import AppKit
import IOKit.ps
import UserNotifications
import LedgerCore

struct BatteryReading {
    let percent:Int, external:Bool, charging:Bool, full:Bool
    let minutes:Int?
    var state:String {external ? (charging ? "正在充电" : (full ? "已充满" : "已接电 · 未充电")) : "电池供电"}
    static func current() -> Self? {
        guard let info=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources=IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {return nil}
        for item in sources {
            guard let d=IOPSGetPowerSourceDescription(info,item)?.takeUnretainedValue() as? [String:Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  d[kIOPSIsPresentKey] as? Bool != false,
                  let n=d[kIOPSCurrentCapacityKey] as? Int,let maxLevel=d[kIOPSMaxCapacityKey] as? Int,
                  maxLevel>0,n>=0,n<=maxLevel,let mode=d[kIOPSPowerSourceStateKey] as? String,
                  [kIOPSBatteryPowerValue,kIOPSACPowerValue].contains(mode) else {continue}
            let ac=mode == kIOPSACPowerValue, charging=d[kIOPSIsChargingKey] as? Bool ?? false
            let estimate=d[ac ? kIOPSTimeToFullChargeKey:kIOPSTimeToEmptyKey] as? Int
            return .init(percent:Int((100*Double(n)/Double(maxLevel)).rounded()),external:ac,charging:charging,full:(d["Is Charged"] as? Bool) ?? (n==maxLevel),minutes:(!ac || charging) ? estimate.flatMap{$0>0 ? $0:nil}:nil)
        }
        return nil
    }
}
struct Health {
    var condition="—", capacity="—", cycles="—"
    static func read() -> Self {
        let p=Process(), io=Pipe()
        p.executableURL=URL(fileURLWithPath:"/usr/sbin/system_profiler");p.arguments=["-json","SPPowerDataType"];p.standardOutput=io
        guard (try? p.run()) != nil else {return .init()}
        let data=io.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
        guard let j=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
              let list=j["SPPowerDataType"] as? [[String:Any]],
              let h=list.compactMap({$0["sppower_battery_health_info"] as? [String:Any]}).first else {return .init()}
        let status=h["sppower_battery_health"] as? String ?? "—"
        return .init(condition:["Good":"正常","Normal":"正常","Service Recommended":"建议检修","Check Battery":"建议检查"][status] ?? status,
                     capacity:h["sppower_battery_health_maximum_capacity"] as? String ?? "—",
                     cycles:(h["sppower_battery_cycle_count"] as? NSNumber)?.stringValue ?? "—")
    }
}
final class BatteryMonitor:NSObject,ObservableObject,UNUserNotificationCenterDelegate {
    let energy = EnergyLog()
    @Published var reading:BatteryReading?
    @Published var health=Health()
    @Published var lowPower=false
    @Published var auth:UNAuthorizationStatus = .notDetermined
    @Published var message:String?
    @Published var requesting=false
    @Published var low=UserDefaults.standard.bool(forKey:"battery.low")
    @Published var target=UserDefaults.standard.bool(forKey:"battery.target")
    @Published var lowLimit=BatteryNotice.low.threshold(UserDefaults.standard.integer(forKey:"battery.low.limit"))
    @Published var targetLimit=BatteryNotice.target.threshold(UserDefaults.standard.integer(forKey:"battery.target.limit"))
    @Published var showPercent=UserDefaults.standard.bool(forKey:"battery.menuPercent")
    @Published private(set) var morning=UserDefaults.standard.bool(forKey:"sleep.morning")
    @Published private(set) var sleepAlert=UserDefaults.standard.bool(forKey:"sleep.alert")
    @Published private(set) var sleepLimit=SleepLossAlert.limit(UserDefaults.standard.integer(forKey:"sleep.limit"))
    var updateMenu:(()->Void)?
    private let prefs=UserDefaults.standard
    private var source:CFRunLoopSource?, powerObserver:NSObjectProtocol?
    private var lastHealth:Date?, healthBusy=false
    var deliveryAllowed:Bool {auth == .authorized || auth == .provisional}
    func start() {
        UNUserNotificationCenter.current().delegate=self
        source=IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else{return};Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue().update()
        },Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let source {CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)}
        else {message="系统电源状态监听不可用，可重新打开应用重试。"}
        powerObserver=NotificationCenter.default.addObserver(forName:.NSProcessInfoPowerStateDidChange,object:nil,queue:.main){[weak self] _ in self?.update()}
        update(); permission()
    }
    func stop(){energy.finish();if let source{CFRunLoopSourceInvalidate(source)};if let powerObserver{NotificationCenter.default.removeObserver(powerObserver)}}
    func update(){
        reading=BatteryReading.current()
        energy.update(reading)
        if lastHealth.map({ !Calendar.current.isDateInToday($0) }) ?? true { refreshHealth() }
        lowPower=ProcessInfo.processInfo.isLowPowerModeEnabled;updateMenu?();evaluate()
    }
    func refreshHealth(){
        guard !healthBusy, lastHealth.map({Date().timeIntervalSince($0)>300}) ?? true else {return}
        healthBusy=true;DispatchQueue.global(qos:.utility).async{
            let h=Health.read();DispatchQueue.main.async{self.health=h;self.energy.sample(h);self.healthBusy=false;self.lastHealth=Date()}
        }
    }
    func permission(){UNUserNotificationCenter.current().getNotificationSettings { s in
        DispatchQueue.main.async {self.auth=s.authorizationStatus;self.evaluate()}
    }}
    func setPercent(_ on:Bool){showPercent=on;prefs.set(on,forKey:"battery.menuPercent");updateMenu?()}
    func enabled(_ n:BatteryNotice)->Bool{n == .low ? low:target}
    func limit(_ n:BatteryNotice)->Int{n == .low ? lowLimit:targetLimit}
    private func key(_ n:BatteryNotice)->String{"battery."+n.rawValue}
    func setLimit(_ n:BatteryNotice,_ value:Int){
        let v=n.threshold(value);guard v != limit(n) else{return}
        if n == .low {lowLimit=v}else{targetLimit=v}
        prefs.set(v,forKey:key(n)+".limit");prefs.removeObject(forKey:key(n)+".sent");evaluate()
    }
    private func store(_ n:BatteryNotice,_ on:Bool){
        if n == .low {low=on}else{target=on}
        prefs.set(on,forKey:key(n));prefs.removeObject(forKey:key(n)+".sent");evaluate()
    }
    func setEnabled(_ n:BatteryNotice,_ on:Bool){
        message=nil
        if !on {store(n,false);return}
        authorizeAlerts {self.store(n,true)}
    }
    func setSleepLimit(_ value:Int){
        sleepLimit=SleepLossAlert.limit(value);prefs.set(sleepLimit,forKey:"sleep.limit")
    }
    func setMorning(_ on: Bool) {
        message=nil
        if !on { morning=false; prefs.set(false,forKey:"sleep.morning"); return }
        authorizeAlerts { self.morning=true; self.prefs.set(true,forKey:"sleep.morning") }
    }
    func setSleepAlert(_ on:Bool){
        message=nil
        if !on {sleepAlert=false;prefs.set(false,forKey:"sleep.alert");return}
        authorizeAlerts {self.sleepAlert=true;self.prefs.set(true,forKey:"sleep.alert")}
    }
    private func authorizeAlerts(_ enable:@escaping ()->Void){
        if deliveryAllowed {enable();return}
        guard !requesting else{return};requesting=true
        UNUserNotificationCenter.current().requestAuthorization(options:[.alert]) { ok,err in
            DispatchQueue.main.async{
                self.requesting=false
                if ok {enable()} else {self.message=err == nil ? "通知未获允许，可到系统通知设置中开启。" : "未能申请通知权限，请检查系统通知设置。"}
                self.permission()
            }
        }
    }
    func reportSleepLoss(_ r:Report,wake:Date){
        let key="sleep.lastNotified"
        let last = prefs.object(forKey:key) as? Date
        let alert = sleepAlert && SleepLossAlert.eligible(r,wake:wake,lastSent:last,threshold:sleepLimit)
        let digest = morning && Overview.morningEligible(r,wake:wake,last:last)
        guard deliveryAllowed, alert || digest else { return }
        prefs.set(r.id,forKey:key)
        let c=UNMutableNotificationContent()
        c.title = alert ? "合盖掉电达到提醒值" : "眠迹 · 睡眠简报"
        let level = r.sawCharger ? "中途接过电" : "电量从 "+String(r.samples[0].level)+"% 变为 "+String(r.samples.last!.level)+"%"
        c.body="合盖 "+span(r)+"，"+level+"，后台唤醒 \(r.wakes.count) 次。"
        UNUserNotificationCenter.current().add(.init(identifier:"sleep.loss",content:c,trigger:nil)){err in
            if err != nil {DispatchQueue.main.async{
                if self.prefs.object(forKey:key) as? Date == r.id {self.prefs.removeObject(forKey:key)}
                self.message="本次睡眠通知未送达，请检查通知权限。"
            }}
        }
    }
    private func evaluate(){
        guard deliveryAllowed, let r=reading else{return}
        for n in BatteryNotice.allCases where enabled(n){
            let k=key(n)+".sent",old=prefs.bool(forKey:k)
            let p=n.transition(level:r.percent,external:r.external,limit:limit(n),latched:old)
            if p.latch != old {prefs.set(p.latch,forKey:k)}
            guard p.send else{continue}
            let c=UNMutableNotificationContent()
            c.title=n == .low ? "电量已降至 \(r.percent)%" : "电量已达到 \(r.percent)%"
            c.body=n == .low ? "当前正在使用电池，提醒值为 \(limit(n))%。" : "已达到你设置的 \(limit(n))% 充电目标。"
            UNUserNotificationCenter.current().add(.init(identifier:key(n),content:c,trigger:nil)){ err in
                if err != nil {DispatchQueue.main.async{self.message="这次提醒未能送达，请检查通知权限。";self.prefs.removeObject(forKey:k)}}
            }
        }
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping(UNNotificationPresentationOptions)->Void){completionHandler([.banner,.list])}
}

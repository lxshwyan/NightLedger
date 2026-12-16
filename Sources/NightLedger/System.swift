import AppKit
import IOKit
import IOKit.ps
import LedgerCore
import UniformTypeIdentifiers

enum PowerLog {
    static func read() throws -> [Report] {
        // Filter before loading stdout: pmset also emits many MB of unrelated assertions.
        let power = Process(), filter = Process(), link = Pipe(), output = Pipe()
        power.executableURL = URL(fileURLWithPath:"/usr/bin/pmset"); power.arguments = ["-g","log"]
        filter.executableURL = URL(fileURLWithPath:"/usr/bin/awk")
        filter.arguments = ["""
        $4 == "Sleep" && /Clamshell Sleep/ { active=(tolower($0) ~ /using batt/) }
        active && $4 == "Assertions" && $5 == "PID" { sub(/ "[^"]*.*/, ""); print; next }
        $4 == "Sleep" || ($4 == "Wake" && $5 != "Requests") || $4 == "DarkWake" || $4 == "Start" {
            print; if ($4 == "Start" || $4 == "Wake") active=0
        }
        """]
        power.standardOutput = link; filter.standardInput = link; filter.standardOutput = output
        try filter.run()
        do { try power.run() } catch { filter.terminate(); throw error }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        power.waitUntilExit(); filter.waitUntilExit()
        guard power.terminationStatus == 0 && filter.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return SleepLog.parse(String(decoding:data,as:UTF8.self))
    }
}
enum Hardware {
    static var battery: Bool {
        guard let source = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let providing = IOPSGetProvidingPowerSourceType(source)?.takeUnretainedValue() else { return false }
        return providing as String == kIOPSBatteryPowerValue
    }
    static var closed: Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return nil }; defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service,"AppleClamshellState" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? Bool
    }
}
// Optional local-use adapter. Missing private symbols disable only this action.
// No shell, external executable, root privileges, or periodic radio polling.
final class Radio {
    private typealias Get = @convention(c) () -> Int32
    private typealias SetPower = @convention(c) (Int32) -> Void
    private let get: Get?, setPower: SetPower?
    init() {
        let h = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth",RTLD_LAZY)
        get = h.flatMap { dlsym($0,"IOBluetoothPreferenceGetControllerPowerState") }.map { unsafeBitCast($0,to:Get.self) }
        setPower = h.flatMap { dlsym($0,"IOBluetoothPreferenceSetControllerPowerState") }.map { unsafeBitCast($0,to:SetPower.self) }
    }
    var available: Bool { return get != nil && setPower != nil }
    var on: Bool? { guard let n = get?(), n == 0 || n == 1 else { return nil }; return n == 1 }
    enum Change {case changed, already, failed}
    func change(_ new: Bool) -> Change {
        guard available, let initial = on else {return .failed}
        if initial == new {return .already}
        setPower?(new ? 1 : 0)
        for _ in 0..<12 { if on == new {return .changed}; Thread.sleep(forTimeInterval:0.06) }
        return on == new ? .changed:.failed
    }
}

final class Model: ObservableObject {
    @Published var activeScene: ActiveScene?
    @Published var sceneError:String?
    @Published var sceneChoice:SceneKind = .sleep
    @Published var toolTab=0
    @Published var reviewTab=0
    @Published var nightIndex=NightIndex([])
    @Published var missedSignals=UserDefaults.standard.array(forKey:"review.missed") as? [Date] ?? []
    var sceneTimer:Timer?
    var activityFilter=""
    @Published var taskWindowVisible=false
    var taskSearch=""
    let battery = BatteryMonitor()
    let wifi = WifiRule()
    let buildRule = BuildRule()
    let environment = EnvironmentLog()
    let quick = QuickActions()
    let appAwake = AppAwake()
    @Published var rulesTab=0
    @Published var reports: [Report] = []
    private(set) var catalog=HistoryCatalog([])
    @Published var historyKind:HistoryKind = .all
    @Published var historyDay:Date?
    @Published var historyPage=0
    @Published var historyReturn=false
    @Published var trendReturn=false
    @Published var weekOffset=0
    @Published var weekWakes=false
    @Published var editingReport:Date?
    @Published var selected: Date?
    func openHistoryReport(_ r:Report){selected=r.id;trendReturn=false;historyReturn=true;page=0}
    func resetHistoryFilter(){historyKind = .all;historyDay=nil;historyPage=0}
    @Published var sidebarHidden=UserDefaults.standard.bool(forKey:"ui.hideSidebar") {
        didSet {prefs.set(sidebarHidden,forKey:"ui.hideSidebar")}
    }
    @Published var page = 8
    @Published var showGuide = false
    @Published var showUpdates = false
    @Published var check: NightCheck? = UserDefaults.standard.data(forKey:"night.check").flatMap {
        try? JSONDecoder().decode(NightCheck.self, from:$0)
    } {
        didSet {
            if let check, let data = try? JSONEncoder().encode(check) { prefs.set(data,forKey:"night.check") }
            else { prefs.removeObject(forKey:"night.check") }
        }
    }

    func navigate(_ destination:Int, rule:Int? = nil, record:Date? = nil) {
        taskSearch=""
        activityFilter=""
        historyReturn = false
        trendReturn = false
        if let rule { rulesTab = rule }
        if destination == 0 || destination == 4 { selected = record }
        if destination == 6 { weekOffset = 0 }
        page = destination
    }

    var featured: Report? { Overview.featured(reports,now:Date()) }

    @Published var loading = false
    @Published var error: String?
    @Published var updated: Date?
    @Published var enabled = UserDefaults.standard.bool(forKey:"rule")
    @Published var activity = UserDefaults.standard.string(forKey:"radioEvent") ?? "尚无执行记录"
    @Published private(set) var radioHistory=UserDefaults.standard.stringArray(forKey:"radioHistory") ?? []
    @Published private(set) var observingRadio=false
    private let observer=RadioObserver()
    private var cycle=LidRadioSession()
    private var lastOpenRadio:Bool?
    private var capturedSleep=false
    private var lidScreenSample:(at:Date,on:Bool?)?
    private let radio = Radio()
    var radioReadable:Bool {radio.available && radio.on != nil}
    private let prefs = UserDefaults.standard
    @Published private(set) var contexts = [Date:RecordContext]()
    @Published var archiveMessage:String?
    private let storage=DispatchQueue(label:"app.nightledger.archive",qos:.utility)
    static var parallelPreview:Bool {
        folder=="app.nightledger.preview3" && !NSRunningApplication.runningApplications(withBundleIdentifier:"app.nightledger.desktop").isEmpty
    }
    private static let folder=Bundle.main.bundleIdentifier ?? "app.nightledger.desktop"
    private let archive=SleepArchive(root:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent(Model.folder+"/History"))
    private var opened=false // storage queue only
    private let cache = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
        .appendingPathComponent(Model.folder+"/reports-v1.json")
    var available: Bool {radio.available}
    var report: Report? {
        if let selected, let match = reports.first(where:{$0.id == selected}) { return match }
        return featured
    }
    func note(_ msg:String) {
        activity=stamp(Date(),"yyyy/MM/dd HH:mm:ss")+"  ·  "+msg
        prefs.set(activity,forKey:"radioEvent")
        radioHistory=Array(([activity]+radioHistory).prefix(80))
        prefs.set(radioHistory,forKey:"radioHistory")
    }
    private func observeRadio(request:Bool=false){
        observer.updated={ [weak self] on in
            guard let self else{return}
            self.observingRadio=self.observer.observing
            if Hardware.closed == false {self.lastOpenRadio=on}
            else if Hardware.closed == true && self.cycle.active && self.enabled && on == true {
                self.closedWake(adapterOn:true)
            }
        }
        if enabled {
            if Hardware.closed == false{lastOpenRadio=radio.on}
            observer.start(request:request)
        }else{observer.stop();lastOpenRadio=nil}
        observingRadio=observer.observing
    }
    func configure(_ yes:Bool) {
        guard activeScene==nil else{return}
        if yes && (!radio.available || radio.on == nil) {note("无法读取蓝牙状态，规则未启用");return}
        prefs.set(yes,forKey:"rule");applyRadio(yes,request:yes)
    }
    func applyRadio(_ yes:Bool,request:Bool) {
        enabled=yes;observeRadio(request:request)
        if !yes {cycle.end();lidScreenSample=nil;restore()}
        note(yes ? "规则已开启，等待下一次合盖睡眠":"规则已关闭")
    }
    private var observation=LidObservation()
    @Published var unconfirmedSleep: Date?
    func screenSlept(){
        if Hardware.closed == true && Hardware.battery { observation.screenOff(Date()) }
        guard enabled,!cycle.active,Hardware.closed == true,Hardware.battery,lidScreenSample == nil else{return}
        let value=radio.on
        lidScreenSample=(Date(),value)
        let state=value.map{$0 ? "开启":"关闭"} ?? "未知"
        note("合盖后屏幕熄灭，蓝牙读数为"+state+"；等系统睡眠通知后再执行")
    }
    func sleep() {
        expireScene()
        observation.sleep()
        if Hardware.closed == true {unconfirmedSleep=nil}
        battery.energy.finish()
        buildRule.sleep(true)
        if Self.parallelPreview {return}
        if Hardware.closed == true && Hardware.battery && !capturedSleep {
            capturedSleep=true
            if !enabled {RuleHistory.shared.record(.bluetooth,.disabled)}
            if !wifi.enabled {RuleHistory.shared.record(.wifi,.disabled)}
            environment.capture()
            wifi.sleep()
        }
        guard enabled else{return}
        guard Hardware.battery else{note("跳过本次睡眠：未确认电池供电");return}
        guard let closed=Hardware.closed else{note("跳过本次睡眠：无法读取盖子状态");return}
        guard closed else{note("跳过本次睡眠：盖子仍开着");return}
        // Never arm just because the display slept: external-display use may continue.
        let before:Bool?
        if let sample=lidScreenSample,Date().timeIntervalSince(sample.at)<30,let value=sample.on{before=value}else{before=lastOpenRadio}
        let step=cycle.begin(current:radio.on,lastOpen:before,owed:prefs.bool(forKey:"restore"))
        runRadio(step)
    }
    func closedWake(adapterOn:Bool=false){
        guard enabled,cycle.active,Hardware.closed == true,Hardware.battery else{return}
        let controlState=radio.on
        if adapterOn,controlState != true,cycle.firstDisagreement(){
            note("合盖期间系统上报蓝牙开启，但控制接口未确认开启；未补关")
        }
        let step=cycle.resumed(current:controlState);runRadio(step)
    }
    func wake(){
        expireScene()
        if Hardware.closed == true {closedWake()}else{restore()}
    }
    private func runRadio(_ step:LidRadioSession.Step){
        switch step{
        case .none:return
        case .alreadyOff:RuleHistory.shared.record(.bluetooth,.skipped);note("合盖时读到蓝牙已关闭，没有发出关闭指令");return
        case .unknown:RuleHistory.shared.record(.bluetooth,.unknown);note("合盖时无法读取蓝牙，没有发出关闭指令");return
        case .observeOnly:note("合盖期间读到蓝牙开启；睡前状态未确认为开启，未改动");return
        case .stillOn:RuleHistory.shared.record(.bluetooth,.stillOn);note("合盖期间仍读到蓝牙开启，本轮不再重试");return
        case .close,.retry:break
        }
        let retry=step == .retry
        let prior=prefs.bool(forKey:"restore")
        switch radio.change(false){
        case .already:RuleHistory.shared.record(.bluetooth,.skipped);note("发送指令前蓝牙已变为关闭，本次未操作")
        case .failed:RuleHistory.shared.record(.bluetooth,.closeFailed);note(retry ? "合盖期间读到蓝牙开启；补关未确认":"已尝试在合盖时关闭蓝牙，未能确认结果")
        case .changed:
            RuleHistory.shared.record(.bluetooth,retry ? .retryClosed:.closed)
            if !prior{
                let when=Date();prefs.set(true,forKey:"restore");prefs.set(when,forKey:"radioOffAt")
                mutate({try self.archive.recordOff(when)})
            }
            note(retry ? "合盖期间读到蓝牙开启，已补关并确认":"合盖时已发送关闭指令，并确认蓝牙关闭")
        }
    }
    func restore() {
        guard Hardware.closed == false else{return}
        if let missed=observation.opened(Date()) {
            unconfirmedSleep=missed
            saveMisses([missed]+missedSignals)
            refresh()
        }
        capturedSleep=false
        wifi.restore()
        buildRule.sleep(false)
        environment.opened()
        if lidScreenSample != nil && !cycle.active && enabled {note("已开盖；仅记录到屏幕熄灭，未进入合盖蓝牙执行流程")}
        lidScreenSample=nil;cycle.end()
        defer{if enabled {lastOpenRadio=radio.on}}
        guard prefs.bool(forKey:"restore") else{return}
        switch radio.change(true){
        case .already:
            RuleHistory.shared.record(.bluetooth,.alreadyOn)
            if let off=prefs.object(forKey:"radioOffAt") as? Date {
                let when=Date()
                mutate({try self.archive.recordRestore(when,off:off,alreadyOn:true)})
            }
            prefs.removeObject(forKey:"restore");prefs.removeObject(forKey:"radioOffAt");note("开盖时蓝牙已经开启，未执行恢复")
        case .changed:
            RuleHistory.shared.record(.bluetooth,.restored)
            let when=Date()
            if let off=prefs.object(forKey:"radioOffAt") as? Date {mutate({try self.archive.recordRestore(when,off:off)})}
            prefs.removeObject(forKey:"restore");prefs.removeObject(forKey:"radioOffAt");note("已恢复睡前的蓝牙状态")
        case .failed:RuleHistory.shared.record(.bluetooth,.restoreFailed);note("未能确认蓝牙恢复，可在控制中心检查")
        }
    }
    private func ensureOpen()throws {
        if !opened {try archive.open(legacy:cache);opened=true}
    }
    var latestSleepChanged:((Report?)->Void)?
    private var queuedWake:Date?
    private func publish(_ snapshot:ArchiveSnapshot,index:HistoryCatalog?=nil){
        if let index {catalog=index;reports=snapshot.reports;if !reports.contains(where:{$0.id==selected}) {selected=nil}}
        if index != nil, let check, !reports.contains(where: { $0.id == check.reference }) {
            self.check = nil
        }
        if let date=unconfirmedSleep, reports.contains(where:{abs($0.start.timeIntervalSince(date))<120}) {
            unconfirmedSleep=nil
        }
        if index != nil {
            nightIndex=NightIndex(reports)
            saveMisses(missedSignals.filter{d in !reports.contains{abs($0.start.timeIntervalSince(d))<120}})
        }
        contexts=snapshot.contexts
        if index != nil {latestSleepChanged?(reports.first)}
    }
    private func mutate(_ action:@escaping ()throws->Void,reindex:Bool=false,done:((Bool)->Void)?=nil){
        storage.async{
            do {
                try self.ensureOpen();try action()
                let s=self.archive.snapshot,i=reindex ? HistoryCatalog(s.reports):nil
                DispatchQueue.main.async{self.publish(s,index:i);done?(true)}
            } catch {
                DispatchQueue.main.async{self.archiveMessage="未能保存本机历史。请检查可用空间和文件权限后重试。";done?(false)}
            }
        }
    }
    func saveNote(_ note:NightNote,for id:Date,done:@escaping(Bool)->Void){mutate({try self.archive.save(note,for:id)},done:done)}
    func deleteReport(_ id:Date){
        let removed = reports.first{$0.id == id}
        let finishedCheck = check?.result(reports)?.later.id == id ? check : nil
        mutate({try self.archive.delete(id)},reindex:true){ok in
        if ok {if let removed {RuleHistory.shared.remove(removed)};if let finishedCheck, self.check == finishedCheck {self.check=nil};self.environment.remove(id);self.historyPage=HistoryPage(count:self.catalog.rows(self.historyKind,day:self.historyDay).count,requested:self.historyPage).index;self.historyReturn=false;self.trendReturn=false;self.page=1}
    }}
    func exportHistory(){
        guard let window=NSApp.keyWindow else{return}
        let panel=NSSavePanel();panel.allowedContentTypes=[.json];panel.nameFieldStringValue="眠迹历史-"+stamp(Date(),"yyyy-MM-dd")+".json"
        panel.message="导出全部归档记录，含进程名称、备注与已确认的蓝牙动作。"
        panel.beginSheetModal(for:window){response in
            guard response == .OK,let url=panel.url else{return}
            self.storage.async{
                do{try self.ensureOpen();try self.archive.export(to:url);DispatchQueue.main.async{self.archiveMessage="已导出到“"+url.lastPathComponent+"”。"}}
                catch{DispatchQueue.main.async{self.archiveMessage="导出失败，请选择其他保存位置后重试。"}}
            }
        }
    }
    func start() {
        storage.async {
            do {
                try self.ensureOpen();let s=self.archive.snapshot,i=HistoryCatalog(s.reports)
                DispatchQueue.main.async{self.publish(s,index:i)}
            } catch {DispatchQueue.main.async{self.error="本机历史未能读取，已保留原文件。"}}
        }
        observeRadio();restore();refresh()
    }
    func refresh(wake:Date?=nil) {
        guard !loading else{if let wake {queuedWake=wake};return}
        loading=true;error=nil
        DispatchQueue.global(qos:.utility).async{
            do{
                let rows=try PowerLog.read()
                self.storage.async{
                    do{
                        try self.ensureOpen();try self.archive.merge(rows)
                        let s=self.archive.snapshot,i=HistoryCatalog(s.reports)
                        DispatchQueue.main.async{
                            self.publish(s,index:i);self.updated=Date();self.error=nil
                            if let wake,let latest=s.reports.first {self.battery.reportSleepLoss(latest,wake:wake)}
                            self.finishedRefresh()
                        }
                    }catch{DispatchQueue.main.async{self.error="归档失败，原有记录已保留。请检查本机存储后重试。";self.finishedRefresh()}}
                }
            }catch{DispatchQueue.main.async{self.error="未能读取系统电源日志，仍可查看已归档记录。";self.finishedRefresh()}}
        }
    }
    private func finishedRefresh(){
        loading=false
        if let wake=queuedWake {queuedWake=nil;refresh(wake:wake)}
    }
    func finishWrites(){storage.sync{}}
}

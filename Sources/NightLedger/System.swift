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
        $4 == "Sleep" && /Clamshell Sleep/ { active=($0 ~ /Using Batt/) }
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
    func change(_ new: Bool) -> Bool {
        guard available, let initial = on else {return false}
        if initial == new {return true}
        setPower?(new ? 1 : 0)
        for _ in 0..<12 { if on == new {return true}; Thread.sleep(forTimeInterval:0.06) }
        return on == new
    }
}

final class Model: ObservableObject {
    let battery = BatteryMonitor()
    let quick = QuickActions()
    let appAwake = AppAwake()
    @Published var rulesTab=0
    @Published var reports: [Report] = []
    private(set) var catalog=HistoryCatalog([])
    @Published var historyKind:HistoryKind = .all
    @Published var historyDay:Date?
    @Published var historyPage=0
    @Published var historyReturn=false
    @Published var selected: Date?
    func openHistoryReport(_ r:Report){selected=r.id;historyReturn=true;page=0}
    func resetHistoryFilter(){historyKind = .all;historyDay=nil;historyPage=0}
    @Published var page = 0
    @Published var loading = false
    @Published var error: String?
    @Published var updated: Date?
    @Published var enabled = UserDefaults.standard.bool(forKey:"rule")
    @Published var activity = UserDefaults.standard.string(forKey:"radioEvent") ?? "尚无执行记录"
    private let radio = Radio()
    private let prefs = UserDefaults.standard
    @Published private(set) var contexts = [Date:RecordContext]()
    @Published var archiveMessage:String?
    private let storage=DispatchQueue(label:"app.nightledger.archive",qos:.utility)
    private let archive=SleepArchive(root:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("app.nightledger.desktop/History"))
    private var opened=false // storage queue only
    private let cache = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("app.nightledger.desktop/reports-v1.json")
    var available: Bool {radio.available}
    var report: Report? {
        if let selected, let match = reports.first(where:{$0.id == selected}) { return match }
        let cal=Calendar.current
        let since=cal.date(byAdding:.day,value:-1,to:cal.startOfDay(for:Date())) ?? Date()
        return reports.first(where:{ r in
            let hour=cal.component(.hour,from:r.start)
            return r.end >= since && r.duration >= 7200 &&
                (!cal.isDate(r.start,inSameDayAs:r.end) || hour < 6)
        }) ?? reports.first
    }
    func note(_ msg:String) {
        activity = Date().formatted(date:.numeric,time:.shortened) + "  ·  " + msg
        prefs.set(activity,forKey:"radioEvent")
    }
    func configure(_ yes:Bool) {
        if yes && (!radio.available || radio.on == nil) {note("无法读取蓝牙状态，规则未启用"); return}
        enabled = yes; prefs.set(yes,forKey:"rule")
        if !yes { restore() }
    }
    func sleep() {
        guard enabled, Hardware.battery, Hardware.closed == true else {return}
        guard let state = radio.on else {note("未能读取蓝牙状态");return}
        guard RadioPolicy.shouldDisable(enabled:enabled,battery:true,lidClosed:true,radioOn:state,owesRestore:prefs.bool(forKey:"restore")) else {return}
        if radio.change(false) {let when=Date(); prefs.set(true,forKey:"restore");prefs.set(when,forKey:"radioOffAt")
            mutate({try self.archive.recordOff(when)});note("合盖睡眠时已关闭蓝牙")}
        else {note("未能确认蓝牙已关闭")}
    }
    func restore() {
        guard RadioPolicy.shouldRestore(owesRestore:prefs.bool(forKey:"restore"),lidOpen:Hardware.closed == false) else { return }
        if radio.on == true {prefs.removeObject(forKey:"restore");prefs.removeObject(forKey:"radioOffAt");note("开盖时蓝牙已经开启");return}
        if radio.change(true) {
            let when=Date()
            if let off=prefs.object(forKey:"radioOffAt") as? Date {mutate({try self.archive.recordRestore(when,off:off)})}
            prefs.removeObject(forKey:"restore");prefs.removeObject(forKey:"radioOffAt");note("已恢复睡前的蓝牙状态")
        }
        else {note("未能恢复蓝牙，可在控制中心手动打开")}
    }
    private func ensureOpen()throws {
        if !opened {try archive.open(legacy:cache);opened=true}
    }
    private func publish(_ snapshot:ArchiveSnapshot,index:HistoryCatalog?=nil){
        if let index {catalog=index;reports=snapshot.reports;if !reports.contains(where:{$0.id==selected}) {selected=nil}}
        contexts=snapshot.contexts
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
    func deleteReport(_ id:Date){mutate({try self.archive.delete(id)},reindex:true){ok in
        if ok {self.historyPage=HistoryPage(count:self.catalog.rows(self.historyKind,day:self.historyDay).count,requested:self.historyPage).index;self.historyReturn=false;self.page=1}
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
        restore();refresh()
    }
    func refresh() {
        guard !loading else{return};loading=true;error=nil
        DispatchQueue.global(qos:.utility).async{
            do{
                let rows=try PowerLog.read()
                self.storage.async{
                    do{
                        try self.ensureOpen();try self.archive.merge(rows)
                        let s=self.archive.snapshot,i=HistoryCatalog(s.reports)
                        DispatchQueue.main.async{self.publish(s,index:i);self.loading=false;self.updated=Date();self.error=nil}
                    }catch{DispatchQueue.main.async{self.loading=false;self.error="归档失败，原有记录已保留。请检查本机存储后重试。"}}
                }
            }catch{DispatchQueue.main.async{self.loading=false;self.error="未能读取系统电源日志，仍可查看已归档记录。"}}
        }
    }
    func finishWrites(){storage.sync{}}
}

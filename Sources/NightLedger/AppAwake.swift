import AppKit
import IOKit.pwr_mgt
import LedgerCore
import UniformTypeIdentifiers

struct ChosenApp:Codable,Identifiable,Equatable{
    let id:String, name:String
    static func from(_ url:URL)->Self?{
        guard url.pathExtension.lowercased()=="app",let b=Bundle(url:url),let id=b.bundleIdentifier,!id.isEmpty,
              id != Bundle.main.bundleIdentifier, b.executableURL != nil else{return nil}
        return Self(id:id,name:b.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? url.deletingPathExtension().lastPathComponent)
    }
}
final class AppAwake:ObservableObject {
    private let defaults:UserDefaults
    @Published private(set) var apps:[ChosenApp]
    @Published private(set) var enabled:Bool
    @Published private(set) var mode:AppMatchMode
    @Published private(set) var pauseEnd:Date?
    @Published private(set) var state:AppAwakeState = .off
    @Published var selectionIssue:String?
    var onChange:(()->Void)?
    private var external:Bool?, sleeping=false, started=false
    private var observer:NSKeyValueObservation?, focusObserver:NSKeyValueObservation?, timer:Timer?
    private var token:IOPMAssertionID?
    init(defaults:UserDefaults = .standard){
        self.defaults=defaults
        apps=defaults.data(forKey:"appAwake.apps").flatMap{try? JSONDecoder().decode([ChosenApp].self,from:$0)} ?? []
        enabled=defaults.bool(forKey:"appAwake.enabled")
        mode=AppMatchMode(rawValue:defaults.string(forKey:"appAwake.mode") ?? "") ?? .running
        pauseEnd=defaults.object(forKey:"appAwake.pause") as? Date
    }
    func start(){started=true;observe();schedulePause();evaluate()}
    func shutdown(){started=false;observer=nil;focusObserver=nil;timer?.invalidate();timer=nil;release()}
    func power(_ value:Bool?){guard external != value else{return};external=value;evaluate()}
    func sleep(_ yes:Bool){sleeping=yes;evaluate()}
    func applyScene(_ on:Bool){enabled=on && !apps.isEmpty;observe();evaluate()}
    func setEnabled(_ yes:Bool){
        guard !yes || !apps.isEmpty else{return}
        enabled=yes;defaults.set(yes,forKey:"appAwake.enabled")
        if !yes {setPause(nil)};observe();evaluate()
    }
    func setMode(_ m:AppMatchMode){mode=m;defaults.set(m.rawValue,forKey:"appAwake.mode");observe();evaluate()}
    func setPause(_ end:Date?){pauseEnd=end;defaults.set(end,forKey:"appAwake.pause");schedulePause();evaluate()}
    private func schedulePause(){
        timer?.invalidate();timer=nil
        guard let end=pauseEnd, end>Date() else{return}
        let t=Timer(fire:end,interval:0,repeats:false){[weak self] _ in self?.setPause(nil)}
        timer=t;RunLoop.main.add(t,forMode:.common)
    }
    private func observe(){
        observer=nil;focusObserver=nil
        guard started,enabled,!apps.isEmpty else{return}
        let w=NSWorkspace.shared
        observer=w.observe(\.runningApplications,options:[.new]){[weak self] _,_ in DispatchQueue.main.async{self?.evaluate()}}
        if mode == .frontmost {focusObserver=w.observe(\.frontmostApplication,options:[.new]){[weak self] _,_ in DispatchQueue.main.async{self?.evaluate()}}}
    }
    func add(_ urls:[URL]){
        selectionIssue=nil
        let valid=urls.compactMap(ChosenApp.from)
        if valid.count != urls.count {selectionIssue="未添加眠迹自身或无法识别的应用。"}
        for item in valid where !apps.contains(where:{$0.id==item.id}) {apps.append(item)}
        persistApps()
    }
    func remove(_ id:String){apps.removeAll{$0.id==id};if apps.isEmpty {setEnabled(false)};persistApps()}
    private func persistApps(){if let data=try? JSONEncoder().encode(apps){defaults.set(data,forKey:"appAwake.apps")};observe();evaluate()}
    func choose(){
        let p=NSOpenPanel();p.title="选择触发规则的应用";p.prompt="添加应用";p.allowedContentTypes=[.applicationBundle];p.allowsMultipleSelection=true;p.canChooseFiles=true;p.canChooseDirectories=false;p.treatsFilePackagesAsDirectories=false;p.directoryURL=URL(fileURLWithPath:"/Applications")
        if p.runModal() == .OK {add(p.urls)}
    }
    private func release(){if let token {_ = IOPMAssertionRelease(token);self.token=nil}}
    func evaluate(){
        guard started else{return}
        let check=enabled && external==true && !sleeping && !(pauseEnd.map{$0>Date()} ?? false)
        let running=check ? Set(NSWorkspace.shared.runningApplications.filter{!$0.isTerminated}.compactMap(\.bundleIdentifier)) : Set<String>()
        let want=AppAwakePolicy.state(enabled:enabled,apps:apps.map(\.id),mode:mode,external:external,awake:!sleeping,pausedUntil:pauseEnd,now:Date(),running:running,frontmost:check && mode == .frontmost ? NSWorkspace.shared.frontmostApplication?.bundleIdentifier:nil)
        var next=want
        if case .matched = want {
            if token==nil {
                var id=IOPMAssertionID(0)
                let code=IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,UInt32(kIOPMAssertionLevelOn),"NightLedger selected application rule" as CFString,&id)
                if code==kIOReturnSuccess {token=id} else {next = .failed}
            }
        }else{release()}
        if next != state {state=next;onChange?()}
    }
    var label:String{
        switch state{
        case .off:return "规则未开启"
        case .noApps:return "尚未选择应用"
        case .paused:return "已暂停至 "+(pauseEnd.map{stamp($0,"HH:mm")} ?? "—")
        case .sleeping:return "系统睡眠中"
        case .awaitingPower:return "等待外接电源"
        case .waiting:return mode == .running ? "等待所选应用运行" : "等待所选应用进入前台"
        case .matched(let ids):return "保持唤醒中 · "+apps.filter{ids.contains($0.id)}.map(\.name).joined(separator:"、")
        case .failed:return "系统未接受保持唤醒请求"
        }
    }
}

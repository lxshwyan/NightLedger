import AppKit
import IOKit.pwr_mgt
import ServiceManagement
import LedgerCore

final class QuickActions:ObservableObject {
    private let prefs=UserDefaults.standard
    @Published private(set) var until:Date?
    @Published private(set) var duration=AwakeDuration.minutes(UserDefaults.standard.integer(forKey:"quick.duration"))
    @Published private(set) var stopOnBattery=UserDefaults.standard.object(forKey:"quick.stopOnBattery") as? Bool ?? true
    @Published private(set) var launchStatus=SMAppService.mainApp.status
    @Published private(set) var items=[LiveAssertion]()
    @Published private(set) var fetched:Date?
    @Published private(set) var reading=false
    @Published var issue:String?
    @Published var listError:String?
    @Published var blockAwake=false
    var menuChanged:(()->Void)?
    private var assertion:IOPMAssertionID?, expiry:Timer?, lastExternal:Bool?
    func choose(_ minutes:Int){duration=AwakeDuration.minutes(minutes);prefs.set(duration,forKey:"quick.duration");menuChanged?()}
    func unplugSetting(_ yes:Bool){stopOnBattery=yes;prefs.set(yes,forKey:"quick.stopOnBattery")}
    func powerChanged(_ external:Bool?){
        guard let external else{return}
        if lastExternal == true && !external && stopOnBattery {stop()}
        lastExternal=external
    }
    func start(){
        guard !blockAwake else{issue="当前场景优先省电，请先结束场景。";return}
        guard assertion == nil else{return}
        issue=nil
        let length=TimeInterval(duration*60)
        var id=IOPMAssertionID(0)
        let result=IOPMAssertionCreateWithDescription(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,"NightLedger timed awake session" as CFString,nil,nil,nil,length,"TimeoutActionRelease" as CFString,&id)
        guard result == kIOReturnSuccess else {issue="系统未接受保持唤醒请求（\(result)）。";return}
        assertion=id;until=Date().addingTimeInterval(length)
        let timer=Timer(timeInterval:length,repeats:false){[weak self] _ in self?.stop()}
        expiry=timer;RunLoop.main.add(timer,forMode:.common)
        menuChanged?();refreshList()
    }
    func stop(){
        guard let id=assertion else{return}
        expiry?.invalidate();expiry=nil;_ = IOPMAssertionRelease(id);assertion=nil;until=nil;menuChanged?()
    }
    func refreshLogin(){launchStatus=SMAppService.mainApp.status}
    func login(_ on:Bool){
        issue=nil
        do{
            if on {try SMAppService.mainApp.register()}else{try SMAppService.mainApp.unregister()}
        }catch{issue="登录项未能更新，可在系统登录项中检查。\n"+error.localizedDescription}
        refreshLogin()
    }
    func settings(){SMAppService.openSystemSettingsLoginItems()}
    func sleepDisplay(){
        issue=nil
        let p=Process();p.executableURL=URL(fileURLWithPath:"/usr/bin/pmset");p.arguments=["displaysleepnow"]
        p.terminationHandler={ [weak self] p in
            if p.terminationStatus != 0 {DispatchQueue.main.async{self?.issue="系统未能关闭显示器。"}}
        }
        do{try p.run()}catch{issue="未能请求显示器休眠。"}
    }
    func refreshList(){
        guard !reading else{return}
        reading=true;listError=nil
        DispatchQueue.global(qos:.utility).async{
            let p=Process(),pipe=Pipe();p.executableURL=URL(fileURLWithPath:"/usr/bin/pmset");p.arguments=["-g","assertions"];p.standardOutput=pipe
            let result:Result<[LiveAssertion],Error>=Result {
                try p.run();let d=pipe.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
                guard p.terminationStatus==0 else{throw CocoaError(.fileReadUnknown)}
                return LiveAssertion.parse(String(decoding:d,as:UTF8.self))
            }
            DispatchQueue.main.async{
                self.reading=false
                switch result{
                case .success(let list):self.items=list;self.fetched=Date()
                case .failure:self.listError="暂时读不到系统电源请求，请刷新重试。"
                }
            }
        }
    }
}

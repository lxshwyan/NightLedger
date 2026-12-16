import AppKit
import ApplicationServices
import LedgerCore
import Darwin
import UserNotifications

struct SystemReading:Sendable {
    var counters:Counters?
    var cpu:Double?, memory:Double?, down:Double?, up:Double?, freeGB:Double?, drain:Double?
    static func read(last:Counters?,battery:Bool)->Self {
        var sample=Self()
        let host=mach_host_self()
        defer {mach_port_deallocate(mach_task_self_,host)}
        var load=host_cpu_load_info()
        var count=mach_msg_type_number_t(MemoryLayout.size(ofValue:load)/MemoryLayout<integer_t>.stride)
        let result=withUnsafeMutablePointer(to:&load) {p in
            p.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
                host_statistics(host,HOST_CPU_LOAD_INFO,$0,&count)
            }
        }
        var net=[String:[UInt32]]()
        var ptr:UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ptr)==0,let head=ptr {
            defer {freeifaddrs(head)}
            var cursor:UnsafeMutablePointer<ifaddrs>?=head
            while let node=cursor?.pointee {
                cursor=node.ifa_next
                guard node.ifa_addr?.pointee.sa_family==UInt8(AF_LINK),
                      node.ifa_flags & UInt32(IFF_UP) != 0,
                      let data=node.ifa_data?.assumingMemoryBound(to:if_data.self) else {continue}
                let name=String(cString:node.ifa_name)
                guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else {continue}
                net[name]=[data.pointee.ifi_ibytes,data.pointee.ifi_obytes]
            }
        }
        let c=load.cpu_ticks
        let now=Counters(ticks:[c.0,c.1,c.2,c.3].map(UInt64.init).reduce(0,+),idle:UInt64(c.2),net:net,time:ProcessInfo.processInfo.systemUptime)
        sample.counters=now
        if let last,now.time-last.time<=35 {
            if result==KERN_SUCCESS,last.ticks>0 {sample.cpu=now.cpu(from:last)}
            sample.down=now.speed(from:last,index:0)
            sample.up=now.speed(from:last,index:1)
        }
        var vm=vm_statistics64()
        var size=mach_msg_type_number_t(MemoryLayout.size(ofValue:vm)/MemoryLayout<integer_t>.stride)
        let ok=withUnsafeMutablePointer(to:&vm){p in
            p.withMemoryRebound(to:integer_t.self,capacity:Int(size)){
                host_statistics64(host,HOST_VM_INFO64,$0,&size)
            }
        }
        if ok==KERN_SUCCESS {
            let pages=Double(vm.active_count)+Double(vm.wire_count)+Double(vm.compressor_page_count)
            sample.memory=min(100,100*pages*Double(vm_kernel_page_size)/Double(ProcessInfo.processInfo.physicalMemory))
        }
        if let free=try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage {
            sample.freeGB=Double(free)/1e9
        }
        if battery {sample.drain=EnergyLog.power(discharge:true)}
        return sample
    }
    static func percent(_ value:Double?)->String {value.map{String(format:"%.0f%%",$0)} ?? "—"}
    static func rate(_ value:Double?)->String {
        guard let value else {return "—"}
        return value>=1e6 ? String(format:"%.1f MB/s",value/1e6):String(format:"%.0f KB/s",value/1000)
    }
}

struct MonitorSettings:Codable,Equatable {
    var cpu=false, memory=false, network=false
    var interval=5
    var alerts=false, checkHang=true, highCPU=true, highRAM=true, disk=true, pressure=true, discharge=true
    var cpuLimit=90, ramGB=4, seconds=30
    var showBar:Bool {cpu || memory || network}
}

@MainActor final class Vitals:ObservableObject {
    static let shared=Vitals()
    @Published var settings:MonitorSettings {
        didSet {
            guard settings != oldValue else {return}
            UserDefaults.standard.set(try? JSONEncoder().encode(settings),forKey:"tools.vitals")
            restart()
        }
    }
    @Published private(set) var reading=SystemReading()
    @Published private(set) var ranking=[ProcessGroup]()
    @Published private(set) var notices=[String]()
    @Published private(set) var noticeError:String?
    @Published private(set) var busy=false
    @Published private(set) var permission=false
    @Published private(set) var pressure=false
    private var pressureSource:DispatchSourceMemoryPressure?
    private var task:Task<Void,Never>?
    private var gate=AlertGate()
    private var previous=[Int32:ProcessSample]()
    private var observing=Set<String>()
    private var suspended=false
    var updateMenu:(()->Void)?
    weak var battery:BatteryMonitor?
    private init(){
        settings=UserDefaults.standard.data(forKey:"tools.vitals").flatMap{try? JSONDecoder().decode(MonitorSettings.self,from:$0)} ?? MonitorSettings()
    }
    var menuText:String {
        var parts=[String]()
        if settings.cpu {parts.append("CPU "+SystemReading.percent(reading.cpu))}
        if settings.memory {parts.append("内存 "+SystemReading.percent(reading.memory))}
        if settings.network {parts.append("↓"+SystemReading.rate(reading.down)+" ↑"+SystemReading.rate(reading.up))}
        return parts.joined(separator:"  ")
    }
    func alerts(_ enabled:Bool) {
        guard enabled else {settings.alerts=false;noticeError=nil;return}
        busy=true
        UNUserNotificationCenter.current().requestAuthorization(options:[.alert]) {ok,_ in
            DispatchQueue.main.async {
                self.busy=false
                self.noticeError=ok ? nil:"请在系统设置的「通知」里允许眠迹发送提醒"
                self.settings.alerts=ok
                self.battery?.permission()
            }
        }
    }
    func observe(_ view:String,_ visible:Bool){
        if visible {guard observing.insert(view).inserted else {return}}
        else {guard observing.remove(view) != nil else {return}}
        restart()
    }
    func sleep(_ value:Bool){guard suspended != value else {return};suspended=value;restart()}
    func restart() {
        task?.cancel()
        updateMenu?()
        let active = !suspended && (settings.showBar || settings.alerts || !observing.isEmpty)
        if active && pressureSource==nil {
            let source=DispatchSource.makeMemoryPressureSource(eventMask:[.normal,.warning,.critical],queue:.main)
            source.setEventHandler{ [weak self] in
                if let data=self?.pressureSource?.data {self?.pressure = !data.contains(.normal)}
            }
            pressureSource=source;source.resume()
        }
        guard active else {
            pressureSource?.cancel();pressureSource=nil;pressure=false
            previous.removeAll();ranking=[];reading=SystemReading()
            return
        }
        task=Task {
            while !Task.isCancelled {
                let list = !observing.isEmpty || (settings.alerts && (settings.highCPU || settings.highRAM || settings.checkHang))
                let apps=list ? ProcessMonitor.applications():[]
                let before=previous,last=reading.counters, batteryMode=battery?.reading?.external==false
                let (next,data)=await Task.detached(priority:.utility){
                    (SystemReading.read(last:last,battery:batteryMode),
                     list ? LocalProcesses.read(apps:apps,previous:before):nil)
                }.value
                guard !Task.isCancelled else {return}
                reading=next
                previous=data?.samples ?? [:]
                ranking=(data?.applications ?? []).sorted{ $0.bytes>$1.bytes }
                permission=AXIsProcessTrusted()
                updateMenu?()
                if settings.alerts {await evaluate()}
                let interval=last == nil ? 1 : max(2,settings.interval)
                do {try await Task.sleep(for:.seconds(interval))} catch {return}
            }
        }
    }
    private func evaluate() async {
        var issues=[String:String]()
        let s=settings
        if s.disk,let free=reading.freeGB,free<10 {issues["disk"]="磁盘可用空间不足 10 GB"}
        if s.pressure && pressure {issues["pressure"]="系统内存压力偏高"}
        if s.discharge,let drain=reading.drain,drain>25 {issues["power"]="电池放电功率超过 25 W"}
        let apps=ranking.filter{$0.root.app?.regular==true && $0.id.pid != getpid() && $0.root.app?.launching==false}
        for group in apps {
            let id=String(group.id.start)+"-\(group.id.pid)"
            if s.highCPU,let cpu=group.cpu,cpu>=Double(s.cpuLimit) {issues["cpu"+id]="\(group.root.name) 的 CPU 持续超过 \(s.cpuLimit)%"}
            if s.highRAM && group.bytes>=UInt64(s.ramGB)*1_073_741_824 {issues["ram"+id]="\(group.root.name) 内存占用达到 \(s.ramGB) GB"}
        }
        if s.checkHang && permission {
            let candidates=apps.map(\.root.sample).filter{$0.state != .stopped && $0.state != .exiting}
            let hung=await withTaskGroup(of:ProcessIdentity?.self){ jobs in
                var results=Set<ProcessIdentity>()
                for (i,process) in candidates.enumerated(){
                    if Task.isCancelled {break}
                    if i>=4,let id=await jobs.next() ?? nil {results.insert(id)}
                    jobs.addTask(priority:.utility){
                        !Task.isCancelled && LocalProcesses.probe(process) == .timedOut ? process.id:nil
                    }
                }
                for await id in jobs {if let id {results.insert(id)}}
                return results
            }
            guard !Task.isCancelled else {return}
            for app in apps where hung.contains(app.id) {
                issues["hang\(app.id.pid)-\(app.id.start)"]="\(app.root.name) 多次未响应，建议在任务管理中检查"
            }
        }
        let now=Date()
        let messages=gate.check(issues,at:now,delay:Double(s.seconds),maximumGap:Double(s.interval*3+6))
        guard !messages.isEmpty else {return}
        notices=Array((messages.map{stamp(now,"HH:mm")+"   "+$0}+notices).prefix(12))
        let content=UNMutableNotificationContent()
        content.title="眠迹 · 电脑状态提醒"
        content.body=messages.prefix(3).joined(separator:"\n")
        do {try await UNUserNotificationCenter.current().add(.init(identifier:UUID().uuidString,content:content,trigger:nil))}
        catch {noticeError="提醒发送失败，请检查通知设置"}
    }
}

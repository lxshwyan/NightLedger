import AppKit
import ApplicationServices
import Darwin
import LedgerCore

enum LocalProcesses {
    static func sample(_ pid: Int32) -> ProcessSample? {
        guard pid > 1 else {return nil}
        var info = proc_bsdinfo()
        let length = Int32(MemoryLayout.size(ofValue:info))
        guard proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,length) == length,
              info.pbi_uid == getuid(), info.pbi_ruid == getuid() else {return nil}
        // Darwin's proc_pid_rusage takes an opaque pointer to a versioned struct.
        var r = rusage_info_v2()
        let status = withUnsafeMutablePointer(to:&r) {
            $0.withMemoryRebound(to:rusage_info_t?.self,capacity:1) {proc_pid_rusage(pid,RUSAGE_INFO_V2,$0)}
        }
        guard status == 0, r.ri_proc_start_abstime != 0 else {return nil}
        let time = mach_absolute_time()
        var buffer = [CChar](repeating:0,count:4*Int(MAXPATHLEN))
        let bytes = proc_pidpath(pid,&buffer,UInt32(buffer.count))
        let path = bytes > 0 ? String(cString:buffer) : ""
        let name = path.isEmpty ? withUnsafeBytes(of:info.pbi_name) {
            String(decoding:$0.prefix(while:{$0 != 0}),as:UTF8.self)
        } : String(path.split(separator:"/").last ?? "")
        let state:ProcessState
        switch Int32(info.pbi_status) {
        case SSTOP: state = .stopped
        case SZOMB: state = .exiting
        case SSLEEP: state = .waiting
        default: state = .running
        }
        return ProcessSample(pid:pid,start:r.ri_proc_start_abstime,parent:Int32(info.pbi_ppid),
                             path:path,name:name.isEmpty ? "PID \(pid)":name,bytes:r.ri_phys_footprint,
                             ticks:r.ri_user_time+r.ri_system_time,time:time,state:state)
    }

    static func read(apps:[ProcessApp],previous:[Int32:ProcessSample]) -> ProcessSnapshot? {
        let filter = UInt32(PROC_UID_ONLY)
        let length = proc_listpids(filter,getuid(),nil,0)
        guard length > 0 else {return nil}
        var pids = [Int32](repeating:0,count:Int(length)/4+128)
        let count = proc_listpids(filter,getuid(),&pids,Int32(pids.count*4))
        guard count > 0 else {return nil}
        var samples = [Int32:ProcessSample]()
        for pid in pids.prefix(Int(count)/4) {
            if let row = sample(pid) {samples[pid]=row}
        }
        guard !samples.isEmpty else {return nil}
        return ProcessSnapshot(samples:samples,apps:apps,previous:previous)
    }

    static func isCurrent(_ sample: ProcessSample) -> Bool {
        guard let current = self.sample(sample.id.pid) else {return false}
        return sample.matchesTarget(current)
    }

    // Read only the application's AX role. Never inspect text, documents or windows.
    static func probe(_ sample:ProcessSample) -> ResponseCheck {
        guard sample.id.pid != getpid(), isCurrent(sample) else { return .unavailable }
        let element=AXUIElementCreateApplication(sample.id.pid)
        guard AXUIElementSetMessagingTimeout(element,1.0) == .success else { return .unavailable }
        var role:CFTypeRef?
        let start=ContinuousClock.now
        let result=AXUIElementCopyAttributeValue(element,kAXRoleAttribute as CFString,&role)
        if result == .success { return .responded }
        if result == .cannotComplete && start.duration(to:.now) >= .milliseconds(900) { return .timedOut }
        return .unavailable
    }
}

@MainActor
final class ProcessMonitor: ObservableObject {
    @Published private(set) var snapshot:ProcessSnapshot?
    @Published private(set) var updated:Date?
    @Published var message:String?
    @Published private(set) var unavailable=false
    @Published private(set) var responses=[ProcessIdentity:AppResponse]()
    @Published private(set) var needsAccess=false
    private var icons=[ProcessIdentity:NSImage]()
    private var feedback:Task<Void,Never>?

    static func applications() -> [ProcessApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated, app.activationPolicy != .prohibited,
                  let name=app.localizedName, let url=app.bundleURL, url.pathExtension=="app",
                  let executable=app.executableURL else {return nil}
            return ProcessApp(pid:app.processIdentifier,name:name,bundle:app.bundleIdentifier ?? "",
                              directory:url.path,executable:executable.path,regular:app.activationPolicy == .regular,
                              launching:!app.isFinishedLaunching)
        }
    }

    func requestAccess() {
        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    func checkResponses() async {
        var previous=[ProcessIdentity:AppResponse]()
        while !Task.isCancelled {
            needsAccess = !AXIsProcessTrusted()
            let targets = needsAccess ? [] : (snapshot?.applications ?? []).compactMap { group -> ProcessSample? in
                let root=group.root
                guard let app=root.app, app.regular, !app.launching, root.id.pid != getpid(),
                      root.sample.state != .stopped, root.sample.state != .exiting else {return nil}
                return root.sample
            }
            // Bound parallelism so an unresponsive app never stalls the main actor or CPU samples.
            let results = await withTaskGroup(of:(ProcessIdentity, ResponseCheck).self) { group in
                var values=[ProcessIdentity:AppResponse]()
                for (index,target) in targets.enumerated() {
                    if Task.isCancelled { break }
                    if index >= 4, let (id,value)=await group.next() {
                        values[id]=AppResponse(previous:previous[id],result:value)
                    }
                    group.addTask(priority:.utility) {
                        (target.id,Task.isCancelled ? .unavailable : LocalProcesses.probe(target))
                    }
                }
                for await (id,value) in group { values[id]=AppResponse(previous:previous[id],result:value) }
                return values
            }
            guard !Task.isCancelled else {return}
            if responses != results {responses=results}
            previous=results
            do {try await Task.sleep(for:snapshot == nil ? .milliseconds(600):.seconds(4))}
            catch {return}
        }
    }

    func icon(_ item:ProcessUsage) -> NSImage? {
        guard item.app != nil else {return nil}
        if let cached=icons[item.id] {return cached}
        let image=NSRunningApplication(processIdentifier:item.id.pid)?.icon
        icons[item.id]=image
        return image
    }

    func run() async {
        var previous=[Int32:ProcessSample]()
        while !Task.isCancelled {
            let apps=Self.applications(), last=previous
            let value=await Task.detached(priority:.utility) {LocalProcesses.read(apps:apps,previous:last)}.value
            guard !Task.isCancelled else {return}
            unavailable=value == nil
            snapshot=value
            updated=Date()
            previous=value?.samples ?? [:]
            icons=icons.filter{previous[$0.key.pid]?.id == $0.key}
            do {try await Task.sleep(nanoseconds:last.isEmpty ? 600_000_000 : 3_000_000_000)}
            catch {return}
        }
    }

    func reveal(_ item:ProcessUsage) {
        guard LocalProcesses.isCurrent(item.sample) else {notice("该进程已结束，请刷新列表");return}
        let path=item.app?.directory ?? item.sample.path
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)])
    }

    func activate(_ item:ProcessUsage) {
        guard let app=NSRunningApplication(processIdentifier:item.id.pid),
              LocalProcesses.isCurrent(item.sample), app.activate(options:[]) else {
            notice("未能切换到该应用")
            return
        }
    }

    private func notice(_ text:String) {
        feedback?.cancel()
        message=text
        feedback=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(5))} catch {return}
            self?.message=nil
        }
    }

    func end(_ item:ProcessUsage,force:Bool) {
        let access=ProcessAccess.evaluate(item,current:getpid())
        guard access != .protected else {notice("此进程仅供查看");return}
        let pid=item.id.pid
        let app=NSRunningApplication(processIdentifier:pid)
        guard LocalProcesses.isCurrent(item.sample) else {notice("进程已退出或已更换，未执行操作");return}
        let accepted:Bool
        if access == .application {
            guard let app, !app.isTerminated, app.executableURL?.path == item.sample.path,
                  app.bundleIdentifier == item.app?.bundle || (app.bundleIdentifier == nil && item.app?.bundle == "") else {
                notice("应用身份已改变，请刷新列表");return
            }
            accepted=force ? app.forceTerminate() : app.terminate()
        } else {
            guard app?.activationPolicy != .regular else {notice("请从应用列表退出此应用");return}
            accepted=Darwin.kill(pid,force ? SIGKILL:SIGTERM)==0
        }
        guard accepted else {notice("未能结束「"+item.name+"」，请检查权限或稍后重试");return}
        feedback?.cancel()
        message="已向「"+item.name+"」发送退出请求"
        feedback=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(2))} catch {return}
            let running=LocalProcesses.isCurrent(item.sample)
            self?.notice("「"+item.name+"」"+(running ? "仍在运行，请检查是否有保存提示":"已退出"))
        }
    }
}

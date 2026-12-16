import AppKit
import ApplicationServices
import ScreenCaptureKit
import LedgerCore

struct WindowTarget: Identifiable {
    let id = UUID()
    let app: NSRunningApplication
    let name: String
    let title: String
    let window: AXUIElement?
    let frame: CGRect?
    let minimized: Bool
    let search: WindowSearchKey

    init(_ app: NSRunningApplication, name: String, title: String = "", window: AXUIElement? = nil,
         frame: CGRect? = nil, minimized: Bool = false) {
        self.app=app
        self.name=name
        self.title=title
        self.window=window
        self.frame=frame
        self.minimized=minimized
        search=WindowSearchKey(name:name,title:title,bundle:app.bundleIdentifier ?? "",pid:app.processIdentifier)
    }
}

enum WindowCatalog {
    private static func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element,key as CFString,&result) == .success else { return nil }
        return result
    }

    private static func bounds(_ element: AXUIElement) -> CGRect? {
        guard let pos=value(element,kAXPositionAttribute), let size=value(element,kAXSizeAttribute),
              CFGetTypeID(pos)==AXValueGetTypeID(), CFGetTypeID(size)==AXValueGetTypeID() else {return nil}
        var p=CGPoint.zero, s=CGSize.zero
        guard AXValueGetValue(pos as! AXValue,.cgPoint,&p),AXValueGetValue(size as! AXValue,.cgSize,&s) else {return nil}
        return CGRect(origin:p,size:s)
    }

    // Limit time spent waiting on apps which are busy or don't implement accessibility.
    private static func windows(_ app: NSRunningApplication, name: String, includeMinimized: Bool) -> [WindowTarget] {
        let root=AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.15)
        guard let windows=value(root,kAXWindowsAttribute) as? [AXUIElement] else {return [WindowTarget(app,name:name)]}
        var result=[WindowTarget]()
        var skipped=false
        for window in windows {
            if Task.isCancelled {return []}
            AXUIElementSetMessagingTimeout(window,0.12)
            let subrole=value(window,kAXSubroleAttribute) as? String
            if subrole == kAXFloatingWindowSubrole || subrole == kAXSystemDialogSubrole {continue}
            let minimized=value(window,kAXMinimizedAttribute) as? Bool ?? false
            if !includeMinimized && minimized {skipped=true;continue}
            let title=value(window,kAXTitleAttribute) as? String ?? ""
            let frame=bounds(window)
            if title.isEmpty && (frame?.height ?? 0)<45 {continue}
            result.append(WindowTarget(app,name:name,title:title,window:window,frame:frame,minimized:minimized))
        }
        if result.isEmpty && !skipped {return [WindowTarget(app,name:name)]}
        return result
    }

    static func load(apps: [NSRunningApplication], front: pid_t?, individual: Bool,
                     includeMinimized: Bool) async -> [WindowTarget] {
        let layers=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        let order=layers.compactMap { info -> pid_t? in
            guard info[kCGWindowLayer as String] as? Int == 0 else {return nil}
            return (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
        }
        // Order by visible windows first, retaining the app's own front-to-back window order.
        let sorted=apps.sorted { a,b in
            func rank(_ pid: pid_t) -> Int {pid == front ? -1 : order.firstIndex(of:pid) ?? Int.max}
            return rank(a.processIdentifier)<rank(b.processIdentifier)
        }
        let entries=await withTaskGroup(of:(Int,[WindowTarget]).self) { group in
            var collected=[[WindowTarget]](repeating:[],count:sorted.count)
            for (index,app) in sorted.enumerated() {
                if Task.isCancelled {break}
                if index>=6, let (i,items)=await group.next() {collected[i]=items}
                group.addTask {
                    guard !app.isTerminated, let name=app.localizedName, !Task.isCancelled else {return (index,[])}
                    if individual && app.processIdentifier != getpid() {
                        return (index,windows(app,name:name,includeMinimized:includeMinimized))
                    }
                    return (index,[WindowTarget(app,name:name)])
                }
            }
            for await (i,items) in group {collected[i]=items}
            return collected
        }
        var result=entries.flatMap{$0}
        // Interleave the first few windows when the front app owns many of them.
        var slots=[pid_t:Int]()
        let ranks=result.map { item -> Int in
            let pid=item.app.processIdentifier
            let n=slots[pid,default:0]
            slots[pid]=n+1
            if n==0 && pid==front {return -1}
            return order.indices.lazy.filter{order[$0]==pid}.dropFirst(n).first ?? Int.max
        }
        result=ranks.indices.sorted{ranks[$0]<ranks[$1]}.map{result[$0]}
        return result
    }

    static func raise(_ target: WindowTarget) -> Bool {
        guard let window=target.window, !target.app.isTerminated else {return false}
        AXUIElementSetMessagingTimeout(window,0.75)
        var pid:pid_t=0
        guard AXUIElementGetPid(window,&pid) == .success, pid==target.app.processIdentifier else {return false}
        if target.minimized || (value(window,kAXMinimizedAttribute) as? Bool == true) {
            guard AXUIElementSetAttributeValue(window,kAXMinimizedAttribute as CFString,kCFBooleanFalse) == .success else {return false}
        }
        let owner=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(owner,0.35)
        if !target.app.isActive {
            _=AXUIElementSetAttributeValue(owner,kAXFrontmostAttribute as CFString,kCFBooleanTrue)
        }
        _=AXUIElementSetAttributeValue(window,kAXMainAttribute as CFString,kCFBooleanTrue)
        _=AXUIElementSetAttributeValue(window,kAXFocusedAttribute as CFString,kCFBooleanTrue)
        if AXUIElementPerformAction(window,kAXRaiseAction as CFString) == .success {return true}
        return value(window,kAXMainAttribute) as? Bool == true && value(window,kAXMinimizedAttribute) as? Bool != true
    }
}

enum WindowThumbnails {
    static func read(_ targets:[WindowTarget], receive:@escaping @MainActor (UUID,CGImage)->Void) async {
        guard !targets.isEmpty, !Task.isCancelled, CGPreflightScreenCaptureAccess(),
              let content=try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true) else {return}
        for item in targets {
            if Task.isCancelled {return}
            guard item.window != nil, !item.minimized, !item.app.isTerminated else {continue}
            let matches=content.windows.filter{$0.windowLayer==0 && $0.owningApplication?.processID==item.app.processIdentifier}
            guard let i=WindowSelection.matchingPreview(title:item.title,frame:item.frame,candidates:matches.map{($0.title ?? "",$0.frame)}) else {continue}
            let match=matches[i], frame=match.frame
            guard frame.width>0,frame.height>0 else {continue}
            let filter=SCContentFilter(desktopIndependentWindow:match)
            let config=SCStreamConfiguration()
            let factor=min(640/frame.width,400/frame.height)
            config.width=max(1,Int(frame.width*factor))
            config.height=max(1,Int(frame.height*factor))
            config.showsCursor=false
            if let image=try? await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config),!Task.isCancelled {
                await receive(item.id,image)
            }
        }
    }
}

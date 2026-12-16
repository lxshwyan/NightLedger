import SwiftUI
import ApplicationServices
import LedgerCore

extension Tile {
    var icon:String {
        switch self {
        case .left:return "rectangle.lefthalf.filled"
        case .right:return "rectangle.righthalf.filled"
        case .maximize:return "arrow.up.left.and.arrow.down.right"
        case .center:return "rectangle.center.inset.filled"
        case .restore:return "arrow.uturn.backward"
        case .next:return "display.2"
        case .topLeft:return "arrow.up.left"
        case .topRight:return "arrow.up.right"
        case .bottomLeft:return "arrow.down.left"
        case .bottomRight:return "arrow.down.right"
        }
    }
}

@MainActor
final class WindowLayout:ObservableObject {
    static let shared=WindowLayout()
    @Published private(set) var lastApp:NSRunningApplication?
    @Published private(set) var issue:String?
    private var saved=[(window:AXUIElement,app:NSRunningApplication,frame:CGRect)]()
    private var observer:NSObjectProtocol?
    private var pending=[(window:AXUIElement,token:UUID,task:Task<Void,Never>)]()
    private var latest:UUID?
    var target:NSRunningApplication? {
        if let front=NSWorkspace.shared.frontmostApplication,front.processIdentifier != getpid(),front.activationPolicy == .regular {return front}
        return lastApp?.isTerminated == false ? lastApp:nil
    }
    func start() {
        lastApp=target ?? NSWorkspace.shared.runningApplications.first {
            $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !$0.isTerminated && !$0.isHidden
        }
        observer=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification, object:nil,queue:.main){ [weak self] n in
            guard let app=n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,app.activationPolicy == .regular,app.processIdentifier != getpid() else {return}
            MainActor.assumeIsolated { self?.lastApp=app }
        }
    }
    private func fail(_ message:String) {
        issue=message
        if !NSApp.isActive {NSSound.beep()}
    }
    func apply(_ tile:Tile, item:WindowTarget?=nil, requested:NSRunningApplication?=nil) {
        issue=nil
        let token=UUID()
        latest=token
        guard AXIsProcessTrusted() else {fail("请在系统设置中允许眠迹使用辅助功能");return}
        guard let app=item?.app ?? requested ?? target,app.processIdentifier != getpid(),!app.isTerminated else {fail("请先选中其他应用的窗口");return}
        let root=AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.24)
        var focused=item?.window
        if item == nil,let value=WindowCatalog.value(root,kAXFocusedWindowAttribute),CFGetTypeID(value)==AXUIElementGetTypeID() {
            focused=(value as! AXUIElement)
        }
        guard let window=focused,WindowCatalog.owned(window,by:app),
              let current=WindowCatalog.bounds(window),
              WindowCatalog.value(window,"AXFullScreen") as? Bool != true,
              WindowCatalog.value(window,kAXMinimizedAttribute) as? Bool != true,
              let primary=NSScreen.screens.first else {fail("请先退出全屏或还原窗口");return}
        let areas=NSScreen.screens.map { screen in
            let r=screen.visibleFrame
            return CGRect(x:r.minX,y:primary.frame.maxY-r.maxY,width:r.width,height:r.height)
        }
        func coverage(_ i:Int)->CGFloat {
            let r=areas[i].intersection(current)
            return r.isNull ? 0 : r.width*r.height
        }
        guard let source=areas.indices.max(by:{coverage($0)<coverage($1)}) else {return}
        if tile == .next && areas.count<2 {fail("未连接第二块显示器");return}
        let area=areas[tile == .next ? (source+1)%areas.count:source]
        saved.removeAll{$0.app.isTerminated}
        let previous=saved.first{CFEqual($0.window,window)}?.frame
        guard var frame=tile.frame(current:current,area:area,previous:previous) else {fail("此窗口还没有可还原的布局");return}
        if tile == .restore && !areas.contains(where:{$0.intersects(frame)}) {
            frame=Tile.center.frame(current:frame,area:area) ?? current
        }
        if previous==nil {
            if saved.count>=64 {saved.removeFirst()}
            saved.append((window,app,current))
        }
        pending.filter{CFEqual($0.window,window)}.forEach{$0.task.cancel()}
        let task=Task { @MainActor in
            defer { pending.removeAll{$0.token==token} }
            var placement=WindowPlacement(frame:frame,area:tile == .restore ? nil:area)
            @MainActor func report(_ message:String) {
                if latest==token {fail(message)}
            }
            while !Task.isCancelled {
                guard WindowCatalog.owned(window,by:app),
                      WindowCatalog.value(window,"AXFullScreen") as? Bool != true,
                      WindowCatalog.value(window,kAXMinimizedAttribute) as? Bool != true,
                      let observed=WindowCatalog.bounds(window) else {
                    report("窗口已关闭或暂时不可调整");return
                }
                let key:String
                let value:AXValue?
                switch placement.next(observed:observed) {
                case .move(var point):
                    key=kAXPositionAttribute
                    value=AXValueCreate(.cgPoint,&point)
                case .resize(var size):
                    key=kAXSizeAttribute
                    value=AXValueCreate(.cgSize,&size)
                case .moveLimited:
                    report("该应用不支持移动到此位置");return
                case .sizeLimited:
                    report("应用限制了窗口尺寸，已尽量贴合");return
                case .done:
                    if tile == .restore {saved.removeAll{CFEqual($0.window,window)}}
                    return
                }
                guard let value else {report("未能调整窗口");return}
                _=AXUIElementSetAttributeValue(window,key as CFString,value)
                // During an AppKit animation an immediate read can report the
                // requested frame, then regress to an intermediate frame. Sample
                // on later turns before spending a retry or reporting failure.
                var samples=PlacementSamples()
                for _ in 0..<14 {
                    do {try await Task.sleep(for:.milliseconds(85))} catch {return}
                    guard !Task.isCancelled, !app.isTerminated,
                          let r=WindowCatalog.bounds(window) else {break}
                    let reached=key==kAXPositionAttribute ? r.origin==frame.origin : r.size==frame.size
                    if samples.settled(r,reached:reached) {break}
                }
            }
        }
        pending.append((window,token,task))
        if requested != nil || item != nil {
            _=app.activate(options:[])
            _=AXUIElementPerformAction(window,kAXRaiseAction as CFString)
        }
    }
}

extension WindowCatalog {
    static func owned(_ w:AXUIElement,by app:NSRunningApplication)->Bool {
        var pid:pid_t=0
        AXUIElementSetMessagingTimeout(w,0.25)
        return !app.isTerminated && AXUIElementGetPid(w,&pid) == .success && pid==app.processIdentifier
    }
    static func manage(_ item:WindowTarget, close:Bool)->Bool {
        guard let w=item.window,owned(w,by:item.app) else {return false}
        if close {
            guard let button=value(w,kAXCloseButtonAttribute),CFGetTypeID(button)==AXUIElementGetTypeID() else {return false}
            return AXUIElementPerformAction(button as! AXUIElement,kAXPressAction as CFString) == .success
        }
        return AXUIElementSetAttributeValue(w,kAXMinimizedAttribute as CFString,(item.minimized ? kCFBooleanFalse:kCFBooleanTrue)) == .success
    }
}

enum WindowAction {case inspect, hide, quit, close, minimize, tile(Tile)}

extension WindowSwitcher {
    func perform(_ action:WindowAction, on target:WindowTarget) {
        dismiss()
        DispatchQueue.main.async {
            let app=target.app
            guard !app.isTerminated,app.processIdentifier != getpid() else {return}
            var ok=true
            switch action {
            case .inspect:self.inspect?(app.processIdentifier)
            case .tile(let tile):WindowLayout.shared.apply(tile,item:target)
            case .hide:ok=app.hide()
            case .quit:
                guard app.bundleIdentifier != "com.apple.finder",app.activationPolicy == .regular,
                      let sample=LocalProcesses.sample(app.processIdentifier),sample.path==app.executableURL?.path else {return}
                let alert=NSAlert()
                alert.messageText="退出「\(target.name)」？"
                alert.informativeText="将请求正常退出，所有窗口都会关闭。请留意应用的保存提示。"
                alert.addButton(withTitle:"取消");alert.addButton(withTitle:"退出")
                NSApp.activate()
                guard alert.runModal() == .alertSecondButtonReturn,!app.isTerminated,LocalProcesses.isCurrent(sample) else {return}
                ok=app.terminate()
            case .close,.minimize:
                if case .close=action {ok=WindowCatalog.manage(target,close:true)}
                else {ok=WindowCatalog.manage(target,close:false)}
            }
            if !ok {
                let a=NSAlert();a.messageText="未能完成操作"
                a.informativeText="窗口可能已关闭、没有响应或不支持此操作。"
                NSApp.activate();a.runModal()
            }
        }
    }
}

// Anchor each lazily rendered cell to its real, clipped AppKit bounds.
// A grid index inferred from the pointer would be wrong after scrolling.
final class TargetAnchor:NSView {
    var itemID:UUID?
    override func hitTest(_ point:NSPoint)->NSView? {nil}
}
struct WindowAnchor:NSViewRepresentable {
    let itemID:UUID
    func makeNSView(context:Context)->TargetAnchor {
        let anchor=TargetAnchor()
        WindowSwitcher.shared.anchors.add(anchor)
        return anchor
    }
    func updateNSView(_ view:TargetAnchor,context:Context){view.itemID=itemID}
}

private final class WindowCommand:NSMenuItem {
    var run:(()->Void)?
    @objc func invoke(){run?()}
}

extension WindowSwitcher {
    func performMenu(_ item:WindowTarget){
        guard let anchor=anchors.allObjects.first(where:{$0.itemID==item.id && !$0.visibleRect.isEmpty}) else {return}
        openMenu(point:anchor.convert(NSPoint(x:anchor.visibleRect.midX,y:anchor.visibleRect.midY),to:nil))
    }
    func actionsMenu(for item:WindowTarget)->NSMenu {
        let menu=NSMenu()
        menu.autoenablesItems=false
        func add(_ title:String,_ symbol:String,_ action:WindowAction?,to parent:NSMenu?=nil,enabled:Bool=true){
            let cmd=WindowCommand(title:title,action:#selector(WindowCommand.invoke),keyEquivalent:"")
            cmd.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            cmd.target=cmd
            cmd.isEnabled=enabled
            cmd.run={ [weak self] in
                if let action {self?.perform(action,on:item)}else{self?.choose(item)}
            }
            (parent ?? menu).addItem(cmd)
        }
        add("切换到此窗口","macwindow",nil)
        guard item.app.processIdentifier != getpid() else {return menu}
        if item.window != nil {
            let layouts=NSMenu(title:"窗口布局")
            layouts.autoenablesItems=false
            for tile in Tile.allCases {
                add(tile.rawValue,tile.icon,.tile(tile),to:layouts,enabled:tile != .next || NSScreen.screens.count>1)
            }
            let branch=menu.addItem(withTitle:"窗口布局",action:nil,keyEquivalent:"")
            branch.image=NSImage(systemSymbolName:"rectangle.split.2x1",accessibilityDescription:nil)
            branch.submenu=layouts
            branch.isEnabled = !item.minimized
            add(item.minimized ? "还原窗口":"最小化窗口","minus.circle",.minimize)
            add("关闭窗口","xmark.circle",.close)
        }
        menu.addItem(.separator())
        add("查看 CPU 与内存","cpu",.inspect)
        add("隐藏应用","eye.slash",.hide)
        if item.app.bundleIdentifier != "com.apple.finder" {
            add("退出「"+item.name+"」…","power",.quit)
        }
        return menu
    }
}

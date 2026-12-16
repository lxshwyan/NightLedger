import SwiftUI
import LedgerCore
import ApplicationServices

enum SwitchStyle:String, Codable, CaseIterable {
    case titles="窗口标题", icons="应用图标", thumbnails="缩略图"
    var symbol:String {
        switch self {
        case .titles: return "list.bullet.rectangle"
        case .icons: return "square.grid.3x2"
        case .thumbnails: return "rectangle.grid.2x2"
        }
    }
}

struct SwitchOptions: Codable {
    var style=SwitchStyle.titles
    var size=1
    var theme=0
    var release=true
    var pointerScreen=true
    var includeHidden=true
    var includeMinimized=true
    var excluded=Set<String>()
}

private final class SwitchPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    override func resignKey() {
        super.resignKey()
        if isVisible && !WindowSwitcher.shared.trackingMenu {WindowSwitcher.shared.dismiss()}
    }
    override func sendEvent(_ event:NSEvent) {
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            if WindowSwitcher.shared.openMenu(point:event.locationInWindow) {return}
        }
        if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true {
            let picker=WindowSwitcher.shared
            switch event.keyCode {
            case 53: picker.dismiss();return
            case 36,76: picker.choose();return
            case 48: picker.move(event.modifierFlags.contains(.shift) ? -1:1);return
            case 125: picker.moveRow(down:true);return
            case 126: picker.moveRow(down:false);return
            default:break
            }
            if picker.query.isEmpty && [123,124].contains(event.keyCode) {
                picker.move(event.keyCode==123 ? -1:1);return
            }
        }
        super.sendEvent(event)
        if event.type == .keyDown, isKeyWindow, let editor=firstResponder as? NSTextView {
            WindowSwitcher.shared.composition(editor.hasMarkedText() ? editor.string : nil)
        }
    }
}

@MainActor
final class WindowSwitcher:ObservableObject {
    static let shared=WindowSwitcher()
    private static let optionsKey="switch.options"
    private static let shortcutKey="switch.hotKey"
    private let keys=SwitchHotKeys()
    @Published var options:SwitchOptions {
        didSet {if let data=try? JSONEncoder().encode(options) {UserDefaults.standard.set(data,forKey:Self.optionsKey)}}
    }
    @Published private(set) var shortcut=WindowShortcut.off
    @Published private(set) var conflict:String?
    @Published private(set) var trusted=false
    @Published private(set) var recording=false
    @Published var query="" {didSet {filter()}}
    @Published private(set) var results=[WindowTarget]()
    @Published private(set) var index=0
    @Published private(set) var loading=false
    @Published private(set) var status:String?
    private var targets=[WindowTarget]()
    private var panel:SwitchPanel?
    private var reading:Task<Void,Never>?
    private var releaseWatch:Timer?
    private var offset=0
    private var marked:String?
    private var released=false
    private var width:CGFloat=650
    private var height:CGFloat=460
    private var available=CGRect.zero
    private var layout=ThumbnailLayout(screen:CGSize(width:960,height:680),size:1)
    private var generation=UUID()
    var inspect:((pid_t)->Void)?
    var showMain:(()->Void)?
    var style:SwitchStyle {
        guard trusted else {return .icons}
        return options.style == .thumbnails && !recording ? .titles : options.style
    }
    var columns:Int {
        switch style {
        case .icons:return max(1,Int((width-24)/104))
        case .titles:return 1
        case .thumbnails:return layout.columns
        }
    }
    var rowHeight:CGFloat {style == .icons ? 93 : style == .titles ? 49 : layout.rowHeight}
    var selected:WindowTarget? {results.indices.contains(index) ? results[index]:nil}

    private init() {
        options=UserDefaults.standard.data(forKey:Self.optionsKey).flatMap{try? JSONDecoder().decode(SwitchOptions.self,from:$0)} ?? SwitchOptions()
    }
    func start() {
        if let raw=UserDefaults.standard.string(forKey:Self.shortcutKey),let key=WindowShortcut(rawValue:raw){configure(key)}
    }
    func configure(_ choice:WindowShortcut) {
        if choice == .option && !NSRunningApplication.runningApplications(withBundleIdentifier:"com.lwouis.alt-tab-macos").isEmpty {
            conflict="AltTab 正在运行。请先退出它，或选择其他快捷键。"
            return
        }
        guard keys.register(choice) else {
            if !keys.register(shortcut) {shortcut = .off}
            conflict="快捷键已被占用，请换一个组合。"
            return
        }
        conflict=nil
        shortcut=choice
        UserDefaults.standard.set(choice.rawValue,forKey:Self.shortcutKey)
    }
    func permissions() {
        trusted=AXIsProcessTrusted()
        recording=options.style == .thumbnails && CGPreflightScreenCaptureAccess()
    }
    func requestAccessibility() {
        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true]
        _=AXIsProcessTrustedWithOptions(options as CFDictionary)
        permissions()
    }
    func requestCapture() {
        if !CGRequestScreenCaptureAccess(),let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        permissions()
    }
    func open(step:Int=0) {
        if panel != nil {move(step == 0 ? 1 : step);return}
        permissions()
        let token=UUID()
        generation=token
        let front=NSWorkspace.shared.frontmostApplication?.processIdentifier
        let apps=NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && !app.isTerminated && (options.includeHidden || !app.isHidden)
                && !options.excluded.contains(app.bundleIdentifier ?? "")
        }
        offset=step
        released=false
        loading=true
        status=nil
        query=""
        let individual=style != .icons, include=options.includeMinimized
        let mouse=NSEvent.mouseLocation
        let preferred=options.pointerScreen ? NSScreen.screens.first{$0.frame.contains(mouse)} : NSScreen.screens.first
        let screen=(preferred ?? NSScreen.main)?.visibleFrame ?? CGRect(x:0,y:0,width:960,height:680)
        let scale=options.size == 0 ? 0.84 : options.size == 2 ? 1.2 : 1
        available=screen
        layout=ThumbnailLayout(screen:screen.size,size:options.size)
        width=style == .thumbnails ? layout.width : min(screen.width-36,(style == .titles ? 640.0:784.0)*scale)
        height=style == .thumbnails ? layout.maximumHeight : min(screen.height-40,(style == .icons ? 440.0:534.0)*scale)
        let rect=NSRect(x:screen.midX-width/2,y:screen.midY-height/2,width:width,height:height).integral
        let w=SwitchPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        w.title="眠迹 · 切换窗口"
        w.isReleasedWhenClosed=false
        w.isOpaque=false
        w.backgroundColor = .clear
        w.hasShadow=true
        w.hidesOnDeactivate=false
        w.level = .popUpMenu
        w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        w.animationBehavior = .none
        w.appearance=options.theme==0 ? nil : NSAppearance(named:options.theme==1 ? .aqua:.darkAqua)
        panel=w
        w.contentView=NSHostingView(rootView:WindowPalette(picker:self))
        w.setFrame(rect,display:true)
        w.makeKeyAndOrderFront(nil)
        if step != 0 && options.release {
            let timer=Timer(timeInterval:0.025,repeats:true) { [weak self] _ in
                MainActor.assumeIsolated {
                    if !NSEvent.modifierFlags.contains(.option) {self?.releaseOption()}
                }
            }
            releaseWatch=timer
            RunLoop.main.add(timer,forMode:.common)
        }
        reading=Task { [weak self] in
            let entries=await WindowCatalog.load(apps:apps,front:front,individual:individual,includeMinimized:include)
            guard !Task.isCancelled,let self,self.generation==token else {return}
            self.targets=entries
            self.loading=false
            self.filter()
            let initial = entries.first?.app.processIdentifier==front ? self.offset : max(0,self.offset-1)
            if self.query.isEmpty {self.move(initial)}
            if self.released && self.query.isEmpty {self.choose()}
        }
    }

    var trackingMenu=false
    let anchors=NSHashTable<TargetAnchor>.weakObjects()
    @discardableResult func openMenu(point:NSPoint?=nil)->Bool {
        guard let panel,!trackingMenu else {return false}
        let item:WindowTarget?
        if let point {
            guard let anchor=anchors.allObjects.first(where:{$0.window===panel && $0.visibleRect.contains($0.convert(point,from:nil))}) else {return false}
            item=results.first{$0.id==anchor.itemID}
        } else {item=selected}
        guard let item else {return false}
        holdForMenu()
        trackingMenu=true
        let location=panel.convertPoint(toScreen:point ?? NSPoint(x:panel.frame.width-150,y:42))
        let menu=actionsMenu(for:item)
        let level=panel.level
        panel.level = .floating
        menu.popUp(positioning:nil,at:location,in:nil)
        trackingMenu=false
        if self.panel===panel {
            panel.level=level
            if !panel.isKeyWindow {dismiss()}
        }
        return true
    }
    func holdForMenu() {
        releaseWatch?.invalidate()
        releaseWatch=nil
        released=false
    }
    private func releaseOption() {
        releaseWatch?.invalidate(); releaseWatch=nil
        guard query.isEmpty && marked == nil else {return}
        released=true
        if !loading {choose()}
    }
    func composition(_ text:String?) {
        guard text != marked else {return}
        marked=text
        filter()
    }
    private func filter() {
        status=nil
        // Chinese input methods may insert syllable separators while composing.
        let term=marked?.replacingOccurrences(of:"'",with:"") ?? query
        results=term.isEmpty ? targets : targets.filter{$0.search.matches(term)}
        index=0
        if let panel, !loading {
            let rows=max(1,(results.count+columns-1)/columns)
            let desired=style == .thumbnails ? layout.height(count:results.count) : min(height,118+CGFloat(rows)*rowHeight)
            // Keep the search bar stationary while typing. Only the bottom edge moves.
            let frame=panel.frame
            let top=term.isEmpty ? available.midY+desired/2 : min(available.maxY-12,max(frame.maxY,available.minY+desired+12))
            let next=CGRect(x:frame.minX,y:top-desired,width:frame.width,height:desired).integral
            if next != frame {panel.setFrame(next,display:true)}
        }
    }
    func move(_ delta:Int) {
        status=nil
        if loading {offset+=delta;return}
        index=WindowSelection.move(index,by:delta,count:results.count)
    }
    func moveRow(down:Bool) {
        if loading {offset += down ? columns : -columns;return}
        status=nil
        index=WindowSelection.vertical(index,down:down,columns:columns,count:results.count)
    }
    func inspectSelected() {
        guard let item=selected,!item.app.isTerminated else {return}
        dismiss()
        inspect?(item.app.processIdentifier)
    }
    func choose(_ target:WindowTarget?=nil) {
        guard !loading,let item=target ?? selected else {return}
        if item.app.isTerminated {status="应用已退出，请重新选择";return}
        if item.app.processIdentifier==getpid() {dismiss();showMain?();return}
        // Release the nonactivating panel's key focus before requesting a handoff.
        // A background app can be refused activation even for a valid AX window.
        dismiss()
        let token=generation
        Task { [weak self] in
            await Task.yield()
            guard let self,self.generation==token,!item.app.isTerminated else {return}
            let app=item.app
            if app.isHidden {app.unhide()}
            if !app.isActive {
                if NSApp.isActive {
                    NSApp.yieldActivation(to:app)
                    _=app.activate(from:.current,options:[])
                } else {
                    _=app.activate(options:[])
                }
            }
            let hasWindow=item.window != nil
            if hasWindow {
                _=await Task.detached(priority:.userInitiated){WindowCatalog.raise(item)}.value
            }
            // Activation is asynchronous. Only ask Launch Services to reopen the
            // existing instance if neither AppKit nor the AX request brought it forward.
            try? await Task.sleep(for:.milliseconds(120))
            guard self.generation==token,!app.isTerminated,!app.isActive,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier,
                  let url=app.bundleURL else {return}
            let configuration=NSWorkspace.OpenConfiguration()
            configuration.activates=true
            configuration.createsNewApplicationInstance=false
            guard let opened=try? await NSWorkspace.shared.openApplication(at:url,configuration:configuration),
                  opened.processIdentifier==app.processIdentifier,self.generation==token,!app.isTerminated else {return}
            if hasWindow {
                _=await Task.detached(priority:.userInitiated){WindowCatalog.raise(item)}.value
            }
        }
    }
    func dismiss() {
        guard let current=panel else {return}
        generation=UUID()
        panel=nil
        releaseWatch?.invalidate(); releaseWatch=nil
        reading?.cancel(); reading=nil
        current.orderOut(nil)
        current.contentView=nil
        targets=[]
        results=[]
        marked=nil
        query=""
    }
}

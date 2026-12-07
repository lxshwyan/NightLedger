import AppKit
import SwiftUI
import LedgerCore

final class Delegate:NSObject,NSApplicationDelegate {
    let model=Model()
    var window:NSWindow!, item:NSStatusItem!
    private var observers=[NSObjectProtocol]()
    private var pending:DispatchWorkItem?
    private var slept = false
    private var historyCommands:Any?
    func applicationDidFinishLaunching(_ notification:Notification){
        installMainMenu()
        let host=NSHostingView(rootView:Dashboard(m:model))
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:950,height:676),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        window.title="眠迹";window.contentView=host;window.minSize=NSSize(width:826,height:640)
        window.isReleasedWhenClosed=false;window.center();window.setFrameAutosaveName("NightLedger.Main")
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"moon.zzz",accessibilityDescription:"眠迹");item.button?.toolTip="眠迹 · 睡眠报告"
        let menu=NSMenu()
        for (title,action,key) in [("查看睡眠报告",#selector(showReport),""),("查看合盖活动",#selector(showActivity),""),("电池与提醒…",#selector(showBattery),""),("应用唤醒规则…",#selector(showAppRule),""),("蓝牙规则…",#selector(showRule),""),("快捷操作…",#selector(showQuick),""),("关闭显示器",#selector(displayOff),""),("限时保持唤醒",#selector(toggleAwake),""),("退出眠迹",#selector(quit),"q")]{
            if key=="q" {menu.addItem(.separator())};let i=menu.addItem(withTitle:title,action:action,keyEquivalent:key);i.target=self
        };item.menu=menu
        let awakeItem=menu.items.first(where:{$0.action == #selector(toggleAwake)})
        model.quick.menuChanged={ [weak self,weak awakeItem] in
            guard let q=self?.model.quick else{return}
            awakeItem?.title=q.until.map{"结束保持唤醒（至 "+stamp($0,"HH:mm")+"）"} ?? "保持唤醒 "+String(q.duration)+" 分钟"
        };model.quick.menuChanged?()
        let ruleItem=menu.items.first(where:{$0.action == #selector(showAppRule)})
        model.appAwake.onChange={ [weak self,weak ruleItem] in
            guard let rule=self?.model.appAwake else{return}
            ruleItem?.title=rule.enabled ? "应用唤醒规则 · "+rule.label : "应用唤醒规则…"
            ruleItem?.toolTip=rule.label
        }
        model.appAwake.start()
        let center=NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main){[weak self] _ in self?.slept=true; self?.model.appAwake.sleep(true); self?.model.quick.stop(); self?.model.sleep()})
        for name in [NSWorkspace.didWakeNotification,NSWorkspace.screensDidWakeNotification,NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(center.addObserver(forName:name,object:nil,queue:.main){[weak self] _ in
                guard let self else{return}; if Hardware.closed != true { self.model.appAwake.sleep(false) }; self.model.restore()
                self.pending?.cancel()
                let work=DispatchWorkItem{[weak self] in
                    guard let self, Hardware.closed == false else {return}; self.model.restore(); if self.slept {self.slept=false; self.model.refresh()}
                }
                self.pending=work;DispatchQueue.main.asyncAfter(deadline:.now()+5,execute:work)
            })
        }
        model.battery.updateMenu={ [weak self] in
            guard let self else{return};let b=self.model.battery
            self.model.quick.powerChanged(b.reading?.external)
            self.model.appAwake.power(b.reading?.external)
            let pct=b.reading.map{"\($0.percent)%"} ?? ""
            self.item.length = b.showPercent && !pct.isEmpty ? NSStatusItem.variableLength:NSStatusItem.squareLength
            self.item.button?.title = b.showPercent && !pct.isEmpty ? " "+pct : ""
            self.item.button?.imagePosition = .imageLeft
            self.item.button?.toolTip = "眠迹"+(pct.isEmpty ? "" : " · "+pct+" · "+(b.reading?.state ?? ""))
        }
        model.battery.start()
        if CommandLine.arguments.contains("--battery") {model.page=3}
        if CommandLine.arguments.contains("--activity") {model.page=4}
        if CommandLine.arguments.contains("--quick") {model.page=5}
        if CommandLine.arguments.contains("--rules") {model.page=2;model.rulesTab=0}
        if CommandLine.arguments.contains("--history") {model.page=1}
        // History shortcuts apply only while the report window is active.
        // Route only its documented commands and leave sheets/popovers to AppKit.
        historyCommands=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] event in
            guard let self, self.window.isKeyWindow, self.window.attachedSheet==nil,
                  event.window == nil || event.window === self.window else{return event}
            let m=self.model
            let mods=event.modifierFlags.intersection([.command,.option,.shift,.control])
            if m.page==1, mods == .option, [123,124].contains(Int(event.keyCode)) {
                let count=m.catalog.rows(m.historyKind,day:m.historyDay).count
                let page=HistoryPage(count:count,requested:m.historyPage)
                m.historyPage=HistoryPage(count:count,requested:page.index+(event.keyCode==124 ? 1 : -1)).index
                return nil
            }
            if m.historyReturn, [0,4].contains(m.page),mods == .command,event.charactersIgnoringModifiers=="[" {
                m.historyReturn=false;m.page=1;return nil
            }
            return event
        }
        model.start();show()
    }
    private func installMainMenu(){
        let bar=NSMenu()
        func submenu(_ name:String)->NSMenu{
            let root=NSMenuItem(title:name,action:nil,keyEquivalent:"");bar.addItem(root)
            let menu=NSMenu(title:name);root.submenu=menu;return menu
        }
        let appMenu=submenu("眠迹")
        appMenu.addItem(withTitle:"关于眠迹",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:"隐藏眠迹",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        appMenu.addItem(withTitle:"退出眠迹",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=submenu("编辑")
        for (title,action,key) in [("撤销","undo:","z"),("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")]{
            edit.addItem(withTitle:title,action:Selector(action),keyEquivalent:key)
        }
        let windows=submenu("窗口")
        let open=windows.addItem(withTitle:"显示主窗口",action:#selector(openMainWindow),keyEquivalent:"");open.target=self
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu=bar;NSApp.windowsMenu=windows
    }
    @objc func openMainWindow(){show()}
    func show(){
        if window.isMiniaturized {window.deminiaturize(nil)}
        NSApp.activate();window.makeKeyAndOrderFront(nil)
    }
    @objc func showReport(){model.historyReturn=false;model.page=0;model.selected=nil;show()}
    @objc func showRule(){model.rulesTab=1;model.page=2;show()}
    @objc func showAppRule(){model.rulesTab=0;model.page=2;show()}
    @objc func showBattery(){model.page=3;show()}
    @objc func showActivity(){model.historyReturn=false;model.page=4;model.selected=nil;show()}
    @objc func showQuick(){model.page=5;show()}
    @objc func displayOff(){model.quick.sleepDisplay()}
    @objc func toggleAwake(){if model.quick.until != nil {model.quick.stop();model.quick.refreshList()}else{model.quick.start()};if model.quick.issue != nil{showQuick()}}
    @objc func quit(){NSApp.terminate(nil)}
    func applicationWillTerminate(_ n:Notification){if let historyCommands {NSEvent.removeMonitor(historyCommands)};pending?.cancel();model.appAwake.shutdown();model.quick.stop();model.battery.stop();model.restore();model.finishWrites();for o in observers{NSWorkspace.shared.notificationCenter.removeObserver(o)}}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{show();return true}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{false}
}
let app=NSApplication.shared
let delegate=Delegate()
app.delegate=delegate
app.setActivationPolicy(.regular)
app.run()

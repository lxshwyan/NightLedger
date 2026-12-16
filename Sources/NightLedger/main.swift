import AppKit
import SwiftUI
import LedgerCore

final class Delegate:NSObject,NSApplicationDelegate,NSPopoverDelegate {
    let model=Model()
    private let controls=NSPopover()
    private var shortcuts:NSMenu?
    @objc func statusClick() {
        guard let button=item.button else{return}
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            controls.performClose(nil)
            shortcuts?.popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.minY),in:button)
            return
        }
        if controls.isShown {controls.performClose(nil);return}
        model.expireScene()
        controls.delegate=self
        controls.behavior = .transient
        controls.contentViewController=NSHostingController(rootView:ControlCenter(m:model,battery:model.battery,q:model.quick,wifi:model.wifi,switchWindow:{[weak self] in
            self?.controls.performClose(nil)
            DispatchQueue.main.async {WindowSwitcher.shared.open()}
        }){[weak self] page in
            guard let self else{return}
            self.controls.performClose(nil)
            self.model.navigate(page)
            self.show()
        })
        controls.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
    }
    @MainActor func popoverDidClose(_ notification:Notification){
        Vitals.shared.observe("menu",false)
    }
    var window:NSWindow!, item:NSStatusItem!
    private var observers=[NSObjectProtocol]()
    private var pending:DispatchWorkItem?
    private var slept = false
    private var historyCommands:Any?
    @MainActor private func renderMenu(){
        let b=model.battery
        let pct=b.reading.map{"\($0.percent)%"} ?? ""
        let text=[b.showPercent ? pct:"",Vitals.shared.menuText].filter{!$0.isEmpty}.joined(separator:"  ")
        item.length=text.isEmpty ? NSStatusItem.squareLength:NSStatusItem.variableLength
        item.button?.title=text.isEmpty ? "" : " "+text
        item.button?.imagePosition = .imageLeft
        item.button?.toolTip = "眠迹"+(pct.isEmpty ? "" : " · "+pct+" · "+(b.reading?.state ?? ""))
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        installMainMenu()
        let host=NSHostingView(rootView:Dashboard(m:model))
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:950,height:676),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        window.title=Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? "眠迹";window.contentView=host;window.minSize=NSSize(width:826,height:640)
        window.isReleasedWhenClosed=false;window.center();window.setFrameAutosaveName("NightLedger.Main")
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"moon.zzz",accessibilityDescription:"眠迹");item.button?.toolTip="眠迹 · 睡眠报告"
        let menu=NSMenu()
        let summary=NSMenuItem(title:"正在读取合盖记录…",action:#selector(showLatest),keyEquivalent:"")
        summary.target=self;menu.addItem(summary);menu.addItem(.separator())
        model.latestSleepChanged={ [weak summary] r in
            guard let r else{summary?.title="暂无完整合盖记录";summary?.toolTip=nil;return}
            let delta=r.sawCharger ? "中途接电":r.loss==0 ? "电量持平":(r.loss>0 ? "掉电 ":"回升 ")+"\(abs(r.loss)) 个百分点"
            summary?.title="上次合盖 · "+delta+" · 唤醒 \(r.wakes.count) 次"
            summary?.toolTip=stamp(r.start,"M/d HH:mm")+" – "+stamp(r.end,"M/d HH:mm")+"，点按查看报告"
        }
        for (title,action,key) in [("今日概览",#selector(showHome),""),("切换窗口",#selector(switchWindow),""),("任务管理",#selector(showTasks),""),("查看睡眠报告",#selector(showReport),""),("合盖检查…",#selector(showCheck),""),("查看合盖活动",#selector(showActivity),""),("睡眠周报",#selector(showWeek),""),("电池与提醒…",#selector(showBattery),""),("应用唤醒规则…",#selector(showAppRule),""),("蓝牙规则…",#selector(showRule),""),("工具箱…",#selector(showTools),""),("剪贴板历史",#selector(showClipboard),""),("快捷操作…",#selector(showQuick),""),("关闭显示器",#selector(displayOff),""),("限时保持唤醒",#selector(toggleAwake),""),("退出眠迹",#selector(quit),"q")]{
            if ["电池与提醒…","关闭显示器","退出眠迹"].contains(title) {menu.addItem(.separator())};let i=menu.addItem(withTitle:title,action:action,keyEquivalent:key);i.target=self
        };shortcuts=menu
        item.button?.target=self
        item.button?.action=#selector(statusClick)
        item.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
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
        observers.append(center.addObserver(forName:NSWorkspace.screensDidSleepNotification,object:nil,queue:.main){[weak self] _ in MainActor.assumeIsolated {WindowSwitcher.shared.dismiss();ClipboardHistory.shared.dismiss()};self?.model.screenSlept()})
        observers.append(center.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main){[weak self] _ in MainActor.assumeIsolated {WindowSwitcher.shared.dismiss();Vitals.shared.sleep(true);ClipboardHistory.shared.dismiss()};self?.slept=true; self?.model.appAwake.sleep(true); self?.model.quick.stop(); self?.model.sleep()})
        for name in [NSWorkspace.didWakeNotification,NSWorkspace.screensDidWakeNotification,NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(center.addObserver(forName:name,object:nil,queue:.main){[weak self] _ in
                guard let self else{return}; if Hardware.closed != true { self.model.appAwake.sleep(false);MainActor.assumeIsolated {Vitals.shared.sleep(false)} }; self.model.wake()
                self.pending?.cancel()
                let work=DispatchWorkItem{[weak self] in
                    guard let self, Hardware.closed == false else {return}; self.model.restore(); self.model.battery.update(); if self.slept {self.slept=false; self.model.refresh(wake:Date())}
                }
                self.pending=work;DispatchQueue.main.asyncAfter(deadline:.now()+5,execute:work)
            })
        }
        model.battery.updateMenu={ [weak self] in
            guard let self else{return};let b=self.model.battery
            self.model.quick.powerChanged(b.reading?.external)
            self.model.appAwake.power(b.reading?.external)
            self.model.buildRule.power(b.reading?.external)
            self.renderMenu()
        }
        for event in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                      NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification] {
            observers.append(NotificationCenter.default.addObserver(forName:event,object:window,queue:.main){[weak self] note in
                guard let self else{return}
                self.model.taskWindowVisible = note.name != NSWindow.willCloseNotification && self.window.occlusionState.contains(.visible) && !self.window.isMiniaturized
            })
        }
        Vitals.shared.battery=model.battery
        Vitals.shared.updateMenu={ [weak self] in self?.renderMenu() }
        model.battery.start()
        Vitals.shared.restart()
        WindowLayout.shared.start()
        ClipboardHistory.shared.start()
        ToolKeys.shared.navigate={ [weak self] page in self?.model.navigate(page);self?.show() }
        ToolKeys.shared.start()
        if CommandLine.arguments.contains("--tools") {model.page=12}
        if CommandLine.arguments.contains("--tasks") {model.page=11}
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
        let switcher=WindowSwitcher.shared
        switcher.showMain={ [weak self] in self?.show() }
        switcher.inspect={ [weak self] pid in
            guard let self else {return}
            self.model.navigate(11)
            self.model.taskSearch=String(pid)
            self.show()
        }
        switcher.start()
        model.start();show()
        if CommandLine.arguments.contains("--control-center") {DispatchQueue.main.async { self.statusClick() }}
    }
    private func installMainMenu(){
        let bar=NSMenu()
        func submenu(_ name:String)->NSMenu{
            let root=NSMenuItem(title:name,action:nil,keyEquivalent:"");bar.addItem(root)
            let menu=NSMenu(title:name);root.submenu=menu;return menu
        }
        let appMenu=submenu("眠迹")
        appMenu.addItem(withTitle:"关于眠迹",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        appMenu.addItem(withTitle:"检查更新…",action:#selector(showUpdates),keyEquivalent:"").target=self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:"隐藏眠迹",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        appMenu.addItem(withTitle:"退出眠迹",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=submenu("编辑")
        for (title,action,key) in [("撤销","undo:","z"),("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")]{
            edit.addItem(withTitle:title,action:Selector(action),keyEquivalent:key)
        }
        let view=submenu("显示")
        for (title,action,key) in [("今日概览",#selector(showHome),"1"),("睡眠分析",#selector(showReport),"2"),("合盖检查",#selector(showCheck),"3"),("电池与提醒",#selector(showBattery),"4"),("自动化规则",#selector(showAppRule),"5"),("快捷操作",#selector(showQuick),"6"),("任务管理",#selector(showTasks),"7"),("功能指南",#selector(showGuide),"/")] {
            view.addItem(withTitle:title,action:action,keyEquivalent:key).target=self
        }
        view.addItem(.separator())
        let toggle=view.addItem(withTitle:"切换侧边栏",action:#selector(toggleSidebar),keyEquivalent:"s")
        toggle.target=self; toggle.keyEquivalentModifierMask=[.control,.command]
        view.addItem(withTitle:"刷新睡眠记录",action:#selector(reloadSleep),keyEquivalent:"r").target=self
        view.addItem(withTitle:"工具箱",action:#selector(showTools),keyEquivalent:"9").target=self
        view.addItem(withTitle:"睡眠周报",action:#selector(showWeek),keyEquivalent:"").target=self
        let windows=submenu("窗口")
        windows.addItem(withTitle:"切换窗口",action:#selector(switchWindow),keyEquivalent:"8").target=self
        let open=windows.addItem(withTitle:"显示主窗口",action:#selector(openMainWindow),keyEquivalent:"");open.target=self
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu=bar;NSApp.windowsMenu=windows
    }
    @MainActor @objc func switchWindow(){WindowSwitcher.shared.open()}
    @objc func openMainWindow(){show()}
    func show(){
        if window.isMiniaturized {window.deminiaturize(nil)}
        NSApp.activate();window.makeKeyAndOrderFront(nil)
        model.taskWindowVisible=window.occlusionState.contains(.visible) && !window.isMiniaturized
    }
    @objc func toggleSidebar(){model.sidebarHidden.toggle()}
    @objc func reloadSleep(){model.refresh()}
    @objc func showUpdates(){show();model.showUpdates=true}
    @objc func showHome(){model.navigate(8);show()}
    @objc func showWeek(){model.navigate(6);show()}
    @objc func showGuide(){show();model.showGuide=true}
    @objc func showLatest(){model.trendReturn=false;model.historyReturn=false;model.page=0;model.selected=model.reports.first?.id;show()}
    @objc func showReport(){model.trendReturn=false;model.historyReturn=false;model.page=0;model.selected=nil;show()}
    @objc func showRule(){model.rulesTab=1;model.page=2;show()}
    @objc func showAppRule(){model.rulesTab=0;model.page=2;show()}
    @objc func showCheck(){model.page=7;show()}
    @objc func showBattery(){model.page=3;show()}
    @objc func showActivity(){model.trendReturn=false;model.historyReturn=false;model.page=4;model.selected=nil;show()}
    @objc func showTasks(){model.navigate(11);show()}
    @objc func showTools(){model.navigate(12);show()}
    @MainActor @objc func showClipboard(){
        if ClipboardHistory.shared.enabled {ClipboardHistory.shared.show()}
        else {model.toolTab=1;showTools()}
    }
    @objc func showQuick(){model.page=5;show()}
    @objc func displayOff(){model.quick.sleepDisplay()}
    @objc func toggleAwake(){if model.quick.until != nil {model.quick.stop();model.quick.refreshList()}else{model.quick.start()};if model.quick.issue != nil{showQuick()}}
    @objc func quit(){NSApp.terminate(nil)}
    func applicationWillTerminate(_ n:Notification){ClipboardHistory.shared.finish();if let historyCommands {NSEvent.removeMonitor(historyCommands)};pending?.cancel();model.appAwake.shutdown();model.quick.stop();model.battery.stop();model.restore();model.buildRule.sleep(true);model.finishWrites();for o in observers{NSWorkspace.shared.notificationCenter.removeObserver(o)}}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{show();return true}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{false}
}
let app=NSApplication.shared
let delegate=Delegate()
app.delegate=delegate
app.setActivationPolicy(.regular)
app.run()

import SwiftUI
import LedgerCore

struct Toolbox:View {
    @ObservedObject var model:Model
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let tabs=["窗口布局","剪贴板","性能与提醒","快捷键"]
    var body:some View {
        VStack(spacing:0) {
            Picker("工具",selection:$model.toolTab) {
                ForEach(tabs.indices,id:\.self){i in Text(tabs[i]).tag(i)}
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
                .padding(.horizontal,30).padding(.top,15).padding(.bottom,6)
            Group {
                switch model.toolTab {
                case 1:ClipPage(){model.toolTab=3}
                case 2:PerformancePage(model:model)
                case 3:BindingPage()
                default:LayoutPage(){model.toolTab=3}
                }
            }.animation(reduce ? nil:.easeOut(duration:0.16),value:model.toolTab)
        }
    }
}

private struct LayoutPage:View {
    @ObservedObject private var layout=WindowLayout.shared
    @ObservedObject private var keys=ToolKeys.shared
    @ObservedObject private var picker=WindowSwitcher.shared
    let settings:()->Void
    @State private var hover:Tile?
    @State private var apps=[NSRunningApplication]()
    @State private var choice:NSRunningApplication?
    private var target:NSRunningApplication? {choice ?? layout.target}
    private func update(){
        apps=NSWorkspace.shared.runningApplications.filter{$0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != getpid()}
            .sorted{($0.localizedName ?? "")<($1.localizedName ?? "")}
        if choice?.isTerminated==true {choice=nil}
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0){
                HStack {
                    Text("排列窗口").font(.headline)
                    Menu {
                        Button("最近使用的应用"){choice=nil}
                        Divider()
                        ForEach(apps,id:\.processIdentifier){app in
                            Button(app.localizedName ?? "应用"){choice=app}
                        }
                    } label:{
                        Text(target?.localizedName ?? "选择应用").lineLimit(1)
                    }.frame(width:165)
                    Spacer()
                    Button("配置快捷键",action:settings).buttonStyle(.link)
                }.padding(.vertical,15)
                HStack(spacing:20) {
                    VStack(spacing:10) {
                        ZStack {
                            RoundedRectangle(cornerRadius:7).fill(frost.opacity(0.18))
                            GeometryReader {g in
                                let area=CGRect(origin:.zero,size:g.size)
                                let example=area.insetBy(dx:area.width*0.16,dy:area.height*0.15)
                                let rect=(hover ?? .left).frame(current:example,area:area,previous:example) ?? example
                                RoundedRectangle(cornerRadius:5).fill(peach)
                                    .frame(width:rect.width,height:rect.height)
                                    .position(x:rect.midX,y:rect.midY)
                            }.padding(5)
                        }.frame(width:119,height:76).accessibilityHidden(true)
                        Text((hover ?? .left).rawValue).fontWeight(.medium)
                    }.foregroundStyle(.white).padding(16).background(sky,in:RoundedRectangle(cornerRadius:13))
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:3),spacing:7) {
                        ForEach(Tile.allCases.prefix(6),id:\.self){tile in
                            Button {layout.apply(tile,requested:target)} label:{
                                VStack(spacing:6) {
                                    Image(systemName:tile.icon).font(.system(size:18,weight:.medium))
                                    Text(tile.rawValue).font(.callout)
                                }.frame(maxWidth:.infinity,minHeight:59).contentShape(Rectangle())
                                    .background(hover==tile ? accent.opacity(0.13):surface,in:RoundedRectangle(cornerRadius:9))
                            }.buttonStyle(.plain).foregroundStyle(hover==tile ? accent:ink)
                             .disabled(target==nil || (tile == .next && NSScreen.screens.count<2))
                             .onHover{if $0 {hover=tile}else if hover==tile {hover=nil}}
                             .help(keys.bindings[tile.rawValue]?.label ?? tile.rawValue)
                        }
                    }.frame(maxWidth:.infinity)
                }.frame(maxWidth:.infinity)
                HStack(spacing:9) {
                    Text("四角分屏").foregroundStyle(quiet)
                    ForEach(Tile.allCases.suffix(4),id:\.self){tile in
                        Button {layout.apply(tile,requested:target)}label:{Label(tile.rawValue,systemImage:tile.icon)}
                            .onHover{if $0 {hover=tile}else if hover==tile {hover=nil}}
                            .disabled(target==nil)
                    }
                    Spacer()
                }.padding(.top,13)
                if let issue=layout.issue {Text(issue).foregroundStyle(caution).padding(.top,8)}
                if !picker.trusted && picker.options.style == .icons {
                    Button("允许辅助功能以移动窗口"){picker.requestAccessibility()}.padding(.top,8)
                }
                SwitchSettings()
            }.padding(.horizontal,30).padding(.bottom,10)
        }.onAppear{update()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in update()}
    }
}

private struct ClipPage:View {
    @ObservedObject private var history=ClipboardHistory.shared
    @ObservedObject private var keys=ToolKeys.shared
    @State private var clear=false
    let settings:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Toggle("记录剪贴板",isOn:Binding(get:{history.enabled},set:history.setEnabled)).toggleStyle(.switch)
                if let binding=keys.bindings[ToolKeys.clipboard] {
                    Button(keys.conflicts.contains(ToolKeys.clipboard) ? "快捷键冲突":binding.label,action:settings)
                } else {Button("配置快捷键",action:settings)}
                Spacer()
                Picker("保留",selection:$history.days){
                    ForEach([1,7,30],id:\.self){Text("\($0) 天").tag($0)}
                }.fixedSize()
                Button("清空…"){clear=true}.disabled(history.clips.isEmpty)
            }
            if history.clips.isEmpty && !history.enabled {
                VStack(spacing:15){
                    Spacer()
                    Image(systemName:"doc.on.clipboard").font(.system(size:44,weight:.light)).foregroundStyle(accent)
                    Text("找回复制过的内容").font(.title2.weight(.semibold))
                    Text("开启后在本机保存文字、图片和文件路径。\n会跳过常见密码管理器，但无法识别所有敏感内容。")
                        .hint().multilineTextAlignment(.center)
                    Button("开始记录"){history.setEnabled(true)}.buttonStyle(.borderedProminent).controlSize(.large)
                    if let issue=history.problem {Text(issue).foregroundStyle(caution)}
                    Spacer()
                }.frame(maxWidth:.infinity)
            } else {
                ClipBrowser(history:history,floating:false)
                    .background(surface,in:RoundedRectangle(cornerRadius:13))
                Text("仅存本机 · 最多 120 条或 32 MB · 收藏不会过期 · 文字 1 MB，图片 8 MB").hint()
            }
        }.padding(.horizontal,30).padding(.vertical,18)
        .confirmationDialog("清空剪贴板历史？",isPresented:$clear,titleVisibility:.visible){
            Button("保留收藏，清空其他记录",role:.destructive){history.clear(all:false)}
            Button("所有记录和收藏",role:.destructive){history.clear(all:true)}
            Button("取消",role:.cancel){}
        }
    }
}

struct MenuVitals:View {
    @ObservedObject private var vitals=Vitals.shared
    let go:()->Void
    var body:some View {
        Button(action:go) {
            HStack {
                Text("CPU "+SystemReading.percent(vitals.reading.cpu))
                Spacer()
                Text("内存 "+SystemReading.percent(vitals.reading.memory))
                Spacer()
                Text("↓ "+SystemReading.rate(vitals.reading.down))
                Image(systemName:"chevron.right").font(.caption)
            }.monospacedDigit().font(.callout).foregroundStyle(quiet).contentShape(Rectangle())
        }.buttonStyle(.plain).help("性能与提醒")
            .onAppear{vitals.observe("menu",true)}.onDisappear{vitals.observe("menu",false)}
    }
}

private struct PerformancePage:View {
    @ObservedObject var model:Model
    @ObservedObject private var live=Vitals.shared
    @ObservedObject private var keys=WindowSwitcher.shared
    @State private var order=0
    @State private var customize=false
    private func metric(_ label:String,_ value:String,_ icon:String,warning:Bool=false)->some View{
        VStack(alignment:.leading,spacing:8){
            Label(label,systemImage:icon).font(.callout).foregroundStyle(warning ? peach:frost)
            Text(value).font(.system(size:19,weight:.semibold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var metrics:some View {
        let r=live.reading
        return HStack(spacing:12) {
            metric("CPU",SystemReading.percent(r.cpu),"cpu")
            metric(live.pressure ? "内存紧张":"内存估算",SystemReading.percent(r.memory),"memorychip",warning:live.pressure)
                .help("活动、锁定与压缩内存之和占物理内存的比例")
            metric("下载",SystemReading.rate(r.down),"arrow.down")
            metric("上传",SystemReading.rate(r.up),"arrow.up")
        }.foregroundStyle(.white).padding(18).background(sky,in:RoundedRectangle(cornerRadius:13))
    }
    private var ranking:some View {
        VStack(spacing:0){
            HStack {
                Text("应用占用").font(.headline)
                Picker("排序",selection:$order){Text("内存").tag(0);Text("CPU").tag(1)}
                    .labelsHidden().pickerStyle(.segmented).frame(width:112)
                Spacer()
                Button("任务管理"){model.navigate(11)}.buttonStyle(.link)
            }.padding(.bottom,8)
            let items=order==0 ? live.ranking:live.ranking.sorted{($0.cpu ?? -1)>($1.cpu ?? -1)}
            ForEach(items.prefix(4)){item in
                Button{
                    model.navigate(11);model.taskSearch=String(item.id.pid)
                } label:{
                    HStack {
                        if let icon=NSRunningApplication(processIdentifier:item.id.pid)?.icon {
                            Image(nsImage:icon).resizable().frame(width:20,height:20)
                        }
                        Text(item.root.name).lineLimit(1)
                        Spacer()
                        Text(SystemReading.percent(item.cpu)).foregroundStyle(quiet).help("单核 100%")
                        Text(ByteCountFormatter.string(fromByteCount:Int64(item.bytes),countStyle:.memory))
                            .frame(width:95,alignment:.trailing)
                        Image(systemName:"chevron.right").font(.caption).foregroundStyle(quiet)
                    }.frame(height:32).monospacedDigit().contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if items.isEmpty {Text("暂无应用数据").hint().frame(height:46)}
        }
    }
    private var preferences:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("菜单栏").font(.headline)
                Toggle("CPU",isOn:$live.settings.cpu)
                Toggle("内存",isOn:$live.settings.memory)
                Toggle("网速",isOn:$live.settings.network)
                Spacer()
                Picker("刷新",selection:$live.settings.interval){
                    ForEach([2,5,10,30],id:\.self){Text("\($0) 秒").tag($0)}
                }.fixedSize()
            }.toggleStyle(.checkbox)
            Divider()
            HStack {
                Toggle("异常提醒",isOn:Binding(get:{live.settings.alerts},set:live.alerts)).toggleStyle(.switch).disabled(live.busy)
                Spacer()
                Button(customize ? "收起设置":"设置阈值"){customize.toggle()}.buttonStyle(.link)
            }
            if let error=live.noticeError {Text(error).foregroundStyle(caution)}
            if live.settings.alerts && model.battery.auth == .denied {
                Text("系统已关闭眠迹通知，可在系统设置中恢复。").hint()
            }
            if live.settings.alerts && live.settings.checkHang && !live.permission {
                Button("允许辅助功能以检测无响应"){keys.requestAccessibility()}
            }
            if customize {
                HStack {
                    Toggle("单个应用 CPU",isOn:$live.settings.highCPU)
                    Picker("CPU",selection:$live.settings.cpuLimit){ForEach([60,90,150,200],id:\.self){Text("\($0)%").tag($0)}}.labelsHidden().fixedSize()
                    Spacer()
                    Toggle("应用内存",isOn:$live.settings.highRAM)
                    Picker("GB",selection:$live.settings.ramGB){ForEach([1,2,4,8,16],id:\.self){Text("\($0) GB").tag($0)}}.labelsHidden().fixedSize()
                }
                HStack {
                    Toggle("反复无响应",isOn:$live.settings.checkHang)
                    Toggle("内存压力",isOn:$live.settings.pressure)
                    Toggle("磁盘余量低于 10 GB",isOn:$live.settings.disk)
                }
                HStack {
                    Toggle("放电超过 25 W",isOn:$live.settings.discharge)
                    Spacer()
                    Picker("持续",selection:$live.settings.seconds){ForEach([15,30,60,120],id:\.self){Text("\($0) 秒").tag($0)}}.fixedSize()
                }
                Text("每项异常在半小时内只提醒一次，不会自动退出应用。").hint()
            }
            ForEach(live.notices,id:\.self){Text($0).hint()}
        }.toggleStyle(.checkbox).panel()
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                metrics
                HStack {
                    Text(live.reading.freeGB.map{String(format:"磁盘可用 %.1f GB",$0)} ?? "磁盘余量未知")
                    Spacer()
                    if let watts=live.reading.drain {Text(String(format:"电池放电 %.1f W",watts))}
                    else {Text("应用 CPU 按单核 100% 计算")}
                }.hint()
                ranking
                preferences
            }.padding(.horizontal,30).padding(.vertical,14)
        }.onAppear{live.observe("page",model.taskWindowVisible)}
         .onChange(of:model.taskWindowVisible){_,visible in live.observe("page",visible)}
         .onDisappear{live.observe("page",false)}
    }
}

private struct BindingPage:View {
    @ObservedObject private var keys=ToolKeys.shared
    @ObservedObject private var picker=WindowSwitcher.shared
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("点按录制，按住 ⌃ 或 ⌥ 搭配字母、数字或方向键。Esc 取消。").hint()
                Spacer()
                Button("使用推荐分屏键"){keys.recommend()}
            }.padding(.top,10)
            if let issue=keys.issue ?? picker.conflict {Text(issue).foregroundStyle(caution)}
            ScrollView {
                VStack(spacing:0) {
                    HStack{
                        Label("切换窗口",systemImage:"macwindow.on.rectangle")
                        Spacer()
                        Picker("全局快捷键",selection:Binding(get:{picker.shortcut},set:picker.configure)){
                            ForEach(WindowShortcut.allCases,id:\.self){Text($0.rawValue).tag($0)}
                        }.labelsHidden().frame(width:135)
                    }.padding(.vertical,9)
                    ForEach(ToolKeys.commands,id:\.self){command in
                        Divider()
                        HStack {
                            Label(command,systemImage:Tile(rawValue:command)?.icon ?? (command==ToolKeys.clipboard ? "doc.on.clipboard":command==ToolKeys.tasks ? "cpu":"shippingbox"))
                            Spacer()
                            if keys.conflicts.contains(command){Text("已被占用").foregroundStyle(caution)}
                            if command==ToolKeys.clipboard && !ClipboardHistory.shared.enabled {Text("开启记录后生效").hint()}
                            KeyRecorder(command:command,text:keys.bindings[command]?.label ?? "录制快捷键").frame(width:110,height:29)
                            Button{keys.set(command,nil)}label:{Image(systemName:"xmark.circle")}.buttonStyle(.plain)
                                .help("移除快捷键").disabled(keys.bindings[command]==nil)
                        }.padding(.vertical,6)
                    }
                }.panel()
            }
        }.padding(.horizontal,30)
    }
}

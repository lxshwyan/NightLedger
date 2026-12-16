import SwiftUI
import LedgerCore

private let formatters=NSCache<NSString, DateFormatter>()
func stamp(_ d:Date,_ pattern:String) -> String {
    let zone=TimeZone.current, key=(zone.identifier+"|"+pattern) as NSString
    if let f=formatters.object(forKey:key){return f.string(from:d)}
    let f=DateFormatter();f.locale=Locale(identifier:"zh_CN");f.timeZone=zone;f.dateFormat=pattern
    formatters.setObject(f,forKey:key);return f.string(from:d)
}
func span(_ r:Report) -> String {let n = Int(r.duration/60); return n >= 60 ? "\(n/60) 小时 \(n%60) 分" : "\(n) 分钟"}
func lossLabel(_ r:Report) -> String {r.sawCharger ? "中途接电" : r.loss == 0 ? "0" : r.loss > 0 ? "−\(r.loss)" : "+\(-r.loss)"}
struct LunarMark:View {
    var size:CGFloat = 36
    var body: some View {
        Canvas { c,s in
            let w=s.width
            var path=Path(); path.move(to:.init(x:w*0.75,y:w*0.19))
            path.addQuadCurve(to:.init(x:w*0.22,y:w*0.72),control:.init(x:w*0.26,y:w*0.14))
            path.addQuadCurve(to:.init(x:w*0.84,y:w*0.49),control:.init(x:w*0.59,y:w*1.04))
            path.addQuadCurve(to:.init(x:w*0.75,y:w*0.19),control:.init(x:w*0.57,y:w*0.53))
            c.fill(path,with:.color(peach))
            c.fill(Path(ellipseIn:.init(x:w*0.73,y:w*0.12,width:w*0.09,height:w*0.09)),with:.color(.white))
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}

struct Dashboard:View {
    @ObservedObject var m:Model
    @StateObject private var updates=Updates()
    private let analysisPages=[0,4,1,6]
    private var analysis:Bool { analysisPages.contains(m.page) }

    @Environment(\.accessibilityReduceMotion) private var reduce

    private var visibility:Binding<NavigationSplitViewVisibility> {
        Binding(get:{m.sidebarHidden ? .detailOnly:.all},set:{m.sidebarHidden = $0 == .detailOnly})
    }

    private var selection:Binding<Int?> {
        Binding(get:{analysis ? 0 : m.page}, set:{ if let id=$0, id != (analysis ? 0:m.page) {m.navigate(id)} })
    }

    private var sidebar:some View {
        VStack(spacing:0) {
            HStack(spacing:4){LunarMark(size:29);Text("眠迹").font(.system(size:18,weight:.semibold));Spacer()}.padding(.leading,10).padding(.vertical,7)
            List(selection:selection) {
                Label("今日概览",systemImage:"house").tag(8)
                Label("睡眠分析",systemImage:"chart.xyaxis.line").tag(0)
                Label("深度分析",systemImage:"calendar").tag(10)
                Label("任务管理",systemImage:"cpu").tag(11)
                Label("工具箱",systemImage:"shippingbox").tag(12)
                Label("场景模式",systemImage:"square.grid.2x2").tag(9)
                Label("合盖检查",systemImage:"checklist").tag(7)
                Label("电池与提醒",systemImage:"battery.75percent").tag(3)
                Label("自动化规则",systemImage:"switch.2").tag(2)
                Label("快捷操作",systemImage:"slider.horizontal.3").tag(5)
            }.listStyle(.sidebar).environment(\.defaultMinListRowHeight,35)
            Button {m.showUpdates=true} label:{
                Label(updates.package == nil ? "检查更新":"有新版本",systemImage:"arrow.down.circle")
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,6).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal,18)
            Button {m.showGuide=true} label:{
                Label("功能指南",systemImage:"questionmark.circle").frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.vertical,10).contentShape(Rectangle())
            }.buttonStyle(.plain).help("搜索所有功能（⌘/）").padding(.horizontal,18)
            Divider().padding(.horizontal,12)
            SidebarPower(battery:m.battery){m.navigate(3)}.padding(.horizontal,16)
        }.padding(.top,9).navigationSplitViewColumnWidth(min:164,ideal:177,max:235)
         .toolbar(removing:.sidebarToggle)
    }

    private var toolbar: some View {
        HStack(spacing:10) {
            Button {withAnimation(reduce ? nil:.easeOut(duration:0.17)){m.sidebarHidden.toggle()}} label:{
                Image(systemName:"sidebar.left").font(.system(size:16)).frame(width:25,height:27)
            }.buttonStyle(.plain).foregroundStyle(quiet)
                .accessibilityLabel(m.sidebarHidden ? "显示侧边栏":"隐藏侧边栏").help("切换侧边栏（⌃⌘S）")
            if analysis {
                if m.trendReturn && [0,4].contains(m.page) {
                    Button {m.trendReturn=false;m.page=6} label:{Image(systemName:"chevron.left")}
                        .keyboardShortcut("[",modifiers:.command).accessibilityLabel("返回睡眠周报").help("返回睡眠周报（⌘[）")
                } else if m.historyReturn && [0,4].contains(m.page) {
                    Button {m.historyReturn=false;m.page=1} label:{Image(systemName:"chevron.left")}
                        .keyboardShortcut("[",modifiers:.command).accessibilityLabel("返回历史记录").help("返回历史记录（⌘[）")
                }
                Picker("睡眠分析",selection:Binding(get:{m.page},set:{page in
                    if [0,4].contains(page) {m.page=page}
                    else {m.historyReturn=false;m.trendReturn=false;m.page=page}
                })) {
                    Text("睡眠报告").tag(0)
                    Text("后台活动").tag(4)
                    Text("历史记录").tag(1)
                    Text("睡眠周报").tag(6)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            } else {
                Text([8:"今日概览",11:"任务管理",12:"工具箱",9:"场景模式",10:"深度分析",2:"自动化规则",3:"电池与提醒",5:"快捷操作",7:"合盖检查"][m.page] ?? "眠迹")
                    .font(.system(size:22,weight:.semibold))
                if m.page==8 {
                    Text(stamp(Date(),"M月d日  EEEE")).font(.callout).foregroundStyle(quiet)
                }
            }
            Spacer(minLength:0)
            if m.page==11 {
                Button{m.toolTab=2;m.navigate(12)}label:{Label("异常提醒",systemImage:"bell")}
                Button{NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/Utilities/Activity Monitor.app"))}label:{
                    Label("活动监视器",systemImage:"arrow.up.forward.app")
                }.help("打开系统活动监视器，查看所有用户的进程")
            }
            if analysis || m.page==8 || m.page==10 {
                if m.loading {ProgressView().controlSize(.small).accessibilityLabel("读取电源日志中")}
                if m.page==8 {
                    Button {m.showGuide=true} label:{Image(systemName:"magnifyingglass").frame(width:17,height:22)}
                        .accessibilityLabel("搜索功能").help("搜索功能（⌘/）")
                }
                Button {m.refresh()} label:{Image(systemName:"arrow.clockwise").frame(width:15,height:22)}
                    .disabled(m.loading).help(m.updated.map{"上次更新 "+stamp($0,"HH:mm:ss")+"，点按刷新"} ?? "刷新电源日志").accessibilityLabel("刷新电源日志")
            }
        }.padding(.horizontal,30).padding(.top,19).padding(.bottom,14)
    }

    var body:some View {
        NavigationSplitView(columnVisibility:visibility) {
            sidebar
        } detail:{
            VStack(spacing:0){
                toolbar
                if m.page != 8 { Rectangle().fill(ink.opacity(0.12)).frame(height:1).padding(.horizontal,30) }
                if let e=m.error, analysis || m.page==8 || m.page==10 {
                    Text(e).foregroundStyle(caution).padding(.horizontal,30).padding(.vertical,6)
                }
                if Model.parallelPreview && [2,9].contains(m.page) {
                    Label("主版本运行中，预览版暂停合盖控制。",systemImage:"info.circle").hint().padding(.top,9)
                }
                if m.page != 9 {SceneBanner(m:m).padding(.horizontal,30)}
                if m.page == 12 {Toolbox(model:m)}
                else if m.page == 11 {ProcessView(model:m).id(m.taskSearch)}
                else if m.page == 10 {ReviewPage(m:m)}
                else if m.page == 9 {ScenePage(m:m,q:m.quick)}
                else if m.page == 8 { Home(m:m,battery:m.battery) }
                else if m.page == 7 { CheckView(log:m.environment,q:m.quick){process in m.navigate(11);m.taskSearch=process} }
                else if m.page == 5 {QuickView(q:m.quick){m.navigate(7)}}
                else if m.page == 3 { BatteryView(b:m.battery) }
                else if m.page == 2 {
                    HStack {Picker("规则类别",selection:$m.rulesTab){Text("应用防休眠").tag(0);Text("合盖蓝牙").tag(1);Text("合盖 Wi-Fi").tag(2);Text("编译防休眠").tag(3)}.pickerStyle(.segmented).labelsHidden().fixedSize();Spacer()}.padding(.horizontal,32).padding(.top,14)
                    Group {
                    if m.rulesTab == 0 {AppAwakeView(rule:m.appAwake)}
                    else if m.rulesTab == 1 {RuleView(m:m)}
                    else if m.rulesTab == 2 {WifiRuleView(rule:m.wifi)}
                    else {BuildRuleView(rule:m.buildRule)}
                    }.disabled(m.activeScene != nil)
                }
                else if m.page == 1 {History(m:m)}
                else if m.page == 6 {TrendsView(m:m)}
                else if let r=m.report, m.page == 4 {ActivityView(r:r,search:m.activityFilter).id(r.id)}
                else if let r=m.report {ScrollView{VStack(alignment:.leading,spacing:3){ReportView(m:m,r:r);SessionNotes(m:m,r:r)}.padding(.horizontal,32).padding(.vertical,16)}.id(r.id)}
                else {Spacer(); Image(systemName:m.loading ? "moon.zzz":"moon").font(.largeTitle).foregroundStyle(accent).padding(9)
                    Text(m.loading ? "正在整理睡眠记录" : "暂无完整的合盖记录").font(.headline)
                    Text(m.loading ? "首次读取系统日志可能需要片刻。" : "电池供电时合盖睡眠至少一分钟，唤醒后再来查看。").font(.callout).foregroundStyle(quiet).padding(8);Spacer()}
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top).background(paper).foregroundStyle(ink)
            .frame(minWidth:585).buttonStyle(LedgerButton())
        }.navigationSplitViewStyle(.balanced).frame(minWidth:810,minHeight:595).tint(accent)
        .onAppear{updates.checkIfDue()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in updates.checkIfDue()}
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didWakeNotification)){_ in
            if Hardware.closed == false {updates.checkIfDue()}
        }
        .sheet(isPresented:$m.showUpdates){UpdatePanel(updates:updates)}
        .sheet(isPresented:$m.showGuide){FeatureGuide(m:m)}
        .alert("本机历史",isPresented:Binding(get:{m.archiveMessage != nil},set:{if !$0{m.archiveMessage=nil}})){Button("好"){m.archiveMessage=nil}}message:{Text(m.archiveMessage ?? "")}
    }
}

private enum ReportScope:Int {case whole,peak,tail}
struct ReportView:View {
    @ObservedObject var m:Model
    let r:Report
    @State private var scope=ReportScope.whole
    @State private var showActivity=false
    @Environment(\.accessibilityReduceMotion) private var reduce
    private func elapsed(_ seconds:TimeInterval?)->String{
        guard let seconds else{return "无法估算"}
        let n=Int(seconds)
        if n<60{return "\(n) 秒"}
        if n<3600{return "\(n/60) 分 \(n%60) 秒"}
        return "\(n/3600) 小时 \(n/60%60) 分"
    }
    private func date(_ t:Date)->String{stamp(t,Calendar.current.isDate(t,equalTo:Date(),toGranularity:.year) ? "M月d日":"yyyy/M/d")}
    private var title:String{date(r.start)+(Calendar.current.isDate(r.start,inSameDayAs:r.end) ? "" : " – "+date(r.end))}
    var body:some View{
        let x=ReportInsights(r)
        let segment=(scope == .peak ? x.peak:scope == .tail ? x.tail:nil) ?? x.whole
        let stats=segment.wakeStats(in:r)
        let context=m.contexts[r.id] ?? RecordContext()
        let baseline=SleepBaseline(report:r,history:m.reports)
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:10){
                Text(title).font(.system(size:17,weight:.semibold))
                Text(stamp(r.start,"HH:mm")+" – "+stamp(r.end,"HH:mm")).foregroundStyle(quiet).monospacedDigit()
                Spacer()
                CopySummary(report:r)
                Button{m.editingReport=r.id}label:{Label(context.note.empty ? "添加备注":"编辑备注",systemImage:"square.and.pencil")}
            }.padding(.bottom,13)
            VStack(alignment:.leading,spacing:0){
                HStack(alignment:.top,spacing:14){
                    metric("电量变化",r.sawCharger ? "接电":lossLabel(r),r.sawCharger ? "":"个百分点",.white)
                    metric("后台唤醒","\(r.wakes.count)","次",peach)
                    Spacer(minLength:0)
                    VStack(alignment:.trailing,spacing:5){
                        Text("合盖时长   "+span(r))
                        Text("起止电量   \(r.samples[0].level)% → \(r.samples.last!.level)%")
                        Text("每小时   "+(r.sawCharger || r.duration < 1800 ? "不计算":r.loss == 0 ? "持平" : String(format:"%+.2f 个百分点",-Double(r.loss)*3600/r.duration)))
                    }.monospacedDigit().font(.system(size:12,weight:.medium)).foregroundStyle(frost)
                }
                Trace(r:r,selection:segment == x.whole ? nil:segment).frame(height:104).padding(.top,7)

                HStack{Text(stamp(r.start,"HH:mm"));Spacer();Text(stamp(r.start.addingTimeInterval(r.duration/2),"HH:mm"));Spacer();Text(stamp(r.end,"HH:mm"))}
                    .font(.system(size:11,design:.monospaced)).foregroundStyle(frost).padding(.trailing,37).padding(.top,5)
            }.padding(.horizontal,20).padding(.vertical,16).background(sky,in:RoundedRectangle(cornerRadius:14))
            HStack(spacing:8){
                Image(systemName:context.radio == nil ? "info.circle":"checkmark.circle.fill").foregroundStyle(context.radio == nil ? quiet:positive)
                if let radio=context.radio{
                    Text("蓝牙   "+stamp(radio.off,"HH:mm")+" 已关闭"+(radio.restored.map{"   ·   "+stamp($0,"HH:mm")+(radio.alreadyOn == true ? " 已开启":" 已恢复")} ?? "   ·   未记录到恢复动作")).monospacedDigit()
                }else{Text("未确认本次合盖是否关闭了蓝牙").foregroundStyle(quiet)}
                Spacer()
                Button("查看规则"){m.rulesTab=1;m.page=2}.buttonStyle(.link)
            }.font(.callout).padding(.vertical,11)
            if let b=baseline{
                HStack(spacing:8){
                    Image(systemName:"chart.line.uptrend.xyaxis").foregroundStyle(accent)
                    Text("每小时掉电").fontWeight(.medium)
                    Text(String(format:"本次 %.2f   ·   平时 %.2f 个百分点",b.rate,b.typical)).monospacedDigit()
                    Spacer()
                    Text("\(b.nights) 晚可比").foregroundStyle(quiet)
                }.font(.callout).padding(.bottom,11)
                .help("按醒来日期取前七天每晚最长一段，至少三晚才展示。仅比较 2 至 24 小时的夜间记录，排除中途接电和电量回升。")
            }
            SnapshotLine(log:m.environment,id:r.id)
            Divider()
            HStack(spacing:8){
                Text("哪段时间最耗电？").font(.system(size:16,weight:.semibold))
                Spacer()
                if x.peak != nil || x.tail != nil {
                    Picker("分析时段",selection:$scope){
                        Text("整段").tag(ReportScope.whole)
                        if x.peak != nil {Text("掉电高峰").tag(ReportScope.peak)}
                        if x.tail != nil {Text("最后约 2 小时").tag(ReportScope.tail)}
                    }.labelsHidden().pickerStyle(.segmented).fixedSize().help("使用时长在 105 到 135 分钟之间的实际采样。掉电最多按起止电量差选择。")
                }
            }.padding(.top,14).padding(.bottom,10)
            HStack{
                Text(stamp(segment.from.date,"HH:mm")+" – "+stamp(segment.to.date,"HH:mm")).monospacedDigit().fontWeight(.medium)
                Text("·").foregroundStyle(quiet)
                Text("\(segment.from.level)% → \(segment.to.level)%").monospacedDigit()
                if !r.sawCharger{
                    Text(segment.loss == 0 ? "持平":(segment.loss>0 ? "下降 ":"回升 ")+"\(abs(segment.loss)) 个百分点").foregroundStyle(quiet)
                }
                Spacer()
                Button{showActivity=true}label:{Label("查看活动",systemImage:"list.bullet.rectangle")}.help("只显示该时段里的进程请求")
            }.font(.callout)
            HStack(spacing:10){
                stat("后台唤醒","\(stats.count) 次")
                stat("估算唤醒时长",elapsed(stats.seconds)).help("从后台唤醒到下次睡眠或开盖的时间总和。缺少采样时不做估算。")
                stat("带无线标记","\(stats.wireless) 次")
            }.padding(.vertical,12)
            Diagnosis(report:r,segment:segment,insights:x,baseline:baseline) {
                scope = .peak
            }.padding(.bottom,6)
            if scope == .whole {NextStep(m:m,report:r)}
        }.animation(reduce ? nil:.easeOut(duration:0.14),value:scope)
        .sheet(isPresented:$showActivity){
            VStack(spacing:0){
                HStack{Text("合盖活动").font(.title2.bold());Spacer();Button("完成"){showActivity=false}.keyboardShortcut(.defaultAction)}.padding(.horizontal,32).padding(.top,20)
                ActivityView(r:r,interval:segment.range)
            }.frame(width:590,height:490).background(paper).foregroundStyle(ink).tint(accent)
        }
    }
    private func metric(_ title:String,_ value:String,_ unit:String,_ color:Color)->some View{
        VStack(alignment:.leading,spacing:2){
            Text(title).font(.system(size:12,weight:.medium)).foregroundStyle(frost)
            HStack(alignment:.lastTextBaseline,spacing:5){
                Text(value).font(.system(size:35,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(color)
                Text(unit).font(.callout).foregroundStyle(frost)
            }
        }.frame(minWidth:112,alignment:.leading)
    }
    private func stat(_ title:String,_ value:String)->some View{
        VStack(alignment:.leading,spacing:4){
            Text(title).font(.callout).foregroundStyle(quiet)
            Text(value).font(.system(size:17,weight:.semibold,design:.rounded)).monospacedDigit()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct Trace:View {
    let r:Report
    let selection:ReportWindow?
    @State private var pointer:CGFloat?
    var body:some View{
        Canvas {c,s in
            let lo=max(0,(r.samples.map(\.level).min() ?? 0)-2), hi=min(100,(r.samples.map(\.level).max() ?? 100)+2)
            let h=s.height-28, w=s.width-37
            guard w > 0, h > 0 else {return}
            func x(_ date:Date)->CGFloat{min(w,max(0,date.timeIntervalSince(r.start)/r.duration*w))}
            func y(_ n:Int)->CGFloat{6 + (1-Double(n-lo)/Double(max(1,hi-lo)))*(h-9)}
            if let selection {
                let start=x(selection.from.date),end=x(selection.to.date)
                c.fill(Path(CGRect(x:start,y:0,width:end-start,height:s.height)),with:.color(peach.opacity(0.15)))
                for pos in [start,end] {c.fill(Path(CGRect(x:pos,y:0,width:1,height:s.height)),with:.color(peach.opacity(0.8)))}
            }
            for n in [hi,(hi+lo)/2,lo]{var p=Path();p.move(to:.init(x:0,y:y(n)));p.addLine(to:.init(x:w,y:y(n)));c.stroke(p,with:.color(frost.opacity(0.25)),style:.init(lineWidth:0.7,dash:[3,5]))
                c.draw(Text("\(n)%").font(.system(size:9,design:.monospaced)).foregroundColor(frost),at:.init(x:w+6,y:y(n)),anchor:.leading)}
            var path=Path();var prev:CGFloat?
            for v in r.samples {let pt=CGPoint(x:x(v.date),y:y(v.level));if let prev {path.addLine(to:.init(x:pt.x,y:prev));path.addLine(to:pt)}else{path.move(to:pt)};prev=pt.y}
            var area=path;area.addLine(to:.init(x:w,y:h+1));area.addLine(to:.init(x:0,y:h+1));area.closeSubpath()
            c.fill(area,with:.linearGradient(.init(colors:[frost.opacity(0.23),frost.opacity(0.02)]),startPoint:.zero,endPoint:.init(x:0,y:h)))
            c.stroke(path,with:.color(Color(hex:0xDFE7FF)),style:.init(lineWidth:2,lineJoin:.round))
            let bins=64; var counts=Array(repeating:0,count:bins)
            for a in r.wakes {let i=min(bins-1,max(0,Int(x(a.date)/w*Double(bins))));counts[i]+=1}
            let peak=Double(max(1,counts.max() ?? 1))
            for i in 0..<bins {let height=counts[i]==0 ? 1 : 3+15*Double(counts[i])/peak
                c.fill(Path(roundedRect:.init(x:Double(i)*w/Double(bins),y:s.height-height,width:max(1,w/Double(bins)-2),height:height),cornerRadius:1),with:.color(counts[i]==0 ? frost.opacity(0.2):peach))}
            if let pointer, pointer >= 0, pointer <= w {
                let index=min(bins-1,Int(pointer/w*Double(bins)))
                let date=r.start.addingTimeInterval(pointer/w*r.duration)
                if let sample=r.samples.last(where:{$0.date<=date}) {
                    let px=x(sample.date),py=y(sample.level)
                    c.fill(Path(CGRect(x:pointer,y:0,width:1,height:s.height)),with:.color(frost.opacity(0.55)))
                    c.fill(Path(ellipseIn:CGRect(x:px-3,y:py-3,width:6,height:6)),with:.color(peach))
                    let start=r.start.addingTimeInterval(Double(index)*r.duration/Double(bins))
                    let end=r.start.addingTimeInterval(Double(index+1)*r.duration/Double(bins))
                    let format=r.duration<3840 ? "HH:mm:ss":"HH:mm"
                    let label=stamp(sample.date,format)+"  ·  电量 "+String(sample.level)+"%"
                    let wakes=stamp(start,format)+" – "+stamp(end,format)+"  ·  "+String(counts[index])+" 次唤醒"
                    let box=CGRect(x:pointer>w/2 ? max(0,pointer-193):pointer+9,y:2,width:184,height:45)
                    c.fill(Path(roundedRect:box,cornerRadius:8),with:.color(midnight.opacity(0.97)))
                    c.draw(Text(label).font(.system(size:12,weight:.semibold)).foregroundColor(.white),at:CGPoint(x:box.midX,y:box.minY+13))
                    c.draw(Text(wakes).font(.system(size:11)).foregroundColor(peach),at:CGPoint(x:box.midX,y:box.minY+31))
                }
            }
        }.contentShape(Rectangle()).onContinuousHover { phase in
            switch phase { case .active(let location):pointer=location.x;case .ended:pointer=nil }
        }.accessibilityLabel("电量由 \(r.samples.first!.level)% 变为 \(r.samples.last!.level)%，期间 \(r.wakes.count) 次后台唤醒")
    }
}
struct RuleView:View {
    @ObservedObject var m:Model
    var body:some View {ScrollView{VStack(alignment:.leading,spacing:17){
        HStack(spacing:12){Image(systemName:"moon.zzz.fill").font(.title2).foregroundStyle(peach)
            VStack(alignment:.leading,spacing:5){Text("合盖睡眠时关闭蓝牙").font(.system(size:18,weight:.semibold));Text(m.enabled ? "规则已开启" : "规则未开启").font(.callout).foregroundStyle(frost)}
            Spacer();Toggle("启用规则",isOn:Binding(get:{m.enabled},set:{m.configure($0)})).labelsHidden().toggleStyle(.switch).disabled(!m.available).accessibilityLabel("合盖睡眠时关闭蓝牙")
        }.padding(20).foregroundStyle(.white).background(sky,in:RoundedRectangle(cornerRadius:13))
        if !m.available {Text("此版本的 macOS 未提供可用的蓝牙控制接口。").foregroundStyle(.red)}
        RadioSteps(wifi:false)
        if m.enabled {
            HStack {
                Label(m.observingRadio ? "正在监听蓝牙变化" : "仅在睡眠和唤醒时检查",systemImage:"waveform")
                Explain("蓝牙监听","系统支持时，合盖期间若检测到蓝牙重新开启，眠迹最多补关一次。无法监听时，可检查系统蓝牙权限并重新开启规则。")
            }.foregroundStyle(quiet)
        }
        Divider()
        DisclosureGroup("最近执行记录") {
            VStack(alignment:.leading,spacing:9) {
                if m.radioHistory.isEmpty {Text(m.activity).hint()}
                ForEach(Array(m.radioHistory.prefix(16).enumerated()),id:\.offset){entry in Text(entry.element).hint().textSelection(.enabled)}
            }.padding(.top,8).frame(maxWidth:.infinity,alignment:.leading)
        }
    }.padding(.horizontal,32).padding(.vertical,18).frame(maxWidth:.infinity,alignment:.leading)}}
}

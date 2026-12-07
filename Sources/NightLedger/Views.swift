import SwiftUI
import LedgerCore

private extension Color {
    init(hex: Int) {self.init(red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255)}
}
let paper = Color(hex:0xF6F5F0), ink = Color(hex:0x202947), quiet = Color(hex:0x58637B), accent = Color(hex:0x5161A3), frost = Color(hex:0xC6D1EF), peach = Color(hex:0xFFBE91)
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
    let pages=["睡眠报告","历史记录","自动化规则","电池与提醒","合盖活动","快捷操作","多晚对比"], icons=["moon.zzz","clock.arrow.circlepath","switch.2","battery.75percent","list.bullet.rectangle","slider.horizontal.3","chart.xyaxis.line"]
    var body:some View {
        HStack(spacing:0){
            VStack(alignment:.leading,spacing:0){
                HStack(spacing:8){LunarMark(size:39); Text("眠迹").font(.system(size:25,weight:.semibold))}.padding(.top,34)
                VStack(spacing:6){ForEach([0,4,1,6,3,2,5],id:\.self){ i in
                    Button {m.historyReturn=false;if i == 0 {m.selected=nil};m.page=i} label:{
                        HStack(spacing:8){Image(systemName:icons[i]).frame(width:18);Text(pages[i]).lineLimit(1).fixedSize(horizontal:true,vertical:false).font(.system(size:14,weight:m.page==i ? .semibold:.regular));Spacer()
                            if m.page==i {Circle().fill(peach).frame(width:5,height:5)}
                        }.padding(.horizontal,10).frame(height:39).contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(m.page==i ? .white:frost)
                        .background(m.page==i ? .white.opacity(0.11):.clear,in:RoundedRectangle(cornerRadius:8))
                        .accessibilityAddTraits(m.page==i ? .isSelected:[])
                }}.padding(.top,39)
                Spacer()
                Divider().overlay(.white.opacity(0.15))
                Label("仅存储在这台 Mac",systemImage:"internaldrive").font(.system(size:11)).foregroundStyle(frost).padding(.vertical,18)
            }.padding(.horizontal,16).frame(width:172).background(Color(hex:0x232D4D)).foregroundStyle(.white)
            VStack(spacing:0){
                HStack(alignment:.center){
                    if m.historyReturn && [0,4].contains(m.page) {
                        Button {m.historyReturn=false;m.page=1} label:{Label("返回历史记录",systemImage:"chevron.left")}.keyboardShortcut("[",modifiers:.command).help("返回历史记录（⌘[）")
                    }
                    Text(pages[m.page]).font(.system(size:27,weight:.semibold))
                    Spacer()
                    if [0,1,4,6].contains(m.page) {
                        if m.loading {ProgressView().controlSize(.small);Text("读取日志中").font(.caption).foregroundStyle(quiet)}
                        Button {m.refresh()} label:{Image(systemName:"arrow.clockwise").frame(width:27,height:24)}.disabled(m.loading).help("刷新电源日志").accessibilityLabel("刷新电源日志")
                    }
                }.padding(.horizontal,32).padding(.top,27).padding(.bottom,18)
                Rectangle().fill(ink.opacity(0.12)).frame(height:1).padding(.horizontal,32)
                if let e=m.error, [0,1,4,6].contains(m.page) {Text(e).foregroundStyle(.red).padding(.top,8)}
                if m.page == 5 {QuickView(q:m.quick)}
                else if m.page == 3 { BatteryView(b:m.battery) }
                else if m.page == 2 {
                    HStack {Picker("规则类别",selection:$m.rulesTab){Text("应用唤醒").tag(0);Text("合盖蓝牙").tag(1)}.pickerStyle(.segmented).labelsHidden().fixedSize();Spacer()}.padding(.horizontal,32).padding(.top,14)
                    if m.rulesTab == 0 {AppAwakeView(rule:m.appAwake)}else{RuleView(m:m)}
                }
                else if m.page == 1 {History(m:m)}
                else if m.page == 6 {TrendsView(m:m)}
                else if let r=m.report, m.page == 4 {ActivityView(r:r).id(r.id)}
                else if let r=m.report {ScrollView{VStack(alignment:.leading,spacing:3){ReportView(r:r);Button("查看合盖期间的进程记录 →"){m.page=4};SessionNotes(m:m,r:r).id(r.id)}.padding(.horizontal,32).padding(.vertical,22)}}
                else {Spacer(); Image(systemName:m.loading ? "moon.zzz":"moon").font(.largeTitle).foregroundStyle(accent).padding(9)
                    Text(m.loading ? "正在整理睡眠记录" : "暂无完整的合盖记录").font(.headline)
                    Text(m.loading ? "首次读取系统日志可能需要片刻。" : "电池供电时合盖睡眠至少一分钟，唤醒后再来查看。").font(.callout).foregroundStyle(quiet).padding(8);Spacer()}
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top).background(paper).foregroundStyle(ink)
        }.frame(minWidth:810,minHeight:595).environment(\.colorScheme,.light).tint(accent)
        .alert("本机历史",isPresented:Binding(get:{m.archiveMessage != nil},set:{if !$0{m.archiveMessage=nil}})){Button("好"){m.archiveMessage=nil}}message:{Text(m.archiveMessage ?? "")}
    }
}

struct ReportView:View {
    let r:Report
    var body:some View{
        VStack(alignment:.leading,spacing:0){
            HStack(alignment:.lastTextBaseline){Text(stamp(r.start,"M月d日") + (Calendar.current.isDate(r.start,inSameDayAs:r.end) ? "" : " — " + stamp(r.end,"M月d日"))).font(.system(size:19,weight:.semibold))
                Spacer();Text(stamp(r.start,"HH:mm")+" – "+stamp(r.end,"HH:mm")).font(.system(size:13,design:.monospaced)).foregroundStyle(quiet)}
            .padding(.bottom,13)
            VStack(alignment:.leading,spacing:0){
                HStack(alignment:.top){VStack(alignment:.leading,spacing:2){
                    Text(r.sawCharger ? "电源变化" : "睡眠电量变化").font(.system(size:13,weight:.medium)).foregroundStyle(frost)
                    HStack(alignment:.lastTextBaseline,spacing:7){Text(lossLabel(r)).font(.system(size:r.sawCharger ? 32:52,weight:.medium,design:.rounded)).monospacedDigit()
                        if !r.sawCharger {Text("个百分点").font(.system(size:13)).foregroundStyle(frost)}}
                }
                    Rectangle().fill(frost.opacity(0.23)).frame(width:1,height:48).padding(.horizontal,14).padding(.top,8)
                    VStack(alignment:.leading,spacing:2){
                        Text("后台唤醒").font(.system(size:13,weight:.medium)).foregroundStyle(frost)
                        HStack(alignment:.lastTextBaseline,spacing:5){
                            Text("\(r.wakes.count)").font(.system(size:44,weight:.medium,design:.rounded)).monospacedDigit().foregroundStyle(peach)
                            Text("次").font(.system(size:13)).foregroundStyle(frost)
                        }
                    }
                    Spacer()
                    VStack(alignment:.trailing,spacing:6){
                        Label("电池电量",systemImage:"waveform.path").foregroundStyle(frost)
                        Label("后台唤醒",systemImage:"chart.bar.xaxis").foregroundStyle(peach)
                    }.font(.system(size:11)).padding(.top,5)
                }
                Trace(r:r).frame(height:115).padding(.top,7).help("浅色曲线显示电量。橙色柱越高，该时段的后台唤醒越多。")
                HStack{Text(stamp(r.start,"HH:mm")); Spacer();Text(stamp(r.start.addingTimeInterval(r.duration/2),"HH:mm"));Spacer();Text(stamp(r.end,"HH:mm"))}.font(.system(size:11,design:.monospaced)).foregroundStyle(frost).padding(.trailing,37).padding(.top,5)
            }.foregroundStyle(.white).padding(.horizontal,22).padding(.vertical,17).background(Color(hex:0x283558),in:RoundedRectangle(cornerRadius:15))
            HStack(spacing:0){stat("睡眠时长",span(r)); Divider().frame(height:33); stat("起止电量","\(r.samples.first!.level)% → \(r.samples.last!.level)%");Divider().frame(height:33);stat("每小时电量变化",r.sawCharger ? "—" : (r.loss == 0 ? "持平" : String(format:"%+.1f 个百分点", -Double(r.loss)*3600/r.duration)))}.padding(.vertical,17)
            Divider()
            Text("这段时间发生了什么").font(.system(size:17,weight:.semibold)).padding(.top,17).padding(.bottom,10)
            let cutoff = max(r.start,r.end.addingTimeInterval(-7200))
            let before = r.samples.last(where:{$0.date <= cutoff}) ?? r.samples[0]
            let tailLoss = before.level - r.samples.last!.level
            if !r.sawCharger && r.duration >= 7200 && cutoff.timeIntervalSince(before.date) <= 900 && tailLoss >= 0 {
                line("battery.50percent","最后约两小时掉了 \(tailLoss) 个百分点","\(stamp(before.date,"HH:mm")) 电量 \(before.level)%，\(stamp(r.end,"HH:mm")) 为 \(r.samples.last!.level)%。")
            } else {line("moon","记录范围",r.sawCharger ? "期间出现接电，电量变化无法单独衡量睡眠耗电。" : "从合盖进入睡眠，到下一次完全唤醒。")}
            line("antenna.radiowaves.left.and.right","其中 \(r.wireless) 次唤醒带无线标记","系统日志未区分 Wi-Fi、蓝牙或具体设备。")
        }
    }
    func line(_ icon:String,_ title:String,_ detail:String)-> some View {
        HStack(alignment:.top,spacing:11){Image(systemName:icon).frame(width:20,height:20).foregroundStyle(accent);VStack(alignment:.leading,spacing:3){
            Text(title).font(.system(size:13,weight:.semibold));Text(detail).font(.system(size:12)).foregroundStyle(quiet)
        };Spacer()}.padding(.bottom,10)
    }
    func stat(_ title:String,_ value:String)->some View{
        VStack(alignment:.leading,spacing:5){Text(title).font(.system(size:12)).foregroundStyle(quiet);Text(value).font(.system(size:18,weight:.medium,design:.rounded)).monospacedDigit()}.frame(maxWidth:.infinity,alignment:.leading).padding(.leading,12)
    }
}

struct Trace:View {
    let r:Report
    var body:some View{
        Canvas {c,s in
            let lo=max(0,(r.samples.map(\.level).min() ?? 0)-2), hi=min(100,(r.samples.map(\.level).max() ?? 100)+2)
            let h=s.height-28, w=s.width-37
            func x(_ date:Date)->CGFloat{min(w,max(0,date.timeIntervalSince(r.start)/r.duration*w))}
            func y(_ n:Int)->CGFloat{6 + (1-Double(n-lo)/Double(max(1,hi-lo)))*(h-9)}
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
        }.accessibilityLabel("电量由 \(r.samples.first!.level)% 变为 \(r.samples.last!.level)%，期间 \(r.wakes.count) 次后台唤醒")
    }
}
struct RuleView:View {
    @ObservedObject var m:Model
    var body:some View {ScrollView{VStack(alignment:.leading,spacing:17){
        HStack(spacing:12){Image(systemName:"moon.zzz.fill").font(.title2).foregroundStyle(peach)
            VStack(alignment:.leading,spacing:5){Text("合盖睡眠时关闭蓝牙").font(.system(size:18,weight:.semibold));Text(m.enabled ? "规则已开启" : "规则未开启").font(.callout).foregroundStyle(frost)}
            Spacer();Toggle("启用规则",isOn:Binding(get:{m.enabled},set:{m.configure($0)})).labelsHidden().toggleStyle(.switch).disabled(!m.available).accessibilityLabel("合盖睡眠时关闭蓝牙")
        }.padding(20).foregroundStyle(.white).background(Color(hex:0x283558),in:RoundedRectangle(cornerRadius:13))
        if !m.available {Text("此版本的 macOS 未提供可用的蓝牙控制接口。").foregroundStyle(.red)}
        rule("battery.75percent","使用电池时执行","只有合盖且系统准备睡眠时才会关闭蓝牙。插电或合盖外接屏继续工作时跳过。")
        rule("sunrise","打开屏幕后恢复","仅恢复由眠迹关闭的蓝牙。原本手动关闭的蓝牙会保持关闭。")
        rule("menubar.rectangle","运行范围","关闭窗口后仍在菜单栏运行，退出应用后停止监听。系统更新可能影响蓝牙控制。")
        Divider();Text("最近执行").font(.headline);Text(m.activity).font(.callout).foregroundStyle(quiet)
    }.padding(32).frame(maxWidth:.infinity,alignment:.leading)}}
    func rule(_ icon:String,_ title:String,_ desc:String)->some View{HStack(alignment:.top,spacing:12){Image(systemName:icon).frame(width:24).foregroundStyle(accent);VStack(alignment:.leading,spacing:5){Text(title).font(.headline);Text(desc).font(.callout).foregroundStyle(quiet).fixedSize(horizontal:false,vertical:true)}}}
}

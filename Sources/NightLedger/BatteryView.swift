import SwiftUI
import LedgerCore

struct BatteryView:View {
    @ObservedObject var b:BatteryMonitor
    @State private var tab = 0
    func systemSettings(_ id:String) {
        if !NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:"+id)!) { b.message="未能打开系统设置，请从苹果菜单进入。" }
    }
    var body:some View {ScrollView {
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:20){
                VStack(alignment:.leading,spacing:2){Text(b.reading?.state ?? "未检测到内置电池").font(.headline).foregroundStyle(frost)
                    Text(b.reading.map{"\($0.percent)%"} ?? "—").font(.system(size:46,weight:.medium,design:.rounded)).monospacedDigit().foregroundStyle(.white)}
                if let power = b.energy.watts {
                    VStack(alignment:.leading,spacing:3){
                        Text("电池充入功率").font(.callout).foregroundStyle(frost)
                        Text(String(format:"%.1f W",power)).font(.title2.weight(.medium)).monospacedDigit().foregroundStyle(peach)
                    }
                }
                Spacer()
                VStack(alignment:.trailing,spacing:8){
                    if let r=b.reading {
                        HStack(spacing:3){ForEach(0..<20,id:\.self){i in
                            Capsule().fill(frost.opacity(0.17)).frame(width:5,height:23).overlay(alignment:.leading){
                                Rectangle().fill(peach).frame(width:5 * max(0,min(1,CGFloat(r.percent-i*5)/5)),height:23)
                            }.clipShape(Capsule())
                        }}.accessibilityHidden(true)
                    }
                    if b.reading?.external==false || b.reading?.charging==true {Text(b.estimate).font(.callout).foregroundStyle(frost)
                        .help("按最近一小时内连续放电样本估算。充电目标按当前速度推算，实际时间随负载和充电策略变化。")}
                    if b.lowPower {Label("低电量模式",systemImage:"leaf").font(.caption).foregroundStyle(peach)}
                }
            }.padding(.horizontal,22).padding(.vertical,16).background(sky,in:RoundedRectangle(cornerRadius:13))
            HStack{metric("电池状况",b.health.condition);Divider().frame(height:30);metric("最大容量",b.health.capacity);Divider().frame(height:30);metric("循环次数",b.health.cycles)}.padding(.vertical,16)
            HStack {
                Picker("电池详情",selection:$tab) {
                    Text("电量提醒").tag(0)
                    Text("健康趋势").tag(1)
                    Text("充电记录").tag(2)
                }.pickerStyle(.segmented).labelsHidden().frame(width:295)
                Spacer()
                Button("系统电池设置 ↗"){systemSettings("com.apple.Battery-Settings.extension")}
            }.padding(.bottom,14)
            if tab == 0 {VStack(alignment:.leading,spacing:0){
            reminder(.low,"电量低至","使用电池时，达到或低于此电量时通知。")
            Divider();reminder(.target,"充电达到","接通电源达到目标时通知，充电仍由 macOS 管理。")
            Divider()
            HStack(spacing:14){
                Label("合盖掉电达到",systemImage:"moon.zzz").font(.headline)
                Explain("合盖掉电提醒","电池供电合盖满 2 小时，开盖时通知。电量从 80% 变为 75% 就是下降 5 个百分点。")
                Spacer()
                Picker("合盖掉电阈值",selection:Binding(get:{b.sleepLimit},set:b.setSleepLimit)){
                    ForEach(SleepLossAlert.choices,id:\.self){Text("\($0) 个百分点").tag($0)}
                }.labelsHidden().frame(width:122)
                Toggle("合盖掉电提醒",isOn:Binding(get:{b.sleepAlert},set:b.setSleepAlert)).labelsHidden().toggleStyle(.switch).disabled(b.requesting)
            }.padding(.vertical,12)
            Divider()
            HStack {
                Label("开盖时发送睡眠简报",systemImage:"sunrise").font(.headline)
                Explain("睡眠简报","夜间合盖满 2 小时，上午开盖时通知电量变化和唤醒次数。同一次合盖只发一条通知，掉电提醒优先。")
                Spacer()
                Toggle("睡眠简报",isOn:Binding(get:{b.morning},set:b.setMorning)).labelsHidden().toggleStyle(.switch).disabled(b.requesting)
            }.padding(.vertical,12)
            if let msg=b.message {Text(msg).font(.caption).foregroundStyle(quiet).padding(.bottom,4)}
            if b.auth == .denied {Button("打开系统通知设置"){systemSettings("com.apple.Notifications-Settings.extension")}.padding(.bottom,8)}
            Divider()
            HStack{Label("菜单栏显示电量",systemImage:"menubar.rectangle").font(.headline)
                Spacer();Toggle("菜单栏显示电量",isOn:.init(get:{b.showPercent},set:b.setPercent)).labelsHidden().toggleStyle(.switch)
            }.padding(.vertical,14)
            }.padding(.horizontal,16).panel(0)
            Label("充电由 macOS 控制，提醒不会停止充电。",systemImage:"info.circle").hint().padding(.top,12)
            } else { EnergyView(energy:b.energy,charging:tab == 2) }
        }.padding(.horizontal,32).padding(.vertical,20)
    }.task {
        while !Task.isCancelled {
            do { try await Task.sleep(for:.seconds(15)) } catch { break }
            if b.reading?.charging == true && NSApp.isActive { b.update() }
        }
    }.onAppear{b.refreshHealth();b.update();b.permission()}.onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in b.permission(); b.update()}}
    func metric(_ name:String,_ value:String)->some View {VStack(alignment:.leading,spacing:4){Text(name).font(.caption).foregroundStyle(quiet);Text(value).font(.system(size:20,weight:.medium,design:.rounded)).monospacedDigit()}.frame(maxWidth:.infinity,alignment:.leading).padding(.leading,10)}
    func reminder(_ n:BatteryNotice,_ title:String,_ desc:String)->some View{
        HStack(spacing:14){
            Label(title,systemImage:n == .low ? "battery.25percent":"bolt.batteryblock").font(.headline).help(desc)
            Spacer();Picker(title+"阈值",selection:.init(get:{b.limit(n)},set:{b.setLimit(n,$0)})){ForEach(n.choices,id:\.self){Text("\($0)%").tag($0)}}.labelsHidden().frame(width:75)
            Toggle(title,isOn:.init(get:{b.enabled(n)},set:{b.setEnabled(n,$0)})).labelsHidden().toggleStyle(.switch).disabled(b.requesting)
        }.padding(.vertical,12)
    }
}

import SwiftUI
import LedgerCore

struct BatteryView:View {
    @ObservedObject var b:BatteryMonitor
    func systemSettings(_ id:String) {
        if !NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:"+id)!) { b.message="未能打开系统设置，请从苹果菜单进入。" }
    }
    var body:some View {ScrollView {
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:20){
                VStack(alignment:.leading,spacing:2){Text(b.reading?.state ?? "未检测到内置电池").font(.headline).foregroundStyle(frost)
                    Text(b.reading.map{"\($0.percent)%"} ?? "—").font(.system(size:46,weight:.medium,design:.rounded)).monospacedDigit().foregroundStyle(.white)}
                Spacer()
                VStack(alignment:.trailing,spacing:8){
                    if let r=b.reading {
                        HStack(spacing:3){ForEach(0..<20,id:\.self){i in
                            Capsule().fill(frost.opacity(0.17)).frame(width:5,height:23).overlay(alignment:.leading){
                                Rectangle().fill(peach).frame(width:5 * max(0,min(1,CGFloat(r.percent-i*5)/5)),height:23)
                            }.clipShape(Capsule())
                        }}.accessibilityHidden(true)
                    }
                    Text(b.reading?.minutes.map{(b.reading?.charging == true ? "距充满约 " : "预计可用 ")+String($0)+" 分钟"} ?? (b.lowPower ? "低电量模式已开启" : "低电量模式未开启")).font(.callout).foregroundStyle(frost)
                }
            }.padding(.horizontal,22).padding(.vertical,16).background(ink,in:RoundedRectangle(cornerRadius:13))
            HStack{metric("电池状况",b.health.condition);Divider().frame(height:30);metric("最大容量",b.health.capacity);Divider().frame(height:30);metric("循环次数",b.health.cycles)}.padding(.vertical,16)
            Divider()
            Text("电量提醒").font(.system(size:18,weight:.semibold)).padding(.top,18).padding(.bottom,4)
            reminder(.low,"低电量提醒","使用电池时，达到或低于此电量时通知。")
            Divider();reminder(.target,"充电目标提醒","接通电源达到目标时通知，充电仍由 macOS 管理。")
            if let msg=b.message {Text(msg).font(.caption).foregroundStyle(quiet).padding(.bottom,4)}
            if b.auth == .denied {Button("打开系统通知设置"){systemSettings("com.apple.Notifications-Settings.extension")}.padding(.bottom,8)}
            Divider()
            HStack{VStack(alignment:.leading,spacing:4){Text("菜单栏显示电量").font(.headline);Text("在眠迹的月亮图标旁显示百分比。").font(.caption).foregroundStyle(quiet)}
                Spacer();Toggle("菜单栏显示电量",isOn:.init(get:{b.showPercent},set:b.setPercent)).labelsHidden().toggleStyle(.switch)
            }.padding(.vertical,14)
            HStack{Text("提醒在眠迹运行时生效。").foregroundStyle(quiet).font(.caption);Spacer();Button("系统电池设置 ↗"){systemSettings("com.apple.Battery-Settings.extension")}}
        }.padding(.horizontal,32).padding(.vertical,20)
    }.onAppear{b.refreshHealth();b.update();b.permission()}.onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in b.permission(); b.update()}}
    func metric(_ name:String,_ value:String)->some View {VStack(alignment:.leading,spacing:4){Text(name).font(.caption).foregroundStyle(quiet);Text(value).font(.system(size:20,weight:.medium,design:.rounded)).monospacedDigit()}.frame(maxWidth:.infinity,alignment:.leading).padding(.leading,10)}
    func reminder(_ n:BatteryNotice,_ title:String,_ desc:String)->some View{
        HStack(spacing:14){VStack(alignment:.leading,spacing:4){Text(title).font(.headline);Text(desc).font(.caption).foregroundStyle(quiet).fixedSize(horizontal:false,vertical:true)}
            Spacer();Picker(title+"阈值",selection:.init(get:{b.limit(n)},set:{b.setLimit(n,$0)})){ForEach(n.choices,id:\.self){Text("\($0)%").tag($0)}}.labelsHidden().frame(width:75)
            Toggle(title,isOn:.init(get:{b.enabled(n)},set:{b.setEnabled(n,$0)})).labelsHidden().toggleStyle(.switch).disabled(b.requesting)
        }.padding(.vertical,12)
    }
}

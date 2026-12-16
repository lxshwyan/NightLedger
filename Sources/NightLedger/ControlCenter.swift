import SwiftUI
import LedgerCore

extension BatteryMonitor {
    var estimate:String {
        guard let r=reading else{return "未检测到内置电池"}
        if !r.external {
            guard let n=energy.remaining ?? r.minutes else{return "正在估算续航"}
            let time=n<60 ? "\(n) 分钟":"\(n/60) 小时 \(n%60) 分"
            return (energy.remaining == nil ? "系统预计 ":"按近期用量约 ")+time
        }
        guard r.charging else{return r.state}
        let goal=target && r.percent<targetLimit ? targetLimit:100
        if let n=goal==100 ? r.minutes ?? energy.current?.minutes(to:goal):energy.current?.minutes(to:goal) {
            return "预计 "+stamp(Date().addingTimeInterval(Double(n*60)),"HH:mm")+" 充至 \(goal)%"
        }
        if let n=r.minutes {return "系统预计 \(n) 分钟充满"}
        return "正在估算充电时间"
    }
}

struct ControlCenter:View {
    @ObservedObject var m:Model
    @ObservedObject var battery:BatteryMonitor
    @ObservedObject var q:QuickActions
    @ObservedObject var wifi:WifiRule
    let switchWindow:()->Void
    let go:(Int)->Void
    @State private var confirmWifi=false
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                LunarMark(size:23)
                Text("眠迹").font(.headline)
                Spacer()
                Button("切换窗口",action:switchWindow).buttonStyle(.link)
                Divider().frame(height:12)
                Button("任务管理"){go(11)}.buttonStyle(.link)
                Divider().frame(height:12)
                Button("打开首页"){go(8)}.buttonStyle(.link)
            }
            Button{go(3)} label:{
                VStack(alignment:.leading,spacing:9){
                    HStack {
                        Text(battery.reading.map{"\($0.percent)%"} ?? "—").font(.title.bold())
                        Spacer()
                        Text(battery.estimate).font(.callout).foregroundStyle(frost)
                    }
                    ProgressView(value:Double(battery.reading?.percent ?? 0),total:100).tint(peach)
                }.padding(15).foregroundStyle(.white).background(sky,in:RoundedRectangle(cornerRadius:12))
            }.buttonStyle(.plain)
            MenuVitals {m.toolTab=2;go(12)}
            if let r=m.featured {
                Button{go(0)}label:{
                    HStack {
                        Label(Overview.isNight(r) && Calendar.current.isDateInToday(r.end) ? "昨晚":"上次",systemImage:"moon.zzz")
                        Spacer()
                        Text("\(r.samples[0].level)% → \(r.samples.last!.level)%")
                        Text("唤醒 \(r.wakes.count) 次").foregroundStyle(quiet)
                        Image(systemName:"chevron.right").font(.caption)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            } else {Button("合盖前检查"){go(7)}}
            Divider()
            if let scene=m.activeScene {
                HStack {
                    Label(scene.summary,systemImage:scene.kind.icon)
                    Spacer()
                    Button("恢复"){m.endScene()}
                }
            } else {
                HStack {
                    Label("场景模式",systemImage:"square.grid.2x2")
                    Spacer()
                    Menu("启用 8 小时"){
                        ForEach(SceneKind.allCases,id:\.self){kind in
                            let settings=kind.saved
                            let configure=settings.wifi || kind == .custom || !settings.conflicts(kind:kind,timed:q.until != nil,hasApps:!m.appAwake.apps.isEmpty).isEmpty
                            Button(kind.title+(configure ? "…":"")){
                                m.sceneChoice=kind
                                if configure {go(9);return}
                                m.activate(kind,settings:settings,hours:8)
                                if m.sceneError != nil {go(9)}
                                else if settings.preflight || settings.lowReminder {go(7)}
                            }
                        }
                        Divider()
                        Button("编辑场景…"){go(9)}
                    }.frame(width:123)
                }
            }
            Group {
                HStack {
                    Label("合盖关蓝牙",systemImage:"antenna.radiowaves.left.and.right")
                    Spacer()
                    Toggle("合盖关蓝牙",isOn:Binding(get:{m.enabled},set:m.configure)).disabled(!m.available).labelsHidden()
                }
                HStack {
                    Label("合盖断开 Wi-Fi",systemImage:"wifi")
                    Spacer()
                    Toggle("合盖断开 Wi-Fi",isOn:Binding(get:{wifi.enabled},set:{if $0 {confirmWifi=true}else{wifi.configure(false)}})).labelsHidden()
                }
            }.toggleStyle(.switch).disabled(m.activeScene != nil)
            if Model.parallelPreview {Text("主版本运行中，预览版暂停合盖控制。").hint()}
            if confirmWifi {
                HStack {
                    Text("会中断远程访问").foregroundStyle(caution)
                    Spacer()
                    Button("取消"){confirmWifi=false}
                    Button("确认"){wifi.configure(true);confirmWifi=false}.disabled(m.activeScene != nil)
                }
            }
            if let end=q.until {
                HStack {
                    Label("保持唤醒至 "+stamp(end,"HH:mm"),systemImage:"cup.and.saucer")
                    Spacer()
                    Button("结束"){q.stop()}
                }
            } else {
                HStack {
                    Label("保持唤醒",systemImage:"cup.and.saucer")
                    Spacer()
                    Menu("开始…"){
                        ForEach(AwakeDuration.choices,id:\.self){n in
                            Button("\(n) 分钟"){q.choose(n);q.start()}
                        }
                    }.frame(width:100).disabled(q.blockAwake)
                }
            }
            if let error=q.issue {Text(error).font(.caption).foregroundStyle(caution)}
            Divider()
            HStack {
                Button("工具箱"){go(12)}
                Button("合盖检查"){go(7)}
                Button("规则报告"){m.reviewTab=2;go(10)}
                Spacer()
                Button("退出"){NSApp.terminate(nil)}
            }
        }.padding(17).frame(width:330).foregroundStyle(ink).tint(accent).background(paper)
        .onDisappear{confirmWifi=false}
    }
}

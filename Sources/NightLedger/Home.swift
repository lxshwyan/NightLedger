import SwiftUI
import LedgerCore

struct Home: View {
    @ObservedObject var m: Model
    @ObservedObject var battery: BatteryMonitor
    @AppStorage("home.hasExplored") private var explored=false
    @State private var investigating = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    private func result(_ r:Report, _ base:SleepBaseline?) -> String {
        if r.sawCharger { return "中途接电" }
        if r.loss < 0 { return "电量回升" }
        if r.loss == 0 { return "电量持平" }
        guard let base else { return "下降 \(r.loss) 个百分点" }
        if base.elevated { return "掉电偏快" }
        return base.rate < base.typical - 0.005 ? "比平时省电" : "接近平时"
    }

    private func hero(_ report:Report?, _ base:SleepBaseline?) -> some View {
        VStack(alignment:.leading,spacing:13) {
            if let r = report {
                let night = Overview.isNight(r) && Calendar.current.isDateInToday(r.end)
                let status = result(r,base)
                HStack(alignment:.center,spacing:12) {
                    Text(night ? "昨晚" : stamp(r.end,"M/d")+" 开盖").font(.title3.weight(.medium))
                    Text("\(r.samples[0].level)% → \(r.samples.last!.level)%")
                        .font(.system(size:29,weight:.semibold,design:.rounded)).monospacedDigit()
                    Text(status).font(.system(size:13,weight:.semibold)).foregroundStyle(base?.elevated == true ? peach : frost)
                        .help(base.map{String(format:"本次每小时掉电 %.2f，前七天 %d 晚的中位数为 %.2f 个百分点。", $0.rate,$0.nights,$0.typical)} ?? "根据合盖与开盖时的电量计算")
                }
                HStack(spacing:17) {
                    Label(span(r),systemImage:"moon.zzz")
                    Label("唤醒 \(r.wakes.count) 次",systemImage:"waveform")
                }.foregroundStyle(frost).monospacedDigit()
                HStack(spacing:18) {
                    primary("查看睡眠报告"){explored=true;m.navigate(0,record:r.id)}
                    if m.check == nil && Overview.canCompare(r) {
                        Button("排查耗电"){investigating=true}
                            .buttonStyle(.plain).foregroundStyle(.white).help("选择一个排查条件，下一晚自动对比")
                    }
                }.padding(.top,5)
                .sheet(isPresented:$investigating) { CheckSetup(m:m,reference:r) }
            } else {
                Text("合盖后，Mac 还在耗电吗？").font(.title2.bold())
                HStack {
                    if m.loading {ProgressView().controlSize(.small)}
                    Text(m.loading ? "正在查找最近的掉电和唤醒记录…" : "开盖看掉电，找出哪些应用在活动").foregroundStyle(frost)
                }
                primary("检查正在运行的应用"){explored=true;m.navigate(7)}
            }
        }.foregroundStyle(.white).padding(.horizontal,22).padding(.vertical,20)
            .frame(maxWidth:.infinity,minHeight:158,alignment:.leading)
            .background(NightSky()).clipShape(RoundedRectangle(cornerRadius:17))
    }

    private func primary(_ label:String, action:@escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:8) {
                Text(label).fontWeight(.semibold)
                Image(systemName:"arrow.right").font(.system(size:11,weight:.bold))
            }.padding(.horizontal,14).frame(minHeight:32).foregroundStyle(midnight)
        }.buttonStyle(SunButton())
    }

    private func shortcuts(_ report:Report?) -> some View {
        HStack(spacing:5) {
            Shortcut(icon:"rectangle.split.2x1",title:"分屏",tint:accent,help:"排列应用窗口") {m.toolTab=0;m.navigate(12)}
            Shortcut(icon:"doc.on.clipboard",title:"剪贴板",tint:positive,help:"查看本机剪贴板历史") {m.toolTab=1;m.navigate(12)}
            Shortcut(icon:"gauge.with.dots.needle.67percent",title:"性能",tint:accent,help:"查看电脑状态和异常提醒") {m.toolTab=2;m.navigate(12)}
            if report != nil {
                Shortcut(icon:"chart.bar",title:"活动排行",tint:accent,help:"查看近 30 天反复出现的进程") {m.review(1)}
            }
            Shortcut(icon:"checklist",title:"合盖检查",tint:positive,help:"检查哪些应用要求 Mac 保持唤醒") {m.navigate(7)}
            Shortcut(icon:"square.grid.2x2",title:"场景模式",tint:accent,help:"临时切换合盖和防休眠规则") {m.navigate(9)}
            Shortcut(icon:"battery.75percent",title:"充电提醒",tint:positive,help:"查看电池容量、循环和充电提醒") {m.navigate(3)}
        }
    }

    var body: some View {
        let report = m.featured
        let base = report.flatMap{SleepBaseline(report:$0,history:m.reports)}
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                if let date=m.unconfirmedSleep {
                    HStack(spacing:10) {
                        Image(systemName:"exclamationmark.triangle").foregroundStyle(caution)
                        Text(stamp(date,"M/d HH:mm")+" 合盖后未收到睡眠通知，可检查是否有应用阻止睡眠。").hint()
                        Spacer()
                        Button("去检查"){m.navigate(7)}
                        Button{m.unconfirmedSleep=nil}label:{Image(systemName:"xmark")}.accessibilityLabel("忽略这次提示")
                    }.padding(.bottom,12)
                }
                hero(report,base)
                if !explored && report != nil && m.check == nil {
                    HStack {
                        Label("眠迹帮你查合盖掉电，跟踪后台唤醒。",systemImage:"moon.stars").font(.callout)
                        Spacer()
                        Button("了解功能"){explored=true;m.showGuide=true}
                        Button{explored=true}label:{Image(systemName:"xmark")}.buttonStyle(.plain).accessibilityLabel("关闭入门提示")
                    }.padding(.horizontal,4).padding(.top,10)
                }
                SaverNotice(m:m,q:m.quick)
                if let report {NextStep(m:m,report:report)}
                if let plan=m.check {CheckProgress(m:m,plan:plan)}
                if let report, let radio=m.contexts[report.id]?.radio {
                    Button {m.navigate(2,rule:1)} label:{
                        HStack(spacing:10) {
                            Image(systemName:radio.restored == nil ? "info.circle":"checkmark.circle.fill")
                                .foregroundStyle(radio.restored == nil ? quiet:positive)
                            Text("蓝牙").fontWeight(.medium)
                            Text(stamp(radio.off,"HH:mm")+" 关闭").foregroundStyle(quiet)
                            Image(systemName:"arrow.right").font(.caption).foregroundStyle(quiet)
                            Text(radio.restored.map{stamp($0,"HH:mm")+(radio.alreadyOn == true ? " 已开启":" 恢复")} ?? "恢复未确认").foregroundStyle(quiet)
                            Spacer()
                            Image(systemName:"chevron.right").foregroundStyle(quiet).font(.caption)
                        }.monospacedDigit().padding(.vertical,12).padding(.horizontal,5).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("查看蓝牙执行记录")
                    Divider()
                }
                if report != nil && WakeDay.week(m.reports,ending:Date()).contains(where:{$0.report != nil}) {
                    WeekTrend(m:m,compact:true).padding(.top,16).padding(.bottom,13)
                } else {
                    HStack(spacing:0) {
                        Stage(symbol:"battery.75percent",label:"用电池")
                        Stage(symbol:"moon.zzz",label:report == nil ? "合盖睡满 1 分钟":"夜间合盖满 2 小时")
                        Stage(symbol:"chart.bar",label:"开盖看报告",last:true)
                    }.padding(.vertical,24)
                }
                Divider()
                HStack {
                    Text("常用操作").font(.headline)
                    Spacer()
                    Button("全部功能"){m.showGuide=true}.buttonStyle(.link)
                }.padding(.top,15).padding(.bottom,6)
                shortcuts(report)
            }.padding(.horizontal,30).padding(.top,6).padding(.bottom,18)
                .animation(reduce ? nil:.easeOut(duration:0.18),value:m.check)
        }
    }
}

struct SunButton: ButtonStyle {
    @State private var hover=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label
            .background(peach,in:RoundedRectangle(cornerRadius:9))
            .brightness(configuration.isPressed ? -0.09 : hover ? 0.06 : 0)
            .contentShape(Rectangle()).onHover{hover=$0}
    }
}

struct HomeLink: View {
    let icon:String, title:String, detail:String, color:Color
    let action:()->Void
    @State private var hovered=false
    var body: some View {
        Button(action:action) {
            HStack(spacing:12) {
                Image(systemName:icon).font(.system(size:18,weight:.medium)).frame(width:27).foregroundStyle(color)
                VStack(alignment:.leading,spacing:4) {
                    Text(title).font(.system(size:14,weight:.medium))
                    Text(detail).hint()
                }
                Spacer(minLength:4)
                Image(systemName:"chevron.right").font(.system(size:11,weight:.semibold)).foregroundStyle(hovered ? accent : quiet)
            }.padding(.horizontal,5).padding(.vertical,10).contentShape(Rectangle())
                .background(accent.opacity(hovered ? 0.07:0),in:RoundedRectangle(cornerRadius:9))
        }.buttonStyle(.plain).onHover{hovered=$0}
    }
}

struct SidebarPower: View {
    @ObservedObject var battery: BatteryMonitor
    let open:()->Void
    var body: some View {
        if let r=battery.reading {
            Button(action:open) {
                HStack(spacing:8) {
                    Image(systemName:r.charging ? "battery.100percent.bolt" : r.percent < 25 ? "battery.25percent":"battery.75percent")
                        .foregroundStyle(r.charging ? positive:accent)
                    Text("\(r.percent)%").fontWeight(.semibold).monospacedDigit()
                    Text(r.charging ? "充电中" : r.external ? "已接电" : "电池供电").foregroundStyle(.secondary)
                }.font(.system(size:11)).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help("查看电池与提醒").padding(.vertical,16)
        }
    }
}

private struct Shortcut: View {
    let icon:String, title:String, tint:Color, help:String
    let action:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:action) {
            VStack(spacing:7) {
                Image(systemName:icon).font(.system(size:21,weight:.medium)).foregroundStyle(tint).frame(height:25)
                Text(title).font(.system(size:13,weight:.medium))
            }.frame(maxWidth:.infinity).padding(.vertical,9)
                .background(tint.opacity(hover ? 0.09:0),in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
        }.buttonStyle(.plain).help(help).accessibilityHint(help).onHover{hover=$0}
    }
}

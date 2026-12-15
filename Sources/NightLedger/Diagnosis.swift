import SwiftUI
import LedgerCore

struct Diagnosis: View {
    let report: Report
    let segment: ReportWindow
    let insights: ReportInsights
    let baseline: SleepBaseline?
    let showPeak: () -> Void

    private var summary: String {
        if report.sawCharger { return "中途接过电，无法估算整段耗电" }
        if segment != insights.whole {
            if segment.loss == 0 { return "这个时段起止电量持平" }
            return "这个时段电量" + (segment.loss > 0 ? "下降 " : "回升 ") + String(abs(segment.loss)) + " 个百分点"
        }
        if let b = baseline, b.elevated {
            return "掉电速度高于近期水平"
        }
        if report.loss < 0 { return "电量读数回升，本次不计入耗电对比" }
        if report.loss == 0 { return "起止电量持平" }
        if let peak = insights.peak {
            return stamp(peak.from.date,"HH:mm") + " – " + stamp(peak.to.date,"HH:mm") +
                "  ·  约两小时下降 \(peak.loss) 个百分点"
        }
        return "本次下降 \(report.loss) 个百分点"
    }

    var body: some View {
        let top = segment.mostFrequentRequest(in:report)
        let wireless = segment.wakeStats(in:report).wireless
        VStack(alignment:.leading,spacing:7) {
            HStack {
                Image(systemName:"waveform.path.ecg").foregroundStyle(accent)
                Text(summary).font(.headline).monospacedDigit()
                Spacer()
                if let peak = insights.peak, peak != segment {
                    Button("定位掉电时段",action:showPeak).buttonStyle(.link)
                }
            }
            if let top {
                HStack {
                    Text("新请求最多").foregroundStyle(quiet)
                    Text(processTitle(top.name)).lineLimit(1)
                    Spacer()
                    Text("\(top.count) 次").monospacedDigit()
                    Explain("如何理解请求次数？","次数无法换算为耗电量。系统的无线标记也无法区分 Wi-Fi 与蓝牙。")
                }.font(.callout)
            } else if wireless > 0 {
                Text("无线唤醒可能来自 Wi-Fi 或蓝牙。").hint()
            }
        }.panel(13)
    }
}

struct WeeklySummary: View {
    @ObservedObject var m: Model
    let days: [WakeDay]
    private func stat(_ title:String,_ value:Double?,_ previous:Double?,_ compare:Bool)->some View {
        VStack(alignment:.leading,spacing:5) {
            Text(title).font(.callout).foregroundStyle(quiet)
            Text(value.map { String(format:"%.2f",$0) } ?? "—").font(.system(size:22,weight:.semibold,design:.rounded))
            if let value, let previous, compare {
                let change = value - previous
                Text(abs(change) < 0.005 ? "与前期持平" : String(format:"较前期 %+.2f",change))
                    .foregroundStyle(abs(change) < 0.005 ? quiet : change < 0 ? positive : caution).font(.caption)
            } else { Text("暂无可比数据").font(.caption).foregroundStyle(quiet) }
        }.monospacedDigit().frame(maxWidth:.infinity,alignment:.leading)
    }

    var body: some View {
        let current = WeekReview(days)
        let previousEnd = Calendar.current.date(byAdding:.day,value:-1,to:days[0].id)!
        let previous = WeekReview(WakeDay.week(m.reports,ending:previousEnd))
        let compare = current.nights >= 3 && previous.nights >= 3
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:18) {
                VStack(alignment:.leading,spacing:5) {
                    Text("纳入周报").font(.callout).foregroundStyle(quiet)
                    Text("\(current.nights) 晚").font(.system(size:22,weight:.semibold,design:.rounded))
                    Text(String(format:"共 %.1f 小时",current.hours)).font(.caption).foregroundStyle(quiet)
                }.frame(maxWidth:.infinity,alignment:.leading)
                Divider()
                stat("掉电 / 小时（百分点）",current.lossPerHour,previous.lossPerHour,compare)
                Divider()
                stat("唤醒 / 小时（次）",current.wakesPerHour,previous.wakesPerHour,compare)
            }
            if let r = current.largestLoss {
                Divider()
                HStack {
                    Text("掉电最多   "+stamp(r.end,"M月d日")+" 醒来 · \(r.loss) 个百分点").font(.callout)
                    Spacer()
                    Button("查看当晚报告") { m.selected=r.id; m.trendReturn=true; m.historyReturn=false; m.page=0 }.buttonStyle(.link)
                }
            }
            if !compare {Text("两周各满 3 晚后可对比").hint()}
        }.panel()
    }
}

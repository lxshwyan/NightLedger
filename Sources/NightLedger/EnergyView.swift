import SwiftUI
import LedgerCore

struct EnergyView: View {
    @ObservedObject var energy: EnergyLog
    let charging: Bool
    @State private var period=30
    @State private var cycles = false
    @State private var clearing = false
    @State private var limit = 5

    private var points: [(Date,Int)] {
        let cutoff = Calendar.current.date(byAdding:.day,value:1-period,to:Calendar.current.startOfDay(for:Date()))!
        return energy.health.compactMap { point in
            guard point.date >= cutoff, let number = cycles ? point.cycles : point.capacity else { return nil }
            return (point.date,number)
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            if charging {
                if let current = energy.current { chargeRow(current,live:true).panel() }
                if energy.history.isEmpty {
                    Text("充电结束后会显示记录。").hint().panel()
                } else {
                    VStack(alignment:.leading,spacing:12) {
                        Text("最近充电").font(.headline)
                        let history=energy.history
                        let means=history.reduce((0,0)){($0.0+$1.initial,$0.1+$1.final)}
                        Text("近 \(history.count) 次 · 平均从 \(means.0/history.count)% 充至 \(means.1/history.count)%").hint()
                        ForEach(energy.history.prefix(limit),id:\.start) { item in
                            Divider()
                            chargeRow(item,live:false)
                        }
                        if limit < energy.history.count { Button("再看 5 条") { limit += 5 } }
                    }.panel()
                }
                DisclosureGroup("功率和速度怎么算？") {
                    Text("显示电池实际充入功率，可能低于充电器标称功率。充电满 5 分钟后估算速度，最多保存 30 段。").hint()
                }
            } else {
                let list = points
                VStack(alignment:.leading,spacing:14) {
                    HStack {
                        Picker("时间范围",selection:$period){ForEach([30,90,365],id:\.self){d in Text("近 \(d) 天").tag(d)}}.labelsHidden().frame(width:112)
                        Spacer()
                        Picker("电池指标",selection:$cycles) {
                            Text("最大容量").tag(false)
                            Text("循环次数").tag(true)
                        }.pickerStyle(.segmented).labelsHidden().frame(width:180)
                    }
                    if let first = list.first, let last = list.last, list.count > 1 {
                        let delta = last.1 - first.1
                        HStack {
                            Text("\(first.1) → \(last.1)" + (cycles ? " 次" : "%")).font(.title3.bold())
                            Spacer()
                            Text(delta == 0 ? "保持不变" : String(format:"%+d",delta) + (cycles ? " 次" : " 个百分点")).foregroundStyle(quiet)
                        }
                        HealthTrace(points:list).frame(height:96)
                        HStack {
                            Text(stamp(first.0,"M月d日"))
                            Spacer()
                            Text("共 \(list.count) 天")
                            Spacer()
                            Text(stamp(last.0,"M月d日"))
                        }.hint()
                    } else if let only = list.first {
                        Label(stamp(only.0,"M月d日")+"  ·  "+String(only.1)+(cycles ? " 次" : "%"),systemImage:"calendar").font(.title3.weight(.medium))
                        Text("再记录一天即可查看趋势。").hint()
                    } else {
                        Text("暂无可用数据。系统提供该指标后，眠迹会自动记录。").hint()
                    }
                }.panel()
                Text("每天记录一次，最长保留 365 天。").hint()
            }
            if !energy.history.isEmpty || !energy.health.isEmpty {
                Button("清除健康与充电历史",role:.destructive) { clearing = true }.buttonStyle(.link)
            }
        }.alert("清除健康与充电历史？",isPresented:$clearing) {
            Button("取消",role:.cancel) {}
            Button("清除",role:.destructive) { energy.clear() }
        } message: { Text("睡眠报告和提醒设置会保留。新的读数将重新开始记录。") }
    }

    private func chargeRow(_ r: ChargingRecord, live: Bool) -> some View {
        HStack {
            VStack(alignment:.leading,spacing:5) {
                Text(live ? "正在充电" : stamp(r.start,"M/d HH:mm")+" – "+stamp(r.end,Calendar.current.isDate(r.start,inSameDayAs:r.end) ? "HH:mm" : "M/d HH:mm")).font(.headline)
                Text("\(r.initial)% → \(r.final)%  ·  "+(r.end.timeIntervalSince(r.start)<60 ? "不足 1 分钟" : "\(Int(r.end.timeIntervalSince(r.start)/60)) 分钟")).hint()
            }
            Spacer()
            VStack(alignment:.trailing,spacing:5) {
                Text((live ? "当前 " : "峰值 ") + ((live ? energy.watts : r.peakWatts).map { String(format:"%.1f W",$0) } ?? "—")).fontWeight(.medium)
                Text(r.rate.map { String(format:"每小时 +%.1f 个百分点",$0) } ?? "速度待估算").hint()
            }
        }.monospacedDigit()
    }
}

private struct HealthTrace: View {
    let points: [(Date,Int)]
    var body: some View {
        Canvas { ctx,size in
            guard let start = points.first?.0, let end = points.last?.0, end > start else { return }
            let low = Double(points.map(\.1).min() ?? 0)-1, high = Double(points.map(\.1).max() ?? 0)+1
            var line = Path(), dots = Path()
            for (date,value) in points {
                let x = 5 + date.timeIntervalSince(start) / end.timeIntervalSince(start) * (size.width-10)
                let y = (high-Double(value))/(high-low)*size.height
                if line.isEmpty { line.move(to:CGPoint(x:x,y:y)) } else { line.addLine(to:CGPoint(x:x,y:y)) }
                dots.addEllipse(in:CGRect(x:x-3,y:y-3,width:6,height:6))
            }
            ctx.stroke(line,with:.color(accent),lineWidth:2)
            ctx.fill(dots,with:.color(accent))
        }.background(accent.opacity(0.045),in:RoundedRectangle(cornerRadius:8))
    }
}

import SwiftUI
import LedgerCore

struct WeekTrend:View {
    @ObservedObject var m:Model
    var compact=false
    private var showWakes:Bool{!compact && m.weekWakes}
    @State private var hover:Date?
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var end:Date {compact ? Date() : Calendar.current.date(byAdding:.day,value:-7*m.weekOffset,to:Date()) ?? Date()}
    private func value(_ r:Report?)->Int? {
        guard let r else{return nil}
        if showWakes{return r.wakes.count}
        return r.sawCharger || r.loss<0 ? nil:r.loss
    }
    var body:some View{
        let days=WakeDay.week(m.reports,ending:end)
        let values=days.compactMap{value($0.report)}
        let ceiling=Double(max(1,values.max() ?? 1))
        VStack(alignment:.leading,spacing:compact ? 4:12){
            if compact {
                HStack {
                    Text("近 7 晚掉电").font(.headline)
                    Explain("图表怎么看？","数字表示掉电的百分点。例如 57% 降到 55% 记为 2。横线代表没有符合条件的记录。点按日期查看详情。")
                    Spacer()
                    Button("30 天日历"){m.review(0)}.buttonStyle(.link)
                    Button {m.weekWakes=false;m.navigate(6)} label:{Label("睡眠周报",systemImage:"chart.bar")}.buttonStyle(.link)
                }
            } else {
            HStack(spacing:8){
                Text(m.weekOffset==0 ? "睡眠周报 · 近七天":stamp(days[0].id,"M/d")+" – "+stamp(end,"M/d")).font(.title3.weight(.semibold)).monospacedDigit()
                Button{m.weekOffset+=1}label:{Image(systemName:"chevron.left")}.disabled((m.catalog.oldest ?? Date())>=days[0].id).accessibilityLabel("前七天").help("前七天")
                Button{m.weekOffset-=1}label:{Image(systemName:"chevron.right")}.disabled(m.weekOffset==0).accessibilityLabel("后七天").help("后七天")
                Spacer()
                Picker("趋势指标",selection:$m.weekWakes){Text("掉电").tag(false);Text("唤醒").tag(true)}.labelsHidden().pickerStyle(.segmented).frame(width:145)
            }
            WeeklySummary(m:m,days:days)
            }
            HStack(alignment:.bottom,spacing:4){
                ForEach(days){day in column(day,ceiling:ceiling)}
            }.animation(reduce ? nil:.easeOut(duration:0.16),value:showWakes)
            if !compact {Text(showWakes ? "唤醒次数" : "掉电（百分点）").font(.caption).foregroundStyle(quiet)}
        }
    }

    private func column(_ day:WakeDay,ceiling:Double)->some View{
        let v=value(day.report)
        let empty=day.report==nil ? "—":day.report?.sawCharger == true ? "接电":"回升"
        let label=v.map(String.init) ?? empty
        let selected=hover==day.id
        let today=Calendar.current.isDateInToday(day.id)
        let barHeight:CGFloat = v.map{CGFloat(max(2.0,Double($0)/ceiling*(compact ? 64.0 : 53.0)))} ?? 0
        let info=day.report.map{r -> String in
            let start=stamp(r.start,"M/d HH:mm"),end=stamp(r.end,"M/d HH:mm")
            return "\(start) – \(end) · \(span(r))，点按查看报告"
        } ?? "没有符合条件的夜间记录"
        let measure=(showWakes ? "唤醒":"掉电")+label+(v==nil ? "":showWakes ? "次":"个百分点")
        return Button{
            if let r=day.report{if compact {m.weekOffset=0;m.weekWakes=false};m.selected=r.id;m.historyReturn=false;m.trendReturn=true;m.page=0}
        }label:{
            VStack(spacing:6){
                Text(label).font(.system(size:14,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(ink)
                RoundedRectangle(cornerRadius:4).fill(selected ? ink : showWakes ? caution : accent.opacity(today || !compact ? 1:0.56)).frame(width:compact ? 28:22,height:barHeight)
                Text(today ? "今天":stamp(day.id,"M/d")).font(.caption).monospacedDigit().foregroundStyle(quiet)
            }.frame(maxWidth:.infinity,minHeight:compact ? 110:103,alignment:.bottom).padding(.vertical,6)
                .background(accent.opacity(selected ? 0.1:0),in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(day.report == nil)
        .accessibilityLabel(stamp(day.id,"M月d日")+" "+(day.report==nil ? "无记录":measure))
        .onHover{inside in hover=inside ? day.id:nil}.help(info)
    }
}

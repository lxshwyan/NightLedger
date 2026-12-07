import SwiftUI
import LedgerCore

struct ComparisonView:View{
    let pair:SleepComparison
    let contexts:[Date:RecordContext]
    @Environment(\.dismiss) private var dismiss
    private func number(_ n:Double)->String{String(format:"%.1f",n)}
    private var finding:String{
        guard let delta=pair.comparableDelta else {
            if pair.earlier.sawCharger || pair.later.sawCharger{return "有记录中途接电，无法比较纯电池掉电速度"}
            if pair.short{return "有记录不足半小时，短时掉电容易受电量取整影响"}
            return "有记录电量回升，请结合起止电量查看"
        }
        if delta==0{return "按一位小数计算，两次每小时掉电持平"}
        return "较晚这次每小时"+(delta<0 ? "少掉 " : "多掉 ")+number(abs(delta))+" 个百分点"
    }
    private func interval(_ r:Report)->String{
        let same=Calendar.current.isDate(r.start,inSameDayAs:r.end)
        return stamp(r.start,"HH:mm")+" → "+(same ? "" : stamp(r.end,"M/d")+" ")+stamp(r.end,"HH:mm")
    }
    private func change(_ r:Report)->String{
        if r.sawCharger{return "中途接电"}
        if r.loss==0{return "持平"}
        return (r.loss>0 ? "下降 " : "回升 ")+String(abs(r.loss))+" 个百分点"
    }
    private func rate(_ r:Report)->String{
        guard let x=SleepComparison.lossRate(r) else{return "中途接电 · 不计算"}
        return (x<0 ? "回升 " : "")+number(abs(x))+" 个百分点"
    }
    var body:some View{
        VStack(alignment:.leading,spacing:0){
            HStack{Text("睡眠记录对比").font(.system(size:23,weight:.semibold));Spacer()
                Button("完成"){dismiss()}.keyboardShortcut(.defaultAction).help("返回当前历史页")}
            .padding(.bottom,16)
            VStack(alignment:.leading,spacing:7){
                Label("每小时掉电对比",systemImage:"battery.50percent").font(.caption.weight(.medium)).foregroundStyle(frost)
                Text(finding).font(.system(size:18,weight:.semibold)).foregroundStyle(.white).fixedSize(horizontal:false,vertical:true)
            }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(ink,in:RoundedRectangle(cornerRadius:12))
            ScrollView{Grid(alignment:.leading,horizontalSpacing:18,verticalSpacing:0){
                GridRow{Text("对比项目").font(.caption).foregroundStyle(quiet);heading("较早记录",pair.earlier);heading("较晚记录",pair.later)}
                Divider()
                metric("睡眠时长",span(pair.earlier),span(pair.later))
                metric("起止电量",levels(pair.earlier),levels(pair.later))
                metric("电量变化",change(pair.earlier),change(pair.later))
                metric("平均掉电 / 小时",rate(pair.earlier),rate(pair.later))
                metric("后台唤醒","\(pair.earlier.wakes.count) 次","\(pair.later.wakes.count) 次")
                metric("平均唤醒 / 小时",number(SleepComparison.wakeRate(pair.earlier))+" 次",number(SleepComparison.wakeRate(pair.later))+" 次")
                metric("合盖时状态",tags(pair.earlier),tags(pair.later))
                metric("当晚备注",note(pair.earlier),note(pair.later))
                metric("已确认动作",actions(pair.earlier),actions(pair.later))
            }.padding(.top,6).padding(.trailing,5)}.frame(height:320)
            Text("平均值按各自的睡眠时长折算。单次对比无法确定蓝牙或某个应用造成了差异。").font(.caption).foregroundStyle(quiet).padding(.top,12)
        }.padding(23).frame(width:555).background(paper).foregroundStyle(ink).environment(\.colorScheme,.light).tint(accent)
    }
    private func tags(_ r:Report)->String{let labels=contexts[r.id]?.tags ?? [];return labels.isEmpty ? "未标记":labels.joined(separator:"\n")}
    private func note(_ r:Report)->String{let text=contexts[r.id]?.note.text ?? "";return text.isEmpty ? "未填写":text}
    private func actions(_ r:Report)->String{let text=contexts[r.id]?.receipts ?? [];return text.isEmpty ? "无确认记录":text.joined(separator:"\n")}
    private func levels(_ r:Report)->String{"\(r.samples[0].level)% → \(r.samples.last!.level)%"}
    private func heading(_ title:String,_ r:Report)->some View{
        VStack(alignment:.leading,spacing:3){Text(title).font(.caption).foregroundStyle(quiet);Text(stamp(r.start,"yyyy/M/d")).font(.headline);Text(interval(r)).font(.caption).foregroundStyle(quiet)}.monospacedDigit().padding(.vertical,9).frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder private func metric(_ label:String,_ a:String,_ b:String)->some View{
        GridRow{Text(label).foregroundStyle(quiet);Text(a);Text(b)}.font(.callout).monospacedDigit().padding(.vertical,7)
        Divider()
    }
}

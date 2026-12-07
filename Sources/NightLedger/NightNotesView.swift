import SwiftUI
import LedgerCore

extension RecordContext {
    var tags:[String]{
        var labels=[String]()
        if note.radioOff != .unknown {labels.append(note.radioOff == .yes ? "合盖时关闭蓝牙":"合盖时开启蓝牙")}
        if note.quitUU != .unknown {labels.append(note.quitUU == .yes ? "已退出 UU 远程":"保留 UU 远程")}
        return labels
    }
    var receipts:[String]{
        guard let radio else{return []}
        var text=[stamp(radio.off,"M/d HH:mm")+"  已关闭蓝牙"]
        if let when=radio.restored{text.append(stamp(when,"M/d HH:mm")+"  已恢复蓝牙")}
        return text
    }
}
struct SessionNotes:View{
    @ObservedObject var m:Model
    let r:Report
    @State private var editing=false
    @State private var deleting=false
    var body:some View{
        let c=m.contexts[r.id] ?? RecordContext()
        VStack(alignment:.leading,spacing:8){
            Divider().padding(.vertical,5)
            HStack{
                Text("当晚备注").font(.headline);Spacer()
                Button(c.note.empty ? "添加备注":"编辑备注"){editing=true}
                Menu{Button("删除这条记录…",role:.destructive){deleting=true}}label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("记录操作")
            }
            if !c.tags.isEmpty{Text(c.tags.joined(separator:" · ")).font(.callout.weight(.medium))}
            if !c.note.text.isEmpty{Text(c.note.text).textSelection(.enabled)}
            if c.note.empty{Text("记下这次合盖前做了什么，对比两晚时可以一起看。").font(.callout).foregroundStyle(quiet)}
            ForEach(c.receipts,id:\.self){s in Label(s,systemImage:"checkmark.circle").font(.caption).foregroundStyle(quiet)}
        }.frame(maxWidth:.infinity,alignment:.leading)
        .sheet(isPresented:$editing){NoteEditor(m:m,r:r,initial:c.note)}
        .alert("删除这条睡眠记录？",isPresented:$deleting){Button("取消",role:.cancel){};Button("删除",role:.destructive){m.deleteReport(r.id)}}message:{Text("同时删除这条记录的备注和关联动作，以后刷新也不会重新导入。此操作无法撤销。")}
    }
}
struct NoteEditor:View{
    @ObservedObject var m:Model
    let r:Report
    @State private var draft:NightNote
    @State private var saving=false
    @State private var failed=false
    @Environment(\.dismiss) var dismiss
    init(m:Model,r:Report,initial:NightNote){self.m=m;self.r=r;_draft=State(initialValue:initial)}
    var body:some View{
        VStack(alignment:.leading,spacing:15){
            Text("编辑当晚备注").font(.title2.bold())
            Text(stamp(r.start,"M月d日 HH:mm")+" → "+stamp(r.end,"M月d日 HH:mm")).monospacedDigit().foregroundStyle(quiet)
            row("合盖时蓝牙",$draft.radioOff,"关闭","开启")
            row("UU 远程",$draft.quitUU,"已退出","保留")
            VStack(alignment:.leading,spacing:6){Text("补充说明").font(.headline)
                TextEditor(text:$draft.text).font(.body).padding(5).frame(height:82).overlay(RoundedRectangle(cornerRadius:5).stroke(quiet.opacity(0.35))).accessibilityLabel("补充说明")}
            if failed{Text("备注未保存。请检查可用空间后重试。").foregroundStyle(.red)}
            HStack{Spacer();Button("取消"){dismiss()}.keyboardShortcut(.cancelAction);Button(saving ? "正在保存":"保存备注"){
                saving=true;m.saveNote(draft,for:r.id){ok in saving=false;if ok{dismiss()}else{failed=true}}
            }.keyboardShortcut(.defaultAction)}
        }.padding(24).frame(width:420).background(paper).foregroundStyle(ink).disabled(saving).interactiveDismissDisabled(saving)
    }
    func row(_ title:String,_ value:Binding<Choice>,_ yes:String,_ no:String)->some View{
        HStack{Text(title);Spacer();Picker(title,selection:value){Text("未记录").tag(Choice.unknown);Text(yes).tag(Choice.yes);Text(no).tag(Choice.no)}.pickerStyle(.segmented).labelsHidden().frame(width:220)}
    }
}

struct TrendsView:View{
    @ObservedObject var m:Model
    @State private var factor:NightFactor = .bluetooth
    var body:some View{
        let g=NightGroups(reports:m.reports,contexts:m.contexts,factor:factor)
        ScrollView{VStack(alignment:.leading,spacing:18){
            HStack{Text("按合盖条件比较").font(.title3.weight(.semibold));Spacer()
                Picker("比较条件",selection:$factor){Text("蓝牙").tag(NightFactor.bluetooth);Text("UU 远程").tag(NightFactor.remote)}.pickerStyle(.segmented).labelsHidden().frame(width:165)}
            Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:0){
                GridRow{Text("合盖时状态").frame(maxWidth:.infinity,alignment:.leading);Text("夜数").frame(width:52,alignment:.trailing);Text("掉电 / 小时").frame(width:136,alignment:.trailing);Text("唤醒 / 小时").frame(width:105,alignment:.trailing)}.font(.caption.weight(.medium)).foregroundStyle(quiet).padding(.vertical,10)
                Divider()
                group(factor == .bluetooth ? "蓝牙关闭":"已退出 UU",g.yes)
                group(factor == .bluetooth ? "蓝牙开启":"保留 UU",g.no)
            }.frame(maxWidth:.infinity,alignment:.leading)
            if g.yes.nights == 0 || g.no.nights == 0 {
                Text("还缺少可对照的夜晚").font(.headline)
                Text("在睡眠报告的「当晚备注」标记合盖时的状态。两组都有记录后，就能查看各自典型的掉电和唤醒频率。").font(.callout).foregroundStyle(quiet)
            }else{Text("两组显示各晚每小时掉电和唤醒次数的中位数。其他应用、外设和睡眠时长也可能影响结果。").font(.callout).foregroundStyle(quiet)}
            if g.unclassified>0 {Text("另有 \(g.unclassified) 晚缺少这个条件，或同晚标记冲突，未计入两组。").font(.callout).foregroundStyle(quiet)}
            Button("去历史记录添加备注"){m.page=1}
            Divider()
            Text("哪些夜晚会计入？").font(.headline)
            Text("取跨夜或清晨 6 点前入睡、中午前醒来的记录，时长为 2 到 24 小时。排除中途接电和电量回升。同一醒来日期只取条件明确的最长一段。").font(.callout).foregroundStyle(quiet)
            if factor == .bluetooth {Text("蓝牙状态来自你的备注，或眠迹在合盖时确认的关闭动作。它只描述合盖时刻，无法证明蓝牙整晚保持同一状态。").font(.callout).foregroundStyle(quiet)}
        }.padding(.horizontal,32).padding(.vertical,22).frame(maxWidth:.infinity,alignment:.leading)}
    }
    @ViewBuilder private func group(_ name:String,_ group:NightGroup)->some View{
        GridRow{Text(name).fontWeight(.semibold).frame(maxWidth:.infinity,alignment:.leading)
            Text("\(group.nights) 晚").frame(width:52,alignment:.trailing)
            Text(group.lossMedian.map{String(format:"%.1f 个百分点",$0)} ?? "—").frame(width:136,alignment:.trailing)
            Text(group.wakeMedian.map{String(format:"%.1f 次",$0)} ?? "—").frame(width:105,alignment:.trailing)
        }.monospacedDigit().padding(.vertical,14)
        Divider()
    }
}

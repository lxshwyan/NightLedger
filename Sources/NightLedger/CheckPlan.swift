import SwiftUI
import LedgerCore

extension NightCheck.Step {
    var label: String {
        switch self {
        case .remote: return "退出远程控制应用"
        case .bluetooth: return "关闭蓝牙"
        case .peripherals: return "断开外接设备"
        }
    }

    var detail: String {
        switch self {
        case .remote: return "结束远程会话后，退出相关应用。需要远程访问时请选其他方法。"
        case .bluetooth: return "合盖前手动关闭蓝牙，或提前设置合盖蓝牙规则。蓝牙键鼠和耳机会断开。"
        case .peripherals: return "先安全推出存储设备，再断开扩展坞或其他 USB 外设。"
        }
    }
}

struct CheckSetup: View {
    @ObservedObject var m:Model
    let reference:Report
    @State private var step:NightCheck.Step = .remote
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("找出影响合盖耗电的因素").font(.title2.bold())
            Text("以 "+stamp(reference.end,"M月d日")+" 醒来的这次记录为基准。今晚只改一项，其他使用习惯尽量保持一致。").hint()
            Picker("今晚尝试",selection:$step) {
                ForEach(NightCheck.Step.allCases,id:\.self) { option in
                    Text(option.label).tag(option)
                }
            }.pickerStyle(.radioGroup)
            Text(step.detail).font(.body).lineSpacing(3).frame(maxWidth:.infinity,minHeight:43,alignment:.leading)
            if step == .bluetooth && m.contexts[reference.id]?.radio != nil {
                Text("这次合盖时蓝牙已经关闭，建议选择其他条件。").foregroundStyle(caution).font(.callout)
            }
            Divider()
            Text("开始后请自行完成所选操作。眠迹只记录计划，不会退出应用或改动设置。下次符合条件的夜间记录出现后，首页会自动对比每小时掉电和唤醒。").hint()
            HStack {
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("记录计划") {
                    m.check=NightCheck(step:step,reference:reference.id,started:Date())
                    dismiss()
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                .disabled(!m.reports.contains{$0.id==reference.id} || (step == .bluetooth && m.contexts[reference.id]?.radio != nil))
            }
        }.padding(24).frame(width:485).background(paper).foregroundStyle(ink).tint(accent)
    }
}

struct CheckProgress: View {
    @ObservedObject var m:Model
    let plan:NightCheck
    @State private var comparing:SleepComparison?
    @State private var ending=false
    var body: some View {
        let pair=plan.result(m.reports)
        HStack(spacing:12) {
            Image(systemName:pair == nil ? "clock":"chart.bar").font(.title3).foregroundStyle(accent)
            VStack(alignment:.leading,spacing:5) {
                Text((pair == nil ? "排查中 · ":"已有对比 · ")+plan.step.label).fontWeight(.semibold)
                if let pair, let change=pair.comparableDelta {
                    Text((change == 0 ? "每小时掉电持平" : String(format:"每小时%@ %.1f 个百分点",change < 0 ? "少掉":"多掉",abs(change)))+"。计划执行情况需自行确认，单次对比不能证明原因。").hint()
                } else {
                    Text("请自行完成操作。等待下一晚用电池合盖 2–24 小时、上午开盖且电量未回升的记录。").hint()
                }
            }
            Spacer(minLength:0)
            if let pair { Button("对比两晚"){comparing=pair} }
            Button(pair == nil ? "取消排查":"结束排查"){ending=true}.buttonStyle(.link)
        }.padding(.vertical,14)
            .sheet(item:$comparing) {ComparisonView(pair:$0,contexts:m.contexts)}
            .alert("结束这次排查？",isPresented:$ending) {
                Button("继续保留",role:.cancel){}
                Button("结束排查"){m.check=nil}
            } message:{Text("只移除首页的排查计划，所有睡眠记录都会保留。")}
    }
}

struct CopySummary: View {
    let report:Report
    @State private var message:String?
    var body: some View {
        Button {
            let board=NSPasteboard.general
            board.clearContents()
            message=board.setString(Overview.shareText(report),forType:.string) ? "已复制":"复制失败"
        } label:{
            Label(message ?? "复制摘要",systemImage:message == "已复制" ? "checkmark":"doc.on.doc")
        }.help("仅复制合盖时长、电量变化和唤醒次数，不含时间、名称和备注")
        .task(id:message) {
            guard message != nil else{return}
            do {try await Task.sleep(for:.seconds(2)); message=nil} catch {}
        }
    }
}

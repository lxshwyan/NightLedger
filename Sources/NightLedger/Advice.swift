import SwiftUI
import LedgerCore

extension Model {
    func advice(_ r:Report)->SleepAdvice {
        let events=RuleHistory.shared.events
        if let receipt=contexts[r.id]?.radio,receipt.restored==nil {return .reviewRules}
        return SleepAdvice.choose(r,elevated:SleepBaseline(report:r,history:reports)?.elevated==true,
                                  bluetooth:RadioOutcome.evaluate(events,radio:.bluetooth,report:r),
                                  wifi:RadioOutcome.evaluate(events,radio:.wifi,report:r),
                                  hasBluetoothReceipt:contexts[r.id]?.radio != nil)
    }
    func evidence(_ r:Report,step:NightCheck.Step)->Bool? {
        switch step {
        case .wifi,.bluetooth:
            let value=RadioOutcome.evaluate(RuleHistory.shared.events,radio:step == .wifi ? .wifi:.bluetooth,report:r)
            if value.confirmed {return true}
            if value == .failed {return false}
            if step == .bluetooth,value == .missing,let time=contexts[r.id]?.radio?.restored,abs(time.timeIntervalSince(r.end))<=120 {return true}
        case .remote:
            if let note=contexts[r.id]?.note.quitUU,note != .unknown {return note == .yes}
        case .peripherals:
            if let snap=environment.matching(r.id),let usb=snap.usb,let bt=snap.bluetooth,
               let checked=snap.checked,abs(checked.timeIntervalSince(snap.date))<60 {
                return usb.isEmpty && bt.isEmpty
            }
        }
        return nil
    }
}

struct NextStep:View {
    @ObservedObject var m:Model
    let report:Report
    @State private var plan=false
    var body:some View {
        let choice=m.advice(report)
        let step:NightCheck.Step = {
            if case .checkWireless(let s)=choice {return s}
            return .peripherals
        }()
        Group {
            switch choice {
            case .none:EmptyView()
            case .reviewRules:
                row("exclamationmark.circle","规则结果需要核对","查看记录"){m.review(2)}
            case .checkRequests:
                row("waveform.path.ecg","本次合盖有后台电源请求","查看活动"){m.navigate(4,record:report.id)}
            case .checkWireless,.compareDevices:
                if Overview.canCompare(report),m.check == nil {
                    row("lightbulb",choice == .compareDevices ? "可对比不接外设的一晚":"有无线唤醒，可单独测试"+(step == .wifi ? " Wi-Fi":"蓝牙"),"开始对比"){plan=true}
                }
            }
        }.sheet(isPresented:$plan){CheckSetup(m:m,reference:report,step:step)}
    }
    private func row(_ icon:String,_ title:String,_ button:String,action:@escaping ()->Void)->some View {
        HStack {
            Label(title,systemImage:icon).foregroundStyle(caution)
            Spacer()
            Button(button,action:action)
        }.padding(.vertical,9)
    }
}

struct Followups:View {
    @ObservedObject var m:Model
    let plan:NightCheck
    let show:(SleepComparison)->Void
    private func rate(_ r:Report)->String {
        String(format:"%.2f",SleepComparison.lossRate(r) ?? 0)
    }
    var body:some View {
        let nights=plan.followups(m.reports)
        if let reference=m.reports.first(where:{$0.id==plan.reference}), !nights.isEmpty {
            let confirmed=nights.filter{m.evidence($0,step:plan.step)==true}
            DisclosureGroup("排查详情 · 已确认 \(confirmed.count) / \(nights.count) 晚"){
                VStack(alignment:.leading,spacing:9){
                    Text("每小时掉电（百分点） · 基准 \(rate(reference))").fontWeight(.medium)
                    if confirmed.count>=2 {
                        let average=confirmed.compactMap(SleepComparison.lossRate).reduce(0,+)/Double(confirmed.count)
                        Text(String(format:"符合条件的 %d 晚平均 %.2f，仅供对照。",confirmed.count,average)).foregroundStyle(accent)
                    }
                    ForEach(nights){r in
                        let evidence=m.evidence(r,step:plan.step)
                        HStack {
                            Text(stamp(r.end,"M/d"))
                            Text(rate(r)).monospacedDigit()
                            Text(evidence==true ? "条件已记录":evidence==false ? "条件未满足":"缺少证据")
                                .foregroundStyle(evidence==true ? positive:quiet)
                            Spacer()
                            Button("与基准对比"){if let pair=SleepComparison(reference,r){show(pair)}}
                        }
                    }
                    Text("最多跟踪七晚。蓝牙和 Wi-Fi 按规则记录，远程应用按 UU 备注，外设按合盖快照判断。单次读数不能证明整晚状态。").hint()
                }.padding(.vertical,10)
            }.padding(.bottom,8)
        }
    }
}

struct SaverNotice:View {
    @ObservedObject var m:Model
    @ObservedObject var q:QuickActions
    var body:some View {
        if m.activeScene?.settings.lowReminder == true {
            HStack {
                Label(q.reading ? "正在检查…" : q.listError ?? "当前有 \(q.items.count) 条保持唤醒请求",systemImage:"leaf")
                    .foregroundStyle(q.items.isEmpty ? positive:caution)
                Spacer()
                Button("查看并处理"){m.navigate(7)}
            }.padding(.vertical,8).onAppear{q.refreshList()}
        }
    }
}

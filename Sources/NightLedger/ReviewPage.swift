import SwiftUI
import LedgerCore
import UniformTypeIdentifiers

extension RadioOutcome {
    var label:String {
        switch self {
        case .missing:return "无记录"
        case .disabled:return "未启用"
        case .skipped:return "跳过"
        case .uncertain:return "未确认"
        case .failed:return "执行异常"
        case .closed:return "恢复未确认"
        case .restored:return "关闭后已恢复"
        case .alreadyOn:return "开盖时已开启"
        case .retried:return "补关后已开启"
        }
    }
    var needsAttention:Bool {self == .failed || self == .uncertain || self == .closed}
    var color:Color {confirmed ? positive:needsAttention ? caution:quiet}
}

struct RuleJournal:View {
    @ObservedObject var m:Model
    @ObservedObject var history=RuleHistory.shared
    @State private var limit=10
    @State private var failuresOnly=false
    private func status(_ radio:RuleEvent.Radio,_ r:Report,_ events:[RuleEvent])->RadioOutcome {
        let value=RadioOutcome.evaluate(events,radio:radio,report:r)
        if value == .missing,radio == .bluetooth,let receipt=m.contexts[r.id]?.radio {
            guard let at=receipt.restored,abs(at.timeIntervalSince(r.end))<=120 else{return .closed}
            return receipt.alreadyOn==true ? .alreadyOn:.restored
        }
        return value
    }
    var body:some View {
        let events=history.events
        let reports=m.reports.filter{r in
            guard r.end >= Date().addingTimeInterval(-8*86400) else{return false}
            return [RuleEvent.Radio.bluetooth,.wifi].contains{radio in
                let result=status(radio,r,events)
                return failuresOnly ? result.needsAttention:result != .missing
            }
        }
        VStack(alignment:.leading,spacing:12){
            HStack {
                Text("近 8 天 · 合盖规则").font(.headline)
                Spacer()
                Toggle("仅需检查",isOn:$failuresOnly)
                Button("规则设置"){m.navigate(2,rule:1)}
            }
            if !m.missedSignals.isEmpty {
                DisclosureGroup("有 \(m.missedSignals.count) 次合盖未收到睡眠通知"){
                    ForEach(m.missedSignals,id:\.self){d in Text(stamp(d,"M月d日 HH:mm")).hint()}
                    Button("去检查"){m.navigate(7)}
                }.foregroundStyle(caution)
            }
            if !reports.isEmpty {Grid(alignment:.leading,horizontalSpacing:14,verticalSpacing:11){
                GridRow {
                    Text("合盖时间").frame(maxWidth:.infinity,alignment:.leading)
                    Text("蓝牙").frame(maxWidth:.infinity,alignment:.leading)
                    Text("Wi-Fi").frame(maxWidth:.infinity,alignment:.leading)
                }.foregroundStyle(quiet)
                ForEach(reports.prefix(limit)){ r in
                    Divider()
                    GridRow {
                        Button(stamp(r.start,"M/d  HH:mm")){m.navigate(0,record:r.id)}.buttonStyle(.link)
                        outcome(.bluetooth,r,events)
                        outcome(.wifi,r,events)
                    }
                }
            }
            }
            if reports.isEmpty {
                Label(failuresOnly ? "没有已记录的异常结果":"暂无匹配的执行记录",systemImage:"clock").foregroundStyle(quiet)
                if Model.parallelPreview {Text("主版本运行中，预览版暂停合盖控制。").hint()}
                else if !failuresOnly {Text("下一次用电池合盖睡眠后再来看。").hint()}
            }
            if reports.count>limit {Button("再看 10 条"){limit+=10}}
            if !events.isEmpty {DisclosureGroup("查看逐条执行记录 · \(events.count)"){
                LazyVStack(alignment:.leading,spacing:8) {
                    ForEach(Array(events.reversed().enumerated()),id:\.offset){_,e in
                        HStack{
                            Text(stamp(Date(timeIntervalSince1970:e.time),"M/d  HH:mm:ss")).monospacedDigit()
                            Text(e.radio == .wifi ? "Wi-Fi":"蓝牙").frame(width:60)
                            Text(message(e.result))
                        }.hint()
                    }
                }
            }
            }
        }.panel()
    }
    private func outcome(_ radio:RuleEvent.Radio,_ r:Report,_ events:[RuleEvent])->some View {
        let value=status(radio,r,events)
        return Text(value.label).foregroundStyle(value.color).help("状态仅反映执行时的读数，无法证明整晚持续关闭。")
    }
    private func message(_ result:RuleEvent.Result)->String {
        switch result {
        case .disabled:return "规则未启用"
        case .skipped:return "无需操作或条件不符"
        case .unknown:return "状态读取失败"
        case .closed:return "已确认关闭"
        case .retryClosed:return "已补关"
        case .closeFailed:return "关闭未确认"
        case .stillOn:return "重试后仍开启"
        case .alreadyOn:return "开盖前已开启"
        case .restored:return "已恢复"
        case .restoreFailed:return "恢复未确认"
        }
    }
}

struct ReviewPage:View {
    @ObservedObject var m:Model
    @State private var expanded:String?
    @State private var query=""
    @State private var limit=8
    @State private var filter=0
    @State private var highOnly=false
    @State private var exportError=false
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Picker("分析",selection:$m.reviewTab){
                    Text("耗电日历").tag(0);Text("活动排行").tag(1);Text("规则报告").tag(2)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer()
                Button{export()}label:{Label("导出诊断",systemImage:"square.and.arrow.up")}
                    .help("仅导出版本和汇总次数，不含名称、时间、电量或备注")
            }
            if m.reviewTab==0 {
                let days=m.nightIndex.days
                let count=days.compactMap(\.report).count
                HStack {
                    Text("近 30 天").font(.headline)
                    Text("记录 \(count) 晚").foregroundStyle(quiet)
                    Spacer()
                    Label("重点关注 \(days.filter(\.notable).count) 晚",systemImage:"arrow.down.right").foregroundStyle(caution)
                    Explain("如何判断？","按醒来的日期选最长一晚。橙色数字表示掉电至少 5 个百分点或掉电偏快。箭头表示比平时快。每小时掉电比前七天的中位数多 0.2 个百分点以上且达到 1.5 倍，才标为偏快。至少需要三晚可比记录。")
                }
            }
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    if m.reviewTab==0 {calendar}
                    else if m.reviewTab==1 {ranking}
                    else {RuleJournal(m:m)}
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,20)
            }.defaultScrollAnchor(.top).id(m.reviewTab)
        }.padding(.horizontal,30).padding(.top,16)
        .alert("未能保存诊断文件",isPresented:$exportError){Button("好"){}}
    }

    private var calendar:some View {
        let days=m.nightIndex.days
        let offset=days.first.map{(Calendar.current.component(.weekday,from:$0.id)+5)%7} ?? 0
        return VStack(alignment:.leading,spacing:14){
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:7),spacing:6){
                ForEach(["一","二","三","四","五","六","日"],id:\.self){Text($0).hint()}
                ForEach(0..<offset,id:\.self){_ in Color.clear.frame(height:1)}
                ForEach(days){day in cell(day)}
            }
            Text("橙色为掉电 ≥ 5 个百分点或偏快，箭头表示比平时快。横线为缺少记录。").hint()
        }.panel()
    }
    private func cell(_ day:NightIndex.Day)->some View {
        let value=day.report.map{r in r.sawCharger ? "接电":r.loss<0 ? "回升":String(r.loss)} ?? "—"
        let tint=day.notable ? caution:day.report == nil ? quiet:accent
        let date=stamp(day.id,"M/d")
        return Button{
            if let r=day.report {m.navigate(0,record:r.id)}
        }label:{
            VStack(spacing:4) {
                Text(date).font(.caption)
                HStack(spacing:3){
                    if day.elevated {Image(systemName:"arrow.down.right").font(.caption)}
                    Text(value).fontWeight(.semibold)
                }
            }.monospacedDigit().frame(maxWidth:.infinity,minHeight:50)
                .foregroundStyle(tint).background(tint.opacity(day.report==nil ? 0.04:day.notable ? 0.15:0.08),in:RoundedRectangle(cornerRadius:8))
                .overlay{if Calendar.current.isDateInToday(day.id){RoundedRectangle(cornerRadius:8).stroke(accent)}}
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(day.report==nil).accessibilityLabel(date+" "+value+(day.elevated ? " 掉电偏快":""))
    }
    private var ranking:some View {
        let list=m.nightIndex.ranking.filter{p in
            let app=InstalledApps.names[p.id]
            return (filter==0 || (filter==1)==(app != nil)) && (!highOnly || p.high>0) &&
                (query.isEmpty || p.id.localizedCaseInsensitiveContains(query) || (app ?? processTitle(p.id)).localizedCaseInsensitiveContains(query))
        }
        return VStack(alignment:.leading,spacing:12){
            HStack {
                Picker("类型",selection:$filter){Text("全部").tag(0);Text("已识别应用").tag(1);Text("其他进程").tag(2)}.frame(width:126).labelsHidden()
                TextField("搜索应用或进程",text:$query).textFieldStyle(.roundedBorder)
                Toggle("仅重点夜晚",isOn:$highOnly)
            }
            HStack {
                Text("近 30 天 · 电源请求").font(.headline)
                Explain("如何排序？","按重点夜晚（掉电至少 5 个百分点或比平时快）出现的夜数、总夜数和新建请求数排序。仅统计每晚最长记录。同一时间出现不代表造成耗电。")
                Spacer()
                Text("重点夜数 / 出现夜数").hint()
            }
            if list.isEmpty {Text("没有符合条件的电源请求").hint()}
            ForEach(list.prefix(limit)){p in
                Divider()
                Button{expanded=expanded==p.id ? nil:p.id}label:{
                    HStack(spacing:10) {
                        Image(systemName:InstalledApps.names[p.id]==nil ? "gearshape":"app").foregroundStyle(accent)
                        Text(InstalledApps.names[p.id] ?? processTitle(p.id)).lineLimit(1).help(p.id)
                        Text("\(p.count) 次请求").hint()
                        Spacer()
                        Text("\(p.high) / \(p.nights.count)").foregroundStyle(p.high>0 ? caution:quiet).monospacedDigit()
                        Image(systemName:expanded==p.id ? "chevron.down":"chevron.right").foregroundStyle(quiet)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if expanded==p.id {
                    VStack(alignment:.leading,spacing:9){
                        ForEach(p.nights.keys.sorted(by:>),id:\.self){id in
                            if let r=m.reports.first(where:{$0.id==id}){
                                Button{
                                    m.navigate(4,record:id);m.activityFilter=p.id
                                }label:{
                                    HStack{
                                        Text(stamp(r.end,"M/d")+" 醒来")
                                        Text("\(p.nights[id] ?? 0) 次请求")
                                        Spacer()
                                        Text(r.sawCharger ? "接电":r.loss<0 ? "回升":"掉电 \(r.loss) 个百分点")
                                        Image(systemName:"arrow.right")
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.link)
                            }
                        }
                    }.padding(12).background(accent.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
                }
            }
            if list.count>limit {Button("再看 8 项"){limit+=8}}
            Text("同晚出现不能证明耗电原因。部分系统服务会代表应用发出请求。").hint()
        }.panel()
    }
    private func export(){
        let panel=NSSavePanel()
        panel.allowedContentTypes=[.json]
        panel.nameFieldStringValue="NightLedger-Diagnostics.json"
        panel.message="仅包含版本、夜晚、缺失记录和规则结果的汇总次数。保存后可自行查看，不会自动上传。"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {
            let data=try m.nightIndex.diagnostics(version:Updates.version,events:RuleHistory.shared.events,missed:m.missedSignals.count)
            try data.write(to:url,options:.atomic)
        } catch {exportError=true}
    }
}

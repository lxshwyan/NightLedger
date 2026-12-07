import SwiftUI
import LedgerCore

private extension HistoryKind{
    var title:String{switch self{case .all:return "全部";case .overnight:return "跨夜";case .loss:return "有掉电"}}
}

struct History:View{
    @ObservedObject var m:Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var comparing=false
    @State private var selection=ComparisonSelection()
    @State private var presented:SleepComparison?
    @State private var editing:Report?
    @State private var calendarOpen=false
    private func compareChosen(){
        let two=m.reports.filter{selection.ids.contains($0.id)}
        if two.count==2 {presented=SleepComparison(two[0],two[1])}
    }
    @State private var draft=Date()
    @FocusState private var focused:Date?
    private var current:[Report]{m.catalog.rows(m.historyKind,day:m.historyDay)}
    private func go(_ p:Int){m.historyPage=HistoryPage(count:current.count,requested:p).index}
    var body:some View{
        let all=current, page=HistoryPage(count:all.count,requested:m.historyPage)
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:10){
                Picker("记录类型",selection:Binding(get:{m.historyKind},set:{m.historyKind=$0;go(0)})){
                    ForEach(HistoryKind.allCases,id:\.self){Text($0.title).tag($0)}
                }.labelsHidden().pickerStyle(.segmented).frame(width:197)
                Spacer()
                Button {comparing.toggle();selection=ComparisonSelection()} label:{
                    Label(comparing ? "取消对比" : "对比记录",systemImage:comparing ? "xmark" : "rectangle.split.2x1")
                }.disabled(!comparing && m.reports.count<2).help("选择两条睡眠记录并排查看")
                if m.historyDay != nil {Button{m.historyDay=nil;go(0)}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).foregroundStyle(quiet).accessibilityLabel("清除日期筛选").help("清除日期筛选")}
                Button {draft=m.historyDay ?? m.catalog.newest ?? Date();calendarOpen=true} label:{
                    HStack(spacing:6){Image(systemName:"calendar");Text(m.historyDay.map{stamp($0,"yyyy/M/d")} ?? "全部日期");Image(systemName:"chevron.down").font(.system(size:8,weight:.bold))}
                }.disabled(m.catalog.newest==nil).help("按合盖日期筛选").popover(isPresented:$calendarOpen,arrowEdge:.bottom){
                    VStack(alignment:.leading,spacing:12){
                        Text("选择合盖日期").font(.headline)
                        let cal=Calendar.current
                        let first=cal.startOfDay(for:m.catalog.oldest ?? draft), last=max(first,cal.startOfDay(for:m.catalog.newest ?? draft))
                        DatePicker("合盖日期",selection:$draft,in:first...cal.date(byAdding:.day,value:1,to:last)!.addingTimeInterval(-1),displayedComponents:.date).datePickerStyle(.graphical).labelsHidden().environment(\.locale,Locale(identifier:"zh_CN"))
                        HStack{Button("全部日期"){m.historyDay=nil;go(0);calendarOpen=false};Spacer();Button("查看当天"){m.historyDay=cal.startOfDay(for:draft);go(0);calendarOpen=false}.buttonStyle(.borderedProminent)}
                    }.padding(15).frame(width:265)
                }
            }.padding(.vertical,16)
            HistoryColumns{
                Text("合盖日期")
            } time:{Text("睡眠时段")} span:{Text("时长")} wakes:{Text("唤醒")} battery:{Text("电量变化")} end:{Color.clear}
                .font(.system(size:12,weight:.medium)).foregroundStyle(quiet).frame(height:31).background(ink.opacity(0.045),in:RoundedRectangle(cornerRadius:7))
            if page.count == 0 {
                VStack(spacing:9){Image(systemName:m.loading ? "moon.zzz" : "calendar").font(.title2).foregroundStyle(accent)
                    Text(m.loading && m.reports.isEmpty ? "正在读取历史记录" : m.reports.isEmpty ? "暂时没有合盖记录" : "没有符合条件的记录").font(.headline)
                    if !m.reports.isEmpty {Button("显示全部记录"){m.resetHistoryFilter()}}
                    else {Text("电池供电时合盖，完整唤醒后即可查看。").font(.callout).foregroundStyle(quiet)}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }else{
                GeometryReader{g in
                    let height=min(70,max(41,floor(g.size.height/CGFloat(HistoryPage.size))))
                    VStack(spacing:0){
                        ForEach(page.range,id:\.self){i in
                            let r=all[i]
                            HistoryRow(r:r,firstDay:i==page.range.lowerBound || !Calendar.current.isDate(r.start,inSameDayAs:all[i-1].start),marked:comparing ? selection.ids.contains(r.id) : m.selected==r.id,focused:focused==r.id,height:height,comparing:comparing){if comparing {selection.toggle(r.id)}else{m.openHistoryReport(r)}}
                                .disabled(comparing && selection.ids.count==2 && !selection.ids.contains(r.id))
                                .contextMenu{Button("打开睡眠报告"){m.openHistoryReport(r)};Button("编辑当晚备注…"){editing=r}}
                                .focused($focused,equals:r.id)
                                .onMoveCommand{direction in
                                    guard direction == .up || direction == .down else{return}
                                    let next=max(0,min(all.count-1,i+(direction == .up ? -1:1)))
                                    go(next/HistoryPage.size);let id=all[next].id
                                    DispatchQueue.main.async{focused=id}
                                }
                                .id(r.id)
                        }
                    }.animation(reduceMotion ? nil:.easeOut(duration:0.12),value:page.index)
                }
            }
            Divider()
            HStack(spacing:10){
                if comparing {
                    Text("已选 \(selection.ids.count) / 2 条").font(.caption.weight(.medium)).foregroundStyle(ink).monospacedDigit()
                    if selection.ids.isEmpty, m.historyDay==nil, m.historyKind != .loss, let recent=SleepComparison.recentNights(m.catalog.rows(.overnight,day:nil)){
                        Button("对比最近两晚"){selection.toggle(recent.earlier.id);selection.toggle(recent.later.id);presented=recent}.help("选取不同醒来日期的最近两段跨夜记录，至少两小时且中途未接电")
                    }else{
                        Button("查看对比"){compareChosen()}.disabled(selection.ids.count != 2)
                    }
                    if !selection.ids.isEmpty{Button("重选"){selection=ComparisonSelection()}.buttonStyle(.link)}
                }else{Button{m.exportHistory()}label:{Image(systemName:"square.and.arrow.up")}.disabled(m.reports.isEmpty).accessibilityLabel("导出全部历史").help("导出全部历史、备注和已确认动作为 JSON");Text(page.count==0 ? "0 条记录" : "第 \(page.range.lowerBound+1)–\(page.range.upperBound) 条，共 \(page.count) 条").font(.caption).foregroundStyle(quiet).monospacedDigit()}
                Spacer()
                Button{go(page.index-1)}label:{Image(systemName:"chevron.left").frame(width:17,height:16)}.disabled(page.index==0).keyboardShortcut(.leftArrow,modifiers:.option).accessibilityLabel("上一页").help("上一页（⌥←）")
                Text(page.pages==0 ? "0 / 0" : "\(page.index+1) / \(page.pages)").font(.system(size:12,weight:.medium)).monospacedDigit().accessibilityLabel("第 \(page.pages==0 ? 0 : page.index+1) 页，共 \(page.pages) 页")
                Button{go(page.index+1)}label:{Image(systemName:"chevron.right").frame(width:17,height:16)}.disabled(page.index+1>=page.pages).keyboardShortcut(.rightArrow,modifiers:.option).accessibilityLabel("下一页").help("下一页（⌥→）")
            }.padding(.vertical,13)
        }.padding(.horizontal,26)
        .sheet(item:$presented){pair in ComparisonView(pair:pair,contexts:m.contexts)}
        .sheet(item:$editing){r in NoteEditor(m:m,r:r,initial:m.contexts[r.id]?.note ?? NightNote())}
        .onChange(of:m.updated){_,_ in if comparing && !selection.ids.isEmpty{selection.retain(Set(m.reports.map(\.id)))}}
        .onAppear{
            if let id=m.selected,page.range.contains(where:{all[$0].id==id}){focused=id}
        }
    }
}

// The same column geometry drives headers and rows at every supported window size.
private struct HistoryColumns<D:View,T:View,S:View,W:View,B:View,E:View>:View{
    @ViewBuilder var date:()->D
    @ViewBuilder var time:()->T
    @ViewBuilder var span:()->S
    @ViewBuilder var wakes:()->W
    @ViewBuilder var battery:()->B
    @ViewBuilder var end:()->E
    var body:some View{HStack(spacing:8){
        date().frame(width:66,alignment:.leading)
        time().frame(minWidth:112,maxWidth:.infinity,alignment:.leading)
        span().frame(width:74,alignment:.leading)
        wakes().frame(width:46,alignment:.trailing)
        battery().frame(minWidth:112,maxWidth:.infinity,alignment:.trailing)
        end().frame(width:10)
    }.padding(.horizontal,10)}
}
private struct HistoryRow:View{
    let r:Report,firstDay:Bool,marked:Bool,focused:Bool,height:CGFloat,comparing:Bool,open:()->Void
    @State private var hovering=false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View{
        let cal=Calendar.current,days=cal.dateComponents([.day],from:cal.startOfDay(for:r.start),to:cal.startOfDay(for:r.end)).day ?? 0
        let from=r.samples.first?.level ?? 0,to=r.samples.last?.level ?? 0
        let delta=r.sawCharger ? "中途接电" : r.loss==0 ? "持平" : (r.loss>0 ? "下降 " : "回升 ") + String(abs(r.loss))+" 个百分点"
        Button(action:open){
            HistoryColumns{
                if firstDay{VStack(alignment:.leading,spacing:3){Text(stamp(r.start,cal.component(.year,from:r.start)==cal.component(.year,from:Date()) ? "M月d日" : "yy/M/d")).font(.system(size:14,weight:.semibold));Text(stamp(r.start,"EEEE")).font(.caption).foregroundStyle(quiet)}}else{Text(stamp(r.start,"M月d日")).font(.system(size:13)).foregroundStyle(quiet)}
            } time:{
                VStack(alignment:.leading,spacing:3){HStack(spacing:5){Text(stamp(r.start,"HH:mm"));Image(systemName:"arrow.right").font(.system(size:9,weight:.regular)).foregroundStyle(quiet);Text(stamp(r.end,"HH:mm"))}.font(.system(size:14,weight:.medium)).monospacedDigit()
                    if days>0 {Text(days==1 ? "次日醒来" : stamp(r.end,"M月d日")+"醒来").font(.caption).foregroundStyle(accent)}
                }
            } span:{Text(span(r)).font(.callout).monospacedDigit()}
            wakes:{Text("\(r.wakes.count) 次").font(.callout).monospacedDigit()}
            battery:{VStack(alignment:.trailing,spacing:3){
                if !r.sawCharger && from==to {Text("\(from)%").font(.system(size:14,weight:.medium))}
                else {Text("\(from)% → \(to)%").font(.system(size:14,weight:.semibold))}
                Text(delta).font(.caption).foregroundStyle(r.loss>0 && !r.sawCharger ? accent:quiet)
            }.monospacedDigit()}
            end:{Image(systemName:comparing ? (marked ? "checkmark.circle.fill" : "circle") : "chevron.right").font(.system(size:10,weight:.semibold)).foregroundStyle(hovering || focused ? accent:quiet.opacity(0.68))}
            .frame(height:height-1).contentShape(Rectangle())
        }.buttonStyle(HistoryButtonStyle(highlighted:hovering || focused,marked:marked,reduced:reduced))
        .onHover{hovering=$0}
        .accessibilityLabel(stamp(r.start,"yyyy年M月d日 HH:mm")+" 合盖，"+stamp(r.end,"M月d日 HH:mm")+" 唤醒，"+span(r)+"，\(r.wakes.count) 次唤醒，"+delta)
        .accessibilityAddTraits(comparing && marked ? .isSelected : [])
        .accessibilityHint(comparing ? (marked ? "取消选择这条记录" : "选择这条记录") : "打开这次睡眠报告").help(comparing ? (marked ? "取消选择" : "选择对比记录") : "打开睡眠报告")
        Rectangle().fill(ink.opacity(0.09)).frame(height:1).padding(.horizontal,8).accessibilityHidden(true)
    }
}
private struct HistoryButtonStyle:ButtonStyle{
    let highlighted:Bool,marked:Bool,reduced:Bool
    func makeBody(configuration:Configuration)->some View{
        configuration.label.background(accent.opacity(configuration.isPressed ? 0.19 : highlighted ? 0.11 : marked ? 0.06 : 0),in:RoundedRectangle(cornerRadius:6))
            .animation(reduced ? nil:.easeOut(duration:0.1),value:highlighted)
    }
}

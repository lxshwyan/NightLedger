import SwiftUI
import LedgerCore

private enum UsageOrder:String {
    case name="名称", cpu="CPU", memory="内存"
    func earlier(_ a:ProcessGroup,_ b:ProcessGroup,ascending:Bool)->Bool {
        switch self {
        case .name:
            let comparison=a.root.name.localizedStandardCompare(b.root.name)
            if comparison != .orderedSame {return ascending ? comparison == .orderedAscending : comparison == .orderedDescending}
        case .cpu:
            if a.cpu == nil && b.cpu != nil {return false}
            if a.cpu != nil && b.cpu == nil {return true}
            if let x=a.cpu,let y=b.cpu,x != y {return ascending ? x<y:x>y}
        case .memory:
            if a.bytes != b.bytes {return ascending ? a.bytes<b.bytes:a.bytes>b.bytes}
        }
        return a.id.pid<b.id.pid
    }
}

private struct EndRequest:Identifiable {
    let item:ProcessUsage
    let force:Bool
    var id:ProcessIdentity {item.id}
}

private enum TaskStatus:String {
    case running="运行中", waiting="等待中", stopped="已暂停", exiting="退出中", launching="启动中"
    case responsive="有响应", retrying="复查中", suspected="可能无响应", unknown="无法判断"

    init(_ item:ProcessUsage, response:AppResponse?) {
        if item.sample.state == .stopped {self = .stopped;return}
        if item.sample.state == .exiting {self = .exiting;return}
        if item.app?.launching == true {self = .launching;return}
        switch response {
        case .responsive: self = .responsive
        case .retrying: self = .retrying
        case .suspectedHang: self = .suspected
        case .unknown: self = .unknown
        case nil: self = item.app == nil && item.sample.state == .waiting ? .waiting : .running
        }
    }
    var hint:String {
        switch self {
        case .suspected: return "连续两次未及时响应，可能正在忙或等待操作。请先切换到应用检查。"
        case .retrying: return "一次检测超时，稍后会自动复查。"
        case .responsive: return "上一次检测时应用可以响应请求。"
        case .unknown: return "应用不支持检测，或系统无法完成请求。"
        case .waiting: return "进程正在等待事件，这是常见状态。"
        case .stopped: return "系统报告进程暂停或正被调试。"
        default: return "这是进程状态，未确认界面是否有响应。"
        }
    }
}

struct ProcessView:View {
    @ObservedObject var model:Model
    @StateObject private var monitor=ProcessMonitor()
    @State private var query:String
    @State private var flat:Bool
    @State private var paused=false
    @AppStorage("tasks.checkResponses") private var checkResponses=false
    @State private var showAccess=false
    @State private var order:UsageOrder = .memory
    @State private var ascending=false
    @State private var toggled=Set<ProcessIdentity>()
    @State private var request:EndRequest?
    @FocusState private var typing:Bool

    init(model:Model) {
        self.model=model
        _query=State(initialValue:model.taskSearch)
        _flat=State(initialValue:!model.taskSearch.isEmpty)
    }

    private var key:String {query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()}
    private var running:Bool {model.taskWindowVisible && !paused && request == nil}
    private func status(_ item:ProcessUsage)->TaskStatus {
        TaskStatus(item,response:checkResponses && !monitor.needsAccess ? monitor.responses[item.id] : nil)
    }
    var body:some View {
        let source = flat ? monitor.snapshot?.processes : monitor.snapshot?.applications
        let term=key
        let alerts=checkResponses && !monitor.needsAccess ? Set(monitor.responses.compactMap{$0.value == .suspectedHang ? $0.key:nil}) : []
        let rows=(source ?? []).filter{$0.matches(term)}.sorted{ a,b in
            if !alerts.isEmpty {
                let left=alerts.contains(a.id), right=alerts.contains(b.id)
                if left != right {return left}
            }
            return order.earlier(a,b,ascending:ascending)
        }
        let peak=rows.map(\.bytes).max() ?? 0
        VStack(alignment:.leading,spacing:0) {
            toolbar(count:rows.count)
            if monitor.unavailable {
                ContentUnavailableView("无法读取进程",systemImage:"exclamationmark.circle",description:Text("请稍后重试，或打开系统活动监视器。"))
            } else if source == nil {
                ProgressView("正在读取应用…").frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if rows.isEmpty {
                VStack(spacing:10){
                    Text(term.isEmpty ? "没有可显示的应用":"没有找到匹配项").font(.headline)
                    if !flat {Button("在我的进程中查找"){flat=true}}
                    if !query.isEmpty {Button("清空搜索"){query=""}}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing:0,pinnedViews:[.sectionHeaders]) {
                        Section {
                            ForEach(rows){group in
                                let helperMatch = !group.root.matches(term)
                                let isOpen = helperMatch != toggled.contains(group.id)
                                UsageRow(monitor:monitor,item:group.root,status:status(group.root),bytes:group.bytes,cpu:group.cpu,peak:peak,
                                         childCount:group.helpers.count,open:isOpen,level:0,request:$request){
                                    toggled.formSymmetricDifference([group.id])
                                }
                                if !group.helpers.isEmpty && isOpen {
                                    let children = helperMatch ? group.helpers.filter{$0.matches(term)} : [group.root]+group.helpers
                                    ForEach(children){child in
                                        UsageRow(monitor:monitor,item:child,status:status(child),bytes:child.sample.bytes,cpu:child.cpu,peak:peak,
                                                 childCount:0,open:false,level:child.id==group.id ? 1:2,request:$request){}
                                    }
                                }
                                Divider().padding(.leading,50)
                            }
                        } header: { columnHeader }
                    }
                }.id("\(flat)-\(order.rawValue)-\(ascending)-\(term)")
            }
            Divider()
            footer
        }
        .background(surface,in:RoundedRectangle(cornerRadius:13))
        .clipShape(RoundedRectangle(cornerRadius:13))
        .overlay(RoundedRectangle(cornerRadius:13).stroke(ink.opacity(0.09)))
        .padding(.horizontal,24).padding(.vertical,16)
        .task(id:running){if running {await monitor.run()}}
        .task(id:running && checkResponses){if running && checkResponses {await monitor.checkResponses()}}
        .onChange(of:monitor.needsAccess){_,needed in if needed && checkResponses {showAccess=true}}
        .onChange(of:checkResponses){_,enabled in showAccess=enabled && monitor.needsAccess}
        .onChange(of:flat){_,_ in toggled.removeAll()}
        .onChange(of:key){_,_ in toggled.removeAll()}
        .onAppear{typing=true}
        .alert(item:$request){target in
            let title=target.force ? "强制结束":"结束进程"
            let warning=target.force ? "未保存的工作可能丢失。":"这会中断该进程的工作，所属应用可能会重新启动它。"
            return Alert(title:Text(title+"「"+target.item.name+"」？"),message:Text("PID \(target.id.pid) · "+warning),
                         primaryButton:.destructive(Text(title)){monitor.end(target.item,force:target.force)},
                         secondaryButton:.cancel(Text("取消")))
        }
    }

    private var columnHeader:some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                sortButton(.name)
                Spacer(minLength:0)
                Text("状态").fontWeight(.medium).foregroundStyle(quiet).frame(width:86)
                sortButton(.cpu).frame(width:80,alignment:.trailing)
                sortButton(.memory).frame(width:111,alignment:.trailing)
                Color.clear.frame(width:24,height:1)
            }.padding(.horizontal,12).frame(height:34).background(ink.opacity(0.04))
            Divider()
        }.background(surface)
    }

    private func toolbar(count:Int)->some View {
        HStack(spacing:10) {
            Picker("显示范围",selection:$flat) {
                Text("应用").tag(false)
                Text("我的进程").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width:145)
            HStack(spacing:7) {
                Image(systemName:"magnifyingglass").foregroundStyle(quiet)
                TextField("名称、拼音或 PID",text:$query).textFieldStyle(.plain).focused($typing)
                if !query.isEmpty {Button{query=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).accessibilityLabel("清除搜索")}
            }.padding(.horizontal,9).frame(height:29).background(ink.opacity(0.055),in:RoundedRectangle(cornerRadius:8))
            Text("\(count) 项").monospacedDigit().foregroundStyle(quiet).fixedSize()
            Button{paused.toggle()}label:{
                Label(paused ? "继续":"暂停",systemImage:paused ? "play.fill":"pause.fill")
            }.disabled(monitor.updated == nil).help("暂停或继续自动刷新")
        }.padding(13)
    }

    private func sortButton(_ field:UsageOrder)->some View {
        Button {
            if order==field {ascending.toggle()} else {order=field;ascending=field == .name}
        }label:{
            HStack(spacing:5){
                Text(field.rawValue).fontWeight(.medium)
                if order==field {Image(systemName:ascending ? "chevron.up":"chevron.down").font(.caption.bold())}
            }.foregroundStyle(order==field ? accent:quiet).frame(minHeight:28).contentShape(Rectangle())
        }.buttonStyle(.plain).help("按"+field.rawValue+"排序")
         .accessibilityValue(order==field ? (ascending ? "升序":"降序"):"未排序")
    }

    private var footer:some View {
        HStack(spacing:7) {
            Toggle("检测响应",isOn:$checkResponses).toggleStyle(.checkbox).disabled(paused)
                .help("仅在本页可见时检测普通应用的响应。连续两次超时会置顶提醒。")
                .popover(isPresented:$showAccess){
                    VStack(alignment:.leading,spacing:10) {
                        Text("检测应用是否卡住").font(.headline)
                        Text("需要在系统设置中允许眠迹使用「辅助功能」。检测只询问应用能否响应，不读取窗口内容。无需授权也能查看 CPU、内存和进程状态。")
                            .fixedSize(horizontal:false,vertical:true)
                        HStack {
                            Button("暂不开启"){checkResponses=false;showAccess=false}
                            Spacer()
                            Button("申请权限"){showAccess=false;monitor.requestAccess()}.buttonStyle(.borderedProminent)
                        }
                    }.padding(16).frame(width:300).font(.body).foregroundStyle(ink)
                }
            if checkResponses && monitor.needsAccess {
                Button("需授权"){showAccess=true}.buttonStyle(.link)
            }
            Divider().frame(height:12)
            if let message=monitor.message {
                Text(message).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("知道了"){monitor.message=nil}.buttonStyle(.link)
            } else {
                Image(systemName:paused ? "pause.circle":"arrow.triangle.2.circlepath").foregroundStyle(paused ? caution:positive)
                Text(paused ? "已暂停":"每 3 秒刷新")
                if let time=monitor.updated {Text(stamp(time,"HH:mm:ss")).monospacedDigit()}
                Spacer()
                Text("右键管理 · 单核 100%")
                Explain("资源占用怎么算？","只显示当前用户可读取的进程。应用按安装目录合并可识别的辅助进程。内存为物理内存占用估值，横条以列表最大值为基准。CPU 按两次采样间的用量计算，多核可以超过 100%。横线表示正在采样。")
            }
        }.font(.caption).foregroundStyle(quiet).padding(.horizontal,14).frame(height:36)
    }
}

private struct UsageRow:View {
    let monitor:ProcessMonitor
    let item:ProcessUsage
    let status:TaskStatus
    let bytes:UInt64
    let cpu:Double?
    let peak:UInt64
    let childCount:Int
    let open:Bool
    let level:Int
    @Binding var request:EndRequest?
    let expand:()->Void
    @State private var hovered=false

    private var access:ProcessAccess {ProcessAccess.evaluate(item,current:getpid())}
    private var size:String {
        let mb=Double(bytes)/1_048_576
        if mb>=1024 {return String(format:"%.2f GB",mb/1024)}
        if mb<1 && bytes>0 {return "< 1 MB"}
        return String(format:"%.0f MB",mb)
    }
    var body:some View {
        HStack(spacing:12) {
            HStack(spacing:8) {
                if level==0 {
                    if let icon=monitor.icon(item) {
                        Image(nsImage:icon).resizable().frame(width:30,height:30)
                    } else {
                        Image(systemName:"gearshape").foregroundStyle(quiet).frame(width:30,height:30)
                    }
                } else {
                    Image(systemName:"arrow.turn.down.right").foregroundStyle(quiet).padding(.leading,20).frame(width:42)
                }
                VStack(alignment:.leading,spacing:2) {
                    Text(item.name).lineLimit(1).truncationMode(.middle).fontWeight(level==0 ? .medium:.regular)
                    HStack(spacing:5) {
                        Text("PID \(String(item.id.pid))")
                        if childCount>0 {Text("·  \(childCount+1) 个进程");Image(systemName:open ? "chevron.up":"chevron.down").font(.system(size:9))}
                        if level==1 {Text("· 主进程")}
                        if access == .protected {Image(systemName:"lock").accessibilityLabel("仅查看")}
                    }.font(.caption).foregroundStyle(quiet)
                }
                Spacer(minLength:0)
            }.contentShape(Rectangle())
             .onTapGesture{if childCount>0 {expand()}}
             .help(childCount>0 ? "展开或收起进程明细":item.sample.path)
            Text(status.rawValue).font(.caption.weight(.medium)).lineLimit(1)
                .foregroundStyle(status == .suspected || status == .stopped ? caution:status == .responsive ? positive:quiet)
                .padding(.horizontal,8).padding(.vertical,3)
                .background(status == .suspected ? caution.opacity(0.13):Color.clear,in:Capsule())
                .frame(width:86).help(status.hint)
            Text(cpu.map{String(format:"%.1f%%",$0)} ?? "—")
                .foregroundStyle((cpu ?? 0) >= 80 ? caution:ink)
                .frame(width:80,alignment:.trailing)
            VStack(alignment:.trailing,spacing:4){
                Text(size)
                GeometryReader { geo in
                    Capsule().fill(accent.opacity(0.10)).overlay(alignment:.leading){
                        Capsule().fill(accent.opacity(0.77)).frame(width:geo.size.width*CGFloat(bytes)/CGFloat(max(1,peak)))
                    }
                }.frame(height:3)
            }.frame(width:111,alignment:.trailing)
            Menu{actions}label:{Image(systemName:"ellipsis").frame(width:22,height:26)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width:24)
                .accessibilityLabel("管理"+item.name+" PID "+String(item.id.pid))
        }.monospacedDigit().padding(.horizontal,12).frame(height:level==0 ? 51:43)
        .background(hovered ? accent.opacity(0.09):level>0 || open ? ink.opacity(0.035):Color.clear)
        .contentShape(Rectangle()).onHover{hovered=$0}
        .contextMenu{actions}
    }
    @ViewBuilder private var actions:some View {
        if childCount>0 {Button(open ? "收起子进程":"展开子进程",action:expand)}
        if access == .application {Button("切换到应用"){monitor.activate(item)}}
        Button("在访达中显示"){monitor.reveal(item)}.disabled(item.sample.path.isEmpty)
        Button("复制 PID"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(String(item.id.pid),forType:.string)}
        Divider()
        switch access {
        case .protected: Button("受保护的进程 · 仅查看"){}.disabled(true)
        case .application: Button("退出应用"){monitor.end(item,force:false)}
        case .process: Button("结束进程…"){request=EndRequest(item:item,force:false)}
        }
        if access != .protected {
            Button("强制结束…",role:.destructive){request=EndRequest(item:item,force:true)}
        }
    }
}

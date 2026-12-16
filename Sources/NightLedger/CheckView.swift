import SwiftUI
import LedgerCore

private func devices(_ values: [String]?) -> String {
    guard let values else { return "未获取到数据" }
    return values.isEmpty ? "未检测到连接" : values.joined(separator:"、")
}

struct SnapshotLine: View {
    @ObservedObject var log: EnvironmentLog
    let id: Date
    var body: some View {
        if let record = log.matching(id) {
            DisclosureGroup("合盖快照 · \(record.apps.count) 个应用") {
                VStack(alignment:.leading,spacing:5) {
                    Text("应用   " + (record.apps.isEmpty ? "未检测到" : record.apps.joined(separator:"、")))
                    Text("USB   " + devices(record.usb))
                    Text("蓝牙   " + devices(record.bluetooth) + (record.checked.map { "（"+stamp($0,"HH:mm")+" 读取）" } ?? ""))
                }.hint().frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,6)
            }.padding(.bottom,9)
        }
    }
}

struct CheckView: View {
    @ObservedObject var log: EnvironmentLog
    @ObservedObject var q: QuickActions
    let locate:(String)->Void
    @State private var apps = [NSRunningApplication]()
    @State private var usb: [String]?
    @State private var showAll = false
    @State private var clearing = false

    private func refresh() {
        apps = EnvironmentRecord.applications()
        usb = EnvironmentRecord.connectedUSB()
        q.refreshList()
        log.refresh()
    }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15) {
                HStack {
                    Label("谁在请求保持唤醒？",systemImage:"moon.zzz").font(.title3.weight(.semibold))
                    Explain("如何判断？","这里是当前请求。保持屏幕亮起或阻止闲置休眠，不代表一定会阻止合盖睡眠。优先检查远程连接和音视频任务。")
                    Spacer()
                    if let date=q.fetched {Text(stamp(date,"HH:mm:ss")).font(.caption).foregroundStyle(quiet)}
                    if log.refreshing || q.reading { ProgressView().controlSize(.small) }
                    Button(action:refresh) { Label("重新检查",systemImage:"arrow.clockwise") }
                        .disabled(log.refreshing || q.reading)
                }
                VStack(alignment:.leading,spacing:10) {
                    if let error = q.listError { Text(error).foregroundStyle(caution) }
                    else if !q.reading && q.items.isEmpty { Text("当前没有阻止闲置睡眠的请求。").hint() }
                    else {
                        ForEach(q.items) { item in
                            HStack {
                                Image(systemName:item.type=="PreventUserIdleDisplaySleep" ? "display":"moon.zzz").foregroundStyle(accent)
                                Button{locate(item.process)}label:{
                                    HStack(spacing:4){
                                        Text(processTitle(item.process)).fontWeight(.medium).lineLimit(1)
                                        Image(systemName:"arrow.up.right").font(.caption)
                                    }
                                }.buttonStyle(.link).help("在任务管理里查找同名进程")
                                Spacer()
                                Text(item.type == "PreventSystemSleep" ? "阻止系统睡眠" : item.type == "PreventUserIdleDisplaySleep" ? "保持屏幕唤醒" : "阻止闲置睡眠").foregroundStyle(quiet)
                                Text(item.elapsed).monospacedDigit().frame(width:76,alignment:.trailing)
                            }.font(.callout)
                        }
                    }

                }.panel()
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Label("正在运行的应用 · \(apps.count)",systemImage:"square.grid.2x2").font(.headline)
                        Spacer()
                        if apps.count > 6 { Button(showAll ? "收起" : "显示全部") { showAll.toggle() }.buttonStyle(.link) }
                    }
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:150),spacing:12)],alignment:.leading,spacing:10) {
                        ForEach(apps.prefix(showAll ? apps.count : 6),id:\.processIdentifier) { app in
                            Button { _ = app.activate() } label: {
                                HStack {
                                    if let icon = app.icon { Image(nsImage:icon).resizable().frame(width:23,height:23) }
                                    Text(app.localizedName ?? "应用").lineLimit(1)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).help("切换到 " + (app.localizedName ?? "应用"))
                        }
                    }
                    Divider()
                    Label("已连接的设备",systemImage:"cable.connector").font(.headline)
                    Text("USB   " + devices(usb)).hint()
                    Text("蓝牙   " + (log.refreshing ? "检查中…" : devices(log.bluetooth))).hint()
                }.panel()
                HStack {
                    VStack(alignment:.leading,spacing:5) {
                        HStack{
                            Text("合盖时记录应用和外设").font(.headline)
                            Explain("合盖快照","仅记录电池供电的合盖睡眠。蓝牙状态可能取自 15 分钟内的检查结果。仅本机保留最近 30 次，不随报告导出。")
                        }
                        Text("名称仅保存在本机").hint()
                    }
                    Spacer()
                    if !log.records.isEmpty { Button("清空快照",role:.destructive) { clearing = true } }
                    Toggle("保存合盖快照",isOn:Binding(get:{log.enabled},set:log.configure)).toggleStyle(.switch).labelsHidden()
                }.panel()
            }.padding(.horizontal,32).padding(.vertical,18)
        }.onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .alert("清空所有合盖快照？",isPresented:$clearing) {
            Button("取消",role:.cancel) {}
            Button("清空",role:.destructive) { log.remove() }
        } message: { Text("睡眠报告和手动备注会保留。") }
    }
}

struct WifiRuleView: View {
    @ObservedObject var rule: WifiRule
    @State private var confirming = false
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                HStack(spacing:14) {
                    Image(systemName:"wifi").font(.title).foregroundStyle(peach)
                    VStack(alignment:.leading,spacing:5) {
                        Text("合盖睡眠时关闭 Wi-Fi").font(.title3.bold())
                        Text(rule.pending != nil ? "等待恢复原来的 Wi-Fi 接口" : rule.enabled ? "已开启 · 仅电池供电时运行" : "未开启").foregroundStyle(frost)
                    }
                    Spacer()
                    Toggle("合盖睡眠时关闭 Wi-Fi",isOn:Binding(get:{rule.enabled},set:{if $0 {confirming = true} else {rule.configure(false)}})).toggleStyle(.switch).labelsHidden()
                }.padding(20).foregroundStyle(.white).background(sky,in:RoundedRectangle(cornerRadius:13))
                RadioSteps(wifi:true)
                Label("将中断远程连接、同步和下载",systemImage:"exclamationmark.triangle").foregroundStyle(caution)
                if rule.pending != nil { Button("重试恢复 Wi-Fi") { rule.restore() } }
                DisclosureGroup("最近执行记录"){
                if rule.log.isEmpty { Text("暂无记录").hint() }
                ForEach(Array(rule.log.enumerated()),id:\.offset) { entry in Text(entry.element).monospacedDigit().hint().textSelection(.enabled) }
                }
            }.padding(.horizontal,32).padding(.vertical,18)
        }.alert("合盖睡眠时断开 Wi-Fi？",isPresented:$confirming) {
            Button("取消",role:.cancel) {}
            Button("开启规则") { rule.configure(true) }
        } message: { Text("远程控制和后台网络任务可能中断。开盖后，眠迹会尝试重新打开 Wi-Fi。") }
    }
}

struct BuildRuleView: View {
    @ObservedObject var rule: BuildRule
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                HStack(spacing:14) {
                    Image(systemName:"hammer").font(.title).foregroundStyle(peach)
                    VStack(alignment:.leading,spacing:5) {
                        Text("编译期间保持唤醒").font(.title3.bold())
                        Text(rule.status).foregroundStyle(frost)
                    }
                    Spacer()
                    Toggle("编译期间保持唤醒",isOn:Binding(get:{rule.enabled},set:rule.configure)).toggleStyle(.switch).labelsHidden()
                }.padding(20).foregroundStyle(.white).background(sky,in:RoundedRectangle(cornerRadius:13))
                HStack(spacing:0) {
                    Stage(symbol:"powerplug",label:"接电并开盖")
                    Stage(symbol:"hammer",label:"编译时不休眠")
                    Stage(symbol:"moon.zzz",label:"完成后恢复",last:true)
                }.panel()
                DisclosureGroup("支持的编译工具") {
                    Text("每 15 秒检查一次进程，短任务可能漏检。拔掉电源或进入睡眠时停止。").hint()
                    Text("xcodebuild、swift-build、swift-frontend、clang、clang++、javac、kotlinc、gradle、gradlew、mvn、cargo 和 rustc。").hint()
                    Text("进程名为 java 的后台构建和短任务可能无法识别。需要持续运行时，可在「应用防休眠」中添加开发工具。").hint()
                }.panel()
            }.padding(.horizontal,32).padding(.vertical,18)
        }
    }
}

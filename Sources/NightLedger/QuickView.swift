import SwiftUI
import LedgerCore

struct QuickView:View{
    @ObservedObject var q:QuickActions
    var body:some View{ScrollView{
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:18){
                Image(systemName:q.until == nil ? "cup.and.saucer" : "cup.and.saucer.fill").font(.system(size:28)).foregroundStyle(peach)
                VStack(alignment:.leading,spacing:4){Text("限时保持唤醒").font(.system(size:19,weight:.semibold));Text(q.until.map{"已开启 · "+stamp($0,"HH:mm")+" 自动结束"} ?? "适合下载、编译等需要开盖运行的任务。").font(.callout).foregroundStyle(frost)}
                Spacer()
                if q.until == nil {
                    Picker("保持时长",selection:Binding(get:{q.duration},set:q.choose)){ForEach(AwakeDuration.choices,id:\.self){Text("\($0) 分钟").tag($0)}}.frame(width:86).labelsHidden()
                    Button {q.start()} label:{Text("开始").foregroundStyle(ink).fontWeight(.semibold)}.buttonStyle(.borderedProminent).tint(peach).accessibilityLabel("开始限时保持唤醒")
                }else{Button {q.stop();q.refreshList()} label:{Text("提前结束").foregroundStyle(ink)}.buttonStyle(.borderedProminent).tint(peach)}
            }.padding(.horizontal,19).padding(.vertical,19).foregroundStyle(.white).background(ink,in:RoundedRectangle(cornerRadius:13)).environment(\.colorScheme,.dark)
            row("拔掉电源时结束","限时唤醒期间，从外接电源切换到电池就提前结束。"){
                Toggle("拔掉电源时结束",isOn:Binding(get:{q.stopOnBattery},set:q.unplugSetting)).labelsHidden().toggleStyle(.switch)}
            Divider()
            row("关闭显示器","立即让屏幕休眠。键盘或触控板可以重新点亮。"){Button("关闭显示器"){q.sleepDisplay()}}
            Divider()
            row("登录时启动眠迹",q.launchStatus == .requiresApproval ? "等待系统批准，请前往登录项设置。" : "登录 Mac 后自动运行，让提醒和合盖规则生效。"){
                if q.launchStatus == .requiresApproval {Button("系统登录项"){q.settings()}}
                Toggle("登录时启动眠迹",isOn:.init(get:{q.launchStatus == .enabled || q.launchStatus == .requiresApproval},set:q.login)).labelsHidden().toggleStyle(.switch)}
            if let issue=q.issue {Text(issue).font(.caption).foregroundStyle(quiet).padding(.bottom,6);if q.issue?.hasPrefix("登录项") == true {Button("打开系统登录项"){q.settings()}.font(.caption)}}
            Divider()
            HStack{Text("当前睡眠请求").font(.system(size:18,weight:.semibold));Spacer()
                if q.reading{ProgressView().controlSize(.small)}else if let t=q.fetched{Text(stamp(t,"HH:mm:ss")).font(.caption.monospacedDigit()).foregroundStyle(quiet)}
                Button("刷新"){q.refreshList()}.disabled(q.reading)
            }.padding(.top,16)
            Text("开盖时的即时快照。闲置睡眠请求不等于阻止合盖睡眠。").font(.caption).foregroundStyle(quiet).padding(.vertical,6)
            if let msg=q.listError{Text(msg).font(.callout)}else if q.items.isEmpty && !q.reading{Text("未发现阻止系统或显示器闲置睡眠的进程请求。").font(.callout)}
            ForEach(q.items){i in HStack{Text(i.process).font(.system(size:14,weight:.medium));Spacer();Text(i.type=="PreventSystemSleep" ? "阻止系统睡眠" : i.type=="PreventUserIdleDisplaySleep" ? "保持屏幕唤醒" : "阻止闲置睡眠").font(.caption).foregroundStyle(quiet);Text(i.elapsed).font(.system(size:12,design:.monospaced)).foregroundStyle(accent).frame(minWidth:77,alignment:.trailing)}.padding(.vertical,7);Divider()}
        }.padding(.horizontal,32).padding(.vertical,20)
    }.onAppear{q.refreshLogin();q.refreshList()}.onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in q.refreshLogin()}}
    func row<V:View>(_ title:String,_ note:String,@ViewBuilder control:()->V)->some View {
        HStack(spacing:12){VStack(alignment:.leading,spacing:4){Text(title).font(.headline);Text(note).font(.caption).foregroundStyle(quiet).fixedSize(horizontal:false,vertical:true)};Spacer();control()}.padding(.vertical,13)
    }
}

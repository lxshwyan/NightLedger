import SwiftUI
import LedgerCore

struct QuickView:View{
    @ObservedObject var q:QuickActions
    let check:()->Void
    var body:some View{ScrollView{
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:18){
                Image(systemName:q.until == nil ? "cup.and.saucer" : "cup.and.saucer.fill").font(.system(size:28)).foregroundStyle(peach)
                VStack(alignment:.leading,spacing:4){Text("限时保持唤醒").font(.system(size:19,weight:.semibold));Text(q.until.map{"已开启 · "+stamp($0,"HH:mm")+" 自动结束"} ?? "开盖时防止自动休眠").font(.callout).foregroundStyle(frost)}
                Spacer()
                if q.until == nil {
                    Picker("保持时长",selection:Binding(get:{q.duration},set:q.choose)){ForEach(AwakeDuration.choices,id:\.self){Text("\($0) 分钟").tag($0)}}.frame(width:86).labelsHidden()
                    Button {q.start()} label:{Text("开始").foregroundStyle(midnight).fontWeight(.semibold).padding(.horizontal,15).frame(height:30)}.buttonStyle(SunButton()).accessibilityLabel("开始限时保持唤醒").disabled(q.blockAwake)
                }else{Button {q.stop();q.refreshList()} label:{Text("提前结束").foregroundStyle(midnight).padding(.horizontal,12).frame(height:30)}.buttonStyle(SunButton())}
            }.padding(.horizontal,19).padding(.vertical,19).foregroundStyle(.white).background(sky,in:RoundedRectangle(cornerRadius:13)).environment(\.colorScheme,.dark)
            row("powerplug","拔电后结束保持唤醒"){
                Toggle("拔电后结束保持唤醒",isOn:Binding(get:{q.stopOnBattery},set:q.unplugSetting)).labelsHidden().toggleStyle(.switch)}
            Divider()
            SwitchSettings()
            row("display","让屏幕休眠"){Button("关闭显示器"){q.sleepDisplay()}}
            Divider()
            row("person.crop.circle","登录时启动眠迹"){
                if q.launchStatus == .requiresApproval {Button("前往系统批准"){q.settings()}}
                Toggle("登录时启动眠迹",isOn:.init(get:{q.launchStatus == .enabled || q.launchStatus == .requiresApproval},set:q.login)).labelsHidden().toggleStyle(.switch)}
            if let issue=q.issue {Text(issue).font(.caption).foregroundStyle(quiet).padding(.bottom,6);if q.issue?.hasPrefix("登录项") == true {Button("打开系统登录项"){q.settings()}.font(.caption)}}
            Divider()
            Button {check()} label:{Label("检查后台唤醒请求",systemImage:"checklist")}.padding(.top,16)
        }.padding(.horizontal,32).padding(.vertical,20)
    }.onAppear{q.refreshLogin()}.onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in q.refreshLogin()}}
    func row<V:View>(_ symbol:String,_ title:String,@ViewBuilder control:()->V)->some View {
        HStack{Label(title,systemImage:symbol).font(.headline);Spacer();control()}.padding(.vertical,16)
    }
}

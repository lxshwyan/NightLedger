import SwiftUI
import LedgerCore

struct AppAwakeView:View{
    @ObservedObject var rule:AppAwake
    static let xcode=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.dt.Xcode")
    var body:some View {ScrollView{
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:13){
                Image(systemName:"powerplug.fill").foregroundStyle(peach).font(.system(size:25))
                VStack(alignment:.leading,spacing:5){Text("接电时按应用保持唤醒").font(.system(size:19,weight:.semibold));Text(rule.label).font(.callout).foregroundStyle(frost).fixedSize(horizontal:false,vertical:true)}
                Spacer();Toggle("启用应用唤醒规则",isOn:.init(get:{rule.enabled},set:rule.setEnabled)).toggleStyle(.switch).labelsHidden().disabled(rule.apps.isEmpty)
            }.foregroundStyle(.white).padding(18).background(ink,in:RoundedRectangle(cornerRadius:13))
            HStack{VStack(alignment:.leading,spacing:3){Text("触发条件").font(.headline);Text("应用列表中任意一个符合即可。").font(.caption).foregroundStyle(quiet)}
                Spacer();Picker("触发条件",selection:.init(get:{rule.mode},set:rule.setMode)){
                    Text("应用在运行").tag(AppMatchMode.running);Text("仅在前台").tag(AppMatchMode.frontmost)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }.padding(.vertical,16)
            Divider()
            HStack{Text("所选应用").font(.headline);Text("\(rule.apps.count)").foregroundStyle(quiet).monospacedDigit();Spacer();Button("添加应用…"){rule.choose()}}.padding(.vertical,12)
            if rule.apps.isEmpty {
                HStack(spacing:12){Image(systemName:"macwindow.badge.plus").foregroundStyle(accent).font(.title2);VStack(alignment:.leading,spacing:4){
                    Text("先选择应用，再开启规则").font(.callout.weight(.medium))
                    Text("例如开发工具或下载器。只根据应用状态判断。").font(.caption).foregroundStyle(quiet)
                };Spacer()
                    if let x=Self.xcode {Button("添加 Xcode"){rule.add([x])}}
                }.padding(14).background(accent.opacity(0.07),in:RoundedRectangle(cornerRadius:9))
            }
            ForEach(rule.apps){app in HStack{
                Image(systemName:"app").foregroundStyle(accent)
                Text(app.name).font(.callout);Spacer()
                Button {rule.remove(app.id)} label:{Image(systemName:"minus.circle")}.buttonStyle(.plain).foregroundStyle(quiet).accessibilityLabel("移除 "+app.name).help("移除 "+app.name)
            }.padding(.vertical,8);Divider()}
            if let msg=rule.selectionIssue {Text(msg).font(.caption).foregroundStyle(quiet)}
            HStack(alignment:.top){VStack(alignment:.leading,spacing:5){
                Text("暂停规则").font(.headline);Text("暂停一小时后自动恢复，也可随时恢复。").font(.caption).foregroundStyle(quiet)
            };Spacer()
                if case .paused=rule.state {Button("立即恢复"){rule.setPause(nil)}} else {Button("暂停一小时"){rule.setPause(Date().addingTimeInterval(3600))}.disabled(!rule.enabled)}
            }.padding(.vertical,16)
            Divider()
            Text("拔电或触发条件结束时，眠迹会释放这条规则的请求。屏幕可以正常熄灭；手动睡眠和正常合盖睡眠仍然有效。").font(.caption).foregroundStyle(quiet).fixedSize(horizontal:false,vertical:true).padding(.top,11)
            if case .failed=rule.state {Button("重试"){rule.evaluate()}.padding(.top,8)}
        }.padding(.horizontal,32).padding(.vertical,16)
    }}
}

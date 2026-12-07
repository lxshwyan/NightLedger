import SwiftUI
import LedgerCore

private enum InstalledApps {
    // Match an installed application's executable name, never a historical PID
    // against the live process list. Unknown helpers remain in the other group.
    static let names:[String:String] = {
        var map=[String:String]()
        for dir in [URL(fileURLWithPath:"/Applications"),FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),URL(fileURLWithPath:"/System/Applications")] {
            for url in (try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)) ?? [] where url.pathExtension == "app" {
                guard let b=Bundle(url:url),let exec=b.infoDictionary?["CFBundleExecutable"] as? String else {continue}
                map[exec]=(b.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String) ?? url.deletingPathExtension().lastPathComponent
            }
        };return map
    }()
}
private func actionLabel(_ action:String)->String {
    ["Created":"建立请求","Released":"释放请求","Summary":"系统检查时，请求仍有效","TimedOut":"请求超时","TurnedOn":"启用请求","TurnedOff":"停用请求"][action] ?? action
}
private func requestLabel(_ type:String)->String {
    ["PreventSystemSleep":"阻止系统睡眠","PreventUserIdleSystemSleep":"阻止闲置睡眠","PreventUserIdleDisplaySleep":"保持屏幕唤醒","MaintenanceWake":"维护唤醒","InternalPreventSleep":"系统暂缓睡眠","BackgroundTask":"后台任务","UserIsActive":"用户活动标记"][type] ?? type
}
struct ActivityView:View {
    let r:Report
    @State private var expanded:String?
    @State private var limit=10
    var body:some View{
        let groups=Dictionary(grouping:r.events ?? [],by:{$0.process})
        let order=groups.keys.sorted {let a=groups[$0]!.count,b=groups[$1]!.count;return a==b ? $0<$1:a>b}
        ScrollView{VStack(alignment:.leading,spacing:0){
            Text(stamp(r.start,"M月d日 HH:mm")+" — "+stamp(r.end,"M月d日 HH:mm")).font(.headline)
            Text("这里列出与睡眠有关的电源请求。系统可能多次记录同一个请求。仅凭这些记录无法判断应用唤醒了电脑几次，或用了多少电。").font(.callout).foregroundStyle(quiet).fixedSize(horizontal:false,vertical:true).padding(.top,6).padding(.bottom,7)
            if r.events == nil {Text("这份旧报告还没有进程明细。刷新日志后可查看系统保留的记录。").padding(.vertical,16)}
            else if groups.isEmpty {Text("系统在这段时间没有记录带进程名的电源请求。").padding(.vertical,16)}
            else {
                let apps=order.filter{InstalledApps.names[$0] != nil}
                section("识别到的应用",apps,groups)
                section("系统服务及其他进程",order.filter{InstalledApps.names[$0] == nil},groups)
            }
        }.padding(.horizontal,32).padding(.vertical,20)}
    }
    @ViewBuilder func section(_ title:String,_ keys:[String],_ groups:[String:[PowerEvent]])->some View{
        HStack(alignment:.firstTextBaseline){Text(title).font(.system(size:17,weight:.semibold));Text("\(keys.count)").font(.system(size:13,weight:.semibold,design:.rounded)).foregroundStyle(accent)}.padding(.top,15).padding(.bottom,7)
        if keys.isEmpty {Text("没有匹配到已安装应用的主进程。").font(.caption).foregroundStyle(quiet)}
        ForEach(keys,id:\.self){key in
            let rows=groups[key]!, last=rows.last!
            Button {if expanded==key {expanded=nil} else {expanded=key};limit=10} label:{
                HStack{VStack(alignment:.leading,spacing:4){Text(InstalledApps.names[key] ?? key).font(.headline)
                    Text(stamp(rows.first!.time,"HH:mm:ss")+" – "+stamp(last.time,"HH:mm:ss")+"  ·  "+actionLabel(last.action)).font(.caption).foregroundStyle(quiet)}
                    Spacer();Text("\(rows.count) 条记录").font(.callout).monospacedDigit().foregroundStyle(accent);Image(systemName:expanded==key ? "chevron.down":"chevron.right").font(.caption).frame(width:14)
                }.padding(.vertical,9).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if expanded==key {
                VStack(alignment:.leading,spacing:5){
                    Text("进程  "+key).font(.caption.bold()).foregroundStyle(quiet)
                    ForEach(Array(rows.reversed().prefix(limit).enumerated()),id:\.offset){_,row in
                        HStack(spacing:10){Text(stamp(row.time,"HH:mm:ss")).monospacedDigit().foregroundStyle(quiet)
                            if row.action=="Summary" {
                                let purpose = row.request=="PreventUserIdleSystemSleep" ? "防止闲置睡眠" : requestLabel(row.request)
                                Text("系统检查时，\(purpose)的请求仍有效")
                            } else {Text(actionLabel(row.action));Text(requestLabel(row.request)).foregroundStyle(quiet)}
                        }
                            .font(.system(size:12))
                    }
                    if limit<rows.count {Button("显示更多"){limit += 20}.font(.caption)}
                }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(accent.opacity(0.06),in:RoundedRectangle(cornerRadius:8)).padding(.bottom,7)
            }
            Divider()
        }
    }
}

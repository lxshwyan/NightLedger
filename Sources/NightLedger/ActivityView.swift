import SwiftUI
import LedgerCore

func processTitle(_ name:String)->String {
    let names=["runningboardd":"应用管理","mDNSResponder":"域名解析","powerd":"电源管理","bluetoothd":"蓝牙服务",
               "coreaudiod":"音频服务","backupd":"时间机器备份","WindowServer":"窗口与显示"]
    guard let title=names[name] else{return name}
    return title+"（"+name+"）"
}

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
    ["CapExpired":"请求到期","Created":"建立请求","Released":"释放请求","Summary":"系统检查时，请求仍有效","TimedOut":"请求超时","TurnedOn":"启用请求","TurnedOff":"停用请求"][action] ?? action
}
private func requestLabel(_ type:String)->String {
    ["PreventSystemSleep":"阻止系统睡眠","PreventUserIdleSystemSleep":"阻止闲置睡眠","PreventUserIdleDisplaySleep":"保持屏幕唤醒","MaintenanceWake":"维护唤醒","InternalPreventSleep":"系统暂缓睡眠","BackgroundTask":"后台任务","UserIsActive":"用户活动标记"][type] ?? type
}
struct ActivityView:View {
    let r:Report
    var interval:Range<Date>?=nil
    @State private var expanded:String?
    @State private var limit=10
    @State private var search=""
    @State private var newOnly=false
    @State private var hovered:String?
    var body:some View{
        let bounds=interval ?? r.start..<r.end
        let all=(r.events ?? []).filter{bounds.contains($0.time)}
        let query=search.trimmingCharacters(in:.whitespacesAndNewlines)
        let events=all.filter { e in
            (!newOnly || e.isSleepRequestStart) && (query.isEmpty || processTitle(e.process).localizedCaseInsensitiveContains(query)
                || InstalledApps.names[e.process]?.localizedCaseInsensitiveContains(query) == true)
        }
        let groups=Dictionary(grouping:events,by:{$0.process})
        let order=groups.keys.sorted {let a=groups[$0]!.count,b=groups[$1]!.count;return a==b ? $0<$1:a>b}
        VStack(alignment:.leading,spacing:0){
            HStack {
                Text("合盖期间的活动").font(.headline)
                Explain("这些是耗电排名吗？","这里只统计电源请求。一项请求可能有多条记录，次数无法换算为耗电量，也不能确定哪个应用唤醒了电脑。")
                Spacer()
                Text(stamp(bounds.lowerBound,"M/d HH:mm")+" – "+stamp(bounds.upperBound,"M/d HH:mm")).monospacedDigit().foregroundStyle(quiet)
            }.padding(.bottom,6)
            if !all.isEmpty {
                HStack(spacing:12) {
                    HStack {
                        Image(systemName:"magnifyingglass").foregroundStyle(quiet)
                        TextField("搜索应用或进程",text:$search).textFieldStyle(.plain)
                        if !search.isEmpty {
                            Button {search=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).foregroundStyle(quiet).accessibilityLabel("清除搜索")
                        }
                    }.padding(.horizontal,10).frame(height:30).background(surface,in:RoundedRectangle(cornerRadius:8))
                        .overlay(RoundedRectangle(cornerRadius:8).stroke(quiet.opacity(0.24)).allowsHitTesting(false))
                    Picker("请求类型",selection:$newOnly) {
                        Text("全部记录").tag(false)
                        Text("新请求").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:190)
                }.padding(.vertical,6)
            }
            ScrollView { LazyVStack(alignment:.leading,spacing:0) {
            if r.events == nil {Text("这份旧报告还没有进程明细。刷新日志后可查看系统保留的记录。").padding(.vertical,16)}
            else if groups.isEmpty && !all.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    Text("没有匹配的进程记录").font(.headline)
                    Button("清除筛选"){ search="";newOnly=false }
                }.padding(.top,24)
            }
            else if groups.isEmpty {Text("系统在这段时间没有记录带进程名的电源请求。").padding(.vertical,16)}
            else {
                let apps=order.filter{InstalledApps.names[$0] != nil}
                if !apps.isEmpty {section("应用",apps,groups)}
                let services=order.filter{InstalledApps.names[$0] == nil}
                if !services.isEmpty {section("系统服务及其他进程",services,groups)}
            }
            }}.id(query+"-"+String(newOnly))
        }.padding(.horizontal,32).padding(.vertical,16)
            .onChange(of:search){expanded=nil;limit=10}
            .onChange(of:newOnly){expanded=nil;limit=10}
    }
    @ViewBuilder func section(_ title:String,_ keys:[String],_ groups:[String:[PowerEvent]])->some View{
        HStack(alignment:.firstTextBaseline){Text(title).font(.system(size:17,weight:.semibold));Text("\(keys.count)").font(.system(size:13,weight:.semibold,design:.rounded)).foregroundStyle(accent)}.padding(.top,15).padding(.bottom,7)
        ForEach(keys,id:\.self){key in
            let rows=groups[key]!, last=rows.last!
            Button {if expanded==key {expanded=nil} else {expanded=key};limit=10} label:{
                HStack{VStack(alignment:.leading,spacing:4){Text(InstalledApps.names[key] ?? processTitle(key)).font(.headline)
                    Text(stamp(rows.first!.time,"HH:mm:ss")+" – "+stamp(last.time,"HH:mm:ss")+"  ·  "+actionLabel(last.action)).font(.caption).foregroundStyle(quiet)}
                    Spacer();Text("\(rows.count) 条").font(.callout).monospacedDigit().foregroundStyle(accent);Image(systemName:expanded==key ? "chevron.down":"chevron.right").font(.caption).frame(width:14)
                }.padding(.horizontal,8).padding(.vertical,10)
                    .background(accent.opacity(hovered==key || expanded==key ? 0.07:0),in:RoundedRectangle(cornerRadius:8))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).onHover{hovered = $0 ? key : nil}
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

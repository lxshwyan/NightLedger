import SwiftUI

struct FeatureGuide:View {
    @ObservedObject var m:Model
    @Environment(\.dismiss) private var dismiss
    @State private var query=""
    @FocusState private var focused:Bool
    private struct Item:Identifiable {
        let title:String, text:String, icon:String, page:Int, tab:Int?
        var id:String {title}
        init(_ page:Int,_ icon:String,_ title:String,_ text:String,_ tab:Int?=nil){
            self.title=title;self.text=text;self.icon=icon;self.page=page;self.tab=tab
        }
    }
    private let items:[Item] = [
        Item(12,"macwindow.on.rectangle","窗口切换与分屏","左右分屏、居中、还原和跨屏。右键缩略图管理窗口。",0),
        Item(12,"doc.on.clipboard","剪贴板历史","按需记录文字、图片和文件，搜索或收藏。",1),
        Item(12,"cpu","性能监控与异常提醒","菜单栏显示 CPU、内存和网速，设置卡顿、占用和放电提醒。",2),
        Item(12,"keyboard","自定义快捷键","录制分屏、任务管理和剪贴板的全局组合键。",3),
        Item(11,"cpu","查找占用高或卡住的应用","任务管理 · 搜名称、拼音或 PID，右键退出。开启「检测响应」可置顶可能卡住的应用。"),
        Item(9,"square.grid.2x2","选择场景模式","睡眠、通勤、办公、远程、省电和自定义，到期恢复。"),
        Item(10,"calendar","查看 30 天耗电日历","按日期寻找掉电偏快的夜晚。",0),
        Item(10,"chart.bar","查找反复出现的应用","查看异常夜晚的进程活动排行和档案。",1),
        Item(10,"switch.2","查看规则报告与导出诊断","查看蓝牙、Wi-Fi 执行结果，保存脱敏汇总。",2),
        Item(8,"sunrise","判断合盖耗电是否偏快","有可比夜间记录后，在今日概览开始排查，自动对比两晚。"),
        Item(0,"moon.zzz","查看睡眠报告","定位掉电高峰，查看电量曲线、后台唤醒和蓝牙执行记录。"),
        Item(4,"list.bullet.rectangle","查找合盖期间的进程","按名称搜索电源请求。记录次数无法直接换算为耗电量。"),
        Item(1,"clock.arrow.circlepath","筛选和对比历史记录","按日期筛选、添加备注、对比两次合盖，或导出历史。"),
        Item(6,"chart.xyaxis.line","查看睡眠周报","比较最近七天和前七天，也可以按蓝牙、远程控制状态分组。"),
        Item(7,"checklist","合盖前检查","查看应用和外设，可选保存合盖快照。"),
        Item(3,"battery.75percent","电池健康与充电记录","查看充电功率，设置低电量提醒、充电目标或睡眠简报。"),
        Item(2,"moon","合盖关闭蓝牙","使用电池合盖睡眠时尝试关闭蓝牙，开盖后恢复。",1),
        Item(2,"wifi","合盖断开 Wi-Fi","按需暂时断网。需要远程访问时请勿开启。",2),
        Item(2,"powerplug","应用运行时保持唤醒","指定接电时触发的应用，可限定前台运行。",0),
        Item(2,"hammer","编译期间保持唤醒","接电时识别部分构建工具，在任务期间防止闲置睡眠。",3),
        Item(5,"cup.and.saucer","快捷操作与登录设置","限时保持唤醒、关闭显示器或登录时启动眠迹。")
    ]
    var body:some View {
        let term=query.trimmingCharacters(in:.whitespacesAndNewlines)
        let results=items.filter{term.isEmpty || ($0.title+$0.text).localizedCaseInsensitiveContains(term)}
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text("眠迹能做什么？").font(.title2.bold())
                Spacer()
                Button("完成"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            TextField("搜索功能，例如蓝牙、充电、远程",text:$query).textFieldStyle(.roundedBorder)
                .focused($focused).onAppear{focused=true}
                .onSubmit {
                    if let first=results.first, !term.isEmpty {
                        dismiss()
                        if first.page==12 {m.toolTab=first.tab ?? 0;m.navigate(12)} else if first.page==10 {m.review(first.tab ?? 0)} else {m.navigate(first.page,rule:first.tab)}
                    }
                }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    if results.isEmpty {
                        Text("没有匹配的功能").padding(.vertical,10)
                        Button("查看全部"){query=""}
                    }
                    ForEach(results) { item in
                        HomeLink(icon:item.icon,title:item.title,detail:item.text,color:accent) {
                            dismiss()
                            if item.page==12 {m.toolTab=item.tab ?? 0;m.navigate(12)} else if item.page==10 {m.review(item.tab ?? 0)} else {m.navigate(item.page,rule:item.tab)}
                        }
                        Divider()
                    }
                }
            }
            HStack {
                Text("数据仅存本机。关闭窗口后，眠迹仍在菜单栏运行。").hint()
                Spacer()
                Link("版本发布页 ↗",destination:URL(string:"https://github.com/lxshwyan/NightLedger/releases")!)
                    .help("当前版本 "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "未知")+"，公开版可能较早")
            }
        }.padding(22).frame(width:530,height:510).background(paper).foregroundStyle(ink).tint(accent)
    }
}

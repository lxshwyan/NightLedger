import SwiftUI
import LedgerCore

extension SceneKind {
    var title:String {
        switch self {
        case .sleep:return "睡眠"
        case .commute:return "通勤"
        case .work:return "办公"
        case .remote:return "远程"
        case .saver:return "省电"
        case .custom:return "自定义"
        }
    }
    var icon:String {
        switch self {
        case .sleep:return "moon.stars"
        case .commute:return "backpack"
        case .work:return "briefcase"
        case .remote:return "desktopcomputer"
        case .saver:return "leaf"
        case .custom:return "slider.horizontal.3"
        }
    }
    var hint:String {
        switch self {
        case .sleep:return "合盖关蓝牙，开盖恢复"
        case .commute:return "检查应用和外设再出门"
        case .work:return "接电时按应用或编译任务防休眠"
        case .remote:return "暂停合盖断网，不保证睡眠中可远程访问"
        case .saver:return "暂停自动防休眠，检查耗电活动"
        case .custom:return "自由搭配本次使用的规则"
        }
    }
    var saved:SceneSettings {
        let key="scene."+rawValue
        if let data=UserDefaults.standard.data(forKey:key),let s=try? JSONDecoder().decode(SceneSettings.self,from:data) {return s}
        return SceneSettings(self)
    }
}

struct ActiveScene {
    let kind:SceneKind
    let end:Date?
    let settings:SceneSettings
    var summary:String {kind.title+"模式 · "+(end.map{stamp($0,Calendar.current.isDateInToday($0) ? "HH:mm":"M/d HH:mm")+" 结束"} ?? "退出眠迹时结束")}
}

extension Model {
    func saveMisses(_ dates:[Date]) {
        let valid=Array(dates.filter{Date().timeIntervalSince($0)<30*86400}.prefix(30))
        guard missedSignals != valid else{return}
        missedSignals=valid
        prefsForScenes.set(valid,forKey:"review.missed")
    }
    private var prefsForScenes:UserDefaults {.standard}
    func expireScene(){if let until=activeScene?.end,until<=Date() {endScene()}}
    func endScene() {
        guard activeScene != nil else{return}
        sceneTimer?.invalidate();sceneTimer=nil
        activeScene=nil
        quick.blockAwake=false
        applyRadio(prefsForScenes.bool(forKey:"rule"),request:false)
        wifi.applyScene(prefsForScenes.bool(forKey:"wifi.enabled"))
        buildRule.applyScene(prefsForScenes.bool(forKey:"build.enabled"))
        appAwake.applyScene(prefsForScenes.bool(forKey:"appAwake.enabled"))
    }
    func activate(_ kind:SceneKind,settings:SceneSettings,hours:Int) {
        let problems=settings.conflicts(kind:kind,timed:quick.until != nil,hasApps:!appAwake.apps.isEmpty)
        if let error=problems.first {sceneError=error;return}
        guard !settings.bluetooth || radioReadable else {sceneError="无法读取蓝牙，未切换场景";return}
        guard Hardware.closed != true else{sceneError="请先开盖";return}
        let end=hours>0 ? Date().addingTimeInterval(Double(hours)*3600) : nil
        sceneTimer?.invalidate();sceneError=nil
        activeScene=ActiveScene(kind:kind,end:end,settings:settings)
        sceneChoice=kind
        prefsForScenes.set(try? JSONEncoder().encode(settings),forKey:"scene."+kind.rawValue)
        quick.blockAwake=kind == .sleep || kind == .saver || settings.preflight
        applyRadio(settings.bluetooth,request:settings.bluetooth)
        wifi.applyScene(settings.wifi)
        appAwake.applyScene(settings.apps)
        buildRule.applyScene(settings.build)
        if let end {
            let timer=Timer(fire:end,interval:0,repeats:false){[weak self] _ in self?.endScene()}
            sceneTimer=timer
            RunLoop.main.add(timer,forMode:.common)
        }
        if settings.preflight || settings.lowReminder {
            quick.refreshList();environment.refresh();navigate(7)
        }
    }
    func review(_ tab:Int){reviewTab=tab;navigate(10)}
}

struct SceneBanner:View {
    @ObservedObject var m:Model
    var body:some View {
        if let s=m.activeScene {
            HStack {
                Label(s.summary,systemImage:s.kind.icon).foregroundStyle(accent)
                Spacer()
                Button("结束并恢复"){m.endScene()}
            }.padding(.vertical,9)
        }
    }
}

struct ScenePage:View {
    @ObservedObject var m:Model
    @ObservedObject var q:QuickActions
    @State private var settings=SceneSettings(.sleep)
    @State private var hours=8
    private var kind:SceneKind {m.sceneChoice}
    private var conflicts:[String] {
        settings.conflicts(kind:kind,timed:q.until != nil,hasApps:!m.appAwake.apps.isEmpty)
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15){
                if m.activeScene != nil {SceneBanner(m:m)}
                HStack(spacing:5) {
                    ForEach(SceneKind.allCases,id:\.self){ option in
                        Button {
                            m.sceneChoice=option;settings=option.saved;m.sceneError=nil
                        } label:{
                            VStack(spacing:8) {
                                Image(systemName:option.icon).font(.title2).frame(height:26)
                                Text(option.title).fontWeight(.medium)
                            }.frame(maxWidth:.infinity).padding(.vertical,12)
                                .foregroundStyle(kind==option ? Color.white:ink)
                                .background(kind==option ? midnight:surface,in:RoundedRectangle(cornerRadius:12))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(option==kind ? .isSelected:[])
                    }
                }
                HStack {
                    Text(kind.hint).font(.headline)
                    Spacer()
                    Button("恢复预设"){settings=SceneSettings(kind);m.sceneError=nil}.buttonStyle(.link)
                }
                VStack(alignment:.leading,spacing:11) {
                    Toggle("用电池合盖时关闭蓝牙",isOn:$settings.bluetooth)
                    Toggle("用电池合盖时断开 Wi-Fi",isOn:$settings.wifi).disabled(kind == .remote)
                    Divider()
                    HStack {
                        Toggle("所选应用运行时防休眠",isOn:$settings.apps)
                        Spacer()
                        Button("选择应用…"){m.navigate(2,rule:0)}.disabled(m.activeScene != nil)
                    }
                    Toggle("编译时防休眠",isOn:$settings.build)
                    Divider()
                    Toggle("进入场景时检查应用和外设",isOn:$settings.preflight)
                    Toggle("在首页提示保持唤醒的请求",isOn:$settings.lowReminder)
                }.toggleStyle(.checkbox).panel()
                if settings.wifi {Label("合盖会中断网络连接，开盖后尝试恢复。",systemImage:"wifi.slash").foregroundStyle(caution)}
                if let problem=conflicts.first ?? m.sceneError {
                    HStack {
                        Label(problem,systemImage:"exclamationmark.triangle").foregroundStyle(caution)
                        if q.until != nil {Button("结束保持唤醒"){q.stop()}}
                    }
                }
                HStack {
                    Picker("持续",selection:$hours){
                        ForEach([1,4,8,12,0],id:\.self){n in Text(n==0 ? "到退出眠迹":"\(n) 小时").tag(n)}
                    }.frame(width:163)
                    Spacer()
                    Button(m.activeScene == nil ? "启用场景":"切换到此配置"){
                        m.activate(kind,settings:settings,hours:hours)
                    }.buttonStyle(.borderedProminent).disabled(!conflicts.isEmpty)
                }
                Text("未勾选的规则会暂停。场景结束后恢复原设置。").hint()
            }.padding(.horizontal,30).padding(.top,14).padding(.bottom,22)
        }.onAppear{settings=kind.saved}
        .onChange(of:settings){_,_ in m.sceneError=nil}
        .onChange(of:kind){_,value in settings=value.saved}
    }
}

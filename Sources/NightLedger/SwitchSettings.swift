import SwiftUI

struct SwitchSettings:View {
    @ObservedObject private var picker=WindowSwitcher.shared
    @State private var more=false

    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:10) {
                Image(systemName:"macwindow.on.rectangle").font(.title2).foregroundStyle(accent)
                Text("切换窗口").font(.headline)
                Spacer()
                Picker("全局快捷键",selection:Binding(get:{picker.shortcut},set:picker.configure)) {
                    ForEach(WindowShortcut.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }.fixedSize()
                Button("立即切换"){picker.open()}.buttonStyle(.borderedProminent)
            }
            if let conflict=picker.conflict {Text(conflict).font(.callout).foregroundStyle(caution)}
            Picker("外观",selection:$picker.options.style) {
                ForEach(SwitchStyle.allCases,id:\.self){style in
                    Label(style.rawValue,systemImage:style.symbol).tag(style)
                }
            }.pickerStyle(.segmented).labelsHidden().onChange(of:picker.options.style){_,_ in picker.permissions()}
            if picker.options.style != .icons && !picker.trusted {
                HStack {
                    Text("当前按应用切换。允许辅助功能后，可选择具体窗口。").hint()
                    Spacer()
                    Button("允许辅助功能"){picker.requestAccessibility()}.fixedSize()
                }
            } else if picker.options.style == .thumbnails && !picker.recording {
                HStack {
                    Text("缩略图需要录屏权限。仅在面板打开时读取，不保存图片。").hint()
                    Spacer()
                    Button("允许屏幕录制"){picker.requestCapture()}.fixedSize()
                }
            }
            Divider()
            DisclosureGroup("更多设置",isExpanded:$more) {
                VStack(alignment:.leading,spacing:13) {
                    line("松开 ⌥ 后") {
                        Picker("松开按键",selection:$picker.options.release) {
                            Text("直接切换").tag(true)
                            Text("停留搜索").tag(false)
                        }
                    }
                    line(picker.options.style == .thumbnails ? "缩略图大小" : "面板大小") {
                        Picker("面板大小",selection:$picker.options.size) {
                            Text("小").tag(0); Text("中").tag(1); Text("大").tag(2)
                        }
                    }
                    line("主题") {
                        Picker("面板主题",selection:$picker.options.theme) {
                            Text("系统").tag(0); Text("浅色").tag(1); Text("深色").tag(2)
                        }
                    }
                    line("显示位置") {
                        Picker("显示位置",selection:$picker.options.pointerScreen) {
                            Text("鼠标所在屏幕").tag(true); Text("主屏幕").tag(false)
                        }
                    }
                    HStack(spacing:18) {
                        Toggle("包含隐藏应用",isOn:$picker.options.includeHidden)
                        Toggle("包含最小化窗口",isOn:$picker.options.includeMinimized).disabled(picker.style == .icons)
                        Spacer()
                        Menu("排除应用（\(picker.options.excluded.count)）") {
                            if !picker.options.excluded.isEmpty {
                                Button("清空排除列表"){picker.options.excluded=[]}
                                Divider()
                            }
                            ForEach(identifiers,id:\.self){id in
                                Toggle(appName(id),isOn:Binding(get:{picker.options.excluded.contains(id)},set:{ enabled in
                                    if enabled {picker.options.excluded.insert(id)} else {picker.options.excluded.remove(id)}
                                }))
                            }
                        }.fixedSize()
                    }.toggleStyle(.checkbox).font(.callout)
                }.padding(.top,10)
            }
        }.panel().padding(.vertical,16)
        .onAppear{picker.permissions()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in picker.permissions()}
    }

    private var identifiers:[String] {
        let apps=NSWorkspace.shared.runningApplications.filter{$0.activationPolicy == .regular}.compactMap(\.bundleIdentifier)
        return Set(apps).union(picker.options.excluded).sorted()
    }
    private func appName(_ id:String)->String {
        NSRunningApplication.runningApplications(withBundleIdentifier:id).first?.localizedName ?? id
    }
    private func line<V:View>(_ title:String,@ViewBuilder content:()->V)->some View {
        HStack {
            Text(title)
            Spacer()
            content().labelsHidden().pickerStyle(.segmented).frame(width:255)
        }
    }
}

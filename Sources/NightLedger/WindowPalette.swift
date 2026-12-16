import SwiftUI

struct WindowPalette:View {
    @ObservedObject var picker:WindowSwitcher
    @FocusState private var focus:Bool
    @State private var hover:UUID?
    @State private var visible=Set<UUID>()
    @State private var images=[UUID:CGImage]()
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                Image(systemName:"magnifyingglass").font(.title3).foregroundStyle(accent)
                TextField(picker.style == .icons ? "搜索应用或拼音":"搜索窗口标题、应用或拼音",text:$picker.query)
                    .textFieldStyle(.plain).font(.system(size:17)).focused($focus)
                if !picker.query.isEmpty {
                    Button{picker.query="";focus=true}label:{Image(systemName:"xmark.circle.fill")}
                        .buttonStyle(.plain).accessibilityLabel("清空搜索")
                }
                if !picker.results.isEmpty {
                    Text("\(picker.index+1) / \(picker.results.count)").monospacedDigit().foregroundStyle(quiet)
                }
                Button{picker.dismiss()}label:{Image(systemName:"xmark").frame(width:22,height:22)}
                    .buttonStyle(.plain).help("取消切换  Esc").accessibilityLabel("取消切换")
            }.padding(.horizontal,19).frame(height:54)
            Divider()
            Group {
                if picker.loading { ProgressView("正在查找窗口…").controlSize(.small) }
                else if picker.results.isEmpty {
                    ContentUnavailableView("没有匹配项",systemImage:"rectangle.on.rectangle.slash",
                                           description:Text(picker.query.isEmpty ? "可在工具箱中调整排除列表。":"换个名字或试试拼音首字母。"))
                } else {
                    windowGrid
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:picker.results.isEmpty ? .center:.top)
            Divider()
            HStack(spacing:12) {
                if let status=picker.status {Text(status).foregroundStyle(caution)}
                else {
                    Text("Tab  下一个").fontWeight(.medium)
                    Text("⇧ Tab  上一个")
                    Text("↩  切换").lineLimit(1)
                }
                Spacer(minLength:4)
                Button{picker.openMenu()}label:{Label("管理",systemImage:"ellipsis.circle")}
                    .buttonStyle(.link).help("管理所选窗口，也可右键点击窗口").disabled(picker.selected==nil)
                Button{picker.inspectSelected()}label:{Label("任务管理",systemImage:"cpu")}
                    .buttonStyle(.link).help("查看所选应用的 CPU 和内存").disabled(picker.selected==nil)
            }.font(.callout).foregroundStyle(quiet).padding(.horizontal,18).frame(height:44)
        }
        .foregroundStyle(ink).background(surface).clipShape(RoundedRectangle(cornerRadius:18))
        .overlay(RoundedRectangle(cornerRadius:18).stroke(quiet.opacity(0.24)).allowsHitTesting(false))
        .onAppear{focus=true}
    }

    private var windowGrid:some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:picker.columns),spacing:6) {
                    ForEach(picker.results){item in
                        Button{picker.choose(item)} label:{cell(item)}
                            .buttonStyle(.plain)
                            .onHover { inside in
                                if inside {hover=item.id} else if hover==item.id {hover=nil}
                            }
                             .background(WindowAnchor(itemID:item.id))
                            .accessibilityAction(named:"管理窗口"){picker.performMenu(item)}
                            .accessibilityLabel(item.name+" "+item.title)
                            .accessibilityAddTraits(picker.selected?.id == item.id ? .isSelected:[])
                            .id(item.id)
                            .onAppear {if picker.style == .thumbnails {visible.insert(item.id)}}
                            .onDisappear {visible.remove(item.id)}
                    }
                }.padding(.horizontal,12).padding(.vertical,10)
            }
            .onChange(of:picker.selected?.id,initial:true){_,id in
                if let id {proxy.scrollTo(id)}
            }
            .onChange(of:picker.results.first?.id){_,id in
                if let id, picker.index==0 {proxy.scrollTo(id,anchor:.top)}
            }
            .task(id:visible) {await loadVisibleImages()}
        }
    }

    private func loadVisibleImages() async {
        guard picker.style == .thumbnails else {return}
        // Coalesce appearances during fast wheel/trackpad gestures. Keep no images on disk.
        do {try await Task.sleep(for:.milliseconds(70))} catch {return}
        let wanted=visible
        images=images.filter{wanted.contains($0.key)}
        var items=picker.results.filter{wanted.contains($0.id) && images[$0.id]==nil}
        if let first=items.firstIndex(where:{$0.id==picker.selected?.id}) {items.swapAt(0,first)}
        await WindowThumbnails.read(items) { id,image in
            if !Task.isCancelled && visible.contains(id) {images[id]=image}
        }
    }

    private func icon(_ item:WindowTarget,_ size:CGFloat)->some View {
        Image(nsImage:item.app.icon ?? NSApp.applicationIconImage).resizable().scaledToFit().frame(width:size,height:size)
    }

    private func cell(_ item:WindowTarget)->some View {
        let selected=picker.selected?.id==item.id
        return Group {
            switch picker.style {
            case .titles:
                HStack(spacing:12) {
                    icon(item,32)
                    Text(item.name).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
                    if !item.title.isEmpty && item.title != item.name {
                        Text(item.title).foregroundStyle(quiet).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength:0)
                    if item.minimized {Text("已最小化").font(.caption).foregroundStyle(quiet).fixedSize()}
                    if item.app.isHidden {Text("已隐藏").font(.caption).foregroundStyle(quiet)}
                    if selected {Image(systemName:"return").foregroundStyle(accent)}
                }.padding(.horizontal,12)
            case .icons:
                VStack(spacing:5) {
                    icon(item,50)
                    Text(item.name).font(.callout).lineLimit(1).truncationMode(.middle)
                }.padding(.horizontal,4)
            case .thumbnails:
                VStack(spacing:7) {
                    Group {
                        if let image=images[item.id] {
                            Image(decorative:image,scale:1).resizable().scaledToFit()
                        } else {icon(item,52)}
                    }.frame(maxWidth:.infinity).frame(height:max(50,picker.rowHeight-58)).background(ink.opacity(0.045),in:RoundedRectangle(cornerRadius:7))
                    HStack(spacing:5) {
                        icon(item,21)
                        Text(item.title.isEmpty ? item.name:item.title).lineLimit(1).truncationMode(.middle).font(.body.weight(.medium))
                        if item.minimized {Image(systemName:"minus.circle").foregroundStyle(quiet)}
                    }
                }.padding(.horizontal,9)
            }
        }.frame(maxWidth:.infinity).frame(height:picker.rowHeight-6)
         .background(accent.opacity(selected ? 0.14:hover==item.id ? 0.07:0),in:RoundedRectangle(cornerRadius:10))
         .overlay(RoundedRectangle(cornerRadius:10).stroke(selected ? accent.opacity(0.8):.clear,lineWidth:1.5))
         .contentShape(Rectangle())
    }
}

import SwiftUI
import ApplicationServices
import LedgerCore
import ImageIO

enum ClipCodec {
    static func read(_ board:NSPasteboard)->Clip? {
        if board.types?.contains(.fileURL)==true {
            guard let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],
                  !urls.isEmpty,urls.count<=100 else {return nil}
            return Clip(.files,text:urls.map(\.lastPathComponent).joined(separator:"、"),urls:urls)
        }
        if let text=board.string(forType:.string),!text.isEmpty {
            guard text.utf8.count<=1_048_576 else {return nil}
            let rtf=board.data(forType:.rtf)
            return Clip(.text,text:text,data:rtf.flatMap{$0.count<=1_048_576 ? $0:nil})
        }
        if let image=board.data(forType:.png) ?? board.data(forType:.tiff),image.count<=8*1024*1024 {
            return Clip(.image,text:"图片",data:image)
        }
        return nil
    }
    static func write(_ clip:Clip,to board:NSPasteboard,plain:Bool=false)->Bool {
        var ok=false
        switch clip.kind {
        case .text:
            board.clearContents()
            ok=board.setString(clip.text,forType:.string)
            if !plain,let data=clip.data {board.setData(data,forType:.rtf)}
        case .files:
            guard clip.urls.allSatisfy({$0.isFileURL && FileManager.default.fileExists(atPath:$0.path)}) else {
                return false
            }
            board.clearContents();ok=board.writeObjects(clip.urls as [NSURL])
        case .image:
            guard let data=clip.data else {return false}
            board.clearContents()
            ok=board.setData(data,forType:data.starts(with:[137,80,78,71]) ? .png:.tiff)
        }
        return ok
    }
}

private final class HistoryPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override func resignKey() {
        super.resignKey()
        if isVisible {ClipboardHistory.shared.dismiss()}
    }
}

@MainActor
final class ClipboardHistory:ObservableObject {
    static let shared=ClipboardHistory()
    @Published private(set) var clips=[Clip]()
    @Published private(set) var enabled=UserDefaults.standard.bool(forKey:"clips.enabled")
    @Published var problem:String?
    @Published var days=UserDefaults.standard.integer(forKey:"clips.days") {
        didSet {UserDefaults.standard.set(days,forKey:"clips.days");prune()}
    }
    private let store=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "app.nightledger.desktop").appendingPathComponent("Clipboard")
    private var file:URL {store.appendingPathComponent("history.plist")}
    private let io=DispatchQueue(label:"app.nightledger.clips",qos:.utility)
    private var change=0, ticks=0
    private var timer:Timer?
    private var panel:HistoryPanel?
    private var destination:NSRunningApplication?
    private var revision=0
    private var loaded=false
    private init() {if ![1,7,30].contains(days){days=7}}
    func start() {
        if enabled || FileManager.default.fileExists(atPath:file.path) {load()}
        watch()
    }
    private func load() {
        guard !loaded else {return}
        do {
            if FileManager.default.fileExists(atPath:file.path) {
                clips=try PropertyListDecoder().decode([Clip].self,from:Data(contentsOf:file))
            }
            loaded=true
            prune()
        } catch {problem="无法读取历史，已暂停记录。请检查本机储存空间。";enabled=false}
    }
    func setEnabled(_ on:Bool) {
        if on {load();guard loaded else {return}}
        enabled=on
        UserDefaults.standard.set(on,forKey:"clips.enabled")
        watch()
        ToolKeys.shared.reload()
    }
    private func watch() {
        timer?.invalidate()
        guard enabled || !clips.isEmpty else {return}
        if enabled {change=NSPasteboard.general.changeCount}
        let t=Timer(timeInterval:enabled ? 0.65:300,repeats:true){[weak self] _ in
            MainActor.assumeIsolated {self?.poll()}
        }
        t.tolerance=enabled ? 0.12:30
        RunLoop.main.add(t,forMode:.common)
        timer=t
    }
    private func poll() {
        ticks+=1
        if !enabled || ticks%450==0 {prune();if !enabled && clips.isEmpty {timer?.invalidate()}}
        guard enabled else {return}
        let board=NSPasteboard.general, current=board.changeCount
        guard current != change else {return}
        change=current
        let source=NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard Clip.allowed(bundle:source,types:board.types?.map(\.rawValue) ?? []),
              let clip=ClipCodec.read(board),board.changeCount==current,clip.bytes>0,clip.bytes<=8*1024*1024 else {return}
        var list=clips
        var entry=clip
        if let i=list.firstIndex(where:{$0.matches(clip)}) {
            entry=list.remove(at:i);entry.date=Date()
        }
        list.insert(entry,at:0)
        let kept=Clip.filtered(list,days:days,now:Date())
        if !kept.contains(where:{$0.id==entry.id}) {problem="收藏已满，请移除部分收藏";return}
        clips=kept
        persist()
    }
    func star(_ clip:Clip) {
        guard let i=clips.firstIndex(where:{$0.id==clip.id}) else {return}
        clips[i].starred.toggle();clips=Clip.filtered(clips,days:days,now:Date());persist()
    }
    func delete(_ clip:Clip){clips.removeAll{$0.id==clip.id};persist()}
    func clear(all:Bool) {
        clips.removeAll{all || !$0.starred}
        if enabled {change=NSPasteboard.general.changeCount}
        persist()
    }
    private func prune(){
        let live=Clip.filtered(clips,days:days,now:Date())
        if live.count != clips.count {clips=live;persist()}
    }
    private func persist(){
        let values=clips,folder=store,url=file
        revision+=1
        let id=revision
        problem=nil
        io.async { [weak self] in
            do {
                if values.isEmpty {
                    if FileManager.default.fileExists(atPath:url.path){try FileManager.default.removeItem(at:url)}
                    return
                }
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                let encoder=PropertyListEncoder();encoder.outputFormat = .binary
                try encoder.encode(values).write(to:url,options:.atomic)
            } catch {
                DispatchQueue.main.async { [weak self] in
                    if self?.revision==id {self?.problem="本机历史写入失败，请检查磁盘空间。"}
                }
            }
        }
    }
    func finish(){timer?.invalidate();io.sync{}}
    func show(continuous:Bool=false){
        guard panel == nil else {if !continuous {dismiss()};return}
        prune()
        destination=NSWorkspace.shared.frontmostApplication
        let area=(NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? NSScreen.main)?.visibleFrame ?? CGRect(x:0,y:0,width:900,height:700)
        let width=min(650,area.width-30),height=min(490,area.height-30)
        let r=CGRect(x:area.midX-width/2,y:area.midY-height/2,width:width,height:height)
        let p=HistoryPanel(contentRect:r,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isReleasedWhenClosed=false;p.hidesOnDeactivate=false;p.isOpaque=false;p.backgroundColor = .clear
        p.title="眠迹 · 剪贴板";p.hasShadow=true;p.level = .popUpMenu
        p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        panel=p
        p.contentView=NSHostingView(rootView:ClipBrowser(history:self,floating:true,repeatPicker:continuous).frame(width:width,height:height)
            .background(surface,in:RoundedRectangle(cornerRadius:16)).tint(accent))
        p.setFrame(r,display:true);p.makeKeyAndOrderFront(nil)
    }
    func dismiss(){
        guard let p=panel else {return}
        panel=nil;p.orderOut(nil);p.contentView=nil;destination=nil
    }
    var canPaste:Bool {destination != nil && destination?.processIdentifier != getpid() && AXIsProcessTrusted()}
    func use(_ clip:Clip,plain:Bool=false,paste:Bool=false)->Bool {
        let target=paste && canPaste ? destination:nil
        let board=NSPasteboard.general
        let ok=ClipCodec.write(clip,to:board,plain:plain)
        change=board.changeCount
        guard ok else {problem=clip.kind == .files ? "找不到原文件，可能已移动或删除":"复制失败，请重试";return false}
        problem=nil
        dismiss()
        if let target {
            let expected=change
            DispatchQueue.main.asyncAfter(deadline:.now()+0.12) {
                guard !target.isTerminated,NSWorkspace.shared.frontmostApplication==target,
                      NSPasteboard.general.changeCount==expected else {NSSound.beep();return}
                for down in [true,false] {
                    let event=CGEvent(keyboardEventSource:nil,virtualKey:9,keyDown:down)
                    event?.flags = .maskCommand
                    event?.postToPid(target.processIdentifier)
                }
            }
        }
        return true
    }
}

private struct ClipThumbnail:View {
    let clip:Clip
    @State private var image:CGImage?
    var body:some View {
        Group {
            if let image {Image(decorative:image,scale:1).resizable().scaledToFit()}
            else {Image(systemName:clip.kind == .text ? "text.alignleft":clip.kind == .files ? "folder":"photo").foregroundStyle(accent)}
        }.frame(width:36,height:30).task(id:clip.id){
            guard clip.kind == .image,let data=clip.data else {return}
            image=await Task.detached(priority:.utility) {
                guard let src=CGImageSourceCreateWithData(data as CFData,nil) else {return nil as CGImage?}
                return CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:150] as CFDictionary)
            }.value
        }
    }
}

struct ClipBrowser:View {
    @ObservedObject var history:ClipboardHistory
    let floating:Bool
    @State private var search=""
    @State private var category="全部"
    @State private var selected:UUID?
    @State private var copied:UUID?
    @FocusState private var focus:Bool
    private var items:[Clip] {
        history.clips.filter{clip in
            (category=="全部" || category==clip.kind.rawValue || (category=="收藏" && clip.starred))
             && (search.isEmpty || clip.text.localizedCaseInsensitiveContains(search))
        }
    }
    private var current:Clip? {items.first{$0.id==selected} ?? items.first}
    private var paste:Bool {floating && history.canPaste}
    private var continuous:Bool {paste && repeatPicker}
    @State var repeatPicker=false
    private func choose(_ item:Clip,plain:Bool=false){
        let again=continuous
        let original=NSWorkspace.shared.frontmostApplication
        if history.use(item,plain:plain,paste:paste) {
            if again {
                DispatchQueue.main.asyncAfter(deadline:.now()+0.38){
                    guard let original,!original.isTerminated,NSWorkspace.shared.frontmostApplication==original,history.enabled else {return}
                    history.show(continuous:true)
                }
            }
            copied=item.id
            DispatchQueue.main.asyncAfter(deadline:.now()+1.4){if copied==item.id {copied=nil}}
        }
    }
    var body:some View {
        VStack(spacing:10){
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(quiet)
                TextField("搜索复制过的内容",text:$search).textFieldStyle(.plain).font(.title3).focused($focus)
                    .onSubmit {if let current {choose(current)}}
                if floating {Button{history.dismiss()}label:{Image(systemName:"xmark")}.keyboardShortcut(.cancelAction).buttonStyle(.plain)}
            }
            Picker("类别",selection:$category){
                ForEach(["全部","文字","图片","文件","收藏"],id:\.self){Text($0)}
            }.labelsHidden().pickerStyle(.segmented)
            if let issue=history.problem {Text(issue).foregroundStyle(caution)}
            if items.isEmpty {
                ContentUnavailableView(search.isEmpty ? history.enabled ? "等待下一次复制":"记录已暂停":"没有匹配项",
                                       systemImage:"doc.on.clipboard",description:Text(search.isEmpty ? "只保存开启后复制的内容":"换一个关键词试试"))
                    .frame(maxHeight:.infinity)
            } else {
                ScrollViewReader {proxy in
                    ScrollView {
                        LazyVStack(spacing:2){
                            ForEach(items){item in
                                row(item).id(item.id)
                            }
                        }
                    }.onChange(of:selected){_,id in if let id {proxy.scrollTo(id)}}
                }
            }
            Divider()
            HStack {
                Text("\(items.count) 条")
                Spacer()
                if copied != nil && !floating {Label("已复制",systemImage:"checkmark").foregroundStyle(positive)}
                if paste {Toggle("连续粘贴",isOn:$repeatPicker).toggleStyle(.checkbox)}
                Text(paste ? "回车粘贴":"回车复制")
                Button("纯文本"){if let current{choose(current,plain:true)}}.keyboardShortcut(.return,modifiers:.shift).disabled(current?.kind != .text)
                Button("收藏"){if let current{history.star(current)}}.keyboardShortcut("d",modifiers:.command).disabled(current==nil)
            }.font(.callout).foregroundStyle(quiet)
        }.padding(16).foregroundStyle(ink).buttonStyle(LedgerButton())
        .onAppear{focus=floating}
        .onChange(of:search){_,_ in selected=nil;copied=nil}
        .onChange(of:category){_,_ in selected=nil;copied=nil;focus=true}
        .onKeyPress(keys:[.upArrow,.downArrow]){key in
            let list=items
            guard !list.isEmpty else {return .ignored}
            let index=list.firstIndex{$0.id==current?.id} ?? 0
            selected=list[(index+(key.key == .upArrow ? -1:1)+list.count)%list.count].id
            return .handled
        }
    }
    private func row(_ item:Clip)->some View{
        HStack {
            Button{choose(item)} label:{
                HStack {
                    ClipThumbnail(clip:item)
                    Text(String(item.text.prefix(350))).lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading)
                    Text(stamp(item.date,Calendar.current.isDateInToday(item.date) ? "HH:mm":"M/d HH:mm")).font(.caption).foregroundStyle(quiet)
                }.contentShape(Rectangle())
            }
            Button{history.star(item)}label:{Image(systemName:item.starred ? "star.fill":"star").foregroundStyle(item.starred ? caution:quiet)}
                .help(item.starred ? "取消收藏":"收藏")
            Button {history.delete(item)}label:{Image(systemName:"trash").foregroundStyle(quiet)}.help("移除这条记录")
        }.buttonStyle(.plain).padding(.horizontal,9).frame(height:48)
            .background(current?.id==item.id ? accent.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:8))
            .onHover{if $0 {selected=item.id}}
    }
}

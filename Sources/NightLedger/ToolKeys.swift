import SwiftUI
import Carbon.HIToolbox
import LedgerCore

struct ToolBinding:Codable,Equatable {
    let key:UInt32
    let mods:UInt32
    static let allowed:[UInt32:String]=[
        0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",
        18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",25:"9",26:"7",28:"8",29:"0",31:"O",32:"U",34:"I",35:"P",37:"L",38:"J",
        40:"K",45:"N",46:"M",49:"空格",123:"←",124:"→",125:"↓",126:"↑"]
    var label:String {
        var s=""
        for (mod,name) in [(controlKey,"⌃"),(optionKey,"⌥"),(shiftKey,"⇧"),(cmdKey,"⌘")] where mods & UInt32(mod) != 0 {s+=name}
        return s+" "+(Self.allowed[key] ?? "?")
    }
    static func parse(_ event:NSEvent)->Self? {
        let key=UInt32(event.keyCode)
        let flags=event.modifierFlags
        guard allowed[key] != nil,flags.contains(.control) || flags.contains(.option),
              !(flags.contains(.command) && key==9 && !flags.contains(.control)) else {return nil}
        var mods:UInt32=0
        for (flag,value) in [(NSEvent.ModifierFlags.command,cmdKey),(.control,controlKey),(.option,optionKey),(.shift,shiftKey)] where flags.contains(flag) {
            mods |= UInt32(value)
        }
        return Self(key:key,mods:mods)
    }
}

@MainActor final class ToolKeys:ObservableObject {
    static let shared=ToolKeys()
    static let clipboard="剪贴板历史", tasks="任务管理", tools="工具箱"
    static let commands=[clipboard,tasks,tools]+Tile.allCases.map(\.rawValue)
    static let presets:[String:ToolBinding]={
        var defaults=[clipboard:ToolBinding(key:9,mods:UInt32(optionKey))]
        for (tile,key) in [(Tile.left,123),(.right,124),(.maximize,126),(.center,8),(.restore,15),(.next,125)] {
            defaults[tile.rawValue]=ToolBinding(key:UInt32(key),mods:UInt32(controlKey|optionKey))
        }
        return defaults
    }()
    @Published private(set) var bindings=[String:ToolBinding]()
    @Published private(set) var conflicts=Set<String>()
    @Published var issue:String?
    private var refs=[String:EventHotKeyRef]()
    private var handler:EventHandlerRef?
    private static let signature:OSType=0x4E4C544B
    var navigate:((Int)->Void)?
    private let defaults=UserDefaults.standard
    private let key="tools.keymap.v1"
    private init() {
        if let data=defaults.data(forKey:key),let stored=try? JSONDecoder().decode([String:ToolBinding].self,from:data){bindings=stored}
        else {bindings=[Self.clipboard:Self.presets[Self.clipboard]!]}
    }
    func start(){
        var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status=InstallEventHandler(GetApplicationEventTarget(),{_,event,_ in
            var id=EventHotKeyID()
            guard let event,GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                nil,MemoryLayout<EventHotKeyID>.size,nil,&id)==noErr,id.signature==0x4E4C544B else {return OSStatus(eventNotHandledErr)}
            let index=Int(id.id)
            DispatchQueue.main.async {ToolKeys.shared.run(index)}
            return noErr
        },1,&type,nil,&handler)
        if status==noErr {reload()} else {issue="无法注册全局快捷键，请重新启动眠迹"}
    }
    private func run(_ index:Int){
        guard Self.commands.indices.contains(index) else {return}
        let command=Self.commands[index]
        guard refs[command] != nil else {return}
        switch command {
        case Self.clipboard: if ClipboardHistory.shared.enabled {ClipboardHistory.shared.show()}
        case Self.tasks:navigate?(11)
        case Self.tools:navigate?(12)
        default:if let tile=Tile(rawValue:command){WindowLayout.shared.apply(tile)}
        }
    }
    private func register(_ command:String,_ binding:ToolBinding)->Bool {
        if command==Self.clipboard && !ClipboardHistory.shared.enabled {return true}
        guard let index=Self.commands.firstIndex(of:command),handler != nil else {return false}
        var ref:EventHotKeyRef?
        let id=EventHotKeyID(signature:Self.signature,id:UInt32(index))
        guard RegisterEventHotKey(binding.key,binding.mods,id,GetApplicationEventTarget(),0,&ref)==noErr,let ref else {return false}
        refs[command]=ref
        return true
    }
    func reload(){
        for ref in refs.values {UnregisterEventHotKey(ref)}
        refs.removeAll()
        conflicts=[]
        for (command,binding) in bindings where !register(command,binding) {conflicts.insert(command)}
    }
    func set(_ name:String,_ candidate:ToolBinding?) {
        issue=nil
        if let candidate,let other=bindings.first(where:{$0.value==candidate && $0.key != name}){
            issue="已用于「\(other.key)」，请换一个组合";return
        }
        let old=bindings[name]
        if let ref=refs.removeValue(forKey:name){UnregisterEventHotKey(ref)}
        if let candidate,!register(name,candidate) {
            if let old,!register(name,old){conflicts.insert(name)}
            issue="快捷键已被占用，保留原设置";return
        }
        bindings[name]=candidate
        conflicts.remove(name)
        defaults.set(try? JSONEncoder().encode(bindings),forKey:key)
    }
    func recommend(){
        for tile in Tile.allCases where bindings[tile.rawValue]==nil {
            if let preset=Self.presets[tile.rawValue],!bindings.values.contains(preset){
                set(tile.rawValue,preset)
                if issue != nil {return}
            }
        }
    }
}

private final class CaptureButton:NSButton {
    var command=""
    var text=""
    var listening=false
    override var acceptsFirstResponder:Bool {true}
    @objc func begin() {
        guard window?.makeFirstResponder(self)==true else {return}
        listening=true;title="按组合键…"
    }
    override func resignFirstResponder()->Bool {listening=false;title=text;return super.resignFirstResponder()}
    override func keyDown(with event:NSEvent) {
        guard listening else {super.keyDown(with:event);return}
        if event.keyCode==53 {window?.makeFirstResponder(nil);return}
        guard let value=ToolBinding.parse(event) else {
            ToolKeys.shared.issue="请按住 ⌃ 或 ⌥，搭配字母、数字、方向键或空格"
            return
        }
        window?.makeFirstResponder(nil)
        ToolKeys.shared.set(command,value)
    }
    override func performKeyEquivalent(with event:NSEvent)->Bool{
        if listening,event.type == .keyDown {keyDown(with:event);return true}
        return super.performKeyEquivalent(with:event)
    }
}

struct KeyRecorder:NSViewRepresentable {
    let command:String
    let text:String
    func makeNSView(context:Context)->NSButton {
        let button=CaptureButton()
        button.bezelStyle = .rounded
        button.target=button;button.action=#selector(CaptureButton.begin)
        return button
    }
    func updateNSView(_ nsView:NSButton,context:Context){
        guard let button=nsView as? CaptureButton else {return}
        button.command=command;button.text=text;button.toolTip="录制「"+command+"」的组合键，Esc 取消"
        if !button.listening {button.title=text}
    }
}

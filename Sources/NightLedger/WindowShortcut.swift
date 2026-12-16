import AppKit
import Carbon.HIToolbox

enum WindowShortcut: String, CaseIterable {
    case off="关闭", controlOption="⌃⌥ Tab", option="⌥ Tab", optionGrave="⌥ `"
    var code: UInt32 {UInt32(self == .optionGrave ? kVK_ANSI_Grave : kVK_Tab)}
    var modifiers: UInt32 {UInt32(self == .controlOption ? controlKey | optionKey : optionKey)}
}

// Register just the chosen shortcut and its reverse. No global keyboard event monitor.
final class SwitchHotKeys {
    private var handler: EventHandlerRef?
    private var keys=[EventHotKeyRef]()
    private static let signature: OSType=0x4E4C5753
    private func clear() {
        keys.forEach{UnregisterEventHotKey($0)}
        keys.removeAll()
    }
    func register(_ choice:WindowShortcut) -> Bool {
        clear()
        guard choice != .off else {return true}
        if handler == nil {
            var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
            let status=InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var key=EventHotKeyID()
                guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                        nil,MemoryLayout<EventHotKeyID>.size,nil,&key) == noErr,
                      key.signature==SwitchHotKeys.signature else {return OSStatus(eventNotHandledErr)}
                let step=key.id == 1 ? 1 : -1
                DispatchQueue.main.async {WindowSwitcher.shared.open(step:step)}
                return noErr
            },1,&type,nil,&handler)
            guard status==noErr else {return false}
        }
        for id:UInt32 in [1,2] {
            let mods=choice.modifiers | (id==2 ? UInt32(shiftKey):0)
            var hotkey:EventHotKeyRef?
            let result=RegisterEventHotKey(choice.code,mods,EventHotKeyID(signature:Self.signature,id:id),
                                           GetApplicationEventTarget(),0,&hotkey)
            guard result==noErr, let hotkey else {clear();return false}
            keys.append(hotkey)
        }
        return true
    }
    deinit {
        clear()
        if let handler {RemoveEventHandler(handler)}
    }
}

import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(red:Double((hex>>16)&255)/255, green:Double((hex>>8)&255)/255, blue:Double(hex&255)/255)
    }
    static func adaptive(_ light: Int, _ dark: Int) -> Self {
        Color(nsColor: NSColor(name:nil) { appearance in
            let hex = appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed:CGFloat(hex>>16)/255, green:CGFloat((hex>>8)&255)/255, blue:CGFloat(hex&255)/255, alpha:1)
        })
    }
}

let paper = Color.adaptive(0xF7F8FA,0x151B28)
let surface = Color.adaptive(0xFFFFFF,0x20293A)
let ink = Color.adaptive(0x1C2842,0xEFF2FF)
let quiet = Color.adaptive(0x526078,0xB4C1D9)
let accent = Color.adaptive(0x4559AE,0xABBCFF)
let positive = Color.adaptive(0x14705D,0x78DEBF)
let caution = Color.adaptive(0xA0441A,0xFFBE91)
let midnight = Color(hex:0x1D2947)
let frost = Color(hex:0xD3DEF8)
let peach = Color(hex:0xFFC395)
let sky = LinearGradient(colors:[Color(hex:0x233256),Color(hex:0x304577)], startPoint:.topLeading,endPoint:.bottomTrailing)

extension View {
    func panel(_ space: CGFloat = 16) -> some View {
        padding(space).frame(maxWidth:.infinity,alignment:.leading)
            .background(surface, in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).stroke(ink.opacity(0.09),lineWidth:1).allowsHitTesting(false))
    }
    func hint() -> some View {
        font(.system(size:12)).foregroundStyle(quiet).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
    }
}

struct LedgerButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:12,weight:.medium)).lineLimit(1)
            .foregroundStyle(configuration.role == .destructive ? Color.red : accent)
            .padding(.horizontal,10).frame(minHeight:28)
            .background(accent.opacity(configuration.isPressed ? 0.21 : hovered && enabled ? 0.14 : 0.08),
                        in:RoundedRectangle(cornerRadius:8))
            .contentShape(Rectangle()).opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
            .animation(reduce ? nil : .easeOut(duration:0.12),value:hovered)
    }
}

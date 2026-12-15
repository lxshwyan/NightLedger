import SwiftUI

/// Short, keyboard-accessible explanations that don't compete with the controls.
struct Explain:View {
    let title:String
    let text:String
    @State private var open=false
    init(_ title:String,_ text:String){self.title=title;self.text=text}
    var body:some View {
        Button {open.toggle()} label:{
            Image(systemName:"info.circle").frame(width:20,height:22).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(quiet).accessibilityLabel(title).help(title)
        .popover(isPresented:$open) {
            VStack(alignment:.leading,spacing:7) {
                Text(title).font(.headline)
                Text(text).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            }.padding(16).frame(width:274).foregroundStyle(.primary)
        }
    }
}

struct Stage:View {
    let symbol:String
    let label:String
    var last=false
    var body:some View {
        VStack(spacing:9){
            Image(systemName:symbol).font(.system(size:22,weight:.medium)).frame(height:26).foregroundStyle(accent)
            Text(label).font(.system(size:13,weight:.medium))
        }.frame(maxWidth:.infinity)
            .overlay(alignment:.trailing) {
                if !last { Image(systemName:"arrow.right").foregroundStyle(quiet).accessibilityHidden(true) }
            }
    }
}

struct RadioSteps:View {
    let wifi:Bool
    var body:some View {
        HStack(spacing:0) {
            Stage(symbol:"battery.75percent",label:"仅用电池时")
            Stage(symbol:wifi ? "wifi.slash":"moon.zzz",label:"合盖睡眠时关闭")
            Stage(symbol:"macbook",label:"开盖后恢复",last:true)
        }.padding(.vertical,9)
        HStack(spacing:6) {
            Text("手动关闭的"+(wifi ? " Wi-Fi ":"蓝牙")+"不会自动开启。").hint()
            Explain("什么时候执行？","眠迹运行时才生效。插电、仅锁屏或合盖后外接显示器继续工作时，眠迹不会操作。只恢复眠迹关闭的设备。")
        }
    }
}

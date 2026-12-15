import SwiftUI

/// The horizon is decorative. Only the separate report plot represents battery samples.
struct NightSky: View {
    var body: some View {
        Canvas { context, size in
            let unit = min(size.height/200, size.width/548)
            let right = size.width, bottom = size.height
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x:right + x * unit, y:bottom + y * unit)
            }
            func circle(_ at: CGPoint, _ r: CGFloat) -> Path {
                Path(ellipseIn:CGRect(x:at.x-r*unit,y:at.y-r*unit,width:2*r*unit,height:2*r*unit))
            }
            let moon = point(-107,-134)
            let bounds = Path(CGRect(origin:.zero,size:size))
            context.fill(bounds,with:.linearGradient(.init(colors:[Color(hex:0x1C2C50),Color(hex:0x394D88)]),
                                                   startPoint:.zero,endPoint:CGPoint(x:right,y:bottom)))
            context.fill(bounds,with:.radialGradient(.init(colors:[peach.opacity(0.41),peach.opacity(0.10),.clear]),
                                                   center:moon,startRadius:12*unit,endRadius:137*unit))
            for i in 0..<39 {
                let p = point(-CGFloat((i*103+13)%269),-CGFloat(86+(i*43+7)%107))
                let r = CGFloat(i%3+1)*0.34
                if hypot(p.x-moon.x,p.y-moon.y) > 34*unit {
                    context.fill(circle(p,r),with:.color(frost.opacity(i%3==0 ? 0.85:0.45)))
                }
            }
            for (x,y) in [(-207,-149),(-45,-162),(-169,-114)] {
                let p = point(CGFloat(x),CGFloat(y))
                var star = Path()
                for i in 0..<8 {
                    let a = Double(i)*Double.pi/4, k = i%2==0 ? 3.9:1.0
                    star.addLineOrMove(CGPoint(x:p.x+cos(a)*k*unit,y:p.y+sin(a)*k*unit))
                }
                star.closeSubpath()
                context.fill(star,with:.color(frost))
            }
            context.fill(circle(moon,24),with:.linearGradient(.init(colors:[Color(hex:0xFFF1D7),peach]),
                         startPoint:point(-107,-158),endPoint:point(-107,-110)))
            func ridge(_ coordinates:[(CGFloat,CGFloat)], _ color:Int) {
                var path=Path()
                for (x,y) in coordinates { path.addLineOrMove(point(x,y)) }
                path.addLine(to:point(0,2)); path.addLine(to:point(coordinates[0].0,2));path.closeSubpath()
                context.fill(path,with:.color(Color(hex:color)))
            }
            ridge([(-330,-20),(-273,-84),(-262,-78),(-215,-108),(-190,-85),(-175,-91),(-134,-59),(-90,-82),(-74,-78),(-25,-113),(0,-99)],0x58679C)
            ridge([(-332,-51),(-277,-98),(-249,-83),(-232,-85),(-170,-52),(-127,-62),(-102,-54),(-74,-59),(-19,-90),(0,-94)],0x394D7D)
            ridge([(-335,-48),(0,-48)],0x465D8D)
            for i in 0..<15 {
                let p=point(-110+CGFloat((i*7)%13),-46+CGFloat(i)*2.9)
                let w=CGFloat((i*17)%21+7)*unit
                context.fill(Path(roundedRect:CGRect(x:p.x-w/2,y:p.y,width:w,height:1.1*unit),cornerRadius:0.7),
                             with:.color(peach.opacity(0.67-Double(i)*0.035)))
            }
            ridge([(-340,-98),(-268,-67),(-249,-69),(-206,-50),(-149,-39),(-234,-27),(-264,-19),(-198,-16),(-139,0),(-90,2),(0,2)],0x253B65)
            ridge([(-178,2),(-87,-19),(-37,-29),(-69,-32),(-22,-59),(0,-69)],0x1B3055)
            for i in 0..<22 {
                let x=CGFloat((i*17)%52)
                let base=point(-x,-57+x*0.53)
                let height=(CGFloat((i*13)%21)+8)*unit
                var tree=Path()
                tree.move(to:CGPoint(x:base.x,y:base.y-height))
                tree.addLine(to:CGPoint(x:base.x+height/5,y:base.y))
                tree.addLine(to:CGPoint(x:base.x-height/5,y:base.y))
                context.fill(tree,with:.color(Color(hex:0x1B3055)))
            }
            context.fill(bounds,with:.linearGradient(.init(colors:[Color(hex:0x1D2E53),.clear]),
                                                    startPoint:point(-332,-60),endPoint:point(-156,-60)))
        }.accessibilityHidden(true)
    }
}

private extension Path {
    mutating func addLineOrMove(_ p:CGPoint) {
        if isEmpty {move(to:p)} else {addLine(to:p)}
    }
}

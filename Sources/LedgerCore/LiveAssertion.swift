import Foundation

public struct LiveAssertion:Identifiable,Equatable {
    public let id:String
    public let process:String
    public let type:String
    public let elapsed:String
    public static func parse(_ text:String)->[Self]{
        let pattern = #"(?m)^\s*pid \d+\(([^\n]+?)\):\s*\[([^\]]+)\]\s+(\d+:\d{2}:\d{2})\s+(PreventSystemSleep|PreventUserIdleSystemSleep|PreventUserIdleDisplaySleep|NoIdleSleepAssertion)\s+named:"#
        let rx=try! NSRegularExpression(pattern:pattern)
        let s=text as NSString
        return rx.matches(in:text,range:NSRange(location:0,length:s.length)).map { m in
            func field(_ i:Int)->String{s.substring(with:m.range(at:i))}
            return Self(id:field(2),process:field(1),type:field(4),elapsed:field(3))
        }.sorted{ a,b in
            let av=a.elapsed.split(separator:":").compactMap{Int($0)}, bv=b.elapsed.split(separator:":").compactMap{Int($0)}
            if av == bv {return a.process < b.process}
            return bv.lexicographicallyPrecedes(av)
        }
    }
}
public enum AwakeDuration{
    public static let choices=[15,30,60,120]
    public static func minutes(_ stored:Int)->Int{choices.contains(stored) ? stored : 30}
}

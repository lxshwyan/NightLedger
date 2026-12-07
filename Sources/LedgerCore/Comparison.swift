import Foundation

public struct ComparisonSelection:Equatable{
    public private(set) var ids=[Date]()
    public init(){}
    public mutating func toggle(_ id:Date){
        if ids.contains(id){ids.removeAll{$0==id}}else if ids.count<2{ids.append(id)}
    }
    public mutating func retain(_ valid:Set<Date>){ids.removeAll{!valid.contains($0)}}
}
public struct SleepComparison:Identifiable{
    public let earlier:Report, later:Report
    public var id:Date{later.id}
    public init?(_ a:Report,_ b:Report){
        guard a.id != b.id, a.duration>0,b.duration>0,!a.samples.isEmpty,!b.samples.isEmpty else{return nil}
        (earlier,later)=a.start<b.start ? (a,b):(b,a)
    }
    public static func lossRate(_ r:Report)->Double?{
        guard !r.sawCharger,r.duration>0,!r.samples.isEmpty else{return nil}
        return Double(r.loss)*3600/r.duration
    }
    public static func wakeRate(_ r:Report)->Double{Double(r.wakes.count)*3600/r.duration}
    public var short:Bool{min(earlier.duration,later.duration)<1800}
    public var comparableDelta:Double?{
        guard !short,let a=Self.lossRate(earlier),let b=Self.lossRate(later),a>=0,b>=0 else{return nil}
        // Subtract the displayed tenths so the summary agrees with the columns.
        return ((b*10).rounded()-(a*10).rounded())/10
    }
    // Input is the history catalog's newest-first overnight bucket.
    public static func recentNights(_ rows:[Report],calendar:Calendar = .current)->Self?{
        var first:Report?
        for r in rows where r.duration>=7200 && !r.sawCharger && !calendar.isDate(r.start,inSameDayAs:r.end){
            if let first {if !calendar.isDate(first.end,inSameDayAs:r.end){return Self(first,r)}}
            else{first=r}
        }
        return nil
    }
}

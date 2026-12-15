import Foundation

/// Keep real sample boundaries. Missing intervals are never interpolated as battery loss.
public struct ReportWindow: Equatable {
    public let from:Sample, to:Sample
    public var loss:Int {from.level-to.level}
    public var duration:TimeInterval {to.date.timeIntervalSince(from.date)}
    public var range:Range<Date>{from.date..<to.date}
    public func wakeStats(in r:Report)->(count:Int,wireless:Int,seconds:TimeInterval?) {
        // DarkWake and full wake can have the same second in pmset. Include
        // this last mark only at the end of the report, never at an interior split.
        let wakes = r.wakes.filter {
            range.contains($0.date) || (to.date == r.end && $0.date == r.end)
        }
        // A dark wake ends at the following sleep or full wake sample.
        // Older archives store timestamps but no event type on the samples.
        var cursor=1, elapsed=0.0
        var reliable=true
        for (i,wake) in r.wakes.enumerated() {
            if wake.date >= to.date {break}
            while cursor<r.samples.count && r.samples[cursor].date<wake.date {cursor+=1}
            guard cursor+1<r.samples.count,r.samples[cursor].date==wake.date else {reliable=false;break}
            let end=r.samples[cursor+1].date
            if i+1<r.wakes.count && end>from.date {
                // Sleep and the next wake can fall in the same second. They must
                // still occupy two separate positions in the ordered samples.
                let next=r.wakes[i+1].date
                if end>next || (end==next && (cursor+2>=r.samples.count || r.samples[cursor+2].date != next)) {
                    reliable=false
                }
            }
            elapsed+=max(0,min(end,to.date).timeIntervalSince(max(wake.date,from.date)))
            cursor+=2
        }
        return (wakes.count,wakes.filter(\.wireless).count,reliable ? elapsed:nil)
    }
}

public struct ReportInsights {
    public let whole:ReportWindow,peak:ReportWindow?,tail:ReportWindow?
    public init(_ r:Report){
        let s=r.samples
        whole=ReportWindow(from:s[0],to:s[s.count-1])
        guard r.duration>7200, !r.sawCharger else {peak=nil;tail=nil;return}
        // For each sampled end choose the closest observed start to two hours earlier.
        var best:ReportWindow?,last:ReportWindow?,i=0
        for end in s where end.date.timeIntervalSince(r.start)>=7200 {
            let t=end.date.addingTimeInterval(-7200)
            while i+1<s.count && s[i+1].date<=t {i+=1}
            var start=s[i]
            if i+1<s.count && s[i+1].date.timeIntervalSince(t)<t.timeIntervalSince(start.date) {start=s[i+1]}
            guard abs(start.date.timeIntervalSince(t))<=900 else{continue}
            let candidate=ReportWindow(from:start,to:end)
            if end.date==r.end {last=candidate}
            if candidate.loss>0 && (candidate.loss>(best?.loss ?? 0) ||
                (candidate.loss==best?.loss && abs(candidate.duration-7200)<abs((best?.duration ?? 0)-7200))) { best=candidate }
        }
        peak=best;tail=last
    }
}

public struct WakeDay:Identifiable{
    public let id:Date
    public let report:Report?
    /// Display seven local wake dates, leaving missing nights empty.
    public static func week(_ reports:[Report],ending:Date,calendar:Calendar = .current)->[Self]{
        let end=calendar.startOfDay(for:ending)
        let dates=(-6...0).compactMap{calendar.date(byAdding:.day,value:$0,to:end)}
        var byDate=[Date:Report]()
        for r in reports where Overview.isNight(r,calendar:calendar) {
            let day=calendar.startOfDay(for:r.end)
            guard day>=dates[0],day<=end else{continue}
            if let old=byDate[day],old.duration>=r.duration {continue}
            byDate[day]=r
        }
        return dates.map{Self(id:$0,report:byDate[$0])}
    }
}

import Foundation

public enum NightFactor: CaseIterable { case bluetooth, remote }
public struct NightGroup {
    public let nights:Int
    public let lossMedian:Double?
    public let wakeMedian:Double?
    fileprivate init(_ reports:[Report]){
        nights=reports.count
        func median(_ xs:[Double])->Double?{
            guard !xs.isEmpty else{return nil};let a=xs.sorted(),i=a.count/2
            return a.count%2==1 ? a[i]:(a[i-1]+a[i])/2
        }
        lossMedian=median(reports.compactMap(SleepComparison.lossRate))
        wakeMedian=median(reports.map(SleepComparison.wakeRate))
    }
}
public struct NightGroups {
    public let yes:NightGroup,no:NightGroup,unclassified:Int
    public init(reports:[Report],contexts:[Date:RecordContext],factor:NightFactor,calendar:Calendar = .current){
        var nights=[Date:[Report]]()
        for r in reports where r.duration>=7200 && r.duration<=24*3600 && !r.sawCharger && r.loss>=0 {
            let h=calendar.component(.hour,from:r.start), wake=calendar.component(.hour,from:r.end)
            guard (!calendar.isDate(r.start,inSameDayAs:r.end) || h<6),wake<12 else{continue}
            nights[calendar.startOfDay(for:r.end),default:[]].append(r)
        }
        var a=[Report](),b=[Report](),unknown=0
        for rows in nights.values{
            let values=rows.map{r -> (Report,Choice,Bool) in
                let c=contexts[r.id] ?? RecordContext()
                if factor == .remote {return (r,c.note.quitUU,false)}
                if c.radio != nil {return (r,.yes,c.note.radioOff == .no)}
                return (r,c.note.radioOff,false)
            }
            let tagged=values.filter{$0.1 != .unknown}
            let candidates:[Report]=tagged.map { $0.0 }
            let best=candidates.max { (a:Report,b:Report) in
                if a.duration == b.duration {return a.start>b.start}
                return a.duration<b.duration
            }
            guard let first=tagged.first,!values.contains(where:{$0.2}),tagged.allSatisfy({$0.1==first.1}),
                  let longest=best else{unknown+=1;continue}
            if first.1 == .yes {a.append(longest)} else {b.append(longest)}
        }
        yes=NightGroup(a);no=NightGroup(b);unclassified=unknown
    }
}

import Foundation

/// Compare only with earlier wake dates, including when inspecting an old report.
public struct SleepBaseline {
    public let nights:Int
    public let rate:Double
    public let typical:Double
    public init?(report:Report,history:[Report],calendar:Calendar = .current){
        guard let rate=SleepComparison.lossRate(report),rate>=0,
              WakeDay.week([report],ending:report.end,calendar:calendar).last?.report != nil,
              let previous=calendar.date(byAdding:.day,value:-1,to:calendar.startOfDay(for:report.end)) else{return nil}
        let prior=WakeDay.week(history,ending:previous,calendar:calendar).compactMap(\.report)
        let rates=prior.compactMap(SleepComparison.lossRate).filter{$0>=0}.sorted()
        guard rates.count>=3 else{return nil}
        self.rate=rate
        nights=rates.count
        typical=(rates[(nights-1)/2]+rates[nights/2])/2
    }
}

public enum SleepLossAlert {
    public static let choices=[3,5,8,10,15]
    public static func limit(_ n:Int)->Int{choices.contains(n) ? n:5}
    public static func eligible(_ r:Report,wake:Date,lastSent:Date?,threshold:Int)->Bool{
        let age=wake.timeIntervalSince(r.end)
        return r.duration>=7200 && age >= -10 && age<=120 &&
            !r.sawCharger && !r.samples.isEmpty && r.loss>=limit(threshold) && r.id != lastSent
    }
}

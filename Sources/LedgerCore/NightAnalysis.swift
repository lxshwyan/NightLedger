import Foundation

public struct NightIndex {
    public struct Day:Identifiable {
        public let id:Date
        public let report:Report?
        public let elevated:Bool
        public var notable:Bool {
            guard let r=report,!r.sawCharger else{return false}
            return elevated || r.loss>=SleepLossAlert.limit(0)
        }
    }
    public struct Profile:Identifiable {
        public let id:String
        public var nights:[Date:Int] = [:]
        public var high=0
        public var count:Int { nights.values.reduce(0,+) }
    }
    public let days:[Day]
    public let ranking:[Profile]
    public let missingLogs:Int
    public init(_ reports:[Report],now:Date=Date(),calendar:Calendar = .current) {
        let today=calendar.startOfDay(for:now)
        let dates=(-29...0).compactMap{calendar.date(byAdding:.day,value:$0,to:today)}
        var longest=[Date:Report]()
        for r in reports where r.end <= now && !r.samples.isEmpty && Overview.isNight(r,calendar:calendar) {
            let key=calendar.startOfDay(for:r.end)
            if (longest[key]?.duration ?? 0) < r.duration {longest[key]=r}
        }
        var profiles=[String:Profile](), missing=0
        days=dates.map { date in
            guard let r=longest[date] else{return Day(id:date,report:nil,elevated:false)}
            let prior=(-7 ... -1).compactMap { calendar.date(byAdding:.day,value:$0,to:date) }.compactMap{longest[$0]}
            let high=SleepBaseline(report:r,history:prior,calendar:calendar)?.elevated == true
            let day=Day(id:date,report:r,elevated:high)
            if r.events == nil {missing += 1}
            var counts=[String:Int]()
            for e in r.events ?? [] where e.isSleepRequestStart && (r.start..<r.end).contains(e.time) {
                counts[e.process,default:0] += 1
            }
            for (name,n) in counts {
                profiles[name,default:Profile(id:name)].nights[r.id]=n
                if day.notable { profiles[name]?.high += 1 }
            }
            return day
        }
        missingLogs=missing
        ranking=profiles.values.sorted {
            if $0.high != $1.high {return $0.high > $1.high}
            if $0.nights.count != $1.nights.count {return $0.nights.count > $1.nights.count}
            return $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count
        }
    }

    // An allowlist, not a redacted copy of the archive.
    public func diagnostics(version:String,events:[RuleEvent],missed:Int) throws ->Data {
        struct Summary:Encodable {
            let version:String, nights:Int, elevated:Int, missingLogs:Int, missedSleepSignals:Int
            let ruleOutcomes:[String:Int]
        }
        var counts=[String:Int]()
        for e in events { counts[e.radio.rawValue+"."+e.result.rawValue,default:0] += 1 }
        let summary=Summary(version:version,nights:days.compactMap(\.report).count,
                            elevated:days.filter(\.elevated).count,missingLogs:missingLogs,
                            missedSleepSignals:missed,ruleOutcomes:counts)
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.prettyPrinted]
        return try encoder.encode(summary)
    }
}

public enum RadioOutcome:Equatable {
    case missing, disabled, skipped, uncertain, failed, closed, restored, alreadyOn, retried
    public var confirmed:Bool {self == .restored || self == .alreadyOn || self == .retried}
    public static func evaluate(_ events:[RuleEvent],radio:RuleEvent.Radio,report r:Report)->Self {
        let a=r.start.timeIntervalSince1970, b=r.end.timeIntervalSince1970
        let records=events.filter{$0.radio == radio && $0.time >= a-60 && $0.time <= b+120}.sorted{$0.time<$1.time}
        let starts=records.filter{$0.time <= min(a+60,b-1) && [.disabled,.skipped,.unknown,.closed,.closeFailed].contains($0.result)}
        guard !starts.isEmpty else {
            return records.contains{$0.time >= a && $0.time <= b && [.retryClosed,.stillOn,.closeFailed,.restored,.alreadyOn].contains($0.result)} ? .uncertain:.missing
        }
        guard starts.count == 1,let first=starts.first else{return .uncertain}
        let row=records.filter{$0.time >= first.time && $0.time < b}
        if row.contains(where:{[.stillOn,.closeFailed].contains($0.result)}) {return .failed}
        if first.result == .disabled {return .disabled}
        if first.result == .unknown {return .uncertain}
        let retry=row.contains{$0.result == .retryClosed}
        if first.result == .skipped && !retry {return .skipped}
        let finish=records.filter{$0.time >= b-10 && $0.time > first.time && [.restored,.alreadyOn,.restoreFailed].contains($0.result)}
        if finish.contains(where:{$0.result == .restoreFailed}) {return .failed}
        guard finish.count == 1,let result=finish.first else{return finish.isEmpty ? .closed:.uncertain}
        if retry {return .retried}
        return result.result == .alreadyOn ? .alreadyOn:.restored
    }
}

public extension NightCheck {
    func followups(_ history:[Report],calendar:Calendar = .current)->[Report] {
        guard let original=history.first(where:{$0.id==reference}),original.end<=started,
              Overview.canCompare(original,calendar:calendar) else{return []}
        let nights=history.filter{$0.start>=started && Overview.canCompare($0,calendar:calendar) &&
            !calendar.isDate(original.end,inSameDayAs:$0.end)}
        let grouped=Dictionary(grouping:nights){calendar.startOfDay(for:$0.end)}
        return grouped.keys.sorted().prefix(7).compactMap{grouped[$0]?.max{$0.duration<$1.duration}}
    }
}

public struct DischargeTrend {
    private var samples:[(Date,Int)]=[]
    public init(){}
    public mutating func reset(){samples=[]}
    public mutating func add(_ level:Int,at now:Date) {
        guard (0...100).contains(level) else{reset();return}
        if let last=samples.last, now<last.0 || now.timeIntervalSince(last.0)>900 || level>last.1 {reset()}
        samples.removeAll{now.timeIntervalSince($0.0)>3600}
        if let last=samples.last,last.1==level,now.timeIntervalSince(last.0)<60 {return}
        samples.append((now,level))
    }
    public var minutes:Int? {
        guard let first=samples.first,let last=samples.last,last.1>0,first.1-last.1>=2,
              last.0.timeIntervalSince(first.0)>=600 else{return nil}
        let n=Double(last.1)*last.0.timeIntervalSince(first.0)/Double(first.1-last.1)/60
        return (1...2880).contains(n) ? Int(n.rounded()):nil
    }
}
public extension ChargingRecord {
    func minutes(to target:Int)->Int? {
        guard target<=100,target>final,let rate,rate>0,final-initial>=2 else{return nil}
        let estimate=Double(target-final)*60/rate
        return (0...1440).contains(estimate) ? max(1,Int(estimate.rounded())):nil
    }
}

public enum SceneKind:String,CaseIterable,Codable {
    case sleep, commute, work, remote, saver, custom
}
public struct SceneSettings:Codable,Equatable {
    public var bluetooth=false,wifi=false,apps=false,build=false,preflight=false,lowReminder=false
    public init(_ kind:SceneKind) {
        switch kind {
        case .sleep: bluetooth=true
        case .commute: preflight=true
        case .work: apps=true;build=true
        case .saver: lowReminder=true;preflight=true
        case .remote,.custom:break
        }
    }
    public func conflicts(kind:SceneKind,timed:Bool,hasApps:Bool)->[String] {
        var warnings=[String]()
        if kind == .remote && wifi {warnings.append("远程模式需要保留 Wi-Fi")}
        if timed && (kind == .sleep || kind == .saver || preflight) {warnings.append("请先结束限时保持唤醒")}
        if apps && !hasApps {warnings.append("请先选择防休眠应用")}
        if lowReminder && (apps || build) {warnings.append("省电提醒与自动防休眠不能同时启用")}
        return warnings
    }
}

public enum SleepAdvice:Equatable {
    case reviewRules, checkWireless(NightCheck.Step), checkRequests, compareDevices, none
    public static func choose(_ r:Report, elevated:Bool, bluetooth:RadioOutcome, wifi:RadioOutcome, hasBluetoothReceipt:Bool)->Self {
        let problems:[RadioOutcome]=[.failed,.closed,.uncertain]
        if problems.contains(bluetooth) || problems.contains(wifi) {return .reviewRules}
        guard !r.sawCharger,r.loss>0 else{return .none}
        let peak=ReportInsights(r).peak
        guard elevated || r.loss>=SleepLossAlert.limit(0) || (peak?.loss ?? 0)>=3 else{return .none}
        let marks=peak?.wakeStats(in:r).wireless ?? r.wireless
        if marks>0 {
            if !hasBluetoothReceipt && !bluetooth.confirmed && bluetooth != .skipped {return .checkWireless(.bluetooth)}
            if !wifi.confirmed && wifi != .skipped {return .checkWireless(.wifi)}
        }
        if r.events?.contains(where:{$0.isSleepRequestStart}) == true {return .checkRequests}
        return .compareDevices
    }
}

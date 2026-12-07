import Foundation

public struct Sample: Equatable, Codable { public let date: Date; public let level: Int }
public struct WakeMark: Equatable, Codable { public let date: Date; public let wireless: Bool }
public struct PowerEvent: Equatable, Codable {
    public let time: Date
    public let process: String
    public let action: String
    public let request: String
}
public struct Report: Equatable, Codable, Identifiable {
    public var id: Date { start }
    public let start: Date
    public let end: Date
    public let samples: [Sample]
    public let wakes: [WakeMark]
    public let events: [PowerEvent]?
    public let sawCharger: Bool
    public var loss: Int { samples.first!.level - samples.last!.level }
    public var duration: TimeInterval { end.timeIntervalSince(start) }
    public var wireless: Int { wakes.filter(\.wireless).count }
}
public enum SleepLog {
    // Only complete lid-sleep intervals that start on battery are reports. Maintenance
    // sleep belongs to the same interval; a full wake closes it even on AC.
    public static func parse(_ text: String) -> [Report] {
        let format = DateFormatter()
        format.locale = Locale(identifier:"en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        let rx = try! NSRegularExpression(pattern: #"^(.{25})\s+(Sleep|DarkWake|Wake|Start|Assertions)\s+(.+)$"#)
        let charge = try! NSRegularExpression(pattern: #"(?i)Using (Batt|AC)\s+\(Charge:\s*(\d{1,3})%\)"#)
        let owner = try! NSRegularExpression(pattern: #"^PID \d+\((.+?)\)\s+(\S+)\s+([A-Za-z][A-Za-z0-9_-]*)"#)
        var events = [PowerEvent]()
        var reports = [Report](), points = [Sample](), wakes = [WakeMark](), ac = false
        for line in text.split(separator:"\n") {
            let s = String(line) as NSString
            guard let m = rx.firstMatch(in:s as String,range:NSRange(location:0,length:s.length)) else { continue }
            let kind = s.substring(with:m.range(at:2)), body = s.substring(with:m.range(at:3))
            if kind == "Assertions" {
                let b = body as NSString
                if let start = points.first?.date,
                   let match = owner.firstMatch(in:body,range:NSRange(location:0,length:b.length)),
                   let at = format.date(from:s.substring(with:m.range(at:1))), at > start {
                    events.append(.init(time:at,process:b.substring(with:match.range(at:1)),action:b.substring(with:match.range(at:2)),request:b.substring(with:match.range(at:3))))
                }
                continue
            }
            if kind == "Wake" && body.hasPrefix("Requests") { continue }
            if kind == "Start" { points = []; wakes = []; continue }
            let lid = kind == "Sleep" && body.contains("'Clamshell Sleep'")
            if lid { events = []; points = []; wakes = []; ac = false }
            guard lid || !points.isEmpty else {continue}
            guard let c = charge.firstMatch(in:s as String,range:m.range(at:3)),
                  let percent = Int(s.substring(with:c.range(at:2))), (0...100).contains(percent),
                  let date = format.date(from:s.substring(with:m.range(at:1))) else {
                if kind == "Wake" { points=[]; wakes=[] }; continue
            }
            let onAC = s.substring(with:c.range(at:1)).uppercased() == "AC"
            if lid && onAC { continue }
            // An adapter attached at the final wake doesn't invalidate the preceding night.
            if kind != "Wake" && onAC { ac = true }
            if let last = points.last, date < last.date { points=[]; wakes=[]; continue }
            points.append(.init(date:date,level:percent))
            if kind == "DarkWake" { wakes.append(.init(date:date,wireless:body.localizedCaseInsensitiveContains("wifibt"))) }
            if kind == "Wake" {
                if let first = points.first, date.timeIntervalSince(first.date) >= 60 {
                    reports.append(.init(start:first.date,end:date,samples:points,wakes:wakes,events:events.filter{$0.time < date},sawCharger:ac))
                }
                points=[]; wakes=[]
            }
        }
        return reports.reversed()
    }
}

// Persist intent only for a confirmed on -> off transition. Never turn an
// already-disabled radio on merely because the machine woke up.
public enum RadioPolicy {
    public static func shouldDisable(enabled:Bool, battery:Bool, lidClosed:Bool, radioOn:Bool, owesRestore:Bool) -> Bool {
        enabled && battery && lidClosed && radioOn && !owesRestore
    }
    public static func shouldRestore(owesRestore:Bool, lidOpen:Bool) -> Bool { owesRestore && lidOpen }
}

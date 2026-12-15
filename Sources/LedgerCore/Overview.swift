import Foundation

public extension SleepBaseline {
    var elevated: Bool { rate > typical + 0.2 && rate >= typical * 1.5 }
}

public enum Overview {
    public static func isNight(_ r: Report, calendar: Calendar = .current) -> Bool {
        let morning = calendar.startOfDay(for: r.end)
        return (7200...86400).contains(r.duration) && calendar.component(.hour, from: r.end) < 12 &&
            (r.start < morning || calendar.component(.hour, from: r.start) < 6)
    }

    /// Today's longest night has priority over daytime naps. Never call an older session last night.
    public static func featured(_ history: [Report], now: Date, calendar: Calendar = .current) -> Report? {
        let eligible = history.filter { $0.end <= now }
        return eligible.filter { calendar.isDate($0.end, inSameDayAs: now) && isNight($0, calendar: calendar) }
            .max { $0.duration < $1.duration } ?? eligible.max { $0.end < $1.end }
    }

    public static func canCompare(_ r: Report, calendar: Calendar = .current) -> Bool {
        isNight(r, calendar: calendar) && !r.sawCharger && !r.samples.isEmpty && r.loss >= 0
    }

    public static func morningEligible(_ r: Report, wake: Date, last: Date?, calendar: Calendar = .current) -> Bool {
        let lag = wake.timeIntervalSince(r.end)
        return last != r.id && (-10...120).contains(lag) && isNight(r, calendar: calendar)
    }

    /// Explicit allowlist. Never copy timestamps, notes, identifiers or process names.
    public static func shareText(_ r: Report) -> String {
        let minutes = Int(r.duration / 60)
        let change = r.sawCharger ? "中途接过电，未计算耗电" :
            (r.loss == 0 ? "电量持平" : (r.loss > 0 ? "下降 " : "回升 ") + String(abs(r.loss)) + " 个百分点")
        return "眠迹 · 合盖摘要\n合盖 \(minutes / 60) 小时 \(minutes % 60) 分钟，\(change)。\n后台唤醒 \(r.wakes.count) 次，其中 \(r.wireless) 次带无线标记。"
    }
}

public struct NightCheck: Codable, Equatable {
    public enum Step: String, Codable, CaseIterable {
        case remote, bluetooth, peripherals, wifi
    }
    public let step: Step
    public let reference: Date
    public let started: Date

    public init(step: Step, reference: Date, started: Date) {
        self.step = step
        self.reference = reference
        self.started = started
    }

    /// Compare the first subsequent qualifying night. A later night must not overwrite the result.
    public func result(_ history: [Report], calendar: Calendar = .current) -> SleepComparison? {
        guard let before = history.first(where: { $0.id == reference }),
              before.end <= started, Overview.canCompare(before, calendar: calendar) else { return nil }
        let after = history.filter {
            $0.start >= started && !calendar.isDate($0.end, inSameDayAs: before.end) &&
            Overview.canCompare($0, calendar: calendar)
        }.min { $0.end < $1.end }
        return after.flatMap { SleepComparison(before, $0) }
    }
}

/// A missed notification is a clue, never proof that the machine stayed awake.
public struct LidObservation {
    private var closedAt: Date?
    private var didSleep = false
    public init() {}
    public mutating func screenOff(_ now:Date) {
        if closedAt == nil { closedAt = now }
    }
    public mutating func sleep() { didSleep=true }
    public mutating func opened(_ now:Date) -> Date? {
        defer { closedAt=nil; didSleep=false }
        guard !didSleep, let closedAt, now.timeIntervalSince(closedAt) >= 120 else {return nil}
        return closedAt
    }
}

import Foundation

public struct WeekReview {
    public let nights: Int
    public let hours: Double
    public let lossPerHour: Double?
    public let wakesPerHour: Double?
    public let largestLoss: Report?

    public init(_ days: [WakeDay]) {
        let eligible = days.compactMap(\.report).filter { !$0.sawCharger && $0.loss >= 0 }
        nights = eligible.count
        hours = eligible.reduce(0) { $0 + $1.duration } / 3600
        lossPerHour = hours > 0 ? Double(eligible.reduce(0) { $0 + $1.loss }) / hours : nil
        wakesPerHour = hours > 0 ? Double(eligible.reduce(0) { $0 + $1.wakes.count }) / hours : nil
        largestLoss = eligible.filter { $0.loss > 0 }.max { $0.loss < $1.loss }
    }
}

public extension PowerEvent {
    var isSleepRequestStart: Bool {
        ["Created", "TurnedOn"].contains(action) &&
        ["PreventSystemSleep", "PreventUserIdleSystemSleep", "MaintenanceWake",
         "InternalPreventSleep", "BackgroundTask"].contains(request)
    }
}

public extension ReportWindow {
    func mostFrequentRequest(in report: Report) -> (name: String, count: Int)? {
        var counts = [String: Int]()
        for event in report.events ?? [] where range.contains(event.time) {
            guard event.isSleepRequestStart else { continue }
            counts[event.process, default: 0] += 1
        }
        guard let first = counts.max(by: {
            $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value
        }) else { return nil }
        return (first.key, first.value)
    }
}

public enum BuildTools {
    public static func detected(in names: String) -> [String] {
        let known: Set<String> = ["xcodebuild", "swift-frontend", "swift-build", "clang", "clang++",
                                  "javac", "kotlinc", "gradle", "gradlew", "mvn", "cargo", "rustc"]
        let found = names.split(separator: "\n").map {
            ($0.trimmingCharacters(in: .whitespaces) as NSString).lastPathComponent
        }
        return known.intersection(found).sorted()
    }
}

public struct HealthSample: Codable, Equatable {
    public let date: Date
    public let capacity: Int?
    public let cycles: Int?

    public init?(date: Date, capacity: String, cycles: String) {
        self.date = date
        self.capacity = Int(capacity.filter(\.isNumber)).flatMap { (0...100).contains($0) ? $0 : nil }
        self.cycles = Int(cycles).flatMap { $0 >= 0 ? $0 : nil }
        if self.capacity == nil && self.cycles == nil { return nil }
    }

    public func adding(to samples: [Self], calendar: Calendar = .current) -> [Self] {
        let previous = samples.filter { !calendar.isDate($0.date, inSameDayAs: date) }
        return Array((previous + [self]).sorted { $0.date < $1.date }.suffix(365))
    }
}

public struct ChargingRecord: Codable, Equatable {
    public let start: Date
    public let initial: Int
    public private(set) var end: Date
    public private(set) var final: Int
    public private(set) var peakWatts: Double?
    public var rate: Double? {
        let seconds = end.timeIntervalSince(start)
        guard seconds >= 300, final >= initial else { return nil }
        return Double(final - initial) * 3600 / seconds
    }

    public init(date: Date, level: Int, watts: Double?) {
        start = date
        initial = level
        end = date
        final = level
        peakWatts = watts
    }

    public mutating func update(date: Date, level: Int, watts: Double?) {
        guard date >= end else { return }
        end = date
        final = level
        if let watts { peakWatts = max(peakWatts ?? 0, watts) }
    }

    public static func power(millivolts: Int64, milliamps: Int64) -> Double? {
        guard (1...30000).contains(millivolts), (1...20000).contains(milliamps) else { return nil }
        return Double(millivolts * milliamps) / 1_000_000
    }
}

public enum WifiPolicy {
    public static func shouldDisconnect(enabled: Bool, battery: Bool, closed: Bool?, on: Bool?, pending: Bool) -> Bool {
        enabled && battery && closed == true && on == true && !pending
    }
    public static func shouldRestore(closed: Bool?, pending: String?, interface: String?) -> Bool {
        closed == false && pending != nil && pending == interface
    }
}

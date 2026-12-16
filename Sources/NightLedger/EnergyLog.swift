import Foundation
import IOKit
import LedgerCore

final class EnergyLog: ObservableObject {
    private var trend=DischargeTrend()
    var remaining:Int? {trend.minutes}
    private let prefs = UserDefaults.standard
    @Published private(set) var health = [HealthSample]()
    @Published private(set) var history = [ChargingRecord]()
    @Published private(set) var current: ChargingRecord?
    @Published private(set) var watts: Double?

    init() {
        if let data = prefs.data(forKey:"energy.health"),
           let list = try? JSONDecoder().decode([HealthSample].self, from:data) { health = list }
        if let data = prefs.data(forKey:"energy.charging"),
           let list = try? JSONDecoder().decode([ChargingRecord].self, from:data) { history = list }
    }

    func sample(_ value: Health) {
        guard let point = HealthSample(date:Date(),capacity:value.capacity,cycles:value.cycles) else { return }
        health = point.adding(to:health)
        prefs.set(try? JSONEncoder().encode(health), forKey:"energy.health")
    }

    static func power(discharge:Bool=false) -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func number(_ key: String) -> Int64? {
            let raw = IORegistryEntryCreateCFProperty(service,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue()
            return (raw as? NSNumber)?.int64Value
        }
        guard let voltage = number("Voltage"), let current = number("InstantAmperage") ?? number("Amperage") else { return nil }
        return ChargingRecord.power(millivolts:voltage,milliamps:discharge ? (current < 0 && current >= -20000 ? -current:0):current)
    }

    func update(_ reading: BatteryReading?) {
        if let reading,!reading.external {trend.add(reading.percent,at:Date())}
        else {trend.reset()}
        guard let reading, reading.external && reading.charging else {
            if let reading, reading.external, reading.full {
                current?.update(date:Date(),level:reading.percent,watts:nil)
            }
            finish(resetTrend:false)
            return
        }
        watts = Self.power()
        if current == nil {
            current = ChargingRecord(date:Date(),level:reading.percent,watts:watts)
        } else {
            current?.update(date:Date(),level:reading.percent,watts:watts)
        }
    }

    func finish(resetTrend:Bool=true) {
        if resetTrend {trend.reset()}
        defer { current = nil; watts = nil }
        guard let record = current, record.end > record.start else { return }
        history = [record] + history.prefix(29)
        prefs.set(try? JSONEncoder().encode(history), forKey:"energy.charging")
    }

    func clear() {
        trend.reset()
        health = []
        history = []
        current = nil
        prefs.removeObject(forKey:"energy.charging")
        prefs.removeObject(forKey:"energy.health")
    }
}

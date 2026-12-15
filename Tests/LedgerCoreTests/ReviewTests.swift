import XCTest
@testable import LedgerCore

final class ReviewTests: XCTestCase {
    let base = Date(timeIntervalSince1970:23 * 3600)

    func testOnlyDisconnectOnKnownBatteryLidSleep() {
        for enabled in [true,false] {
            for battery in [true,false] {
                for lid in [true,false,nil] {
                    for on in [true,false,nil] {
                        for pending in [true,false] {
                            let decision = WifiPolicy.shouldDisconnect(enabled:enabled,battery:battery,closed:lid,on:on,pending:pending)
                            XCTAssertEqual(decision, [enabled,battery,lid,on,!pending].allSatisfy { $0 == true })
                        }
                    }
                }
            }
        }
    }

    func testRestoreRequiresTheSameInterfaceAndOpenLid() {
        XCTAssertTrue(WifiPolicy.shouldRestore(closed:false,pending:"en0",interface:"en0"))
        XCTAssertFalse(WifiPolicy.shouldRestore(closed:nil,pending:"en0",interface:"en0"))
        XCTAssertFalse(WifiPolicy.shouldRestore(closed:true,pending:"en0",interface:"en0"))
        XCTAssertFalse(WifiPolicy.shouldRestore(closed:false,pending:"en0",interface:"en2"))
        XCTAssertFalse(WifiPolicy.shouldRestore(closed:false,pending:nil,interface:nil))
    }

    func testBuildProcessNames() {
        let names = "/Applications/Xcode.app/Contents/MacOS/Xcode\njava\n /usr/bin/xcodebuild\n/usr/bin/rustc\nrustc\nmyclang\n"
        XCTAssertEqual(BuildTools.detected(in:names),["rustc","xcodebuild"])
    }

    func testDaySamplesDeduplicateAndRejectMissingData() throws {
        XCTAssertNil(HealthSample(date:base,capacity:"—",cycles:"-1"))
        let a = try XCTUnwrap(HealthSample(date:base,capacity:"91%",cycles:"210"))
        let b = try XCTUnwrap(HealthSample(date:base.addingTimeInterval(10),capacity:"90%",cycles:"211"))
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(secondsFromGMT:0)!
        XCTAssertEqual(b.adding(to:[a],calendar:cal),[b])
        XCTAssertEqual(b.capacity,90)
        XCTAssertEqual(b.cycles,211)
    }

    func testPowerAndSpeed() {
        XCTAssertNil(ChargingRecord.power(millivolts:12000,milliamps:-100))
        XCTAssertNil(ChargingRecord.power(millivolts:0,milliamps:1000))
        XCTAssertEqual(ChargingRecord.power(millivolts:12000,milliamps:2500),30)
        var record = ChargingRecord(date:base,level:21,watts:nil)
        record.update(date:base.addingTimeInterval(89),level:22,watts:35)
        XCTAssertNil(record.rate)
        record.update(date:base.addingTimeInterval(600),level:26,watts:26)
        XCTAssertEqual(record.rate,30)
        XCTAssertEqual(record.peakWatts,35)
    }

    private func night(_ day: Int,_ hours: Double,_ loss: Int,ac: Bool = false,events:[PowerEvent] = []) -> WakeDay {
        let start = base.addingTimeInterval(Double(day)*86400)
        let end = start.addingTimeInterval(hours*3600)
        let r = Report(start:start,end:end,samples:[Sample(date:start,level:90),Sample(date:end,level:90-loss)],
            wakes:[WakeMark(date:start.addingTimeInterval(30),wireless:true)],events:events,sawCharger:ac)
        return WakeDay(id:end,report:r)
    }

    func testWeeklyWeightingAndMissingNights() {
        let week = WeekReview([night(0,2,3),night(1,8,1),night(2,8,30,ac:true),night(3,5,-2)])
        XCTAssertEqual(week.nights,2)
        XCTAssertEqual(week.lossPerHour,0.4)
        XCTAssertEqual(week.wakesPerHour,0.2)
        XCTAssertEqual(week.largestLoss?.loss,3)
        XCTAssertNil(WeekReview([]).lossPerHour)
        XCTAssertNil(WeekReview([night(0,5,0)]).largestLoss)
    }

    func testDiagnosisCountsNewRequestsOnlyWithinRange() throws {
        let events = [("A","Released",10),("A","Summary",11),("B","Created",13),("B","TurnedOn",14),("C","Created",7200)]
            .map { PowerEvent(time:base.addingTimeInterval(Double($0.2)),process:$0.0,action:$0.1,request:"BackgroundTask") }
        let report = try XCTUnwrap(night(0,2,3,events:events).report)
        let top = ReportInsights(report).whole.mostFrequentRequest(in:report)
        XCTAssertEqual(top?.name,"B")
        XCTAssertEqual(top?.count,2)
    }
}

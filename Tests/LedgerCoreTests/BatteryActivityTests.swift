import XCTest
@testable import LedgerCore

final class BatteryActivityTests:XCTestCase {
    func testLowReminderAndHysteresis(){
        let n=BatteryNotice.low
        XCTAssertFalse(n.transition(level:21,external:false,limit:20,latched:false).send)
        XCTAssertTrue(n.transition(level:20,external:false,limit:20,latched:false).send)
        XCTAssertFalse(n.transition(level:18,external:false,limit:20,latched:true).send)
        XCTAssertTrue(n.transition(level:21,external:false,limit:20,latched:true).latch)
        XCTAssertFalse(n.transition(level:22,external:false,limit:20,latched:true).latch)
        XCTAssertFalse(n.transition(level:10,external:true,limit:20,latched:true).latch)
    }
    func testChargeBoundaries(){
        let n=BatteryNotice.target
        XCTAssertTrue(n.transition(level:86,external:true,limit:85,latched:false).send)
        XCTAssertTrue(n.transition(level:84,external:true,limit:85,latched:true).latch)
        XCTAssertFalse(n.transition(level:83,external:true,limit:85,latched:true).latch)
        XCTAssertFalse(n.transition(level:85,external:false,limit:85,latched:true).latch)
        XCTAssertFalse(n.transition(level:101,external:true,limit:85,latched:false).send)
        XCTAssertEqual(n.threshold(0),80);XCTAssertEqual(BatteryNotice.low.threshold(100),20)
    }
    let close="2024-02-12 23:00:00 +0800 Sleep    Entering Sleep state due to 'Clamshell Sleep' Using Batt (Charge:90%)"
    let wake="2024-02-13 09:00:00 +0800 Wake     DarkWake to FullWake Using BATT (Charge:82%)"
    func entry(_ time:String,_ text:String)->String {"2024-02-13 "+time+" +0800 Assertions   "+text}
    func testNamesActionsAndPrivacy(){
        let events=SleepLog.parse([close,entry("01:00:00","PID 123(My Desktop App) Created PreventSystemSleep \"secret path /tmp/test\""),entry("01:10:15","PID 456(Agent) Summary PreventUserIdleSystemSleep"),entry("01:11:00","Summary- [System: PrevIdle]"),entry("01:12:00","PID 123(My Desktop App) Released PreventSystemSleep"),wake].joined(separator:"\n"))[0].events!
        XCTAssertEqual(events.map(\.process),["My Desktop App","Agent","My Desktop App"])
        XCTAssertEqual(events.map(\.action),["Created","Summary","Released"])
        XCTAssertEqual(events.first?.request,"PreventSystemSleep")
        XCTAssertFalse(String(decoding:try! JSONEncoder().encode(events),as:UTF8.self).contains("secret"))
    }
    func testActivityDoesNotEscapeSleepInterval(){
        let e="PID 12(App) Summary PreventSystemSleep"
        let r=SleepLog.parse([entry("00:00:00",e),close,close.replacingOccurrences(of:"Sleep    Entering Sleep state due to 'Clamshell Sleep' Using Batt (Charge:90%)",with:"Assertions    "+e),entry("01:12:00",e),entry("09:00:00",e),wake,entry("09:30:00",e)].joined(separator:"\n"))
        XCTAssertEqual(r[0].events?.count,1);XCTAssertEqual(r[0].wakes.count,0)
    }
    func testHistoricalCacheStillLoads() throws {
        let old=Data(#"{"start":1,"end":100,"samples":[{"date":1,"level":80},{"date":100,"level":79}],"wakes":[],"sawCharger":false}"#.utf8)
        let r=try JSONDecoder().decode(Report.self,from:old)
        XCTAssertNil(r.events);XCTAssertEqual(r.loss,1)
    }
}

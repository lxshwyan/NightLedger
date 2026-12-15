import XCTest
@testable import LedgerCore

final class OverviewTests:XCTestCase {
    private var calendar:Calendar {
        var c=Calendar(identifier:.gregorian)
        c.timeZone=TimeZone(secondsFromGMT:0)!
        return c
    }

    private func session(_ day:Int, start:Double=23, hours:Double=9, loss:Int=3, ac:Bool=false) -> Report {
        let s=Date(timeIntervalSince1970:(Double(day)*24+start)*3600)
        let e=s.addingTimeInterval(hours*3600)
        return Report(start:s,end:e,samples:[Sample(date:s,level:80),Sample(date:e,level:80-loss)],
                      wakes:[WakeMark(date:s.addingTimeInterval(50),wireless:true)],
                      events:[PowerEvent(time:s,process:"Private App",action:"Created",request:"BackgroundTask")],sawCharger:ac)
    }

    func testShowTodayNightDespiteNapAndSelectionOrder() {
        let night=session(1), nap=session(2,start:13,hours:1)
        XCTAssertEqual(Overview.featured([nap,night],now:nap.end,calendar:calendar),night)
        XCTAssertEqual(Overview.featured([night,nap],now:nap.end.addingTimeInterval(86400),calendar:calendar),nap)
        XCTAssertNil(Overview.featured([night],now:night.start,calendar:calendar))
        XCTAssertNil(Overview.featured([],now:nap.end,calendar:calendar))
    }

    func testEligibilityOfSleepSessions() {
        XCTAssertFalse(Overview.canCompare(session(1,ac:true),calendar:calendar))
        XCTAssertFalse(Overview.canCompare(session(1,loss:-1),calendar:calendar))
        XCTAssertFalse(Overview.canCompare(session(1,start:13,hours:4),calendar:calendar))
        XCTAssertFalse(Overview.canCompare(session(1,hours:1.99),calendar:calendar))
        XCTAssertTrue(Overview.canCompare(session(1,start:2,hours:2,loss:0),calendar:calendar))
    }

    func testCheckSurvivesRelaunchAndIgnoresIneligibleNights() throws {
        let original=session(0), valid=session(6)
        let plan=NightCheck(step:.peripherals,reference:original.id,started:session(1).end)
        let loaded=try JSONDecoder().decode(NightCheck.self,from:JSONEncoder().encode(plan))
        XCTAssertEqual(loaded,plan)
        let ignored=[original,session(1),session(2,hours:1),session(3,ac:true),session(4,loss:-1),session(5,start:12,hours:3)]
        XCTAssertNil(loaded.result(ignored,calendar:calendar))
        XCTAssertEqual(loaded.result([session(7),valid]+ignored,calendar:calendar)?.later,valid)
        XCTAssertNil(loaded.result([valid],calendar:calendar))
    }

    func testAlertOnlyOnFreshMorningOnce() {
        let night=session(1)
        XCTAssertTrue(Overview.morningEligible(night,wake:night.end,last:nil,calendar:calendar))
        XCTAssertFalse(Overview.morningEligible(night,wake:night.end,last:night.id,calendar:calendar))
        XCTAssertFalse(Overview.morningEligible(night,wake:night.end.addingTimeInterval(121),last:nil,calendar:calendar))
        let day=session(1,start:12,hours:2)
        XCTAssertFalse(Overview.morningEligible(day,wake:day.end,last:nil,calendar:calendar))
    }

    func testBaselineNeedsThreePriorNightsAndMaterialDifference() {
        let r=session(4,loss:9), past=[session(1),session(2),session(3)]
        XCTAssertNil(SleepBaseline(report:r,history:Array(past.prefix(2)),calendar:calendar))
        XCTAssertEqual(SleepBaseline(report:r,history:past,calendar:calendar)?.elevated,true)
        XCTAssertEqual(SleepBaseline(report:session(4,loss:4),history:past,calendar:calendar)?.elevated,false)
    }

    func testSummaryNeverExportsRawEventsOrTimes() {
        let text=Overview.shareText(session(1))
        XCTAssertEqual(text,"眠迹 · 合盖摘要\n合盖 9 小时 0 分钟，下降 3 个百分点。\n后台唤醒 1 次，其中 1 次带无线标记。")
        XCTAssertFalse(Overview.shareText(session(1,ac:true)).contains("下降"))
    }

    func testLidSignalRequiresTwoMinutesWithoutSleep() {
        var observation=LidObservation()
        let start=Date(timeIntervalSince1970:0)
        observation.screenOff(start)
        XCTAssertNil(observation.opened(start.addingTimeInterval(119)))
        observation.screenOff(start)
        observation.sleep()
        XCTAssertNil(observation.opened(start.addingTimeInterval(300)))
        observation.screenOff(start)
        XCTAssertEqual(observation.opened(start.addingTimeInterval(300)),start)
        XCTAssertNil(observation.opened(start.addingTimeInterval(310)))
    }
}

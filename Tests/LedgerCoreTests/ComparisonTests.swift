import XCTest
@testable import LedgerCore

final class ComparisonTests:XCTestCase{
    var utc:Calendar{var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(secondsFromGMT:0)!;return c}
    func report(_ day:Int=1,_ hour:Int=23,hours:Double=8,endLevel:Int=72,ac:Bool=false,wakes:Int=0)->Report {
        let s=utc.date(from:.init(year:2026,month:12,day:day,hour:hour))!
        let e=s.addingTimeInterval(hours*3600)
        return Report(start:s,end:e,samples:[.init(date:s,level:80),.init(date:e,level:endLevel)],wakes:Array(repeating:.init(date:s,wireless:false),count:wakes),events:nil,sawCharger:ac)
    }
    func testSelectionLimitsAndRemoval(){
        let a=report().id,b=report(2).id,c=report(3).id;var s=ComparisonSelection()
        s.toggle(a);s.toggle(b);s.toggle(c);XCTAssertEqual(s.ids,[a,b])
        s.toggle(a);s.toggle(c);XCTAssertEqual(s.ids,[b,c]);s.retain([a,c]);XCTAssertEqual(s.ids,[c])
    }
    func testRatesAndOrder(){
        let a=report(hours:8,endLevel:64,wakes:32),b=report(2,hours:10,endLevel:65,wakes:70)
        let pair=SleepComparison(b,a)!
        XCTAssertEqual(pair.earlier.id,a.id);XCTAssertEqual(pair.later.id,b.id)
        XCTAssertEqual(pair.comparableDelta,-0.5);XCTAssertEqual(SleepComparison.wakeRate(b),7)
    }
    func testMixedPowerShowsNoBatteryComparison(){let b=report(2,ac:true);XCTAssertNil(SleepComparison.lossRate(b));XCTAssertNil(SleepComparison(report(),b)?.comparableDelta)}
    func testShortAndChargeRise(){XCTAssertNil(SleepComparison(report(),report(2,hours:0.05))?.comparableDelta);XCTAssertNil(SleepComparison(report(),report(2,endLevel:81))?.comparableDelta)}
    func testInvalidPair(){let a=report();XCTAssertNil(SleepComparison(a,a));XCTAssertNil(SleepComparison(a,report(2,hours:0)))}
    func testRecentNightsExcludeIneligibleAndSameWakeDay(){
        let first=report(5), duplicate=report(5,21),earlier=report(2)
        XCTAssertNil(SleepComparison.recentNights([first,duplicate],calendar:utc))
        let pair=SleepComparison.recentNights([report(7,23,hours:1.5),report(6,23,ac:true),first,duplicate,report(4,12,hours:3),earlier],calendar:utc)
        XCTAssertEqual(pair?.later.id,first.id);XCTAssertEqual(pair?.earlier.id,earlier.id)
    }
}

extension ComparisonTests {
    func testBaselineUsesEarlierCalendarWeekOnly(){
        let target=report(10)
        let history=[report(2,endLevel:40),report(3,endLevel:80),report(5,endLevel:72),
                     report(8,endLevel:64),report(9,endLevel:56),target,report(11,endLevel:40)]
        let b=SleepBaseline(report:target,history:history,calendar:utc)
        XCTAssertEqual(b?.nights,4);XCTAssertEqual(b?.typical,1.5);XCTAssertEqual(b?.rate,1)
    }
    func testBaselineNeverUsesMixedPowerGainOrSameNightTwice(){
        let history=[report(2),report(2,22),report(3,ac:true),report(4,endLevel:81),report(5)]
        XCTAssertNil(SleepBaseline(report:report(6),history:history,calendar:utc))
        XCTAssertNil(SleepBaseline(report:report(6,ac:true),history:[report(),report(2),report(3)],calendar:utc))
        XCTAssertNil(SleepBaseline(report:report(6,12,hours:2),history:[report(),report(2),report(3)],calendar:utc))
    }
    func testSleepLossAlertThresholdAndDuplicateWake(){
        let r=report(endLevel:75)
        XCTAssertTrue(SleepLossAlert.eligible(r,wake:r.end.addingTimeInterval(5),lastSent:nil,threshold:5))
        XCTAssertFalse(SleepLossAlert.eligible(r,wake:r.end,lastSent:nil,threshold:8))
        XCTAssertFalse(SleepLossAlert.eligible(r,wake:r.end,lastSent:r.id,threshold:5))
        XCTAssertFalse(SleepLossAlert.eligible(r,wake:r.end.addingTimeInterval(121),lastSent:nil,threshold:5))
        XCTAssertEqual(SleepLossAlert.limit(0),5)
    }
    func testSleepLossAlertExcludesShortMixedAndRising(){
        for r in [report(hours:1),report(ac:true),report(endLevel:82)]{
            XCTAssertFalse(SleepLossAlert.eligible(r,wake:r.end,lastSent:nil,threshold:3))
        }
    }
}

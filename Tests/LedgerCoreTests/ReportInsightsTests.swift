import XCTest
@testable import LedgerCore

final class ReportInsightsTests:XCTestCase{
    var cal:Calendar{var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(secondsFromGMT:0)!;return c}
    let start=Date(timeIntervalSince1970:23*3600)
    func report(_ points:[(Int,Int)],wake:[Int]=[],ac:Bool=false,offset:Int=0)->Report{
        func d(_ n:Int)->Date {start.addingTimeInterval(TimeInterval(n+offset))}
        let s=points.map{Sample(date:d($0.0),level:$0.1)}
        return Report(start:s.first!.date,end:s.last!.date,samples:s,wakes:wake.map{WakeMark(date:d($0),wireless:true)},events:nil,sawCharger:ac)
    }
    func testPeakAndTailUseActualSamples(){
        let r=report([(0,94),(7200,90),(9000,89),(14400,88),(16500,87)])
        let x=ReportInsights(r)
        XCTAssertEqual(x.peak?.loss,4);XCTAssertEqual(x.tail?.duration,7500)
        XCTAssertEqual(x.tail?.loss,2)
    }
    func testNoInventedPeak(){
        XCTAssertNil(ReportInsights(report([(0,98),(9800,92)])).tail)
        XCTAssertNil(ReportInsights(report([(0,98),(7200,92),(9000,92)],ac:true)).peak)
        XCTAssertNil(ReportInsights(report([(0,98),(7200,98),(14400,98)])).peak)
        XCTAssertNil(ReportInsights(report([(0,98),(1200,94)])).tail)
    }
    func testWakeIntervalsAndBoundary(){
        let r=report([(0,50),(100,50),(145,50),(7200,49),(7210,49),(14400,48)],wake:[100,7200])
        let x=ReportInsights(r)
        XCTAssertEqual(x.whole.wakeStats(in:r).seconds,55)
        XCTAssertEqual(x.tail?.wakeStats(in:r).seconds,10)
        XCTAssertEqual(x.tail?.wakeStats(in:r).count,1)
        XCTAssertEqual(x.tail?.wakeStats(in:r).wireless,1)
    }
    func testSeparateSleepAndNextWakeInSameSecond(){
        let r=report([(0,60),(20,59),(41,59),(41,59),(64,59),(18000,58)],wake:[20,41])
        XCTAssertEqual(ReportInsights(r).whole.wakeStats(in:r).seconds,44)
    }
    func testFinalWakeTimestampIsCountedOnce() {
        let r=report([(0,58),(7200,57),(7210,57),(14400,55),(14400,55)],wake:[7200,14400])
        let x=ReportInsights(r)
        let first=ReportWindow(from:r.samples[0],to:r.samples[1])
        XCTAssertEqual(first.wakeStats(in:r).count,0)
        XCTAssertEqual(x.whole.wakeStats(in:r).count,2)
        XCTAssertEqual(x.whole.wakeStats(in:r).wireless,2)
        XCTAssertEqual(x.whole.wakeStats(in:r).seconds,10)
        XCTAssertEqual(x.tail?.wakeStats(in:r).count,2)
    }
    func testUnpairedWakeIsUnknown(){
        let r=report([(0,50),(200,50),(300,50),(7200,48)],wake:[200,300])
        XCTAssertNil(ReportInsights(r).whole.wakeStats(in:r).seconds)
    }
    func testWeekUsesLongestAndPreservesMissingDays(){
        let a=report([(0,50),(10000,49)]),b=report([(0,50),(17000,48)],offset:3600)
        let days=WakeDay.week([a,b],ending:b.end,calendar:cal)
        XCTAssertEqual(days.count,7);XCTAssertEqual(days.last?.report?.id,b.id)
        XCTAssertEqual(days.filter{$0.report==nil}.count,6)
    }
}

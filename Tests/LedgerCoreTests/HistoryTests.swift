import XCTest
@testable import LedgerCore

final class HistoryTests:XCTestCase{
    var cal:Calendar{var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(secondsFromGMT:8*3600)!;return c}
    func row(_ d:Date,_ duration:TimeInterval,_ end:Int=70,_ ac:Bool=false)->Report{
        let t=d.addingTimeInterval(duration)
        return Report(start:d,end:t,samples:[.init(date:d,level:80),.init(date:t,level:end)],wakes:[],events:nil,sawCharger:ac)
    }
    func testEmptyAndClampedPages(){
        XCTAssertEqual(HistoryPage(count:0,requested:4).range,0..<0)
        XCTAssertEqual(HistoryPage(count:18,requested:55).range,12..<18)
        XCTAssertEqual(HistoryPage(count:19,requested:55).range,18..<19)
        XCTAssertEqual(HistoryPage(count:20,requested:-1).index,0)
    }
    func testLocalMidnightAndStartDate(){
        let night=cal.date(from:.init(year:2026,month:12,day:6,hour:23,minute:53))!
        let next=night.addingTimeInterval(7200)
        let c=HistoryCatalog([row(next,1800),row(night,9*3600)],calendar:cal)
        XCTAssertEqual(c.rows(.all,day:nil).map(\.start),[next,night])
        XCTAssertEqual(c.rows(.overnight,day:night).map(\.start),[night]);XCTAssertTrue(c.rows(.overnight,day:next).isEmpty)
    }
    func testLossFilterSkipsFlatGainsAndCharger(){
        let d=Date()
        let c=HistoryCatalog([row(d,600),row(d.addingTimeInterval(700),600,80),row(d.addingTimeInterval(1400),600,81),row(d.addingTimeInterval(2100),600,68,true)])
        XCTAssertEqual(c.rows(.loss,day:nil).map(\.start),[d])
    }
    func testTenThousandRowsPageCoverage(){
        let d=Date(timeIntervalSinceReferenceDate:780000000)
        let rows=(0..<10000).map{row(d.addingTimeInterval(Double($0*1800)),600)}
        let c=HistoryCatalog(rows,calendar:cal), ordered=c.rows(.all,day:nil)
        XCTAssertEqual(ordered.first?.id, rows.last?.id)
        var ids=Set<Date>()
        for i in 0..<HistoryPage(count:ordered.count,requested:0).pages{let page=HistoryPage(count:ordered.count,requested:i);XCTAssertLessThanOrEqual(page.range.count,6);ids.formUnion(ordered[page.range].map(\.id))}
        XCTAssertEqual(ids.count,10000);XCTAssertEqual(c.rows(.all,day:d.addingTimeInterval(-86400)).count,0)
    }
}

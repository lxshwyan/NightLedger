import XCTest
@testable import LedgerCore

final class NightAnalysisTests:XCTestCase {
    private var cal:Calendar {
        var c=Calendar(identifier:.gregorian)
        c.timeZone=TimeZone(secondsFromGMT:0)!
        return c
    }
    private func night(_ date:Int,_ loss:Int=2,ac:Bool=false,wireless:Bool=true,hours:Double=8)->Report {
        let a=Date(timeIntervalSince1970:Double(date)*86400)
        let b=a.addingTimeInterval(hours*3600)
        let events=["Created","TurnedOn","Released"].map{
            PowerEvent(time:a.addingTimeInterval(100),process:"Confidential App",action:$0,request:"BackgroundTask")
        }
        return Report(start:a,end:b,samples:[Sample(date:a,level:90),Sample(date:b,level:90-loss)],
                      wakes:wireless ? [WakeMark(date:a.addingTimeInterval(300),wireless:true)]:[],events:events,sawCharger:ac)
    }
    func testCalendarAndRequests(){
        let rows=[night(1),night(2),night(3),night(4,15),night(4,1,hours:3),night(5,14,ac:true),night(7)]
        let index=NightIndex(rows,now:night(6).end,calendar:cal)
        XCTAssertEqual(index.days.count,30)
        XCTAssertNil(index.days.last?.report)
        XCTAssertEqual(index.days.compactMap(\.report).count,5)
        XCTAssertEqual(index.days.filter(\.elevated).first?.report?.loss,15)
        XCTAssertEqual(index.ranking.first?.count,10)
        XCTAssertEqual(index.ranking.first?.high,1)
    }
    func testDiagnosticsOnlyExportsAggregates()throws{
        let r=night(20)
        let index=NightIndex([r],now:r.end,calendar:cal)
        let data=try index.diagnostics(version:"3.0.0",events:[RuleEvent(.wifi,.restoreFailed,at:r.start)],missed:1)
        let result=try XCTUnwrap(try JSONSerialization.jsonObject(with:data) as? [String:Any])
        XCTAssertEqual(Set(result.keys),["version","nights","elevated","missingLogs","missedSleepSignals","ruleOutcomes"])
        XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("Confidential"))
        XCTAssertEqual(result["ruleOutcomes"] as? [String:Int],["wifi.restoreFailed":1])
    }
    func testRadioEvidence(){
        let r=night(1)
        let start=RuleEvent(.bluetooth,.closed,at:r.start)
        let end=RuleEvent(.bluetooth,.alreadyOn,at:r.end)
        func outcome(_ e:[RuleEvent])->RadioOutcome {RadioOutcome.evaluate(e,radio:.bluetooth,report:r)}
        XCTAssertEqual(outcome([]),.missing)
        XCTAssertEqual(outcome([start]),.closed)
        XCTAssertEqual(outcome([end]),.uncertain)
        XCTAssertEqual(outcome([end,start]),.alreadyOn)
        XCTAssertEqual(outcome([start,start,end]),.uncertain)
        XCTAssertEqual(outcome([start,.init(.bluetooth,.stillOn,at:r.start.addingTimeInterval(180)),end]),.failed)
        XCTAssertEqual(outcome([start,.init(.bluetooth,.retryClosed,at:r.start.addingTimeInterval(180)),end]),.retried)
        XCTAssertEqual(outcome([.init(.bluetooth,.skipped,at:r.start)]),.skipped)
        XCTAssertEqual(outcome([.init(.bluetooth,.disabled,at:r.start)]),.disabled)
        XCTAssertEqual(outcome([.init(.wifi,.closed,at:r.start)]),.missing)
    }
    func testNoInferenceFromWirelessFlagAlone(){
        func propose(_ r:Report,high:Bool=true,bt:RadioOutcome = .missing)->SleepAdvice {
            SleepAdvice.choose(r,elevated:high,bluetooth:bt,wifi:.disabled,hasBluetoothReceipt:false)
        }
        XCTAssertEqual(propose(night(1),high:false),.none)
        XCTAssertEqual(propose(night(1,0)),.none)
        XCTAssertEqual(propose(night(1,9,ac:true)),.none)
        XCTAssertEqual(propose(night(1,8)),.checkWireless(.bluetooth))
        XCTAssertEqual(propose(night(1,8),bt:.restored),.checkWireless(.wifi))
        XCTAssertEqual(propose(night(1,8),bt:.closed),.reviewRules)
        XCTAssertEqual(propose(night(1,8,wireless:false)),.checkRequests)
    }
    func testOneFollowupPerDay(){
        let reference=night(1)
        let plan=NightCheck(step:.wifi,reference:reference.id,started:reference.end)
        let rows=[reference,night(2,8,ac:true),night(3,-1),night(4,hours:3)]+(4...12).map{night($0)}
        let result=plan.followups(rows.reversed(),calendar:cal)
        XCTAssertEqual(result.count,7)
        XCTAssertEqual(result.first,night(4))
        XCTAssertEqual(result.last,night(10))
    }
    func testSceneConflicts(){
        var s=SceneSettings(.remote)
        XCTAssertFalse(s.wifi)
        s.wifi=true
        XCTAssertFalse(s.conflicts(kind:.remote,timed:false,hasApps:true).isEmpty)
        XCTAssertTrue(SceneSettings(.work).conflicts(kind:.work,timed:false,hasApps:true).isEmpty)
        XCTAssertFalse(SceneSettings(.work).conflicts(kind:.work,timed:false,hasApps:false).isEmpty)
        XCTAssertFalse(SceneSettings(.sleep).conflicts(kind:.sleep,timed:true,hasApps:true).isEmpty)
        XCTAssertFalse(SceneSettings(.saver).conflicts(kind:.saver,timed:true,hasApps:false).isEmpty)
    }
    func testDischargeRejectsBreaks(){
        var t=DischargeTrend()
        let a=Date()
        t.add(82,at:a)
        t.add(81,at:a.addingTimeInterval(200))
        XCTAssertNil(t.minutes)
        t.add(80,at:a.addingTimeInterval(600))
        XCTAssertEqual(t.minutes,400)
        t.add(81,at:a.addingTimeInterval(630))
        XCTAssertNil(t.minutes)
        t.add(60,at:a.addingTimeInterval(2000))
        XCTAssertNil(t.minutes)
        t.reset()
        XCTAssertNil(t.minutes)
    }
    func testChargingTime(){
        let a=Date()
        var s=ChargingRecord(date:a,level:60,watts:nil)
        s.update(date:a.addingTimeInterval(250),level:62,watts:nil)
        XCTAssertNil(s.minutes(to:80))
        s.update(date:a.addingTimeInterval(600),level:65,watts:nil)
        XCTAssertEqual(s.minutes(to:80),30)
        XCTAssertNil(s.minutes(to:65))
        XCTAssertNil(s.minutes(to:101))
    }
    func testAbsoluteLossWithoutBaselineIsNotAPersonalComparison(){
        let first=night(8,10)
        let index=NightIndex([first],now:first.end,calendar:cal)
        XCTAssertEqual(index.days.filter(\.notable).count,1)
        XCTAssertEqual(index.days.filter(\.elevated).count,0)
        XCTAssertEqual(index.ranking.first?.high,1)
        XCTAssertEqual(SleepAdvice.choose(first,elevated:false,bluetooth:.disabled,wifi:.missing,hasBluetoothReceipt:false),.checkWireless(.bluetooth))
    }
    func testThirtyLocalDatesExcludeOldAndFutureRecords(){
        let r=night(35)
        let rows=[night(5),night(6),r,night(36)]
        let index=NightIndex(rows,now:r.end,calendar:cal)
        XCTAssertEqual(index.days.compactMap(\.report),[night(6),r])
        XCTAssertEqual(index.ranking.first?.nights.count,2)
    }
    func testLateRestoreIsNotSuccess(){
        let r=night(1)
        let on=RuleEvent(.wifi,.restored,at:r.end.addingTimeInterval(121))
        let off=RuleEvent(.wifi,.closed,at:r.start)
        XCTAssertEqual(RadioOutcome.evaluate([off,on],radio:.wifi,report:r),.closed)
        let skip=RuleEvent(.wifi,.disabled,at:r.end.addingTimeInterval(15))
        XCTAssertEqual(RadioOutcome.evaluate([skip],radio:.wifi,report:r),.missing)
    }
}

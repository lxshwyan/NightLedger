import XCTest
@testable import LedgerCore

final class LidRadioSessionTests:XCTestCase{
    func testSleepOffThenClosedWakeOnAfterOpenOn(){
        var s=LidRadioSession()
        XCTAssertEqual(s.begin(current:false,lastOpen:true,owed:false),.alreadyOff)
        XCTAssertEqual(s.resumed(current:false),.none)
        XCTAssertEqual(s.resumed(current:true),.retry)
        XCTAssertEqual(s.resumed(current:true),.stillOn)
        XCTAssertEqual(s.resumed(current:true),.none)
    }
    func testManualOffAndUnknownHistoryAreObservationOnly(){
        for prior in [false,nil] as [Bool?]{
            var s=LidRadioSession()
            XCTAssertEqual(s.begin(current:false,lastOpen:prior,owed:false),.alreadyOff)
            XCTAssertEqual(s.resumed(current:true),.observeOnly)
            XCTAssertEqual(s.resumed(current:true),.none)
        }
    }
    func testDoNotActOutsideSessionAndResetAtOpen(){
        var s=LidRadioSession();XCTAssertEqual(s.resumed(current:true),.none)
        XCTAssertEqual(s.begin(current:true,lastOpen:true,owed:false),.close)
        XCTAssertEqual(s.begin(current:true,lastOpen:true,owed:false),.none)
        XCTAssertEqual(s.resumed(current:true),.retry);s.end()
        XCTAssertEqual(s.resumed(current:true),.none)
        XCTAssertEqual(s.begin(current:false,lastOpen:false,owed:false),.alreadyOff)
        XCTAssertEqual(s.resumed(current:true),.observeOnly)
    }
    func testPriorRestoreDebtNeverCreatesSecondInitialAction(){
        var s=LidRadioSession()
        XCTAssertEqual(s.begin(current:false,lastOpen:nil,owed:true),.none)
        XCTAssertEqual(s.resumed(current:true),.retry)
        XCTAssertEqual(s.resumed(current:nil),.none)
    }
    func testMissingPowerReadingIsNotAConfirmedAction(){
        var s=LidRadioSession();XCTAssertEqual(s.begin(current:nil,lastOpen:nil,owed:false),.unknown)
        XCTAssertEqual(s.resumed(current:nil),.none);XCTAssertEqual(s.resumed(current:true),.observeOnly)
    }
    func testConflictingInterfacesAreReportedOncePerSession(){
        var s=LidRadioSession();XCTAssertFalse(s.firstDisagreement())
        _=s.begin(current:false,lastOpen:true,owed:false)
        XCTAssertTrue(s.firstDisagreement());XCTAssertFalse(s.firstDisagreement())
        XCTAssertEqual(s.resumed(current:true),.retry)
        s.end();XCTAssertFalse(s.firstDisagreement())
    }
}

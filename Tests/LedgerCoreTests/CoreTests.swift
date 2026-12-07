import XCTest
@testable import LedgerCore
final class CoreTests:XCTestCase {
 let lid="2024-02-12 23:00:00 +0800 Sleep     Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:90%)"
 let dark="2024-02-13 01:00:00 +0800 DarkWake    DarkWake from Deep Idle due to wifibt SMC/ Using BATT (Charge:87%)"
 let end="2024-02-13 09:00:00 +0800 Wake     DarkWake to FullWake from Deep Idle due to Notification Using AC (Charge:82%)"
 func testOvernight(){let r=SleepLog.parse([lid,dark,end].joined(separator:"\n")).first!;XCTAssertEqual(r.loss,8);XCTAssertEqual(r.duration,36000);XCTAssertEqual(r.wireless,1);XCTAssertEqual(r.wakes.count,1);XCTAssertFalse(r.sawCharger)}
 func testScheduledWakeIsNotARealWake(){
 let request="2024-02-13 00:59:59 +0800 Wake Requests       \t[process=powerd request=Maintenance]"
 XCTAssertEqual(SleepLog.parse([lid,request,dark,end].joined(separator:"\n")).first?.wakes.count,1)
 }
 func testIncomplete(){XCTAssertTrue(SleepLog.parse([lid,dark].joined(separator:"\n")).isEmpty)}
 func testStartAC(){XCTAssertTrue(SleepLog.parse([lid.replacingOccurrences(of:"Using Batt",with:"Using AC"),dark,end].joined(separator:"\n")).isEmpty)}
 func testIntermediateAC(){XCTAssertTrue(SleepLog.parse([lid,dark.replacingOccurrences(of:"Using BATT",with:"Using AC"),end].joined(separator:"\n")).first!.sawCharger)}
 func testReboot(){XCTAssertTrue(SleepLog.parse([lid,"2024-02-13 06:00:00 +0800 Start    powerd process started",end].joined(separator:"\n")).isEmpty)}
 func testNoInventedDays(){XCTAssertTrue(SleepLog.parse([dark,end].joined(separator:"\n")).isEmpty)}
 func testRadioPolicy(){for mask in 0..<32 {let b=(0..<5).map{(mask & (1 << $0)) != 0};XCTAssertEqual(RadioPolicy.shouldDisable(enabled:b[0],battery:b[1],lidClosed:b[2],radioOn:b[3],owesRestore:b[4]),mask==15)}
 XCTAssertFalse(RadioPolicy.shouldRestore(owesRestore:false,lidOpen:true));XCTAssertFalse(RadioPolicy.shouldRestore(owesRestore:true,lidOpen:false));XCTAssertTrue(RadioPolicy.shouldRestore(owesRestore:true,lidOpen:true))}
}

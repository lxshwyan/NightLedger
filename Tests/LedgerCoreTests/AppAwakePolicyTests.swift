import XCTest
@testable import LedgerCore

final class AppAwakePolicyTests:XCTestCase{
    let now=Date(timeIntervalSince1970:100)
    func state(_ enabled:Bool=true,_ apps:[String]=["x","y"],mode:AppMatchMode = .running,external:Bool?=true,awake:Bool=true,pause:Date?=nil,running:Set<String>=["x"],front:String?="z")->AppAwakeState {
        AppAwakePolicy.state(enabled:enabled,apps:apps,mode:mode,external:external,awake:awake,pausedUntil:pause,now:now,running:running,frontmost:front)
    }
    func testOptInAndSelection(){XCTAssertEqual(state(false),.off);XCTAssertEqual(state(true,[]),.noApps)}
    func testExternalPowerRequired(){XCTAssertEqual(state(external:nil),.awaitingPower);XCTAssertEqual(state(external:false),.awaitingPower)}
    func testSleepReleases(){XCTAssertEqual(state(awake:false),.sleeping)}
    func testRunningMatches(){XCTAssertEqual(state(running:["z","y","x"]),.matched(["x","y"]));XCTAssertEqual(state(running:["y"]),.matched(["y"]));XCTAssertEqual(state(running:[]),.waiting)}
    func testFocusRequired(){XCTAssertEqual(state(mode:.frontmost),.waiting);XCTAssertEqual(state(mode:.frontmost,front:"x"),.matched(["x"]));XCTAssertEqual(state(mode:.frontmost,front:nil),.waiting)}
    func testPauseExpiry(){XCTAssertEqual(state(pause:now.addingTimeInterval(2)),.paused);XCTAssertEqual(state(pause:now),.matched(["x"]));XCTAssertEqual(state(external:false,pause:now),.awaitingPower)}
}

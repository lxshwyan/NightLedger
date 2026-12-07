import XCTest
@testable import LedgerCore

final class QuickTests:XCTestCase{
    func testLiveSleepRequests(){
        let text="""
        PreventSystemSleep              0
        Listed by owning process:
           pid 23(Agent): [0x30] 12:09:01 PreventUserIdleSystemSleep named: "private"
           pid 50(Browser With Spaces): [0x10] 603:20:48 NoIdleSleepAssertion named: "Active Content"
           pid 12(WindowServer): [0x42] 00:00:00 UserIsActive named: "unrelated"
           pid 37(Tool): [0x11] 01:05:11 PreventUserIdleDisplaySleep named: "display"
           pid 10(Tool): [0x12] 00:00:12 PreventSystemSleep named: "system"
        Kernel Assertions: 0x100=MAGICWAKE
        """
        let rows=LiveAssertion.parse(text);XCTAssertEqual(rows.map(\.process),["Browser With Spaces","Agent","Tool","Tool"])
        XCTAssertEqual(Set(rows.map(\.id)).count,4);XCTAssertEqual(rows.first?.elapsed,"603:20:48")
    }
    func testEmptySnapshot(){XCTAssertTrue(LiveAssertion.parse("No kernel assertions.").isEmpty)}
    func testDurationBounds(){XCTAssertEqual(AwakeDuration.minutes(0),30);XCTAssertEqual(AwakeDuration.minutes(120),120);XCTAssertEqual(AwakeDuration.minutes(-1),30)}
}

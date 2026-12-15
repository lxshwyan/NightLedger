import XCTest
@testable import LedgerCore

final class ReleaseTests:XCTestCase {
    private let checksum="ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    private func row(_ version:String, beta:Bool=false,draft:Bool=false) -> String {
        let name="NightLedger-\(version)-macOS-arm64.dmg"
        return """
        {"tag_name":"v\(version)","prerelease":\(beta),"draft":\(draft),"assets":[
        {"name":"\(name)","size":3,"state":"uploaded","digest":"sha256:\(checksum)",
         "browser_download_url":"\(ReleaseFeed.repository)/releases/download/v\(version)/\(name)"}]}
        """
    }
    private func latest(_ rows:[String],_ previews:Bool=true,_ current:String="1.9.0") throws -> ReleaseFeed.Package? {
        try ReleaseFeed.latest(Data(("["+rows.joined(separator:",")+"]").utf8),current:current,previews:previews,architecture:"arm64")
    }
    func testVersionOrderAndChannels() throws {
        let rows=[row("1.10.0"),row("1.9.8"),row("3.0.0",draft:true),row("2.0.0",beta:true),row("3.0.bad")]
        XCTAssertEqual(try latest(rows)?.version,"2.0.0")
        XCTAssertEqual(try latest(rows,false)?.version,"1.10.0")
        XCTAssertNil(try latest(rows,true,"2.0.0"))
        XCTAssertNil(try latest(rows,false,"2.1.0"))
        XCTAssertThrowsError(try latest([row("2.0.0",beta:true)],false))
    }
    func testRejectsUnsupportedAssets() {
        let valid=row("2.0.0")
        for (field,replacement) in [("github.com","example.com"),("arm64","x86_64"),("uploaded","open"),("digest","missing"),(checksum,"bad")] {
            XCTAssertThrowsError(try latest([valid.replacingOccurrences(of:field,with:replacement)]))
        }
    }
    func testChecksumAndSize() throws {
        let pkg=try XCTUnwrap(latest([row("2.0.0")]))
        XCTAssertTrue(pkg.matches(Data("abc".utf8)))
        XCTAssertFalse(pkg.matches(Data("abd".utf8)))
        XCTAssertFalse(pkg.matches(Data("ab".utf8)))
    }
    func testRuleTraceLimitsAndErasure() throws {
        let date=Date()
        var trace=RuleTrace()
        for _ in 0...512 {trace.record(.wifi,.disabled,at:date)}
        XCTAssertEqual(trace.events.count,512)
        let next=date.addingTimeInterval(9*86400)
        trace.record(.bluetooth,.closed,at:next)
        trace.record(.bluetooth,.alreadyOn,at:next.addingTimeInterval(7200))
        let decoded=try JSONDecoder().decode(RuleTrace.self,from:JSONEncoder().encode(trace))
        XCTAssertEqual(decoded.events.map(\.result),[.closed,.alreadyOn])
        trace.remove(start:next,end:next.addingTimeInterval(7200))
        XCTAssertTrue(trace.events.isEmpty)
    }
}

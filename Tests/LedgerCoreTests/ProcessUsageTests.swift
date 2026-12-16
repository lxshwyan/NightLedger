import XCTest
@testable import LedgerCore

final class ProcessUsageTests:XCTestCase {
    private let base="/Applications/Example.app"
    private func sample(_ pid:Int32,_ path:String="Contents/MacOS/Example",parent:Int32=1,start:UInt64=1,ticks:UInt64=80,time:UInt64=100)->ProcessSample {
        ProcessSample(pid:pid,start:start,parent:parent,path:path.hasPrefix("/") ? path:base+"/"+path,
                      name:(path as NSString).lastPathComponent,bytes:100,ticks:ticks,time:time)
    }
    private func app(_ pid:Int32)->ProcessApp {
        ProcessApp(pid:pid,name:"微信",bundle:"test.WeChat",directory:base,executable:base+"/Contents/MacOS/Example",regular:true)
    }
    func testSingleCoreAndFirstSample(){
        XCTAssertNil(sample(3).cpu(since:nil))
        XCTAssertEqual(sample(3,ticks:230,time:200).cpu(since:sample(3)),150)
        XCTAssertEqual(sample(3,ticks:80,time:200).cpu(since:sample(3)),0)
        XCTAssertNil(sample(3,ticks:40,time:200).cpu(since:sample(3)))
        XCTAssertNil(sample(3).cpu(since:sample(3)))
    }
    func testTimeoutRequiresRecheckAndRecovers(){
        let first=AppResponse(previous:.responsive,result:.timedOut)
        XCTAssertEqual(first,.retrying)
        let second=AppResponse(previous:first,result:.timedOut)
        XCTAssertEqual(second,.suspectedHang)
        XCTAssertEqual(AppResponse(previous:second,result:.timedOut),.suspectedHang)
        XCTAssertEqual(AppResponse(previous:second,result:.responded),.responsive)
    }
    func testUnsupportedOrInterruptedProbeIsNotAHang(){
        let missing=AppResponse(previous:.retrying,result:.unavailable)
        XCTAssertEqual(missing,.unknown)
        XCTAssertEqual(AppResponse(previous:missing,result:.timedOut),.retrying)
        XCTAssertEqual(AppResponse(previous:nil,result:.timedOut),.retrying)
        XCTAssertEqual(AppResponse(previous:.suspectedHang,result:.unavailable),.unknown)
    }
    func testSearchForSpecificHelperByPID(){
        let rows:[Int32:ProcessSample]=[2:sample(2),3:sample(3,"Contents/Worker4"),4:sample(4,"Contents/Worker3")]
        let group=ProcessSnapshot(samples:rows,apps:[app(2)],previous:[:]).applications[0]
        XCTAssertTrue(group.matches("4"))
        XCTAssertFalse(group.root.matches("4"))
        XCTAssertEqual(group.helpers.filter{$0.matches("4")}.map(\.id.pid),[4])
    }
    func testPIDReuseAndExecInvalidateTarget(){
        let a=sample(8)
        for b in [sample(8,start:2),sample(8,"Contents/MacOS/other"),sample(9)] {
            XCTAssertFalse(a.matchesTarget(b))
            XCTAssertNil(b.cpu(since:a))
        }
        XCTAssertTrue(a.matchesTarget(sample(8,ticks:800,time:900)))
        XCTAssertFalse(sample(1).matchesTarget(sample(1)))
    }
    func testAggregateAndSearch()throws {
        let rows:[Int32:ProcessSample]=[2:sample(2),3:sample(3,"Contents/Frameworks/Worker.app/Contents/MacOS/Renderer",parent:2),
                                     4:sample(4,"/usr/local/bin/Example",parent:2)]
        let old=rows.mapValues{ProcessSample(pid:$0.id.pid,start:1,parent:$0.parent,path:$0.path,name:$0.name,bytes:80,ticks:70,time:80)}
        let snapshot=ProcessSnapshot(samples:rows,apps:[app(2)],previous:old)
        let group=try XCTUnwrap(snapshot.applications.first)
        XCTAssertEqual(group.helpers.map(\.id.pid),[3])
        XCTAssertEqual(group.bytes,200)
        XCTAssertEqual(group.cpu,100)
        XCTAssertEqual(snapshot.processes.count,3)
        for q in ["微信","weixin","wx","wechat","example","renderer","3","2"] {XCTAssertTrue(group.matches(q),q)}
        XCTAssertFalse(group.matches("4"))
        XCTAssertFalse(group.matches("23"))
    }
    func testAmbiguousHelperOwnership(){
        let rows:[Int32:ProcessSample]=[2:sample(2),3:sample(3),4:sample(4,"helper",parent:3),5:sample(5,"loose",parent:1)]
        let s=ProcessSnapshot(samples:rows,apps:[app(2),app(3)],previous:[:])
        XCTAssertEqual(s.applications.first{$0.id.pid==3}?.helpers.map(\.id.pid),[4])
        XCTAssertEqual(s.applications.first{$0.id.pid==2}?.helpers.count,0)
    }
    func testMissingMetadataCannotMisidentifyExecutable(){
        let s=ProcessSnapshot(samples:[10:sample(10,"/usr/libexec/Example")],apps:[app(10)],previous:[:])
        XCTAssertTrue(s.applications.isEmpty)
        XCTAssertNil(s.processes.first?.root.app)
    }
    func testProtectedProcesses(){
        let rows:[Int32:ProcessSample]=[2:sample(2),3:sample(3,"/System/Library/Example"),4:sample(4,"Contents/MacOS/NightLedgerPreview"),5:sample(5,"Contents/MacOS/Worker"),6:sample(6,"/usr/libexec/Service")]
        let s=ProcessSnapshot(samples:rows,apps:[app(2)],previous:[:])
        let access=Dictionary(uniqueKeysWithValues:s.processes.map{($0.id.pid,ProcessAccess.evaluate($0.root,current:88))})
        XCTAssertEqual(access,[2:.application,3:.protected,4:.protected,5:.process,6:.protected])
        XCTAssertEqual(ProcessAccess.evaluate(s.applications[0].root,current:2),.protected)
    }
}

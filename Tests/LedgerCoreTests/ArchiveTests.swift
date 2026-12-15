import XCTest
@testable import LedgerCore

final class ArchiveTests:XCTestCase{
    var temp:URL!,folder:URL!,legacy:URL!,store:SleepArchive!
    override func setUpWithError()throws{
        temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        folder=temp.appendingPathComponent("history");legacy=temp.appendingPathComponent("old.json")
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true);store=SleepArchive(root:folder)
    }
    override func tearDownWithError()throws{try FileManager.default.removeItem(at:temp)}
    func testAlreadyOnReceiptSurvivesReopen() throws {
        try reopen()
        let a=r()
        try store.merge([a])
        try store.recordOff(a.start)
        try store.recordRestore(a.end,off:a.start,alreadyOn:true)
        try reopen()
        XCTAssertEqual(store.snapshot.contexts[a.id]?.radio?.alreadyOn,true)
        XCTAssertEqual(store.snapshot.contexts[a.id]?.radio?.restored,a.end)
        let legacy=try JSONDecoder().decode(RadioReceipt.self,from:Data(#"{"off":1,"restored":2}"#.utf8))
        XCTAssertNil(legacy.alreadyOn)
    }
    var utc:Calendar{var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(secondsFromGMT:0)!;return c}
    func r(_ day:Int=1,_ hour:Int=23,_ hours:Double=6,_ loss:Int=6,_ wakes:Int=6,_ ac:Bool=false)->Report{
        let s=utc.date(from:.init(year:2026,month:10,day:day,hour:hour))!,e=s.addingTimeInterval(hours*3600)
        return .init(start:s,end:e,samples:[.init(date:s,level:90),.init(date:e,level:90-loss)],wakes:Array(repeating:.init(date:s,wireless:false),count:wakes),events:[],sawCharger:ac)
    }
    func reopen()throws{store=SleepArchive(root:folder);try store.open(legacy:legacy)}
    func testMigratesAndMergesWhenSystemHistoryRotates()throws{
        let old=r(),new=r(2);try JSONEncoder().encode([old]).write(to:legacy)
        try reopen();XCTAssertFalse(FileManager.default.fileExists(atPath:legacy.path))
        try store.merge([new,new]);try store.merge([]);try reopen()
        XCTAssertEqual(store.snapshot.reports,[new,old])
        let revised=r(1,23,6,9);try store.merge([revised]);XCTAssertEqual(store.snapshot.reports,[new,revised])
    }
    func testCorruptLegacyOrIndexIsPreserved()throws{
        let broken=Data("invalid".utf8);try broken.write(to:legacy)
        XCTAssertThrowsError(try reopen());XCTAssertEqual(try Data(contentsOf:legacy),broken)
        XCTAssertThrowsError(try store.merge([r()]))
        let index=folder.appendingPathComponent("index-v1.json");try broken.write(to:index)
        XCTAssertThrowsError(try reopen());XCTAssertEqual(try Data(contentsOf:index),broken)
    }
    func testNotesEvidenceAndExportSurviveRelaunch()throws{
        try reopen();let a=r(),b=r(2),off=a.start.addingTimeInterval(-2)
        try store.recordOff(off);try store.recordRestore(a.end,off:off)
        try store.merge([a,b]);var note=NightNote();note.text="  出差  ";note.quitUU = .yes
        try store.save(note,for:a.id);try reopen()
        let context=try XCTUnwrap(store.snapshot.contexts[a.id])
        XCTAssertEqual(context.note.text,"出差");XCTAssertEqual(context.radio?.restored,a.end)
        let out=temp.appendingPathComponent("export.json");try store.export(to:out)
        let data=try Data(contentsOf:out), decoder=JSONDecoder();decoder.dateDecodingStrategy = .iso8601
        struct Snapshot:Decodable{struct Row:Decodable{let report:Report;let context:RecordContext};let records:[Row]}
        let records=try decoder.decode(Snapshot.self,from:data).records
        XCTAssertEqual(records.map(\.report),[b,a]);XCTAssertEqual(records.last?.context,context)
        XCTAssertThrowsError(try store.export(to:folder.appendingPathComponent("index-v1.json")))
        try store.save(NightNote(),for:a.id);XCTAssertTrue(store.snapshot.contexts[a.id]!.note.empty)
    }
    func testDeletedRecordNeverReturnsAndLeavesExport()throws{
        try reopen();let a=r();try store.merge([a]);try store.recordOff(a.start)
        var n=NightNote();n.text="private";try store.save(n,for:a.id)
        try store.delete(a.id);try JSONEncoder().encode([a]).write(to:legacy)
        try reopen();try store.merge([a]);XCTAssertTrue(store.snapshot.reports.isEmpty);XCTAssertTrue(store.snapshot.contexts.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath:folder.appendingPathComponent("sessions").path).isEmpty)
        XCTAssertFalse(try String(contentsOf:folder.appendingPathComponent("index-v1.json")).contains("private"))
        XCTAssertThrowsError(try store.save(n,for:a.id))
    }
    func testNoReceiptGuessedFromOldOrConflictingActions()throws{
        try reopen();let a=r();try store.merge([a]);try store.recordOff(a.start.addingTimeInterval(-61))
        XCTAssertNil(store.snapshot.contexts[a.id]);try store.recordOff(a.start);XCTAssertNotNil(store.snapshot.contexts[a.id]?.radio)
        try store.recordOff(a.start.addingTimeInterval(1));XCTAssertNil(store.snapshot.contexts[a.id]?.radio)
    }
    func testGroupsUseNightMediansAndExcludeUnusableData(){
        let a=r(1,23,6,6,12),b=r(2,23,6,18,36),c=r(3,23,6,24),short=r(4,23,1),ac=r(5,23,6,6,6,true),gain=r(6,23,6,-1),day=r(7,13,2),early=r(2,5,2),unmarked=r(8)
        var yes=RecordContext(),no=RecordContext(),automatic=RecordContext();yes.note.radioOff = .yes;no.note.radioOff = .no;automatic.radio=RadioReceipt(off:a.start)
        let all=[a,b,c,early,short,ac,gain,day,unmarked]
        var contexts=Dictionary(uniqueKeysWithValues:all.dropLast().map{($0.id,yes)});contexts[a.id]=automatic;contexts[c.id]=no
        let g=NightGroups(reports:all,contexts:contexts,factor:.bluetooth,calendar:utc)
        XCTAssertEqual(g.yes.nights,2);XCTAssertEqual(g.no.nights,1);XCTAssertEqual(g.unclassified,1)
        XCTAssertEqual(g.yes.lossMedian,2);XCTAssertEqual(g.yes.wakeMedian,4);XCTAssertEqual(g.no.lossMedian,4)
        contexts[early.id]=no;let conflict=NightGroups(reports:[a,early],contexts:contexts,factor:.bluetooth,calendar:utc)
        XCTAssertEqual(conflict.unclassified,1);XCTAssertEqual(conflict.yes.nights,0)
        automatic.note.radioOff = .no;contexts[a.id]=automatic
        XCTAssertEqual(NightGroups(reports:[a],contexts:contexts,factor:.bluetooth,calendar:utc).unclassified,1)
        automatic.note.quitUU = .yes;contexts[a.id]=automatic
        let remote=NightGroups(reports:[a,b],contexts:contexts,factor:.remote,calendar:utc)
        XCTAssertEqual(remote.yes.nights,1);XCTAssertNil(remote.no.lossMedian);XCTAssertEqual(remote.unclassified,1)
    }
}

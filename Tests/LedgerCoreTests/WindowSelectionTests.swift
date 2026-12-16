import XCTest
import LedgerCore

final class WindowSelectionTests:XCTestCase {
    func testMixedSearch() {
        let key=WindowSearchKey(name:"微信",title:"开发计划",bundle:"com.example.WeChat",pid:538)
        for q in ["", " WX ", "weiXin", "微信 jihua","开发 wx","wechat 538","kfjh"] {
            XCTAssertTrue(key.matches(q),q)
        }
        XCTAssertFalse(key.matches("微信 会议"))
    }

    func testCyclingAcrossBoundary() {
        XCTAssertEqual(WindowSelection.move(0,by:-1,count:5),4)
        XCTAssertEqual(WindowSelection.move(4,by:1,count:5),0)
        XCTAssertEqual(WindowSelection.move(2,by:-14,count:5),3)
        XCTAssertEqual(WindowSelection.move(0,by:1,count:0),0)
    }

    let frame=CGRect(x:10,y:200,width:650,height:400)
    func testTitlesCanRepeat() {
        let other=frame.offsetBy(dx:40,dy:10)
        XCTAssertEqual(WindowSelection.matchingPreview(title:"笔记",frame:frame,candidates:[("笔记",other),("笔记",frame)]),1)
        XCTAssertNil(WindowSelection.matchingPreview(title:"笔记",frame:frame,candidates:[("笔记",frame),("笔记",frame)]))
        XCTAssertNil(WindowSelection.matchingPreview(title:"笔记",frame:nil,candidates:[("笔记",other),("笔记",frame)]))
    }
    func testRejectStaleOrAmbiguousScreenshots() {
        XCTAssertNil(WindowSelection.matchingPreview(title:"新闻",frame:frame,candidates:[("文件",frame)]))
        XCTAssertNil(WindowSelection.matchingPreview(title:"",frame:nil,candidates:[("",frame)]))
        XCTAssertNil(WindowSelection.matchingPreview(title:"文件",frame:frame,candidates:[("文件",frame.offsetBy(dx:100,dy:0))]))
        XCTAssertEqual(WindowSelection.matchingPreview(title:"",frame:frame,candidates:[("",frame.offsetBy(dx:1,dy:0))]),0)
    }
}

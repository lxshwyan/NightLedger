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

    func testVerticalNavigationIntoShortFinalRow() {
        XCTAssertEqual(WindowSelection.vertical(9,down:true,columns:5,count:12),11)
        XCTAssertEqual(WindowSelection.vertical(11,down:true,columns:5,count:12),11)
        XCTAssertEqual(WindowSelection.vertical(11,down:false,columns:5,count:12),6)
        XCTAssertEqual(WindowSelection.vertical(3,down:false,columns:5,count:12),3)
        XCTAssertEqual(WindowSelection.vertical(0,down:true,columns:5,count:0),0)
    }

    func testThumbnailDensityChangesActualPreviewSize() {
        let screen=CGSize(width:1800,height:1060)
        let layouts=(0...2).map {ThumbnailLayout(screen:screen,size:$0)}
        XCTAssertEqual(layouts.map(\.columns),[7,5,4])
        XCTAssertLessThan(layouts[0].rowHeight,layouts[1].rowHeight)
        XCTAssertLessThan(layouts[1].rowHeight,layouts[2].rowHeight)
        XCTAssertEqual(layouts[1].visibleRows,4)
        XCTAssertGreaterThan(layouts[1].rowHeight-58,135)
    }

    func testCompactSearchAndBoundedScrollingArea() {
        for screen in [CGSize(width:800,height:550),CGSize(width:1280,height:700),
                       CGSize(width:1440,height:840),CGSize(width:2560,height:1350)] {
            for size in 0...2 {
                let layout=ThumbnailLayout(screen:screen,size:size)
                XCTAssertGreaterThan(layout.columns,0)
                XCTAssertLessThan(layout.width,screen.width)
                XCTAssertLessThanOrEqual(layout.maximumHeight,screen.height*0.90)
                XCTAssertEqual(layout.height(count:1),layout.height(count:layout.columns))
                XCTAssertLessThan(layout.height(count:1),layout.height(count:1000))
                XCTAssertEqual(layout.height(count:1000),layout.maximumHeight)
            }
        }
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

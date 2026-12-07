import Foundation

public enum HistoryKind:Int, CaseIterable {case all, overnight, loss}
public struct HistoryPage {
    public static let size=6
    public let index:Int, pages:Int, count:Int, range:Range<Int>
    public init(count:Int, requested:Int){
        self.count=max(0,count)
        pages=self.count==0 ? 0 : 1+(self.count-1)/Self.size
        index=max(0,min(requested,pages-1))
        let start=index*Self.size
        range=start..<(start+min(Self.size,self.count-start))
    }
}
public struct HistoryCatalog{
    private struct Bucket{var all=[Report](), overnight=[Report](), loss=[Report]()
        mutating func add(_ r:Report,_ night:Bool){all.append(r);if night{overnight.append(r)};if !r.sawCharger && r.loss>0{loss.append(r)}}
        func rows(_ k:HistoryKind)->[Report]{switch k{case .all:return all;case .overnight:return overnight;case .loss:return loss}}
    }
    private let calendar:Calendar
    private var total=Bucket(), days=[Date:Bucket]()
    public var newest:Date? {total.all.first?.start}
    public var oldest:Date? {total.all.last?.start}
    public init(_ reports:[Report],calendar:Calendar = .current){
        self.calendar=calendar
        for r in reports.sorted(by:{$0.start>$1.start}){
            let d=calendar.startOfDay(for:r.start), night = !calendar.isDate(r.start,inSameDayAs:r.end)
            total.add(r,night);days[d,default:Bucket()].add(r,night)
        }
    }
    public func rows(_ kind:HistoryKind,day:Date?)->[Report]{
        guard let day else{return total.rows(kind)}
        return days[calendar.startOfDay(for:day)]?.rows(kind) ?? []
    }
}

import Foundation

public enum Choice: String, Codable, CaseIterable { case unknown, yes, no }
public struct NightNote: Codable, Equatable {
    public var radioOff: Choice = .unknown
    public var quitUU: Choice = .unknown
    public var text = ""
    public init() {}
    public var empty: Bool { self == NightNote() }
}
public struct RadioReceipt: Codable, Equatable {
    public let off: Date
    public var restored: Date?
    public var alreadyOn: Bool?
    public init(off: Date) { self.off = off }
}
public struct RecordContext: Codable, Equatable {
    public var note = NightNote()
    public var radio: RadioReceipt?
    public init() {}
}
private struct ArchiveIndex: Codable {
    var version = 1
    var deleted = Set<Date>()
    var notes = [Date:NightNote]()
    var radio = [RadioReceipt]()
}
public struct ArchiveSnapshot {
    public let reports: [Report]
    public let contexts: [Date:RecordContext]
}
// Access from one serial queue. Report files are immutable between log revisions.
// Keep the small editable index separate so saving a note never rewrites log history.
public final class SleepArchive {
    private let root: URL
    private var index = ArchiveIndex()
    private var rows = [Date:Report]()
    private var ready = false
    private let fm = FileManager.default
    public init(root: URL) { self.root = root }
    private var indexURL: URL { root.appendingPathComponent("index-v1.json") }
    private var directory: URL { root.appendingPathComponent("sessions",isDirectory:true) }
    private func url(_ id:Date)->URL { directory.appendingPathComponent("\(Int64(id.timeIntervalSince1970)).json") }
    private func commit(_ next:ArchiveIndex)throws {
        try JSONEncoder().encode(next).write(to:indexURL,options:.atomic); index=next
    }
    private func check()throws {guard ready else {throw CocoaError(.fileReadUnknown)}}
    private func validate(_ r:Report)throws {
        guard r.end>r.start,r.samples.count>=2,r.samples.first?.date==r.start,r.samples.last?.date==r.end,
              r.samples.allSatisfy({(0...100).contains($0.level)}) else {throw CocoaError(.fileReadCorruptFile)}
    }
    public func open(legacy:URL?)throws {
        ready=false
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        let next=fm.fileExists(atPath:indexURL.path) ? try JSONDecoder().decode(ArchiveIndex.self,from:Data(contentsOf:indexURL)) : ArchiveIndex()
        guard next.version==1 else {throw CocoaError(.fileReadCorruptFile)}
        var saved=[Date:Report]()
        for file in try fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil) where file.pathExtension=="json" {
            if let ts=Int64(file.deletingPathExtension().lastPathComponent),next.deleted.contains(Date(timeIntervalSince1970:Double(ts))) {
                try fm.removeItem(at:file);continue
            }
            let r=try JSONDecoder().decode(Report.self,from:Data(contentsOf:file));try validate(r)
            guard file.lastPathComponent==url(r.id).lastPathComponent else {throw CocoaError(.fileReadCorruptFile)}
            saved[r.id]=r
        }
        rows=saved;index=next
        if let legacy,fm.fileExists(atPath:legacy.path){
            let previous=try JSONDecoder().decode([Report].self,from:Data(contentsOf:legacy))
            for r in previous {try validate(r)}
            for r in previous where rows[r.id]==nil && !next.deleted.contains(r.id){try write(r)}
            // Only remove the old copy after every surviving record is safely on disk.
            try fm.removeItem(at:legacy)
        }
        ready=true
    }
    private func write(_ r:Report)throws {
        try JSONEncoder().encode(r).write(to:url(r.id),options:.atomic);rows[r.id]=r
    }
    public func merge(_ incoming:[Report])throws {
        try check()
        for r in incoming where !index.deleted.contains(r.id) && rows[r.id] != r {
            try validate(r);try write(r)
        }
    }
    public func save(_ note:NightNote,for id:Date)throws {
        try check();guard rows[id] != nil else {throw CocoaError(.fileNoSuchFile)}
        var next=index;var clean=note;clean.text=clean.text.trimmingCharacters(in:.whitespacesAndNewlines)
        next.notes[id]=clean.empty ? nil:clean;try commit(next)
    }
    public func recordOff(_ date:Date)throws {
        try check();var next=index
        guard !next.radio.contains(where:{$0.off==date}) else{return}
        next.radio.append(.init(off:date));try commit(next)
    }
    public func recordRestore(_ date:Date,off:Date,alreadyOn:Bool=false)throws {
        try check();var next=index
        guard let i=next.radio.firstIndex(where:{$0.off==off}),date>=off else{return}
        next.radio[i].restored=date;next.radio[i].alreadyOn=alreadyOn;try commit(next)
    }
    // Match only a unique nearby lid transition. A missing event never means "on".
    private func matches()->[Date:RadioReceipt]{
        let starts=Set(rows.keys).union(index.deleted).sorted()
        var found=[Date:[RadioReceipt]]()
        for item in index.radio{
            var l=0,h=starts.count
            while l<h {let m=(l+h)/2;if starts[m]<item.off{l=m+1}else{h=m}}
            let nearby=starts[max(0,l-1)..<min(starts.count,l+1)].map{($0,abs($0.timeIntervalSince(item.off)))}.sorted{$0.1<$1.1}
            if let best=nearby.first,best.1<=60,(nearby.count==1 || nearby[1].1>best.1),rows[best.0] != nil{
                found[best.0,default:[]].append(item)
            }
        }
        return found.compactMapValues{$0.count==1 ? $0[0]:nil}
    }
    public func delete(_ id:Date)throws {
        try check();guard rows[id] != nil else{return}
        var next=index
        if let receipt=matches()[id]{next.radio.removeAll{$0.off==receipt.off}}
        next.deleted.insert(id);next.notes[id]=nil;try commit(next)
        rows[id]=nil;try fm.removeItem(at:url(id))
    }
    public var snapshot:ArchiveSnapshot{
        let events=matches()
        var contexts=[Date:RecordContext]()
        for id in Set(events.keys).union(index.notes.keys) where rows[id] != nil{
            var c=RecordContext();c.note=index.notes[id] ?? NightNote();c.radio=events[id];contexts[id]=c
        }
        return ArchiveSnapshot(reports:rows.values.sorted{$0.start>$1.start},contexts:contexts)
    }
    public func export(to file:URL)throws{
        try check()
        // A save panel can navigate into Application Support. Never overwrite an archive component.
        let path=file.resolvingSymlinksInPath().standardizedFileURL.path,base=root.resolvingSymlinksInPath().standardizedFileURL.path
        guard !path.hasPrefix(base+"/"), path != base else{throw CocoaError(.fileWriteNoPermission)}
        struct Entry:Encodable{let report:Report;let context:RecordContext}
        struct Export:Encodable{let version:Int;let records:[Entry]}
        let s=snapshot,encoder=JSONEncoder();encoder.dateEncodingStrategy = .iso8601;encoder.outputFormatting=[.sortedKeys]
        try encoder.encode(Export(version:1,records:s.reports.map{Entry(report:$0,context:s.contexts[$0.id] ?? RecordContext())})).write(to:file,options:.atomic)
    }
}

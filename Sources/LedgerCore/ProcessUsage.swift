import Foundation

public enum ProcessState: Sendable {
    case running, waiting, stopped, exiting
}

/// A failed accessibility request can also mean unsupported messaging or a busy app.
/// Require two consecutive timeouts for the same process lifetime.
public enum ResponseCheck: Sendable {
    case responded, timedOut, unavailable
}

public enum AppResponse: Sendable {
    case responsive, retrying, suspectedHang, unknown

    public init(previous: Self?, result: ResponseCheck) {
        switch result {
        case .responded: self = .responsive
        case .unavailable: self = .unknown
        case .timedOut: self = previous == .retrying || previous == .suspectedHang ? .suspectedHang : .retrying
        }
    }
}

/// A PID may be recycled even while a menu or confirmation sheet is open.
public struct ProcessIdentity: Hashable, Sendable {
    public let pid: Int32
    public let start: UInt64
    public init(pid: Int32, start: UInt64) {
        self.pid = pid
        self.start = start
    }
}

public struct ProcessSample: Identifiable, Sendable {
    public let id: ProcessIdentity
    public let parent: Int32
    public let path: String
    public let name: String
    public let bytes: UInt64
    public let ticks: UInt64
    public let time: UInt64
    public let state: ProcessState
    public init(pid: Int32, start: UInt64, parent: Int32, path: String, name: String, bytes: UInt64, ticks: UInt64, time: UInt64, state: ProcessState = .running) {
        id = ProcessIdentity(pid: pid, start: start)
        self.parent = parent
        self.path = path
        self.name = name
        self.bytes = bytes
        self.ticks = ticks
        self.time = time
        self.state = state
    }

    /// The two counters share the mach absolute time base. One saturated core is 100%.
    public func cpu(since previous: Self?) -> Double? {
        guard let p = previous, id == p.id, path == p.path, time > p.time, ticks >= p.ticks else { return nil }
        return Double(ticks - p.ticks) * 100 / Double(time - p.time)
    }

    public func matchesTarget(_ other: Self) -> Bool {
        id.pid > 1 && id.start != 0 && id == other.id && !path.isEmpty && path == other.path && name == other.name
    }
}

public struct ProcessApp: Sendable {
    public let pid: Int32
    public let name, bundle, directory, executable: String
    public let regular: Bool
    public let launching: Bool
    public init(pid: Int32, name: String, bundle: String, directory: String, executable: String, regular: Bool, launching: Bool = false) {
        self.pid = pid
        self.name = name
        self.bundle = bundle
        self.directory = directory
        self.executable = executable
        self.regular = regular
        self.launching = launching
    }
}

public struct ProcessUsage: Identifiable, Sendable {
    public let sample: ProcessSample
    public let app: ProcessApp?
    public let cpu: Double?
    public let lookup: String
    public var id: ProcessIdentity { sample.id }
    public var name: String { app?.name ?? sample.name }

    public func matches(_ query: String) -> Bool {
        if let pid = Int32(query) { return id.pid == pid }
        return query.isEmpty || lookup.contains(query)
    }

    public static func searchKey(_ text: String) -> String {
        let lower = text.lowercased()
        guard lower.unicodeScalars.contains(where: { (0x3400...0x9fff).contains($0.value) }),
              let latin = lower.applyingTransform(.mandarinToLatin, reverse: false)?
                .folding(options: .diacriticInsensitive, locale: Locale(identifier:"en_US_POSIX")) else { return lower }
        let parts = latin.split(separator:" ")
        return lower + " " + parts.joined() + " " + String(parts.compactMap(\.first))
    }
}

public struct ProcessGroup: Identifiable, Sendable {
    public let root: ProcessUsage
    public let helpers: [ProcessUsage]
    public var id: ProcessIdentity { root.id }
    public let bytes: UInt64
    public let cpu: Double?
    init(_ root: ProcessUsage, _ helpers: [ProcessUsage] = []) {
        self.root = root
        self.helpers = helpers
        bytes = helpers.reduce(root.sample.bytes) { $0 + $1.sample.bytes }
        cpu = root.cpu.map { base in helpers.reduce(base) { $0 + ($1.cpu ?? 0) } }
    }

    public func matches(_ query: String) -> Bool {
        root.matches(query) || helpers.contains { $0.matches(query) }
    }
}

public struct ProcessSnapshot: Sendable {
    public let applications: [ProcessGroup]
    public let processes: [ProcessGroup]
    public let samples: [Int32: ProcessSample]

    public init(samples: [Int32: ProcessSample], apps: [ProcessApp], previous: [Int32: ProcessSample]) {
        self.samples = samples
        var metadata = [Int32: ProcessApp]()
        for app in apps where !app.directory.isEmpty && samples[app.pid]?.path == app.executable {
            metadata[app.pid] = app
        }
        var items = [Int32: ProcessUsage]()
        for (pid,s) in samples {
            let app = metadata[pid]
            let key = ProcessUsage.searchKey(app?.name ?? s.name) + " " + s.name.lowercased() + " " + (app?.bundle.lowercased() ?? "")
            items[pid] = ProcessUsage(sample:s, app:app, cpu:s.cpu(since:previous[pid]), lookup:key)
        }
        // Group packaged helpers by their owning .app, never by a similar process name.
        // Unrelated processes started from a terminal or a launcher stay separate.
        var roots = [String:[Int32]]()
        var owners = Set<Int32>()
        for app in metadata.values {
            let embedded = app.directory.contains(".app/") && !app.regular
            let userApp = app.directory.hasPrefix("/Applications/") || app.directory.hasPrefix("/Users/")
            guard app.regular || (userApp && !embedded) else { continue }
            roots[app.directory,default:[]].append(app.pid)
            owners.insert(app.pid)
        }
        var children = [Int32:[ProcessUsage]]()
        for (pid,item) in items where !owners.contains(pid) {
            let path = item.sample.path
            guard let pos = path.range(of:".app/") else { continue }
            let directory = String(path[..<pos.upperBound].dropLast())
            guard let options = roots[directory] else { continue }
            if options.count == 1 {
                children[options[0],default:[]].append(item)
            } else {
                var parent = item.sample.parent
                var seen = Set<Int32>()
                while let p = samples[parent], seen.insert(parent).inserted {
                    if options.contains(parent) {children[parent,default:[]].append(item);break}
                    parent = p.parent
                }
            }
        }
        applications = owners.compactMap { pid in
            guard let root = items[pid] else {return nil}
            let helpers = (children[pid] ?? []).sorted{$0.sample.bytes == $1.sample.bytes ? $0.id.pid < $1.id.pid : $0.sample.bytes > $1.sample.bytes}
            return ProcessGroup(root,helpers)
        }
        processes = items.values.map{ProcessGroup($0)}
    }
}

public enum ProcessAccess: Equatable {
    case protected, application, process

    public static func evaluate(_ item: ProcessUsage, current: Int32) -> Self {
        let s = item.sample
        guard s.id.pid > 1, s.id.pid != current, s.id.start > 0, !s.path.isEmpty,
              !["NightLedger","NightLedgerPreview","Finder","Dock","SystemUIServer","loginwindow","WindowServer","ControlCenter","WindowManager"].contains(s.name),
              !(item.app?.bundle.hasPrefix("app.nightledger.") ?? false) else { return .protected }
        if let app = item.app, !app.directory.contains(".app/"),
           app.regular || app.directory.hasPrefix("/Applications/") || app.directory.hasPrefix("/Users/") {
            guard app.bundle != "com.apple.finder", !s.path.hasPrefix("/System/Library/") else { return .protected }
            return .application
        }
        // Only expose direct signals for user programs and their packaged helpers.
        guard ["/Applications/","/Users/","/opt/","/usr/local/","/Volumes/"].contains(where:s.path.hasPrefix) else {return .protected}
        return .process
    }
}

import CoreGraphics
import Foundation

/// Window titles and search keys only live for one invocation of the switcher.
public struct WindowSearchKey: Sendable {
    let name, title, identifiers: String
    public init(name: String, title: String, bundle: String, pid: Int32) {
        self.name = ProcessUsage.searchKey(name)
        self.title = ProcessUsage.searchKey(title)
        identifiers = bundle.lowercased() + " " + String(pid)
    }
    public func matches(_ query: String) -> Bool {
        query.lowercased().split(whereSeparator: { $0.isWhitespace }).allSatisfy {
            name.contains($0) || title.contains($0) || identifiers.contains($0)
        }
    }
}

public enum WindowSelection {
    public static func move(_ index: Int, by offset: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return ((index + offset) % count + count) % count
    }

    /// Multiple windows can have the same title and bounds. Don't guess in that case.
    public static func matchingPreview(title: String, frame: CGRect?, candidates: [(title: String, frame: CGRect)]) -> Int? {
        var close = [Int]()
        for (i, candidate) in candidates.enumerated() {
            let other = candidate.frame
            if let frame {
                guard abs(other.minX - frame.minX) < 3, abs(other.minY - frame.minY) < 3,
                      abs(other.width - frame.width) < 3, abs(other.height - frame.height) < 3 else { continue }
            }
            close.append(i)
        }
        let exact = close.filter { !title.isEmpty && candidates[$0].title == title }
        if exact.count == 1 { return exact.first }
        if frame != nil, close.count == 1, let i=close.first,
           title.isEmpty || candidates[i].title.isEmpty { return i }
        return nil
    }
}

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

    /// Arrow keys stay in the same column, clamping to the final item in a short row.
    public static func vertical(_ index: Int, down: Bool, columns: Int, count: Int) -> Int {
        guard count > 0, columns > 0, (0..<count).contains(index) else {return 0}
        let row = index / columns, last = (count - 1) / columns
        if down {return row == last ? index : min(count - 1, index + columns)}
        return row == 0 ? index : index - columns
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

/// All dimensions are in logical points. The row budget only sizes the viewport.
public struct ThumbnailLayout {
    public let width: CGFloat
    public let columns: Int
    public let rowHeight: CGFloat
    public let visibleRows: Int
    public var maximumHeight: CGFloat { 118 + CGFloat(visibleRows) * rowHeight }

    public init(screen: CGSize, size: Int) {
        let density = min(2, max(0, size))
        let minimum: CGFloat = [221, 267, 335][density]
        let maxColumns = [7, 5, 4][density]
        let maxWidth = min(1680, screen.width * 0.88)
        let maxHeight = max(1, min(screen.height - 40, screen.height * 0.90) - 118)
        columns = max(1, min(maxColumns, Int((maxWidth - 28) / minimum)))
        width = floor(min(maxWidth, CGFloat(columns) * minimum * 1.21 + 28))
        let idealHeight = ((width - 28) / CGFloat(columns) - 30) * 0.58 + 56
        let rows = max(maxHeight >= 330 ? 2 : 1, Int(maxHeight / (idealHeight * 0.90)))
        visibleRows = min(rows, 5)
        rowHeight = floor(min(idealHeight, maxHeight / CGFloat(visibleRows)))
    }

    public func height(count: Int) -> CGFloat {
        let rows = max(1, (count + columns - 1) / columns)
        return 118 + CGFloat(min(rows, visibleRows)) * rowHeight
    }
}

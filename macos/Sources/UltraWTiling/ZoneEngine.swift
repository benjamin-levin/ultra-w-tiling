import AppKit

struct ZoneSelection {
    let columns: Int
    let start: Int
    let span: Int
    var rows = 1
    var row = 0
    var rowSpan = 1
}

struct DisplayLayout {
    var columns: Int
    var rows: Int
}

final class ZoneEngine {
    static let validCounts = 1...12
    static let maxRows = 12

    private static let layoutsKey = "displayLayouts"

    // Each display keeps its own columns and rows, keyed by its hardware UUID so
    // the layout follows the monitor across reconnects and rearrangement.
    func layout(for screen: NSScreen) -> DisplayLayout {
        let stored = storedLayouts()[Self.key(for: screen)]
        let columns = stored?["columns"] ?? Self.legacyDefault(forKey: "zoneCount", fallback: 3)
        let rows = stored?["rows"] ?? Self.legacyDefault(forKey: "rowCount", fallback: 1)
        return DisplayLayout(
            columns: clamp(columns, lower: Self.validCounts.lowerBound, upper: Self.validCounts.upperBound),
            rows: clamp(rows, lower: 1, upper: Self.maxRows)
        )
    }

    func setLayout(_ layout: DisplayLayout, for screen: NSScreen) {
        var layouts = storedLayouts()
        layouts[Self.key(for: screen)] = ["columns": layout.columns, "rows": layout.rows]
        UserDefaults.standard.set(layouts, forKey: Self.layoutsKey)
    }

    func zoneIndex(at point: CGPoint, in frame: CGRect, columns: Int) -> Int {
        guard columns > 0, frame.width > 0 else {
            return 0
        }

        let relativeX = min(max(point.x - frame.minX, 0), frame.width - 1)
        let rawIndex = Int(floor(relativeX / (frame.width / CGFloat(columns))))
        return clamp(rawIndex, lower: 0, upper: columns - 1)
    }

    // Row 0 is the top row; AppKit y grows upward.
    func rowIndex(at point: CGPoint, in frame: CGRect, rows: Int) -> Int {
        guard rows > 1, frame.height > 0 else {
            return 0
        }

        let fromTop = min(max(frame.maxY - point.y, 0), frame.height - 1)
        return clamp(Int(floor(fromTop / (frame.height / CGFloat(rows)))), lower: 0, upper: rows - 1)
    }

    func selection(start: Int, end: Int, span: Bool, columns: Int) -> ZoneSelection {
        if !span {
            return ZoneSelection(columns: columns, start: clamp(end, lower: 0, upper: columns - 1), span: 1)
        }

        let first = clamp(min(start, end), lower: 0, upper: columns - 1)
        let last = clamp(max(start, end), lower: 0, upper: columns - 1)
        return ZoneSelection(columns: columns, start: first, span: last - first + 1)
    }

    func frame(for selection: ZoneSelection, in visibleFrame: CGRect) -> CGRect {
        let columns = max(selection.columns, 1)
        let safeStart = clamp(selection.start, lower: 0, upper: columns - 1)
        let safeSpan = clamp(selection.span, lower: 1, upper: columns - safeStart)
        let left = visibleFrame.minX + visibleFrame.width * CGFloat(safeStart) / CGFloat(columns)
        let right = visibleFrame.minX + visibleFrame.width * CGFloat(safeStart + safeSpan) / CGFloat(columns)

        let rows = max(selection.rows, 1)
        let row = clamp(selection.row, lower: 0, upper: rows - 1)
        let rowSpan = clamp(selection.rowSpan, lower: 1, upper: rows - row)
        let top = visibleFrame.maxY - visibleFrame.height * CGFloat(row) / CGFloat(rows)
        let bottom = visibleFrame.maxY - visibleFrame.height * CGFloat(row + rowSpan) / CGFloat(rows)

        return CGRect(
            x: round(left),
            y: round(bottom),
            width: round(right) - round(left),
            height: round(top) - round(bottom)
        )
    }

    static func key(for screen: NSScreen) -> String {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else {
            return screen.localizedName
        }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private func storedLayouts() -> [String: [String: Int]] {
        UserDefaults.standard.dictionary(forKey: Self.layoutsKey) as? [String: [String: Int]] ?? [:]
    }

    // Values saved before layouts were per display seed every display.
    private static func legacyDefault(forKey key: String, fallback: Int) -> Int {
        let value = UserDefaults.standard.integer(forKey: key)
        return value > 0 ? value : fallback
    }

    private func clamp(_ value: Int, lower: Int, upper: Int) -> Int {
        min(max(value, lower), upper)
    }
}

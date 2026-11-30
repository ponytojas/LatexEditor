import AppKit
import LaTeXCore

/// Owns temporary foreground attributes and ranges for the last rendered UTF-16 snapshot.
/// Invalidate on document replacement, palette changes, explicit refresh, or IME commit;
/// TextKit shifts attributes through ordinary edits, allowing the diff to retain them.
@MainActor
final class HighlightRenderer {
    private var highlightedSource: [UInt16]?
    private var highlightedRanges: [LaTeXHighlight] = []

    func invalidate() {
        highlightedSource = nil
        highlightedRanges = []
    }

    /// Update only attributes that may have changed. TextKit shifts temporary attributes
    /// as the text storage is edited, so unchanged spans on either side can be retained.
    func update(_ text: [UInt16], highlights: [LaTeXHighlight], layoutManager: NSLayoutManager,
                highlightsEnabled: Bool, colorForHighlight: (LaTeXHighlight.Kind) -> NSColor?) {
        let fullRange = NSRange(location: 0, length: text.count)
        guard let previous = highlightedSource else {
            layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: fullRange)
            if highlightsEnabled {
                for highlight in highlights {
                    if let color = colorForHighlight(highlight.kind) {
                        layoutManager.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: highlight.range)
                    }
                }
            }
            highlightedSource = text
            highlightedRanges = highlights
            return
        }

        guard let (prefix, oldEnd, newEnd) = changedSpan(from: previous, to: text) else { return }

        // Include an adjacent character because insertion can inherit its attributes.
        var start = max(0, prefix - 1)
        var end = min(text.count, newEnd + 1)
        let delta = newEnd - oldEnd
        var first = 0
        while first < highlightedRanges.count && first < highlights.count {
            let old = highlightedRanges[first]
            let new = highlights[first]
            guard NSMaxRange(old.range) <= prefix, old == new else { break }
            first += 1
        }
        var oldLast = highlightedRanges.count
        var newLast = highlights.count
        while oldLast > first && newLast > first {
            let old = highlightedRanges[oldLast - 1]
            let new = highlights[newLast - 1]
            guard old.range.location >= oldEnd,
                  old.kind == new.kind,
                  old.range.location + delta == new.range.location,
                  old.range.length == new.range.length else { break }
            oldLast -= 1
            newLast -= 1
        }

        func mapped(_ offset: Int) -> Int {
            if offset <= prefix { return offset }
            if offset >= oldEnd { return offset + delta }
            return newEnd
        }
        for highlight in highlightedRanges[first..<oldLast] {
            start = min(start, mapped(highlight.range.location))
            end = max(end, mapped(NSMaxRange(highlight.range)))
        }
        for highlight in highlights[first..<newLast] {
            start = min(start, highlight.range.location)
            end = max(end, NSMaxRange(highlight.range))
        }
        start = max(0, min(start, text.count))
        end = max(start, min(end, text.count))
        let affected = NSRange(location: start, length: end - start)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: affected)
        if highlightsEnabled && affected.length > 0 {
            for highlight in highlights {
                let range = NSIntersectionRange(highlight.range, affected)
                if range.length > 0, let color = colorForHighlight(highlight.kind) {
                    layoutManager.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: range)
                }
            }
        }
        highlightedSource = text
        highlightedRanges = highlights
    }
}

/// The edited span between two snapshots: a shared prefix, then `previous[prefix..<oldEnd]`
/// replaced by `text[prefix..<newEnd]`. Returns nil when the snapshots are equal.
func changedSpan(from previous: [UInt16], to text: [UInt16]) -> (prefix: Int, oldEnd: Int, newEnd: Int)? {
    var prefix = 0
    while prefix < previous.count && prefix < text.count && previous[prefix] == text[prefix] {
        prefix += 1
    }
    var oldEnd = previous.count
    var newEnd = text.count
    while oldEnd > prefix && newEnd > prefix && previous[oldEnd - 1] == text[newEnd - 1] {
        oldEnd -= 1
        newEnd -= 1
    }
    if prefix == previous.count && prefix == text.count { return nil }
    return (prefix, oldEnd, newEnd)
}

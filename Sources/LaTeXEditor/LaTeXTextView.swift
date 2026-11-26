import AppKit
import LaTeXCore

/// An editable source view. The host owns its document, scrolling and completion UI.
/// Syntax colors are temporary layout attributes and do not register undo operations.
@MainActor
public final class LaTeXTextView: NSTextView {
    /// Return nil to leave a token in the view's ordinary text color.
    public var colorForHighlight: (LaTeXHighlight.Kind) -> NSColor? = { kind in
        switch kind {
        case .command: .systemBlue
        case .comment: .systemGreen
        case .groupDelimiter, .mathDelimiter: .systemPurple
        case .literal: .systemOrange
        }
    } {
        didSet {
            highlightedSource = nil
            refreshAnalysis()
        }
    }

    public var highlightsEnabled = true {
        didSet {
            highlightedSource = nil
            refreshAnalysis()
        }
    }

    public var completionProvider = LaTeXCompletionProvider()

    /// Called when the section outline is refreshed. Ranges refer to the current string.
    public var onSectionsChanged: (([LaTeXSection]) -> Void)? {
        didSet {
            lastReportedSections = nil
            refreshAnalysis()
        }
    }

    /// Called after a user edit or an accepted completion.
    public var onSourceChanged: ((String) -> Void)?

    private let editorUndoManager = UndoManager()
    /// Each view owns its undo history, allowing source replacement to clear it safely.
    public override var undoManager: UndoManager? { editorUndoManager }

    private let analyzer = LaTeXAnalyzer()
    private var lastReportedSource = ""
    private var lastReportedSections: [LaTeXSection]?
    private var sourceRevision = 0
    private var highlightedSource: NSString?
    private var highlightedRanges: [LaTeXHighlight] = []

    @objc public func undo(_ sender: Any?) {
        guard isEditable else { return }
        breakUndoCoalescing()
        editorUndoManager.undo()
    }

    @objc public func redo(_ sender: Any?) {
        guard isEditable else { return }
        editorUndoManager.redo()
    }

    public override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(undo(_:)) { return isEditable && editorUndoManager.canUndo }
        if menuItem.action == #selector(redo(_:)) { return isEditable && editorUndoManager.canRedo }
        return super.validateMenuItem(menuItem)
    }

    public init() {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)

        isRichText = false
        importsGraphics = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        textColor = .textColor
        backgroundColor = .textBackgroundColor
        isVerticallyResizable = true
        isHorizontallyResizable = false
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        container.widthTracksTextView = true
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("LaTeXTextView does not support decoding")
    }

    /// Replace the displayed snapshot when opening or externally changing a document.
    public func setSource(_ source: String) {
        sourceRevision += 1
        editorUndoManager.removeAllActions()
        highlightedSource = nil
        string = source
        lastReportedSource = source
        refreshAnalysis()
    }

    public override func didChangeText() {
        super.didChangeText()
        sourceRevision += 1
        let revision = sourceRevision
        let source = string
        reportCommittedSource(source)
        if revision == sourceRevision { refreshAnalysis(source) }
    }

    public override func unmarkText() {
        super.unmarkText()
        highlightedSource = nil
        sourceRevision += 1
        let revision = sourceRevision
        let source = string
        reportCommittedSource(source)
        if revision == sourceRevision { refreshAnalysis(source) }
    }

    private func reportCommittedSource(_ source: String) {
        guard !hasMarkedText(), !source.utf16.elementsEqual(lastReportedSource.utf16) else { return }
        lastReportedSource = source
        onSourceChanged?(source)
    }

    /// During marked-text input, analysis waits until the input method commits it.
    public func refreshAnalysis() {
        highlightedSource = nil
        refreshAnalysis(string)
    }

    private func refreshAnalysis(_ source: String) {
        guard !hasMarkedText() else { return }
        let analysis = analyzer.analyze(source)
        updateHighlighting(source, highlights: analysis.highlights)
        if analysis.sections != lastReportedSections {
            lastReportedSections = analysis.sections
            onSectionsChanged?(analysis.sections)
        }
    }

    /// Update only attributes that may have changed. TextKit shifts temporary attributes
    /// as the text storage is edited, so unchanged spans on either side can be retained.
    private func updateHighlighting(_ source: String, highlights: [LaTeXHighlight]) {
        guard let layoutManager else { return }
        let text = source as NSString
        let fullRange = NSRange(location: 0, length: text.length)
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

        var prefix = 0
        while prefix < previous.length && prefix < text.length &&
                previous.character(at: prefix) == text.character(at: prefix) {
            prefix += 1
        }
        var oldEnd = previous.length
        var newEnd = text.length
        while oldEnd > prefix && newEnd > prefix &&
                previous.character(at: oldEnd - 1) == text.character(at: newEnd - 1) {
            oldEnd -= 1
            newEnd -= 1
        }
        if prefix == previous.length && prefix == text.length { return }

        // Include an adjacent character because insertion can inherit its attributes.
        var start = max(0, prefix - 1)
        var end = min(text.length, newEnd + 1)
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
        start = max(0, min(start, text.length))
        end = max(start, min(end, text.length))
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

    /// Compute choices for an insertion point. The host decides how to show them.
    public func completions() -> [LaTeXCompletion] {
        guard isEditable, !hasMarkedText(), selectedRange().length == 0 else { return [] }
        return completionProvider.completions(in: string, atUTF16Offset: selectedRange().location)
    }

    /// Apply a choice only if the source and insertion point still match its snapshot.
    @discardableResult
    public func applyCompletion(_ completion: LaTeXCompletion, forSource source: String) -> Bool {
        guard isEditable, !hasMarkedText(), string.utf16.elementsEqual(source.utf16),
              completions().contains(completion)
        else { return false }
        let expected = (source as NSString).replacingCharacters(
            in: completion.replacementRange, with: completion.insertedText
        )
        breakUndoCoalescing()
        insertText(completion.insertedText, replacementRange: completion.replacementRange)
        breakUndoCoalescing()
        return string.utf16.elementsEqual(expected.utf16)
    }
}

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
            highlightRenderer.invalidate()
            refreshAnalysis()
        }
    }

    public var highlightsEnabled = true {
        didSet {
            highlightRenderer.invalidate()
            refreshAnalysis()
        }
    }

    public var completionProvider = LaTeXCompletionProvider() {
        didSet { cachedCompletions = nil }
    }

    /// Delivered synchronously on subscription and when the outline changes, after committed
    /// edits (including undo and redo) or source replacement. Ranges use UTF-16 offsets in
    /// the delivered document snapshot. Composition defers delivery until it commits.
    /// A callback may synchronously replace the source; capture the view weakly if needed
    /// to avoid retaining it through this closure.
    public var onSectionsChanged: (([LaTeXSection]) -> Void)? {
        didSet {
            lastReportedSections = nil
            refreshAnalysis()
        }
    }

    /// Delivered synchronously for changed, committed user edits, completions, undo and redo.
    /// Marked text is deferred until commit; `setSource(_:)` does not call this closure.
    /// The callback may synchronously replace the source. Capture the view weakly if needed
    /// to avoid retaining it through this closure.
    public var onSourceChanged: ((String) -> Void)?

    private let editorUndoManager = UndoManager()
    /// Each view owns its undo history, allowing source replacement to clear it safely.
    public override var undoManager: UndoManager? { editorUndoManager }

    private let analyzer = LaTeXAnalyzer()
    private var lastReportedSource = ""
    private var lastReportedSections: [LaTeXSection]?
    private var sourceRevision = 0
    private let highlightRenderer = HighlightRenderer()
    private var cachedAnalysis: (revision: Int, source: String, analysis: LaTeXAnalysis, codeUnits: [UInt16])?
    private var cachedCompletions: (source: String, selection: NSRange, choices: [LaTeXCompletion])?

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
    /// Clears this view's undo history and refreshes the outline without reporting a source edit.
    public func setSource(_ source: String) {
        sourceRevision += 1
        cachedAnalysis = nil
        cachedCompletions = nil
        editorUndoManager.removeAllActions()
        highlightRenderer.invalidate()
        string = source
        lastReportedSource = source
        refreshAnalysis()
    }

    public override func didChangeText() {
        super.didChangeText()
        processTextChange()
    }

    public override func unmarkText() {
        super.unmarkText()
        highlightRenderer.invalidate()
        processTextChange()
    }

    private func processTextChange() {
        sourceRevision += 1
        cachedAnalysis = nil
        cachedCompletions = nil
        let revision = sourceRevision
        let source = string
        reportCommittedSource(source)
        if revision == sourceRevision { refreshAnalysis(source) }
    }

    private func reportCommittedSource(_ source: String) {
        guard !hasMarkedText(), !sameSnapshot(source, lastReportedSource) else { return }
        lastReportedSource = source
        onSourceChanged?(source)
    }

    /// During marked-text input, analysis waits until the input method commits it.
    public func refreshAnalysis() {
        highlightRenderer.invalidate()
        refreshAnalysis(string)
    }

    private func refreshAnalysis(_ source: String) {
        guard !hasMarkedText() else { return }
        let analysis: LaTeXAnalysis
        let codeUnits: [UInt16]
        if let cachedAnalysis, cachedAnalysis.revision == sourceRevision,
           sameSnapshot(cachedAnalysis.source, source) {
            analysis = cachedAnalysis.analysis
            codeUnits = cachedAnalysis.codeUnits
        } else {
            let result = analyzer.analyzeForRendering(source)
            analysis = result.analysis
            codeUnits = result.codeUnits
            cachedAnalysis = (sourceRevision, source, analysis, codeUnits)
        }
        if let layoutManager {
            highlightRenderer.update(codeUnits, highlights: analysis.highlights, layoutManager: layoutManager,
                                     highlightsEnabled: highlightsEnabled, colorForHighlight: colorForHighlight)
        }
        if analysis.sections != lastReportedSections {
            lastReportedSections = analysis.sections
            onSectionsChanged?(analysis.sections)
        }
    }

    /// Compute choices for an insertion point. The host decides how to show them.
    public func completions() -> [LaTeXCompletion] {
        let selection = selectedRange()
        guard isEditable, !hasMarkedText(), selection.length == 0 else { return [] }
        let source = string
        if let cachedCompletions, cachedCompletions.selection == selection,
           sameSnapshot(cachedCompletions.source, source) {
            return cachedCompletions.choices
        }
        let choices = completionProvider.completions(in: source, atUTF16Offset: selection.location)
        cachedCompletions = (source, selection, choices)
        return choices
    }

    /// Apply a choice only if the source, insertion point and current provider still match.
    /// Pass the exact UTF-16 snapshot used to obtain the choice; stale choices are rejected.
    /// The edit is one undo step. `onSourceChanged` is delivered during the edit; the
    /// completion's `selectionInInsertedText` is applied after it, unless the callback
    /// replaced the source. Undo restores the previous text without restoring that selection.
    @discardableResult
    public func applyCompletion(_ completion: LaTeXCompletion, forSource source: String) -> Bool {
        guard isEditable, !hasMarkedText(), sameSnapshot(string, source),
              completions().contains(completion),
              let expected = completion.applied(to: source)
        else { return false }
        breakUndoCoalescing()
        insertText(completion.insertedText, replacementRange: completion.replacementRange)
        breakUndoCoalescing()
        guard sameSnapshot(string, expected.source) else { return false }
        setSelectedRange(expected.selection)
        scrollRangeToVisible(expected.selection)
        return true
    }
}

// Literal comparison distinguishes canonically equivalent UTF-16 snapshots.
private func sameSnapshot(_ lhs: String, _ rhs: String) -> Bool {
    let left = lhs as NSString
    let right = rhs as NSString
    return left.length == right.length && left.compare(rhs, options: .literal) == .orderedSame
}

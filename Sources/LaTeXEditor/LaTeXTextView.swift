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

    /// When true, structure problems from `LaTeXAnalysis.diagnostics` are underlined with
    /// temporary layout attributes that do not change the text or register undo operations.
    public var underlinesDiagnostics = false {
        didSet { refreshAnalysis() }
    }

    public var diagnosticUnderlineColor: NSColor = .systemRed {
        didSet { refreshAnalysis() }
    }

    public var completionProvider = LaTeXCompletionProvider() {
        didSet { cachedCompletions = nil }
    }

    /// When true, completion also offers the `\label` and `\bibitem` keys defined in the
    /// current source, after the provider's own labels and citation keys.
    public var completesDocumentDefinitions = false {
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

    /// Delivered like `onSectionsChanged`: on subscription and whenever the structure
    /// problems change. Ranges use UTF-16 offsets in the delivered document snapshot.
    public var onDiagnosticsChanged: (([LaTeXDiagnostic]) -> Void)? {
        didSet {
            lastReportedDiagnostics = nil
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
    private var lastReportedDiagnostics: [LaTeXDiagnostic]?
    /// Underlined ranges and the snapshot they were applied to. Nil means nothing is drawn.
    private var underlinedDiagnostics: (codeUnits: [UInt16], ranges: [NSRange])?
    private var sourceRevision = 0
    private let highlightRenderer = HighlightRenderer()
    private var cachedAnalysis: (revision: Int, source: String, analysis: LaTeXAnalysis, codeUnits: [UInt16])?
    private var cachedCompletions: (source: String, selection: NSRange, choices: [LaTeXCompletion])?
    private lazy var completionListView: CompletionList = {
        let list = CompletionList()
        list.strings = strings
        list.onAccept = { [weak self] choice in self?.acceptListed(choice) }
        return list
    }()
    private var typingInsertion = false
    /// Remaining Tab stops of the last accepted snippet and the text it occupies, in the
    /// current source. Edits shift both; an edit across a stop or a region boundary ends it.
    private var snippet: (stops: [Int], region: NSRange)?
    private var applyingCompletion = false

    @objc public func undo(_ sender: Any?) {
        guard isEditable else { return }
        hideCompletionList()
        snippet = nil
        breakUndoCoalescing()
        editorUndoManager.undo()
    }

    @objc public func redo(_ sender: Any?) {
        guard isEditable else { return }
        hideCompletionList()
        snippet = nil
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
        hideCompletionList()
        snippet = nil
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
        let typed = typingInsertion
        let source = string
        reportCommittedSource(source)
        if revision == sourceRevision { refreshAnalysis(source) }
        if revision == sourceRevision && !hasMarkedText() { updateCompletionListAfterEdit(typed: typed) }
    }

    private func reportCommittedSource(_ source: String) {
        guard !hasMarkedText(), !sameSnapshot(source, lastReportedSource) else { return }
        lastReportedSource = source
        onSourceChanged?(source)
    }

    /// During marked-text input, analysis waits until the input method commits it.
    public func refreshAnalysis() {
        highlightRenderer.invalidate()
        if underlinedDiagnostics != nil { clearDiagnosticUnderlines() }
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
        renderDiagnosticUnderlines(underlinesDiagnostics ? underlineRanges(analysis.diagnostics, in: codeUnits) : [],
                                   in: codeUnits)
        let revision = sourceRevision
        if analysis.sections != lastReportedSections {
            lastReportedSections = analysis.sections
            onSectionsChanged?(analysis.sections)
        }
        // A sections callback may replace the source; its own refresh reports the new state.
        if revision == sourceRevision, analysis.diagnostics != lastReportedDiagnostics {
            lastReportedDiagnostics = analysis.diagnostics
            onDiagnosticsChanged?(analysis.diagnostics)
        }
    }

    /// A lone brace is hard to see underlined, so an unclosed group is marked to the end of its line.
    private func underlineRanges(_ diagnostics: [LaTeXDiagnostic], in text: [UInt16]) -> [NSRange] {
        diagnostics.map { diagnostic in
            guard diagnostic.kind == .unclosedGroup else { return diagnostic.range }
            var end = NSMaxRange(diagnostic.range)
            while end < text.count && text[end] != 10 && text[end] != 13 { end += 1 }
            return NSRange(location: diagnostic.range.location, length: end - diagnostic.range.location)
        }
    }

    /// Temporary attributes shift with edits and can extend to adjacent insertions. Only the
    /// previous underlines, shifted by the edit, and the edited span are cleared, so typing
    /// in a large document does not invalidate all of it. Documents without problems cost nothing.
    private func renderDiagnosticUnderlines(_ ranges: [NSRange], in text: [UInt16]) {
        guard let layoutManager else { return }
        if let underlined = underlinedDiagnostics {
            let span = changedSpan(from: underlined.codeUnits, to: text)
            if span == nil && underlined.ranges == ranges { return }
            var stale = underlined.ranges
            if let (prefix, oldEnd, newEnd) = span {
                func mapped(_ offset: Int) -> Int {
                    offset <= prefix ? offset : offset >= oldEnd ? offset + newEnd - oldEnd : newEnd
                }
                stale = stale.map { NSRange(location: mapped($0.location),
                                            length: mapped(NSMaxRange($0)) - mapped($0.location)) }
                // Characters inserted next to an underline can inherit it.
                stale.append(NSRange(location: max(0, prefix - 1), length: newEnd + 1 - max(0, prefix - 1)))
            }
            for range in stale {
                let clamped = NSIntersectionRange(range, NSRange(location: 0, length: text.count))
                guard clamped.length > 0 else { continue }
                layoutManager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: clamped)
                layoutManager.removeTemporaryAttribute(.underlineColor, forCharacterRange: clamped)
            }
            underlinedDiagnostics = nil
        }
        guard !ranges.isEmpty else { return }
        let style = NSUnderlineStyle([.thick, .patternDot]).rawValue
        for range in ranges {
            layoutManager.addTemporaryAttributes([.underlineStyle: style, .underlineColor: diagnosticUnderlineColor],
                                                 forCharacterRange: range)
        }
        underlinedDiagnostics = (text, ranges)
    }

    private func clearDiagnosticUnderlines() {
        underlinedDiagnostics = nil
        guard let layoutManager else { return }
        let all = NSRange(location: 0, length: (string as NSString).length)
        layoutManager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: all)
        layoutManager.removeTemporaryAttribute(.underlineColor, forCharacterRange: all)
    }

    /// The analysis of the current source, reusing the cached result for this revision.
    private func currentAnalysis() -> LaTeXAnalysis {
        let source = string
        if let cachedAnalysis, cachedAnalysis.revision == sourceRevision,
           sameSnapshot(cachedAnalysis.source, source) {
            return cachedAnalysis.analysis
        }
        let result = analyzer.analyzeForRendering(source)
        cachedAnalysis = (sourceRevision, source, result.analysis, result.codeUnits)
        return result.analysis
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
        var provider = completionProvider
        if completesDocumentDefinitions {
            let analysis = currentAnalysis()
            provider.labels = merged(provider.labels, analysis.labels)
            provider.citationKeys = merged(provider.citationKeys, analysis.citationKeys)
        }
        let choices = provider.completions(in: source, atUTF16Offset: selection.location)
        cachedCompletions = (source, selection, choices)
        return choices
    }

    private func merged(_ first: [String], _ second: [String]) -> [String] {
        var seen = Set(first)
        return first + second.filter { seen.insert($0).inserted }
    }

    // MARK: Completion list

    /// Shows the view's choices on Esc or Control-Space, and with `.whileTyping` also after
    /// typing inside a command, environment name, label or citation key. Keyboard focus stays
    /// in the view: Up and Down move, Return or Tab accept, Esc closes and typing filters.
    /// A choice is never inserted without the user picking it.
    public enum CompletionListMode: Sendable {
        case off, onRequest, whileTyping
    }

    public var completionList: CompletionListMode = .off {
        didSet { if completionList == .off { hideCompletionList() } }
    }

    public var isShowingCompletionList: Bool { completionListView.isVisible }

    /// Text for the completion list and its VoiceOver announcements. Defaults to the
    /// built-in strings matching the app's localization.
    public var strings = LaTeXStrings.preferred() {
        didSet { completionListView.strings = strings }
    }

    /// With `completionList` off, Esc keeps the standard NSTextView behavior.
    public override func complete(_ sender: Any?) {
        guard completionList != .off else { return super.complete(sender) }
        presentCompletionList(requested: true)
    }

    public override func doCommand(by selector: Selector) {
        if completionListView.isVisible {
            switch selector {
            case #selector(moveDown(_:)):
                return completionListView.move(by: 1)
            case #selector(moveUp(_:)):
                return completionListView.move(by: -1)
            case #selector(insertNewline(_:)), #selector(insertTab(_:)):
                if let choice = completionListView.selected { return acceptListed(choice) }
            case #selector(cancelOperation(_:)):
                return hideCompletionList()
            case #selector(deleteBackward(_:)), #selector(deleteForward(_:)):
                break // The edit refilters the list.
            default:
                hideCompletionList()
            }
        } else if selector == #selector(insertTab(_:)), let target = nextSnippetStop() {
            setSelectedRange(NSRange(location: target, length: 0))
            scrollRangeToVisible(NSRange(location: target, length: 0))
            return
        } else if completionList != .off,
                  selector == #selector(cancelOperation(_:)) || selector == #selector(complete(_:)) {
            // Esc and Option-Esc open the list directly rather than relying on NSTextView routing.
            return presentCompletionList(requested: true)
        }
        super.doCommand(by: selector)
    }

    /// Control-Space opens the list like Esc. macOS may reserve it for switching input
    /// sources, in which case the view never receives it.
    public override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if completionList != .off, modifiers == .control, event.charactersIgnoringModifiers == " ",
           !hasMarkedText() {
            return presentCompletionList(requested: true)
        }
        super.keyDown(with: event)
    }

    public override func mouseDown(with event: NSEvent) {
        hideCompletionList()
        snippet = nil
        super.mouseDown(with: event)
    }

    public override func resignFirstResponder() -> Bool {
        hideCompletionList()
        return super.resignFirstResponder()
    }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        hideCompletionList()
        super.viewWillMove(toWindow: newWindow)
    }

    public override func insertText(_ string: Any, replacementRange: NSRange) {
        let wasTyping = typingInsertion
        typingInsertion = !applyingCompletion
        defer { typingInsertion = wasTyping }
        super.insertText(string, replacementRange: replacementRange)
    }

    private func presentCompletionList(requested: Bool) {
        let choices = completions()
        guard let first = choices.first else {
            hideCompletionList()
            if requested { NSSound.beep() }
            return
        }
        // While typing, stay quiet once the text already matches every choice.
        if !requested {
            let typed = (string as NSString).substring(with: first.replacementRange)
            if choices.allSatisfy({ $0.label == typed }) { return hideCompletionList() }
        }
        let caret = firstRect(forCharacterRange: NSRange(location: first.replacementRange.location, length: 0),
                              actualRange: nil)
        completionListView.show(choices, below: caret, in: window)
    }

    /// After an edit, refilter an open list, or open one when typing could start a completion.
    private func updateCompletionListAfterEdit(typed: Bool) {
        if completionListView.isVisible {
            presentCompletionList(requested: false)
        } else if typed, completionList == .whileTyping, mayStartCompletion() {
            presentCompletionList(requested: false)
        }
    }

    /// A cheap check before scanning: the caret follows `\`, `{` or `,` with no whitespace between.
    private func mayStartCompletion() -> Bool {
        let selection = selectedRange()
        guard selection.length == 0 else { return false }
        let text = string as NSString
        var index = selection.location - 1
        let limit = max(0, selection.location - 128)
        while index >= limit {
            let c = text.character(at: index)
            if c == 92 || c == 123 || c == 44 { return true }
            if c == 32 || c == 9 || c == 10 || c == 13 || c == 125 || c == 37 { return false }
            index -= 1
        }
        return false
    }

    /// Tab moves to the next stop only while the insertion point is inside the snippet.
    private func nextSnippetStop() -> Int? {
        guard let current = snippet else { return nil }
        let selection = selectedRange()
        guard selection.location >= current.region.location,
              NSMaxRange(selection) <= NSMaxRange(current.region),
              let target = current.stops.first else {
            snippet = nil
            return nil
        }
        let remaining = Array(current.stops.dropFirst())
        snippet = remaining.isEmpty ? nil : (remaining, current.region)
        return target
    }

    public override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
        guard super.shouldChangeText(in: range, replacementString: replacementString) else { return false }
        if let replacement = replacementString, let current = snippet {
            snippet = shifted(current, by: range, replacementLength: (replacement as NSString).length)
        }
        return true
    }

    private func shifted(_ snippet: (stops: [Int], region: NSRange), by range: NSRange,
                         replacementLength: Int) -> (stops: [Int], region: NSRange)? {
        let delta = replacementLength - range.length
        let region = snippet.region
        var newRegion = region
        if NSMaxRange(range) <= region.location && !(range.length == 0 && range.location == region.location) {
            newRegion.location += delta
        } else if range.location >= region.location && NSMaxRange(range) <= NSMaxRange(region) {
            newRegion.length += delta
        } else if range.location > NSMaxRange(region) || (range.location == NSMaxRange(region) && range.length > 0) {
            // An edit after the snippet leaves it unchanged.
        } else {
            return nil
        }
        var stops: [Int] = []
        for stop in snippet.stops {
            if stop >= NSMaxRange(range) {
                stops.append(stop + delta)
            } else if stop <= range.location {
                stops.append(stop)
            } else {
                return nil
            }
        }
        return (stops, newRegion)
    }

    private func acceptListed(_ choice: LaTeXCompletion) {
        hideCompletionList()
        applyCompletion(choice, forSource: string)
    }

    private func hideCompletionList() {
        if completionListView.isVisible { completionListView.hide() }
    }

    /// Apply a choice only if the source, insertion point and current provider still match.
    /// Pass the exact UTF-16 snapshot used to obtain the choice; stale choices are rejected.
    /// The edit is one undo step. `onSourceChanged` is delivered during the edit; the
    /// completion's `selectionInInsertedText` is applied after it, unless the callback
    /// replaced the source. Undo restores the previous text without restoring that selection.
    @discardableResult
    public func applyCompletion(_ completion: LaTeXCompletion, forSource source: String) -> Bool {
        guard isEditable, !hasMarkedText(), sameSnapshot(string, source),
              completions().contains(completion)
        else { return false }
        // A presented choice has valid ranges for this snapshot, so the result is checked by
        // revision and by the inserted span instead of rebuilding and comparing the document.
        let revision = sourceRevision
        let inserted = NSRange(location: completion.replacementRange.location,
                               length: (completion.insertedText as NSString).length)
        let expectedLength = (source as NSString).length - completion.replacementRange.length + inserted.length
        hideCompletionList()
        breakUndoCoalescing()
        applyingCompletion = true
        insertText(completion.insertedText, replacementRange: completion.replacementRange)
        applyingCompletion = false
        breakUndoCoalescing()
        let text = string as NSString
        guard sourceRevision == revision + 1, text.length == expectedLength,
              text.substring(with: inserted) == completion.insertedText else { return false }
        let selection = NSRange(location: inserted.location + completion.selectionInInsertedText.location,
                                length: completion.selectionInInsertedText.length)
        setSelectedRange(selection)
        scrollRangeToVisible(selection)
        snippet = completion.tabStops.isEmpty ? nil
            : (completion.tabStops.map { inserted.location + $0 }, inserted)
        return true
    }
}

/// Compares UTF-16 code units exactly, so canonically equivalent snapshots differ.
/// Chunked buffers avoid `NSString.compare`, which costs milliseconds on large documents.
private func sameSnapshot(_ lhs: String, _ rhs: String) -> Bool {
    let left = lhs as NSString
    let right = rhs as NSString
    if left === right { return true }
    let length = left.length
    guard length == right.length else { return false }
    if let a = CFStringGetCharactersPtr(left), let b = CFStringGetCharactersPtr(right) {
        return memcmp(a, b, length * MemoryLayout<unichar>.size) == 0
    }
    let chunk = 16_384
    var a = [unichar](repeating: 0, count: min(chunk, length))
    var b = a
    var location = 0
    while location < length {
        let range = NSRange(location: location, length: min(chunk, length - location))
        left.getCharacters(&a, range: range)
        right.getCharacters(&b, range: range)
        if memcmp(a, b, range.length * MemoryLayout<unichar>.size) != 0 { return false }
        location = NSMaxRange(range)
    }
    return true
}

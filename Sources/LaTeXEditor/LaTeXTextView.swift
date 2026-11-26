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
        didSet { refreshAnalysis() }
    }

    public var highlightsEnabled = true {
        didSet { refreshAnalysis() }
    }

    public var completionProvider = LaTeXCompletionProvider()

    /// Called when the section outline is refreshed. Ranges refer to the current string.
    public var onSectionsChanged: (([LaTeXSection]) -> Void)? {
        didSet { refreshAnalysis() }
    }

    /// Called after a user edit or an accepted completion.
    public var onSourceChanged: ((String) -> Void)?

    private let editorUndoManager = UndoManager()
    /// Each view owns its undo history, allowing source replacement to clear it safely.
    public override var undoManager: UndoManager? { editorUndoManager }

    private let analyzer = LaTeXAnalyzer()
    private var lastReportedSource = ""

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
        editorUndoManager.removeAllActions()
        string = source
        lastReportedSource = source
        refreshAnalysis()
    }

    public override func didChangeText() {
        super.didChangeText()
        reportCommittedSource()
        refreshAnalysis()
    }

    public override func unmarkText() {
        super.unmarkText()
        reportCommittedSource()
        refreshAnalysis()
    }

    private func reportCommittedSource() {
        guard !hasMarkedText(), !string.utf16.elementsEqual(lastReportedSource.utf16) else { return }
        lastReportedSource = string
        onSourceChanged?(string)
    }

    /// During marked-text input, analysis waits until the input method commits it.
    public func refreshAnalysis() {
        guard !hasMarkedText() else { return }
        let analysis = analyzer.analyze(string)
        if let layoutManager {
            let fullRange = NSRange(location: 0, length: (string as NSString).length)
            layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: fullRange)
            if highlightsEnabled {
                for highlight in analysis.highlights {
                    if let color = colorForHighlight(highlight.kind) {
                        layoutManager.addTemporaryAttribute(
                            .foregroundColor, value: color, forCharacterRange: highlight.range
                        )
                    }
                }
            }
        }
        onSectionsChanged?(analysis.sections)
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
        insertText(completion.insertedText, replacementRange: completion.replacementRange)
        return string.utf16.elementsEqual(expected.utf16)
    }
}

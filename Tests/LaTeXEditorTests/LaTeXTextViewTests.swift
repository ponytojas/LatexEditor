import AppKit
import Testing
import LaTeXCore
@testable import LaTeXEditor

@MainActor
@Test func highlightingKeepsTextAndSelection() throws {
    let view = LaTeXTextView()
    view.setSource("😀 \\section{Intro}")
    view.setSelectedRange(NSRange(location: 3, length: 8))
    let original = view.string
    view.refreshAnalysis()
    #expect(view.string == original)
    #expect(view.selectedRange() == NSRange(location: 3, length: 8))
    let layout = try #require(view.layoutManager)
    #expect(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 3, effectiveRange: nil) != nil)
    view.highlightsEnabled = false
    #expect(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 3, effectiveRange: nil) == nil)
}

@MainActor
@Test func outlineAndCompletionFollowCurrentSource() throws {
    let view = LaTeXTextView()
    var titles: [String] = []
    view.onSectionsChanged = { titles = $0.map(\.title) }
    view.setSource("\\section{First}\n\\sec")
    #expect(titles == ["First"])
    view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
    let source = view.string
    let choice = try #require(view.completions().first { $0.insertedText == "\\section" })
    #expect(view.applyCompletion(choice, forSource: source))
    #expect(view.string == "\\section{First}\n\\section")
    #expect(!view.applyCompletion(choice, forSource: source))
}

@MainActor
private final class EditingDelegate: NSObject, NSTextViewDelegate {
    var changes = 0
    var allow = true

    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        changes += 1
        return allow
    }
}

@MainActor
@Test func completionUsesOneChangeCallbackAndSupportsUndo() throws {
    _ = NSApplication.shared
    let view = LaTeXTextView()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = view
    let delegate = EditingDelegate()
    view.delegate = delegate
    view.setSource("\\sec")
    view.setSelectedRange(NSRange(location: 4, length: 0))
    let choice = try #require(view.completions().first { $0.insertedText == "\\section" })
    #expect(view.textStorage != nil)
    #expect(view.applyCompletion(choice, forSource: "\\sec"))
    #expect(delegate.changes == 1)
    #expect(view.string == "\\section")
    let undo = try #require(view.undoManager)
    undo.undo()
    #expect(view.string == "\\sec")
    view.setSelectedRange(NSRange(location: 4, length: 0))
    delegate.allow = false
    #expect(!view.applyCompletion(choice, forSource: "\\sec"))
    #expect(view.string == "\\sec")
}

@MainActor
@Test func markedTextDefersHighlightingUntilCommit() throws {
    _ = NSApplication.shared
    let view = LaTeXTextView()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = view
    view.setSource("\\sec")
    view.setSelectedRange(NSRange(location: 4, length: 0))
    var reported: [String] = []
    view.onSourceChanged = { reported.append($0) }
    var outlines = 0
    view.onSectionsChanged = { _ in outlines += 1 }
    outlines = 0
    view.setMarkedText("é", selectedRange: NSRange(location: 1, length: 0), replacementRange: view.selectedRange())
    #expect(view.hasMarkedText())
    #expect(reported.isEmpty)
    #expect(view.completions().isEmpty)
    view.refreshAnalysis()
    #expect(outlines == 0)
    view.unmarkText()
    #expect(!view.hasMarkedText())
    #expect(outlines == 0)
    #expect(view.string == "\\secé")
    #expect(reported == ["\\secé"])
}

@MainActor
@Test func replacingSourceDoesNotUndoPreviousDocumentEdit() throws {
    _ = NSApplication.shared
    let view = LaTeXTextView()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = view
    view.setSource("\\sec")
    view.setSelectedRange(NSRange(location: 4, length: 0))
    let choice = try #require(view.completions().first { $0.insertedText == "\\section" })
    #expect(view.applyCompletion(choice, forSource: "\\sec"))
    view.setSource("other")
    view.undoManager?.undo()
    #expect(view.string == "other")
}

@MainActor
@Test func completionRejectsCanonicallyEqualDifferentSnapshots() throws {
    let view = LaTeXTextView()
    let source = "é \\sec"
    view.setSource(source)
    view.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
    let choice = try #require(view.completions().first)
    #expect(!view.applyCompletion(choice, forSource: "e\u{301} \\sec"))
    #expect(view.string == source)
}

@MainActor
@Test func environmentCompletionIsAnUndoableTextEdit() throws {
    _ = NSApplication.shared
    let view = LaTeXTextView()
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
        styleMask: [.titled], backing: .buffered, defer: false
    )
    window.contentView = view

    let original = #"😀 \begin{equOld}"#
    view.setSource(original)
    view.setSelectedRange(NSRange(location: #"😀 \begin{equ"#.utf16.count, length: 0))
    let suggestion = try #require(view.completions().first { $0.insertedText == "equation" })
    #expect(view.applyCompletion(suggestion, forSource: original))
    #expect(view.string == #"😀 \begin{equation}"#)

    let undo = try #require(view.undoManager)
    undo.undo()
    #expect(view.string == original)
}

@MainActor
@Test func citationCompletionPreservesNeighboringKeys() throws {
    let view = LaTeXTextView()
    view.completionProvider = LaTeXCompletionProvider(citationKeys: ["knuth", "lamport"])
    let original = #"📚 \cite{knuth, lamWrong, texbook}"#
    view.setSource(original)
    view.setSelectedRange(NSRange(location: #"📚 \cite{knuth, lam"#.utf16.count, length: 0))

    let suggestion = try #require(view.completions().first)
    #expect(suggestion.insertedText == "lamport")
    #expect(view.applyCompletion(suggestion, forSource: original))
    #expect(view.string == #"📚 \cite{knuth, lamport, texbook}"#)
}


@MainActor
@Test func undoAndRedoTravelThroughTheResponderChain() throws {
    _ = NSApplication.shared
    let view = LaTeXTextView()
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
        styleMask: [.titled], backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = view
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
    defer { window.orderOut(nil) }

    view.setSource("")
    view.insertText("a", replacementRange: NSRange(location: 0, length: 0))
    let undoItem = NSMenuItem(title: "Undo", action: #selector(LaTeXTextView.undo(_:)), keyEquivalent: "z")
    let redoItem = NSMenuItem(title: "Redo", action: #selector(LaTeXTextView.redo(_:)), keyEquivalent: "Z")
    #expect(view.validateMenuItem(undoItem))
    #expect(!view.validateMenuItem(redoItem))
    #expect(view.tryToPerform(undoItem.action!, with: undoItem))
    #expect(view.string.isEmpty)
    #expect(view.validateMenuItem(redoItem))
    #expect(view.tryToPerform(redoItem.action!, with: redoItem))
    #expect(view.string == "a")
}

@MainActor
@Test func undoCompletionKeepsTextTypedBeforeIt() throws {
    _ = NSApplication.shared
    let view = LaTeXTextView()
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
        styleMask: [.titled], backing: .buffered, defer: false
    )
    window.contentView = view
    view.setSource("")
    view.insertText(#"\sec"#, replacementRange: NSRange(location: 0, length: 0))
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
    let choice = try #require(view.completions().first { $0.insertedText == #"\section"# })
    #expect(view.applyCompletion(choice, forSource: #"\sec"#))
    view.undo(nil)
    #expect(view.string == #"\sec"#)
    view.undo(nil)
    #expect(view.string.isEmpty)
}

@MainActor
@Test func outlineCallbacksOnlyReportChangesAndInitialSubscription() {
    let view = LaTeXTextView()
    view.setSource(#"\section{Intro}"#)
    var reports = 0
    view.onSectionsChanged = { _ in reports += 1 }
    #expect(reports == 1)
    view.refreshAnalysis()
    #expect(reports == 1)
    view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
    view.insertText(" text", replacementRange: view.selectedRange())
    #expect(reports == 1)
    view.setSource(#"\section{New}"#)
    #expect(reports == 2)
    view.onSectionsChanged = { _ in reports += 1 }
    #expect(reports == 3)
}


@MainActor
@Test func sourceCallbackMayReplaceTheDocument() {
    let view = LaTeXTextView()
    view.setSource(#"\section{Old}"#)
    view.onSourceChanged = { _ in view.setSource("new") }
    view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
    view.insertText("x", replacementRange: view.selectedRange())
    #expect(view.string == "new")
}

@MainActor
@Test func readOnlyEditorCannotUndoOrRedo() {
    _ = NSApplication.shared
    let view = LaTeXTextView()
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
        styleMask: [.titled], backing: .buffered, defer: false
    )
    window.contentView = view
    view.insertText("a", replacementRange: NSRange(location: 0, length: 0))
    view.isEditable = false
    let undoItem = NSMenuItem(title: "Undo", action: #selector(LaTeXTextView.undo(_:)), keyEquivalent: "z")
    #expect(!view.validateMenuItem(undoItem))
    view.undo(nil)
    #expect(view.string == "a")
}

@MainActor
@Test func incrementalHighlightingMatchesFreshViews() throws {
    let view = LaTeXTextView()
    let source = #"😀 \section{Title}"# + "\nplain % comment\n" + #"\textbf{Text}"#
    view.setSource(source)

    func check() throws {
        let fresh = LaTeXTextView()
        fresh.colorForHighlight = view.colorForHighlight
        fresh.highlightsEnabled = view.highlightsEnabled
        fresh.setSource(view.string)
        let currentLayout = try #require(view.layoutManager)
        let expectedLayout = try #require(fresh.layoutManager)
        for offset in 0..<view.string.utf16.count {
            let actual = currentLayout.temporaryAttribute(.foregroundColor, atCharacterIndex: offset, effectiveRange: nil) as? NSColor
            let expected = expectedLayout.temporaryAttribute(.foregroundColor, atCharacterIndex: offset, effectiveRange: nil) as? NSColor
            #expect(actual == expected, "Offset \(offset) in \(view.string)")
        }
    }

    func replace(_ range: NSRange, _ replacement: String) {
        view.insertText(replacement, replacementRange: range)
    }

    try check()
    replace(NSRange(location: 0, length: 0), "x")
    try check()
    let comment = (view.string as NSString).range(of: "%")
    replace(comment, "")
    try check()
    let command = (view.string as NSString).range(of: #"\textbf"#)
    replace(NSRange(location: command.location, length: 0), "% ")
    try check()
    replace(NSRange(location: command.location, length: 2), "")
    try check()
    let brace = (view.string as NSString).range(of: "{Title}")
    replace(NSRange(location: brace.location + 1, length: 5), "😀")
    try check()
    view.colorForHighlight = { _ in .systemPink }
    try check()
    view.highlightsEnabled = false
    try check()
    view.highlightsEnabled = true
    try check()
}


@MainActor
@Test func explicitRefreshUpdatesMutablePalette() throws {
    let view = LaTeXTextView()
    var color = NSColor.systemRed
    view.colorForHighlight = { _ in color }
    view.setSource(#"\section{Title}"#)
    let layout = try #require(view.layoutManager)
    #expect(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) as? NSColor == .systemRed)
    color = .systemBlue
    view.refreshAnalysis()
    #expect(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) as? NSColor == .systemBlue)
}

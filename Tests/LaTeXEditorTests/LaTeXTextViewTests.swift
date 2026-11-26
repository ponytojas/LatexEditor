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
    #expect(outlines > 0)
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

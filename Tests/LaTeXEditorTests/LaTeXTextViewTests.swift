import AppKit
import Testing
import LaTeXCore
import LaTeXEditor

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

@MainActor
@Test func reentrantSourceReplacementReportsOnlyReplacementOutline() {
    let view = LaTeXTextView()
    view.setSource(#"\section{Old}"#)
    var outlines: [[String]] = []
    view.onSectionsChanged = { outlines.append($0.map(\.title)) }
    view.onSourceChanged = { [weak view] _ in view?.setSource(#"\section{Replacement}"#) }
    view.insertText(#"\section{Stale}"#, replacementRange: NSRange(location: 0, length: view.string.utf16.count))
    #expect(outlines == [["Old"], ["Replacement"]])
}

@MainActor
@Test func refreshRecognizesDirectSourceChangesAndResubscription() {
    let view = LaTeXTextView()
    view.setSource(#"\section{First}"#)
    view.string = #"\section{Second}"#
    var titles: [String] = []
    view.onSectionsChanged = { titles = $0.map(\.title) }
    #expect(titles == ["Second"])
    view.string = #"\section{Third}"#
    view.refreshAnalysis()
    #expect(titles == ["Third"])
}

@MainActor
@Test func presentedCompletionsFollowProviderSelectionAndDirectSourceChanges() throws {
    let view = LaTeXTextView()
    view.completionProvider.citationKeys = ["alpha"]
    let source = #"\cite{a}"#
    view.setSource(source)
    view.setSelectedRange(NSRange(location: #"\cite{a"#.utf16.count, length: 0))
    let old = try #require(view.completions().first)
    view.completionProvider.citationKeys = ["another"]
    #expect(!view.applyCompletion(old, forSource: source))
    #expect(view.completions().map(\.insertedText) == ["another"])

    let current = try #require(view.completions().first)
    view.setSelectedRange(NSRange(location: 0, length: 0))
    #expect(!view.applyCompletion(current, forSource: source))
    view.setSelectedRange(NSRange(location: #"\cite{a"#.utf16.count, length: 0))
    view.string = #"\cite{z}"#
    #expect(!view.applyCompletion(current, forSource: source))
    #expect(view.completions().isEmpty)
}

@MainActor
@Test func completionCanBeAppliedWithoutPresentingChoicesOnThatView() throws {
    let source = #"\sec"#
    let choice = try #require(LaTeXCompletionProvider().completions(in: source, atUTF16Offset: source.utf16.count).first { $0.insertedText == #"\section"# })
    let view = LaTeXTextView()
    view.setSource(source)
    view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
    #expect(view.applyCompletion(choice, forSource: source))
    #expect(view.string == #"\section"#)
}

@MainActor
@Test func completionRejectsReorderedCombiningMarksAtSameUTF16Length() throws {
    let view = LaTeXTextView()
    let source = "a\u{301}\u{327} \\sec"
    let reordered = "a\u{327}\u{301} \\sec"
    #expect(source == reordered)
    #expect(source.utf16.count == reordered.utf16.count)
    view.setSource(source)
    view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
    let choice = try #require(view.completions().first)
    #expect(!view.applyCompletion(choice, forSource: reordered))
}

@MainActor
@Test func highlightSliceHandlesBoundaryAndDistantChanges() throws {
    let view = LaTeXTextView()
    let prefix = String(repeating: #"\textbf{word} "#, count: 100)
    view.setSource(prefix + "\n" + #"\begin{verbatim}"# + "\n" + #"\section{Literal}"# + "\n" + #"\end{verbatim}"# + "\n" + #"\section{After}"#)

    func check() throws {
        let fresh = LaTeXTextView()
        fresh.setSource(view.string)
        let actual = try #require(view.layoutManager)
        let expected = try #require(fresh.layoutManager)
        for offset in 0..<view.string.utf16.count {
            let a = actual.temporaryAttribute(.foregroundColor, atCharacterIndex: offset, effectiveRange: nil) as? NSColor
            let b = expected.temporaryAttribute(.foregroundColor, atCharacterIndex: offset, effectiveRange: nil) as? NSColor
            #expect(a == b, "Mismatch at \(offset)")
        }
    }

    let boundary = (view.string as NSString).range(of: #"\textbf"#).location
    view.insertText("x", replacementRange: NSRange(location: boundary, length: 0))
    try check()
    let begin = (view.string as NSString).range(of: #"\begin{verbatim}"#)
    view.insertText("%", replacementRange: NSRange(location: begin.location, length: 0))
    try check()
    view.insertText("", replacementRange: NSRange(location: begin.location, length: 1))
    try check()
}

@MainActor
@Test func snippetCompletionPlacesCaretAndUndoesInOneStep() throws {
    _ = NSApplication.shared
    let view = LaTeXTextView()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = view
    view.completionProvider = LaTeXCompletionProvider(commands: LaTeXCompletionProvider.snippetCommands)
    view.setSource("😀 ")
    view.setSelectedRange(NSRange(location: 3, length: 0))
    view.insertText("\\sec", replacementRange: view.selectedRange())
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
    var reported: [String] = []
    view.onSourceChanged = { reported.append($0) }
    let source = view.string
    let choice = try #require(view.completions().first { $0.label == "\\section" })
    #expect(view.applyCompletion(choice, forSource: source))
    #expect(view.string == "😀 \\section{}")
    #expect(view.selectedRange() == NSRange(location: ("😀 \\section{" as NSString).length, length: 0))
    #expect(reported == ["😀 \\section{}"])

    view.undo(nil)
    #expect(view.string == "😀 \\sec")
    view.redo(nil)
    #expect(view.string == "😀 \\section{}")
}

@MainActor
@Test func closingEnvironmentCompletionMovesCaretToTheBody() throws {
    let view = LaTeXTextView()
    view.completionProvider = LaTeXCompletionProvider(closesEnvironments: true)
    view.setSource("  \\begin{ite")
    view.setSelectedRange(NSRange(location: 12, length: 0))
    let source = view.string
    let choice = try #require(view.completions().first { $0.label == "itemize" })
    #expect(view.applyCompletion(choice, forSource: source))
    #expect(view.string == "  \\begin{itemize}\n  \n  \\end{itemize}")
    #expect(view.selectedRange() == NSRange(location: 20, length: 0))
}

@MainActor
@Test func diagnosticsAreReportedOnSubscriptionAndChange() {
    let view = LaTeXTextView()
    view.setSource(#"\begin{itemize}"#)
    var reports: [[LaTeXDiagnostic.Kind]] = []
    view.onDiagnosticsChanged = { reports.append($0.map(\.kind)) }
    #expect(reports == [[.unclosedEnvironment("itemize")]])
    view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
    view.insertText(" x", replacementRange: view.selectedRange())
    #expect(reports.count == 1)
    view.insertText(#"\end{itemize}"#, replacementRange: view.selectedRange())
    #expect(reports == [[.unclosedEnvironment("itemize")], []])
}

@MainActor
@Test func documentDefinitionsExtendReferenceAndCitationCompletion() throws {
    let view = LaTeXTextView()
    view.completionProvider = LaTeXCompletionProvider(labels: ["host:label"])
    let source = #"\label{sec:intro}\bibitem{doe2020} \ref{"#
    view.setSource(source)
    view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
    #expect(view.completions().map(\.label) == ["host:label"])
    view.completesDocumentDefinitions = true
    #expect(view.completions().map(\.label) == ["host:label", "sec:intro"])
    let choice = try #require(view.completions().first { $0.label == "sec:intro" })
    #expect(view.applyCompletion(choice, forSource: source))
    #expect(view.string == #"\label{sec:intro}\bibitem{doe2020} \ref{sec:intro"#)

    let cite = #"\bibitem{doe2020} \cite{d"#
    view.setSource(cite)
    view.setSelectedRange(NSRange(location: cite.utf16.count, length: 0))
    #expect(view.completions().map(\.label) == ["doe2020"])
}

@MainActor
@Test func requestedCompletionListNavigatesAcceptsAndCancels() throws {
    let view = LaTeXTextView()
    view.completionProvider = LaTeXCompletionProvider(commands: LaTeXCompletionProvider.snippetCommands)
    view.completionList = .onRequest
    view.setSource("😀 \\su")
    view.setSelectedRange(NSRange(location: 6, length: 0))

    view.complete(nil)
    #expect(view.isShowingCompletionList)
    view.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    #expect(!view.isShowingCompletionList)
    #expect(view.string == "😀 \\su")

    // Choices are \\subsection, \\subsubsection and \\supercite.
    view.complete(nil)
    view.doCommand(by: #selector(NSResponder.moveDown(_:)))
    view.doCommand(by: #selector(NSResponder.moveDown(_:)))
    view.doCommand(by: #selector(NSResponder.moveUp(_:)))
    view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(!view.isShowingCompletionList)
    #expect(view.string == "😀 \\subsubsection{}")
    #expect(view.selectedRange() == NSRange(location: 18, length: 0))

    // Typing a plain character does not open the list in this mode.
    view.insertText("x", replacementRange: view.selectedRange())
    #expect(!view.isShowingCompletionList)
}

@MainActor
@Test func completionListOpensWhileTypingAndNeverInsertsOnItsOwn() throws {
    let view = LaTeXTextView()
    view.completionList = .whileTyping
    view.setSource("Text ")
    func type(_ text: String) {
        for character in text {
            view.insertText(String(character), replacementRange: view.selectedRange())
        }
    }
    view.setSelectedRange(NSRange(location: 5, length: 0))
    type("plain words")
    #expect(!view.isShowingCompletionList)

    type(" \\sectio")
    #expect(view.isShowingCompletionList)
    #expect(view.string == "Text plain words \\sectio")
    // Typing the whole name closes the list; nothing was inserted for the user.
    type("n")
    #expect(!view.isShowingCompletionList)
    #expect(view.string == "Text plain words \\section")

    type(" \\su")
    #expect(view.isShowingCompletionList)
    view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
    #expect(view.isShowingCompletionList)
    type(" ")
    #expect(!view.isShowingCompletionList)

    type("\\sub")
    #expect(view.isShowingCompletionList)
    view.doCommand(by: #selector(NSResponder.moveLeft(_:)))
    #expect(!view.isShowingCompletionList)
    type("s")
    view.undo(nil)
    #expect(!view.isShowingCompletionList)
}

@MainActor
@Test func completionListIsOffByDefault() {
    let view = LaTeXTextView()
    view.setSource("\\su")
    view.setSelectedRange(NSRange(location: 3, length: 0))
    view.insertText("b", replacementRange: view.selectedRange())
    #expect(!view.isShowingCompletionList)
}

@MainActor
@Test func diagnosticUnderlinesFollowProblemsAndDoNotSpread() throws {
    let view = LaTeXTextView()
    let layout = try #require(view.layoutManager)
    func underlined(_ index: Int) -> Bool {
        layout.temporaryAttribute(.underlineStyle, atCharacterIndex: index, effectiveRange: nil) != nil
    }
    // An unclosed group is marked from its brace to the end of the line.
    view.setSource("😀 { text\nnext")
    #expect(!underlined(3))
    view.underlinesDiagnostics = true
    #expect(underlined(3) && underlined(8) && !underlined(2) && !underlined(10))
    #expect(view.string == "😀 { text\nnext")

    // Closing the group removes the problem and its underline.
    view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
    view.insertText("}", replacementRange: view.selectedRange())
    #expect(!underlined(3) && !underlined(8))

    // Typing right after an unexpected closing brace does not extend its underline.
    view.setSource("a } b")
    #expect(underlined(2) && !underlined(3))
    view.setSelectedRange(NSRange(location: 3, length: 0))
    view.insertText("x", replacementRange: view.selectedRange())
    #expect(underlined(2) && !underlined(3))

    view.setSource(#"\begin{itemize}"#)
    #expect(underlined(0) && underlined(14))
    view.underlinesDiagnostics = false
    #expect(!underlined(0))
    #expect(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) != nil)
}

@MainActor
@Test func escapeCommandOpensTheCompletionList() {
    let view = LaTeXTextView()
    view.completionList = .onRequest
    view.setSource("\\su")
    view.setSelectedRange(NSRange(location: 3, length: 0))
    view.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    #expect(view.isShowingCompletionList)
    view.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    #expect(!view.isShowingCompletionList)
    #expect(view.string == "\\su")
}

@MainActor
@Test func tabMovesThroughSnippetStopsWhileTheyShiftWithTyping() throws {
    let view = LaTeXTextView()
    view.completionProvider = LaTeXCompletionProvider(commands: LaTeXCompletionProvider.snippetCommands)
    view.setSource("😀 \\fr tail")
    view.setSelectedRange(NSRange(location: 6, length: 0))
    let choice = try #require(view.completions().first { $0.label == "\\frac" })
    #expect(view.applyCompletion(choice, forSource: view.string))
    #expect(view.string == "😀 \\frac{}{} tail")
    #expect(view.selectedRange().location == 9)

    view.insertText("a+b", replacementRange: view.selectedRange())
    view.doCommand(by: #selector(NSResponder.insertTab(_:)))
    #expect(view.selectedRange() == NSRange(location: 14, length: 0))
    view.insertText("c", replacementRange: view.selectedRange())
    view.doCommand(by: #selector(NSResponder.insertTab(_:)))
    #expect(view.selectedRange() == NSRange(location: 16, length: 0))
    #expect(view.string == "😀 \\frac{a+b}{c} tail")

    // With no stops left, Tab inserts a tab character.
    view.doCommand(by: #selector(NSResponder.insertTab(_:)))
    #expect(view.string == "😀 \\frac{a+b}{c}\t tail")
}

@MainActor
@Test func snippetStopsEndOutsideTheSnippetOrAfterUndo() throws {
    let view = LaTeXTextView()
    view.completionProvider = LaTeXCompletionProvider(commands: LaTeXCompletionProvider.snippetCommands)
    func applySection() throws {
        view.setSource("\\sec\nnext")
        view.setSelectedRange(NSRange(location: 4, length: 0))
        let choice = try #require(view.completions().first { $0.label == "\\section" })
        #expect(view.applyCompletion(choice, forSource: view.string))
    }
    // Moving outside the snippet makes Tab a plain tab again.
    try applySection()
    view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
    view.doCommand(by: #selector(NSResponder.insertTab(_:)))
    #expect(view.string == "\\section{}\nnext\t")

    // An edit before the snippet shifts its stop.
    try applySection()
    view.insertText("%", replacementRange: NSRange(location: 0, length: 0))
    view.setSelectedRange(NSRange(location: 10, length: 0))
    view.doCommand(by: #selector(NSResponder.insertTab(_:)))
    #expect(view.selectedRange() == NSRange(location: 11, length: 0))

    // Undo forgets the stops.
    try applySection()
    view.undo(nil)
    view.setSelectedRange(NSRange(location: 4, length: 0))
    view.doCommand(by: #selector(NSResponder.insertTab(_:)))
    #expect(view.string == "\\sec\t\nnext")
}

@MainActor
@Test func controlSpaceOpensTheCompletionListWithoutInsertingASpace() throws {
    let view = LaTeXTextView()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = view
    view.setSource("\\su")
    view.setSelectedRange(NSRange(location: 3, length: 0))
    func controlSpace() -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: "\u{0}",
                         charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
    }
    view.completionList = .off
    view.keyDown(with: controlSpace())
    #expect(!view.isShowingCompletionList)

    view.setSource("\\su")
    view.setSelectedRange(NSRange(location: 3, length: 0))
    view.completionList = .onRequest
    view.keyDown(with: controlSpace())
    #expect(view.isShowingCompletionList)
    #expect(view.string == "\\su")
}

@MainActor
@Test func documentDefinitionsUseHostDetails() throws {
    let view = LaTeXTextView()
    view.completesDocumentDefinitions = true
    view.completionProvider = LaTeXCompletionProvider(labelDetails: ["sec:intro": "Intro"])
    let source = #"\section{Intro}\label{sec:intro} \ref{s"#
    view.setSource(source)
    view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
    let choice = try #require(view.completions().first)
    #expect(choice.label == "sec:intro" && choice.detail == "Intro")
    #expect(view.applyCompletion(choice, forSource: source))
}

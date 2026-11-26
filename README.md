# LatexEditor

Reusable LaTeX editing tools for Swift. `LaTeXCore` works with text snapshots and can be used by apps with their own editor. The optional `LaTeXEditor` product provides an AppKit text view.

## Getting started

Add this checkout as a local Swift package dependency and select the `LaTeXCore` product. The package uses Swift tools 6.0 and targets macOS 13 or later.

```swift
import Foundation
import LaTeXCore

let source = #"\section{Introduction}"#
let analysis = LaTeXAnalyzer().analyze(source)
let highlights = analysis.highlights
let outline = analysis.sections

let draft = #"\sec"#
let suggestions = LaTeXCompletionProvider().completions(
    in: draft, atUTF16Offset: draft.utf16.count
)
if let suggestion = suggestions.first {
    let updated = (draft as NSString).replacingCharacters(
        in: suggestion.replacementRange, with: suggestion.insertedText
    )
    print(updated)
}
```

The same provider completes names after `\begin{` and `\end{`. Pass
`LaTeXCompletionProvider(environments: ["equation", "theorem"])` to supply your
own catalog. The suggested edit replaces only the name, preserving any existing
braces. An empty catalog disables environment suggestions.

Ranges and cursor offsets are measured in UTF-16 units. Use a result with the exact text snapshot passed to the API. Hosts own rendering, undo, persistence, and compilation.

The core currently scans the whole document. It recognizes common LaTeX syntax and standard sectioning commands using lexical rules. Section titles retain LaTeX source syntax. Features that depend on macro expansion, custom category codes, or project-wide state require additional support.

## AppKit

Add the `LaTeXEditor` product to use a source editor in your own window.

```swift
import AppKit
import LaTeXEditor

@MainActor
func makeEditor() -> LaTeXTextView {
    let editor = LaTeXTextView()
    editor.setSource(#"\section{Introduction}"#)
    return editor
}
```

Embed the view as the document view of an `NSScrollView`. Use `onSectionsChanged` to update an outline and `onSourceChanged` to observe committed edits. Configure `colorForHighlight` and `completionProvider` to set the highlighting palette and completion catalogs. The host presents choices from `completions()` and applies a chosen edit with `applyCompletion(_:forSource:)`, passing the source snapshot used to present it.

The view uses TextKit 1 temporary layout attributes for highlighting. Its analysis runs on the main actor over the full current snapshot. Each view has its own undo history. Calling `setSource(_:)` clears that history when replacing the snapshot. Host apps own their window, persistence, and completion UI.

## Run the example

```sh
swift run LaTeXEditorExample
swift run LaTeXEditorExample /path/to/article.tex
```

Open a UTF-8 file with ⌘O, jump to a heading from Sections, or place the caret after `\sec` or `\begin{equ` and click Complete. Edits in the example are in memory.

Run `swift test` from the package root.

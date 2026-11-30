# LatexEditor

Reusable LaTeX editing tools for Swift. `LaTeXCore` works with text snapshots and can be used by apps with their own editor. The optional `LaTeXEditor` product provides an AppKit text view.

## Getting started

Add the package to your `Package.swift` and select the `LaTeXCore` product, plus `LaTeXEditor` for the AppKit view. The package uses Swift tools 6.0 and targets macOS 13 or later.

```swift
dependencies: [
    .package(url: "https://github.com/ponytojas/LatexEditor.git", from: "0.2.0"),
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "LaTeXCore", package: "LatexEditor"),
        .product(name: "LaTeXEditor", package: "LatexEditor"),
    ]),
]
```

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

Supply the labels and bibliography keys that the host has indexed to enable
reference and citation completion:

```swift
let provider = LaTeXCompletionProvider(
    labels: ["eq:pythagoras", "sec:introduction"],
    citationKeys: ["demoA", "demoB"]
)
let citation = #"\cite{demoA, demoB}"#
let caret = #"\cite{demoA, dem"#.utf16.count
let citationSuggestions = provider.completions(in: citation, atUTF16Offset: caret)
```

Citation edits replace the key at the caret and preserve adjacent keys, commas,
and whitespace. The package does not load project files or index bibliographies.

Hosts can describe their keys with `labelDetails` and `citationDetails`, such as
a section title or a bibliography entry's authors and title. A custom
`LaTeXCommand` can carry a `detail` too. Each `LaTeXCompletion` exposes it as
`detail`, and the editor's completion list shows it beside the label:

```swift
let described = LaTeXCompletionProvider(
    citationKeys: ["knuth1984"],
    citationDetails: ["knuth1984": "Knuth — Literate Programming"]
)
```

Each completion has a `kind` (`.command`, `.environment`, `.label` or
`.citation`) and a `selectionInInsertedText`, the UTF-16 selection relative to
the start of `insertedText`. `applied(to:)` returns the edited source and the
selection to set, or nil when a range does not fit the snapshot or splits a
surrogate pair.

```swift
let snippets = LaTeXCompletionProvider(
    commands: LaTeXCompletionProvider.snippetCommands,
    closesEnvironments: true
)
let typed = #"\sec"#
if let section = snippets.completions(in: typed, atUTF16Offset: typed.utf16.count)
    .first(where: { $0.label == #"\section"# }),
   let edit = section.applied(to: typed) {
    print(edit.source, edit.selection) // \section{} with the caret inside the braces
}
```

`snippetCommands` is opt-in and adds empty mandatory groups, such as
`\section{}` and `\frac{}{}`. Before an existing `{`, `[` or `*` it inserts only
the command name. With `closesEnvironments`, completing an unfinished
`\begin{name` at the end of its line, with no `\end{` on the next non-blank line,
also inserts `}`, an empty body line and
`\end{name}`, using the document's line ending and the line's indentation.
Custom `LaTeXCommand` values can set `selectionInInsertedText` and `tabStops`;
the provider omits a command whose selection or stops do not fit its text.
`tabStops` are later insertion points in `insertedText`: snippets visit each
remaining group and then the position after the command, and a closed
environment ends after its `\end{name}`.

The analysis also lists `definitions` (`\label` keys and `\bibitem` keys)
and structural `diagnostics`: unclosed or unexpected braces, unclosed or
unmatched environments, and literal environments that run to the end. Pass the
current document's keys to completion with
`LaTeXCompletionProvider(labels: analysis.labels, citationKeys: analysis.citationKeys)`.
Checks are lexical: macros that redefine grouping or environments can produce
findings that TeX accepts.

`LaTeXStrings` holds user-facing text for completion kinds, diagnostics and the
editor's completion list. English and Spanish are built into the code, so a
host does not need to ship a resource bundle. `LaTeXStrings.preferred()`
follows the app's localization, and every value can be replaced:

```swift
var strings = LaTeXStrings.preferred()
strings.completionKind = { kind in kind == .citation ? "reference" : LaTeXStrings.english.completionKind(kind) }
let message = strings.diagnostic(.unclosedEnvironment("itemize"))
```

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

Embed the view as the document view of an `NSScrollView`. Use `onSectionsChanged` to get the current outline when subscribing and whenever its sections change. `onDiagnosticsChanged` reports structure problems the same way. Set `underlinesDiagnostics` to mark them with a dotted underline in `diagnosticUnderlineColor`; an unclosed brace is marked to the end of its line. Underlines are temporary layout attributes, like highlighting, and do not change the text or undo history. Use `onSourceChanged` to observe committed edits. Configure `colorForHighlight` and `completionProvider` to set the highlighting palette and completion catalogs. The host presents choices from `completions()` and applies a chosen edit with `applyCompletion(_:forSource:)`, passing the source snapshot used to present it. After the edit, the view selects the completion's `selectionInInsertedText`; `onSourceChanged` is delivered before that selection is set. Set `completionList` to `.onRequest` to show the same choices in a built-in list on Esc, Option-Esc or Control-Space (unless macOS reserves Control-Space for switching input sources), or to `.whileTyping` to also open it while typing a command, environment name, label or citation key. Keyboard focus stays in the editor: Up and Down move, Return or Tab accept, Esc closes, and typing filters. The list never inserts a choice on its own, and `isShowingCompletionList` reports whether it is open. Its text comes from the view's `strings`. It is `.off` by default. After a completion with `tabStops`, Tab moves to each stop in turn while the insertion point stays inside the inserted text; the stops follow edits and are forgotten after undo, a click, or `setSource(_:)`. Set `completesDocumentDefinitions` to also offer the labels and `\bibitem` keys defined in the current source.

The view uses TextKit 1 temporary layout attributes for highlighting. Its analysis runs on the main actor over the full current snapshot. Each view has its own undo history. Standard AppKit Undo and Redo act on the focused editor. Accepting a completion creates a separate undo step from the text already typed. Calling `setSource(_:)` clears that history when replacing the snapshot. Host apps own their window, persistence, and completion UI.

## Run the example

```sh
swift run LaTeXEditorExample
swift run LaTeXEditorExample /path/to/article.tex
```

Open a UTF-8 file with ⌘O or use the built-in sample. Jump to a heading from Sections or to an underlined structure problem from the Problems menu. Suggestions appear while typing a command, environment name, reference label, or citation key; Esc reopens them and Complete shows the host-built menu. Labels and citation keys come from the open document. Edits in the example are in memory.

## Development

Run `swift test` from the package root. The independent smoke client exercises the public core API using ordinary imports.

```sh
swift run --package-path Tests/Consumer Consumer
swift build -c release --product LaTeXEditorExample
```

See [Editor benchmark](Benchmarks/README.md) for repeatable release measurements.

## License

LatexEditor is available under the MIT License. See [LICENSE](LICENSE).

## Changes

See [CHANGELOG.md](CHANGELOG.md). Add an entry under `Unreleased` with every
change to public API or observable behavior.

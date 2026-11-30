# Changelog

All notable changes to this package are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions will follow
[Semantic Versioning](https://semver.org/) from the first tagged release.
Ranges and offsets are UTF-16 code units throughout.

## [Unreleased]

## [0.2.0] - 2026-11-30

### Added

- Optional detail text for completions:
  - `LaTeXCompletion.detail` and `LaTeXCommand(detail:)`.
  - `LaTeXCompletionProvider.labelDetails` and `citationDetails`, which
    hosts fill with, for example, section titles or bibliography entries.
  - The built-in completion list shows a choice's detail in place of its
    kind, and VoiceOver reads both.

### Compatibility notes

- `LaTeXCompletion` equality now includes `detail`.
- The `LaTeXCommand`, `LaTeXCompletion` and `LaTeXCompletionProvider`
  initializers gained a defaulted parameter. Source compatible, not binary
  compatible.

## [0.1.0] - 2026-11-30

First tagged release.

### Added

- `LaTeXCore` analysis of a source snapshot. It returns:
  - semantic highlights;
  - a section outline (`\part` to `\subparagraph`);
  - `definitions` (`\label` and `\bibitem` keys), with `labels` and
    `citationKeys` helpers;
  - structural `diagnostics`: unclosed or unexpected braces, unclosed or
    unmatched environments, and literal environments that run to the end of
    the document.
- `LaTeXCompletionProvider`. It completes:
  - command names;
  - environment names after `\begin{` and `\end{`;
  - host-supplied labels after reference commands;
  - host-supplied citation keys after citation commands, including one key
    within a comma-separated list.
- Completion details:
  - `LaTeXCompletion.kind`, `selectionInInsertedText` and `tabStops`.
  - `applied(to:)`, which returns the edited source and its selection.
  - Opt-in `snippetCommands`, such as `\section{|}` and `\frac{|}{}`.
  - `closesEnvironments`, which inserts a body line and `\end{name}`.
  - Custom `LaTeXCommand` values with their own selection and Tab stops.
- `LaTeXStrings`: replaceable user-facing text for completion kinds,
  diagnostics and the completion list. English and Spanish are built into the
  code, and `preferred(for:)` follows the app's localization.
- `LaTeXEditor`, an optional AppKit `LaTeXTextView` using TextKit 1:
  - highlighting with a configurable palette;
  - each view has its own undo history, reached through the Edit menu;
  - `onSourceChanged`, `onSectionsChanged` and `onDiagnosticsChanged`
    callbacks;
  - `completions()` and `applyCompletion(_:forSource:)` for host-built
    completion UI.
- More editor options:
  - `completionList` (`.off`, `.onRequest`, `.whileTyping`): a built-in list
    navigated from the keyboard, which never inserts a choice on its own. It
    opens with Esc, Option-Esc or Control-Space;
  - `completesDocumentDefinitions`;
  - `underlinesDiagnostics` and `diagnosticUnderlineColor`;
  - Tab to move through snippet stops;
  - `strings`.
- `LaTeXEditorExample`, a sample app that opens UTF-8 `.tex` files. It has
  Sections and Problems menus and keeps edits in memory.
- Release benchmarks: the core and AppKit `EditorBenchmark`, and a
  `VisibleEditorBenchmark` that accepts local files and compares the editor
  with a plain `NSTextView`.
- A macOS CI workflow and an independent consumer package.
- An MIT license.

### Compatibility notes

- Swift tools 6.0 and macOS 13 or later. The runtime was checked on macOS 13.6
  on Apple silicon.
- Changing these to an exhaustive switch would break source compatibility, so
  any such change will be noted here:
  - adding a case to `LaTeXCompletion.Kind`, `LaTeXDiagnostic.Kind` or
    `LaTeXDefinition.Kind`;
  - adding a stored property to `LaTeXStrings`.
- Synthesized equality of `LaTeXCompletion` includes `kind`,
  `selectionInInsertedText` and `tabStops`. `applyCompletion` accepts only a
  choice equal to one the view currently offers.
- Initializers gained parameters with defaults. Existing call sites compile
  unchanged, but this is not binary compatible. The package is distributed as
  source.
- Localized text lives in code rather than SwiftPM resources. Hosts that copy
  only their executable into an app bundle do not need to ship a package
  resource bundle.

[Unreleased]: https://github.com/ponytojas/LatexEditor/compare/0.2.0...HEAD
[0.2.0]: https://github.com/ponytojas/LatexEditor/compare/0.1.0...0.2.0
[0.1.0]: https://github.com/ponytojas/LatexEditor/releases/tag/0.1.0

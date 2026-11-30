import Foundation
import LaTeXCore

let source = #"\section{Título}"#
let outline = LaTeXAnalyzer().analyze(source).sections
let fixture = LaTeXSection(
    command: "section", title: "Título",
    range: NSRange(location: 0, length: 16), titleRange: NSRange(location: 9, length: 6),
    isStarred: false
)
precondition(outline == [fixture])

let draft = #"😀 \sec"#
let suggestions = LaTeXCompletionProvider().completions(in: draft, atUTF16Offset: draft.utf16.count)
guard let suggestion = suggestions.first(where: { $0.insertedText == #"\section"# }) else {
    fatalError("Missing section completion")
}
let edited = (draft as NSString).replacingCharacters(in: suggestion.replacementRange, with: suggestion.insertedText)
precondition(edited == #"😀 \section"#)
precondition(suggestion.kind == .command)

let snippets = LaTeXCompletionProvider(commands: LaTeXCompletionProvider.snippetCommands, closesEnvironments: true)
guard let snippet = snippets.completions(in: draft, atUTF16Offset: draft.utf16.count)
    .first(where: { $0.label == #"\section"# }),
    let applied = snippet.applied(to: draft) else { fatalError("Missing section snippet") }
precondition(applied.source == #"😀 \section{}"# && applied.selection == NSRange(location: 12, length: 0))

let opening = #"\begin{equ"#
guard let environment = snippets.completions(in: opening, atUTF16Offset: opening.utf16.count)
    .first(where: { $0.label == "equation" }),
    let closed = environment.applied(to: opening) else { fatalError("Missing environment completion") }
precondition(closed.source == "\\begin{equation}\n\n\\end{equation}" && environment.kind == .environment)

let structured = LaTeXAnalyzer().analyze(#"\label{sec:a}\bibitem{doe}\begin{itemize}"#)
precondition(structured.labels == ["sec:a"] && structured.citationKeys == ["doe"])
precondition(structured.diagnostics.map(\.kind) == [.unclosedEnvironment("itemize")])
precondition(LaTeXStrings.preferred(for: ["es"]).diagnostic(.unclosedGroup) == "Llave sin cerrar")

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

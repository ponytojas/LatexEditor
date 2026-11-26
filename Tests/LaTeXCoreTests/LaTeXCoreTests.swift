import Foundation
import Testing
@testable import LaTeXCore

@Test func highlightsUnicodeAndEscapes() throws {
    let source = "😀 \\% plain % comentario\r\n\\section{Título}"
    let analysis = LaTeXAnalyzer().analyze(source)
    let text = source as NSString
    let comments = analysis.highlights.filter { $0.kind == .comment }
    #expect(comments.count == 1)
    #expect(text.substring(with: try #require(comments.first).range) == "% comentario")
    let section = try #require(analysis.sections.first)
    #expect(section.title == "Título")
    #expect(text.substring(with: section.range) == "\\section{Título}")
}

@Test func sectionsHandleOptionalStarNestedAndIncompleteArguments() {
    let source = "\\section*[Short]{A {nested} title}\n\\subsection{Incomplete"
    let sections = LaTeXAnalyzer().analyze(source).sections
    #expect(sections.count == 1)
    #expect(sections[0].isStarred)
    #expect(sections[0].title == "A {nested} title")
}

@Test func literalTextAndCommentsDoNotProduceSections() {
    let source = """
    % \\section{Comment}
    \\verb|\\section{Verb}|
    \\begin{verbatim}
    \\section{Literal}
    \\end{verbatim}
    \\section{Real}
    """
    #expect(LaTeXAnalyzer().analyze(source).sections.map(\.title) == ["Real"])
}

@Test func completionReplacesWholeCommandAndAcceptsCustomCommands() throws {
    let source = "😀 \\sectX end"
    let offset = ("😀 \\sec" as NSString).length
    let provider = LaTeXCompletionProvider(commands: [LaTeXCommand(name: "section")])
    let completion = try #require(provider.completions(in: source, atUTF16Offset: offset).first)
    #expect((source as NSString).substring(with: completion.replacementRange) == "\\sectX")
    #expect(completion.insertedText == "\\section")
}

@Test func completionIsSuppressedInCommentsAndLiteralText() {
    let provider = LaTeXCompletionProvider()
    for source in ["% \\sec", "\\verb|\\sec|", "\\begin{verbatim}\\sec"] {
        let offset = (source as NSString).range(of: "\\sec").location + 4
        #expect(provider.completions(in: source, atUTF16Offset: offset).isEmpty)
    }
}

@Test func invalidUTF16OffsetAndControlSymbolDoNotComplete() {
    let provider = LaTeXCompletionProvider()
    #expect(provider.completions(in: "😀", atUTF16Offset: 1).isEmpty)
    #expect(provider.completions(in: "\\%", atUTF16Offset: 2).isEmpty)
}

@Test func recognizesMathAndPreservesUnicodeControlSymbols() {
    let source = #"\😀 \(x\) \[y\] $z$"#
    let analysis = LaTeXAnalyzer().analyze(source)
    let text = source as NSString
    #expect(analysis.highlights.filter { $0.kind == .command }.map {
        text.substring(with: $0.range)
    } == [#"\😀"#])
    #expect(analysis.highlights.filter { $0.kind == .mathDelimiter }.count == 6)
}

@Test func recognizesLiteralRegionsWithWhitespaceAndUnicodeDelimiters() {
    let source = """
    \\verb😀\\section{Hidden}😀
    \\begin {verbatim}
    \\section{Also hidden}
    \\end{verbatim}
    \\section{Visible}
    """
    #expect(LaTeXAnalyzer().analyze(source).sections.map(\.title) == ["Visible"])
}

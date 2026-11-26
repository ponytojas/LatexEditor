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

@Test(arguments: [#"\begin{eq"#, #"\end{eq"#, #"\begin {eq"#])
func completesUnfinishedEnvironmentNames(source: String) throws {
    let provider = LaTeXCompletionProvider(environments: ["equation", "equation*", "figure"])
    let suggestions = provider.completions(in: source, atUTF16Offset: source.utf16.count)
    #expect(suggestions.map(\.label) == ["equation", "equation*"])
    let completion = try #require(suggestions.first)
    #expect((source as NSString).replacingCharacters(in: completion.replacementRange,
                                                       with: completion.insertedText).hasSuffix("{equation"))
}

@Test func environmentCompletionReplacesWholeNameAtUnicodeOffset() throws {
    let source = #"😀 \begin{equation*}"#
    let offset = (#"😀 \begin{equ"# as NSString).length
    let provider = LaTeXCompletionProvider(environments: ["equation", "equation*"])
    let completion = try #require(provider.completions(in: source, atUTF16Offset: offset)
        .first { $0.label == "equation" })
    #expect((source as NSString).substring(with: completion.replacementRange) == "equation*")
    #expect((source as NSString).replacingCharacters(in: completion.replacementRange,
                                                     with: completion.insertedText) == #"😀 \begin{equation}"#)
}

@Test func emptyEnvironmentPrefixAndCustomNames() {
    let provider = LaTeXCompletionProvider(commands: [], environments: ["custom-env", "equation"])
    let source = #"\begin{}"#
    let completions = provider.completions(in: source, atUTF16Offset: (#"\begin{"# as NSString).length)
    #expect(completions.map(\.label) == ["custom-env", "equation"])
    #expect(completions.allSatisfy { $0.replacementRange.length == 0 })
}

@Test func environmentCompletionAvoidsCommentsAndLiteralContents() {
    let provider = LaTeXCompletionProvider(environments: ["equation", "verbatim"])
    let sources = [
        #"% \begin{eq"#,
        #"\verb|\begin{eq|"#,
        "\\begin{verbatim}\n\\begin{eq\n\\end{verbatim}"
    ]
    for source in sources {
        let range = (source as NSString).range(of: #"\begin{eq"#)
        #expect(provider.completions(in: source, atUTF16Offset: NSMaxRange(range)).isEmpty)
    }

    let opening = #"\begin{verbatim}"#
    let offset = (#"\begin{verb"# as NSString).length
    #expect(provider.completions(in: opening, atUTF16Offset: offset).map(\.label) == ["verbatim"])
}

@Test func environmentCompletionRequiresRealBeginOrEndCommand() {
    let provider = LaTeXCompletionProvider(environments: ["equation"])
    for source in [#"\other{eq"#, #"\\begin{eq"#, #"{eq"#] {
        #expect(provider.completions(in: source, atUTF16Offset: source.utf16.count).isEmpty)
    }
}

@Test func completesHostProvidedLabelsAndCitations() throws {
    let provider = LaTeXCompletionProvider(labels: ["sec:intro", "sec:method"], citationKeys: ["doe2020", "doe2021"])
    let ref = #"😀 \eqref{sec:inOld}"#
    let offset = #"😀 \eqref{sec:in"#.utf16.count
    let suggestion = try #require(provider.completions(in: ref, atUTF16Offset: offset).first)
    #expect(suggestion.insertedText == "sec:intro")
    #expect((ref as NSString).replacingCharacters(in: suggestion.replacementRange, with: suggestion.insertedText)
        == #"😀 \eqref{sec:intro}"#)

    let cite = #"\parencite[see][p. 2]{smith, doeX, other}"#
    let citeOffset = #"\parencite[see][p. 2]{smith, doe"#.utf16.count
    let citations = provider.completions(in: cite, atUTF16Offset: citeOffset)
    #expect(citations.map(\.label) == ["doe2020", "doe2021"])
    let choice = try #require(citations.first)
    #expect((cite as NSString).replacingCharacters(in: choice.replacementRange, with: choice.insertedText)
        == #"\parencite[see][p. 2]{smith, doe2020, other}"#)
}

@Test func completesEmptyAndUnfinishedKeys() {
    let provider = LaTeXCompletionProvider(labels: ["fig:one"], citationKeys: ["ref:a"])
    let reference = #"\ref{"#
    #expect(provider.completions(in: reference, atUTF16Offset: reference.utf16.count).map(\.label) == ["fig:one"])
    let citation = #"\cite{first, "#
    #expect(provider.completions(in: citation, atUTF16Offset: citation.utf16.count).map(\.label) == ["ref:a"])
    #expect(LaTeXCompletionProvider().completions(in: reference, atUTF16Offset: reference.utf16.count).isEmpty)
}

@Test func keyCompletionSkipsCommentsAndLiteralText() {
    let provider = LaTeXCompletionProvider(labels: ["sec:intro"], citationKeys: ["doe"])
    for source in [#"% \ref{sec"#, #"\verb|\cite{do|"#, #"\begin{verbatim}\ref{sec"#] {
        let offset = source.contains("sec") ? (source as NSString).range(of: "sec").location + 3
            : (source as NSString).range(of: "do").location + 2
        #expect(provider.completions(in: source, atUTF16Offset: offset).isEmpty)
    }
    let note = #"\cite[do]{other}"#
    #expect(provider.completions(in: note, atUTF16Offset: #"\cite[do"#.utf16.count).isEmpty)
    let unknown = #"\custom{sec"#
    #expect(provider.completions(in: unknown, atUTF16Offset: unknown.utf16.count).isEmpty)
}

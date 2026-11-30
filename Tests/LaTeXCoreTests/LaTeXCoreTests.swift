import Foundation
import Testing
import LaTeXCore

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

@Test(arguments: ["\n", "\r\n", " ", "{", "%", "😀"])
func completionAfterBackslashPreservesFollowingCharacter(suffix: String) throws {
    let source = "prefix \\" + suffix + "after"
    let offset = "prefix \\".utf16.count
    let completion = try #require(LaTeXCompletionProvider(commands: [LaTeXCommand(name: "section")])
        .completions(in: source, atUTF16Offset: offset).first)
    #expect(completion.replacementRange == NSRange(location: offset - 1, length: 1))
    #expect((source as NSString).replacingCharacters(in: completion.replacementRange,
                                                      with: completion.insertedText) == "prefix \\section" + suffix + "after")
}

@Test func sectionsHandleVerbatimDelimitersAndParagraphBoundaries() {
    let source = """
    \\section{Use \\verb|}| and \\verb*😀{😀 here}
    \\section{Incomplete

    Not part of the title}
    \\section{Also incomplete \\par not a title}
    \\section{Good
    multiline}
    \\section{Comments%
    % comment line
    continue}
    """
    let sections = LaTeXAnalyzer().analyze(source).sections
    #expect(sections.map(\.title) == [
        #"Use \verb|}| and \verb*😀{😀 here"#,
        "Good\nmultiline",
        "Comments%\n% comment line\ncontinue"
    ])
}

@Test func literalEnvironmentHighlightsBoundariesAndProtectsOnlyItsBody() {
    let source = "\\begin{verbatim}\n\\section{hidden}\n\\end{verbatim}\n\\section{visible}"
    let analysis = LaTeXAnalyzer().analyze(source)
    let text = source as NSString
    let literals = analysis.highlights.filter { $0.kind == .literal }.map { text.substring(with: $0.range) }
    let commands = analysis.highlights.filter { $0.kind == .command }.map { text.substring(with: $0.range) }
    let delimiters = analysis.highlights.filter { $0.kind == .groupDelimiter }.map { text.substring(with: $0.range) }
    #expect(literals == ["\n\\section{hidden}\n"])
    #expect(commands == ["\\begin", "\\end", "\\section"])
    #expect(delimiters == ["{", "}", "{", "}", "{", "}"])
    #expect(analysis.sections.map(\.title) == ["visible"])
    let offset = (source as NSString).range(of: "verbatim", options: .backwards).location + 4
    #expect(LaTeXCompletionProvider().completions(in: source, atUTF16Offset: offset).map(\.label)
        == ["verbatim", "verbatim*"])
}

@Test func unfinishedLiteralEnvironmentKeepsItsBodyProtected() {
    let source = "\\begin{verbatim}\n\\ref{sec"
    let analyzer = LaTeXAnalyzer().analyze(source)
    #expect(analyzer.highlights.filter { $0.kind == .literal }.map {
        (source as NSString).substring(with: $0.range)
    } == ["\n\\ref{sec"])
    #expect(LaTeXCompletionProvider(labels: ["sec:intro"])
        .completions(in: source, atUTF16Offset: source.utf16.count).isEmpty)
}


@Test func argumentRecognitionDoesNotDependOnCommandSuggestions() {
    let provider = LaTeXCompletionProvider(commands: [], labels: ["sec:one"], citationKeys: ["key"])
    for (source, expected) in [(#"\Cref{sec"#, "sec:one"), (#"\cite{ke"#, "key")] {
        #expect(provider.completions(in: source, atUTF16Offset: source.utf16.count).map(\.label) == [expected])
    }
    let wrongCase = #"\Cite{ke"#
    #expect(provider.completions(in: wrongCase, atUTF16Offset: wrongCase.utf16.count).isEmpty)
}

@Test func combiningMarksAndCRLFKeepSnapshotRanges() throws {
    let source = "😀 % comment\r\n\\section{Cafe\u{301}}\r\n\\ref{sec"
    let section = try #require(LaTeXAnalyzer().analyze(source).sections.first)
    #expect((source as NSString).substring(with: section.titleRange) == "Cafe\u{301}")
    let suggestion = try #require(LaTeXCompletionProvider(commands: [], labels: ["sec:one"])
        .completions(in: source, atUTF16Offset: source.utf16.count).first)
    #expect((source as NSString).substring(with: suggestion.replacementRange) == "sec")
}


@Test func literalClosingMarkerPreservesFoundationSearchBoundaries() {
    let source = "\\begin{verbatim}😀\\end{verbatim}\u{301} still literal\\end{verbatim}\n\\section{Visible}"
    let result = LaTeXAnalyzer().analyze(source)
    let literal = result.highlights.filter { $0.kind == .literal }
    #expect(literal.count == 1)
    #expect((source as NSString).substring(with: literal[0].range) == "😀\\end{verbatim}\u{301} still literal")
    #expect(result.sections.map(\.title) == ["Visible"])
    let unfinished = "\\begin{verbatim}😀\\end{verbatim}\u{301}"
    #expect(LaTeXAnalyzer().analyze(unfinished).highlights.last?.range ==
        NSRange(location: "\\begin{verbatim}".utf16.count, length: "😀\\end{verbatim}\u{301}".utf16.count))
}

@Test func completionsReportTheirKind() throws {
    let provider = LaTeXCompletionProvider(labels: ["sec:intro"], citationKeys: ["doe2020"])
    func kinds(_ source: String, at prefix: String) -> [LaTeXCompletion.Kind] {
        provider.completions(in: source, atUTF16Offset: prefix.utf16.count).map(\.kind)
    }
    #expect(Set(kinds(#"😀 \sec"#, at: #"😀 \sec"#)) == [.command])
    #expect(Set(kinds(#"😀 \begin{equ"#, at: #"😀 \begin{equ"#)) == [.environment])
    #expect(kinds(#"😀 \ref{sec"#, at: #"😀 \ref{sec"#) == [.label])
    #expect(kinds(#"😀 \cite{doe"#, at: #"😀 \cite{doe"#) == [.citation])

    let legacy = LaTeXCompletion(label: "x", replacementRange: NSRange(location: 0, length: 0), insertedText: "x")
    #expect(legacy.kind == .command)
    #expect(legacy.selectionInInsertedText == NSRange(location: 1, length: 0))
    #expect(legacy != LaTeXCompletion(label: "x", replacementRange: NSRange(location: 0, length: 0),
                                      insertedText: "x", kind: .label))
}

@Test func snippetCommandsPlaceTheCaretInsideTheFirstGroup() throws {
    let provider = LaTeXCompletionProvider(commands: LaTeXCompletionProvider.snippetCommands)
    let source = "naïve 😀 \\sec"
    let section = try #require(provider.completions(in: source, atUTF16Offset: source.utf16.count)
        .first { $0.label == "\\section" })
    let applied = try #require(section.applied(to: source))
    #expect(applied.source == "naïve 😀 \\section{}")
    #expect(applied.selection == NSRange(location: ("naïve 😀 \\section{" as NSString).length, length: 0))

    let frac = try #require(provider.completions(in: "\\fr", atUTF16Offset: 3).first)
    #expect(frac.applied(to: "\\fr")?.source == "\\frac{}{}")
    #expect(frac.applied(to: "\\fr")?.selection == NSRange(location: 6, length: 0))

    // The default catalog still inserts only the name.
    let plain = try #require(LaTeXCompletionProvider().completions(in: "\\sec", atUTF16Offset: 4)
        .first { $0.label == "\\section" })
    #expect(plain.insertedText == "\\section")
}

@Test(arguments: ["{Intro}", "[Short]{Intro}", "*{Intro}"])
func snippetsInsertOnlyTheNameBeforeAnExistingArgument(argument: String) throws {
    let provider = LaTeXCompletionProvider(commands: LaTeXCompletionProvider.snippetCommands)
    let source = "\\sec" + argument
    let choice = try #require(provider.completions(in: source, atUTF16Offset: 4).first { $0.label == "\\section" })
    let applied = try #require(choice.applied(to: source))
    #expect(applied.source == "\\section" + argument)
    #expect(applied.selection == NSRange(location: 8, length: 0))
}

@Test func invalidCommandSelectionsAreOmittedAndStaleEditsRejected() {
    let commands = [
        LaTeXCommand(name: "good", insertedText: "\\good{}", selectionInInsertedText: NSRange(location: 6, length: 0)),
        LaTeXCommand(name: "gone", insertedText: "\\gone", selectionInInsertedText: NSRange(location: 9, length: 0)),
        LaTeXCommand(name: "gomoji", insertedText: "\\gomoji{😀}", selectionInInsertedText: NSRange(location: 9, length: 0)),
        LaTeXCommand(name: "golong", selectionInInsertedText: NSRange(location: 1, length: Int.max)),
    ]
    let provider = LaTeXCompletionProvider(commands: commands)
    #expect(provider.completions(in: "\\go", atUTF16Offset: 3).map(\.label) == ["\\good"])

    let edit = LaTeXCompletion(label: "x", replacementRange: NSRange(location: 2, length: 4), insertedText: "x")
    #expect(edit.applied(to: "abc") == nil)
    let split = LaTeXCompletion(label: "x", replacementRange: NSRange(location: 1, length: 0), insertedText: "x")
    #expect(split.applied(to: "😀") == nil)
    let huge = LaTeXCompletion(label: "x", replacementRange: NSRange(location: Int.max, length: Int.max), insertedText: "x")
    #expect(huge.applied(to: "abc") == nil)
}

@Test(arguments: ["\n", "\r\n"])
func closingEnvironmentsUsesLineEndingAndIndent(lineEnding: String) throws {
    let provider = LaTeXCompletionProvider(closesEnvironments: true)
    let head = "😀 text" + lineEnding + "\t  \\begin{equ"
    let source = head + "  " + lineEnding + "after"
    let choice = try #require(provider.completions(in: source, atUTF16Offset: head.utf16.count)
        .first { $0.label == "equation" })
    #expect(choice.kind == .environment)
    let applied = try #require(choice.applied(to: source))
    let body = "😀 text" + lineEnding + "\t  \\begin{equation}" + lineEnding + "\t  "
    #expect(applied.source == body + lineEnding + "\t  \\end{equation}" + "  " + lineEnding + "after")
    #expect(applied.selection == NSRange(location: body.utf16.count, length: 0))
}

@Test(arguments: [#"\begin{eq}"#, #"\begin{eq x"#, #"\end{eq"#, "\\begin{eq\n\n  \\end{equation}"])
func closingEnvironmentsSkipsTerminatedTrailingAndEndNames(source: String) throws {
    let provider = LaTeXCompletionProvider(closesEnvironments: true)
    let offset = (source as NSString).range(of: "eq").location + 2
    let choice = try #require(provider.completions(in: source, atUTF16Offset: offset).first { $0.label == "equation" })
    #expect(choice.insertedText == "equation")
}

@Test func closingEnvironmentsIsOffByDefaultAndWorksForLiteralEnvironments() throws {
    let source = #"\begin{verb"#
    let plain = try #require(LaTeXCompletionProvider().completions(in: source, atUTF16Offset: 11).first)
    #expect(plain.insertedText == "verbatim")
    let closing = try #require(LaTeXCompletionProvider(closesEnvironments: true)
        .completions(in: source, atUTF16Offset: 11).first { $0.label == "verbatim" })
    #expect(closing.applied(to: source)?.source == "\\begin{verbatim}\n\n\\end{verbatim}")
}

@Test func analysisCollectsLabelAndBibitemDefinitions() {
    let source = #"""
    \section{Título 😀}\label{sec:intro}
    \label {eq:one} \label{sec:intro} \label{} \label{bad\x} % \label{commented}
    \begin{verbatim}
    \label{literal}
    \end{verbatim}
    \bibitem{doe2020} \bibitem[Doe et al.]{doe2021}
    \label{unfinished
    """#
    let analysis = LaTeXAnalyzer().analyze(source)
    #expect(analysis.labels == ["sec:intro", "eq:one"])
    #expect(analysis.citationKeys == ["doe2020", "doe2021"])
    let first = analysis.definitions[0]
    #expect(first == LaTeXDefinition(kind: .label, name: "sec:intro",
                                     range: (source as NSString).range(of: "sec:intro")))
}

@Test func diagnosticsReportGroupsEnvironmentsAndLiterals() {
    func kinds(_ source: String) -> [LaTeXDiagnostic.Kind] {
        LaTeXAnalyzer().analyze(source).diagnostics.map(\.kind)
    }
    #expect(kinds(#"\begin{document}{\textbf{ok}} \{ \} % } {"#
        + "\n" + #"\verb|{| \end{document}"#).isEmpty)
    #expect(kinds("a { b") == [.unclosedGroup])
    #expect(kinds("a } b") == [.unexpectedGroupClose])
    #expect(kinds(#"\begin{a}\begin{b}\end{a}"#) == [.unclosedEnvironment("b")])
    #expect(kinds(#"\begin{a} \end{c} \end{a}"#) == [.unexpectedEnvironmentEnd("c")])
    #expect(kinds(#"\begin{itemize}"#) == [.unclosedEnvironment("itemize")])
    #expect(kinds(#"\begin{verbatim} { \end{itemize}"#) == [.unclosedLiteral("verbatim")])
    #expect(kinds(#"\begin{verbatim} { \end{verbatim}"#).isEmpty)
    #expect(kinds(#"\begin{equ"#) == [.unclosedGroup])

    let source = "😀 }\n\\begin{x}"
    let diagnostics = LaTeXAnalyzer().analyze(source).diagnostics
    #expect(diagnostics.map(\.range) == [NSRange(location: 3, length: 1), NSRange(location: 5, length: 9)])
}

@Test func snippetsAndEnvironmentClosingDeclareTabStops() throws {
    let snippets = LaTeXCompletionProvider(commands: LaTeXCompletionProvider.snippetCommands, closesEnvironments: true)
    let frac = try #require(snippets.completions(in: "\\fr", atUTF16Offset: 3).first { $0.label == "\\frac" })
    #expect(frac.insertedText == "\\frac{}{}" && frac.tabStops == [8, 9])
    let section = try #require(snippets.completions(in: "\\sec", atUTF16Offset: 4).first { $0.label == "\\section" })
    #expect(section.tabStops == [10])
    let plain = try #require(snippets.completions(in: "\\sec{x}", atUTF16Offset: 4).first { $0.label == "\\section" })
    #expect(plain.tabStops.isEmpty)
    let environment = try #require(snippets.completions(in: "\\begin{ite", atUTF16Offset: 10).first { $0.label == "itemize" })
    #expect(environment.tabStops == [environment.insertedText.utf16.count])

    let invalid = LaTeXCompletionProvider(commands: [
        LaTeXCommand(name: "ok", insertedText: "\\ok{}", tabStops: [5]),
        LaTeXCommand(name: "out", insertedText: "\\out{}", tabStops: [7]),
        LaTeXCommand(name: "oops", insertedText: "\\oops{😀}", tabStops: [7]),
    ])
    #expect(invalid.completions(in: "\\o", atUTF16Offset: 2).map(\.label) == ["\\ok"])
}

@Test func builtInStringsFollowPreferredLanguagesAndCanBeReplaced() {
    #expect(LaTeXStrings.preferred(for: ["es-ES"]).completionKind(.environment) == "entorno")
    #expect(LaTeXStrings.preferred(for: ["fr", "es"]).completionListLabel == "Sugerencias")
    #expect(LaTeXStrings.preferred(for: ["fr"]).completionListLabel == "Completions")
    #expect(LaTeXStrings.preferred(for: ["en-GB", "es"]).completionKind(.citation) == "citation")
    #expect(LaTeXStrings.spanish.diagnostic(.unclosedEnvironment("itemize")) == "\\begin{itemize} no está cerrado")
    #expect(LaTeXStrings.english.completionAnnouncement("\\section", 2, 5) == "\\section, 2 of 5")

    var custom = LaTeXStrings.english
    custom.completionKind = { _ in "item" }
    #expect(custom.completionKind(.label) == "item")
    #expect(custom.diagnostic(.unclosedGroup) == "Unclosed brace")
}

@Test func completionsCarryHostDetails() throws {
    let provider = LaTeXCompletionProvider(
        commands: [LaTeXCommand(name: "todo", insertedText: "\\todo{}",
                                selectionInInsertedText: NSRange(location: 6, length: 0), detail: "Margin note")],
        labels: ["sec:intro", "sec:other"], citationKeys: ["doe2020"],
        labelDetails: ["sec:intro": "Introducción 😀"], citationDetails: ["doe2020": "Doe — A Title"]
    )
    let labels = provider.completions(in: #"\ref{sec"#, atUTF16Offset: 8)
    #expect(labels.map(\.detail) == ["Introducción 😀", nil])
    let cite = try #require(provider.completions(in: #"\cite{d"#, atUTF16Offset: 7).first)
    #expect(cite.detail == "Doe — A Title")
    let todo = try #require(provider.completions(in: #"\to"#, atUTF16Offset: 3).first)
    #expect(todo.detail == "Margin note" && todo.insertedText == "\\todo{}")
    // The plain fallback before an existing argument keeps the detail.
    let plain = try #require(provider.completions(in: #"\to{x}"#, atUTF16Offset: 3).first)
    #expect(plain.detail == "Margin note" && plain.insertedText == "\\todo")

    let base = LaTeXCompletion(label: "x", replacementRange: NSRange(location: 0, length: 0), insertedText: "x")
    #expect(base.detail == nil)
    #expect(base != LaTeXCompletion(label: "x", replacementRange: NSRange(location: 0, length: 0),
                                    insertedText: "x", detail: "d"))
}

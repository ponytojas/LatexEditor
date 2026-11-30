import Foundation

/// All ranges refer to UTF-16 offsets in the exact source string supplied to the analyzer.
public struct LaTeXHighlight: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case command, comment, groupDelimiter, mathDelimiter, literal
    }

    public let kind: Kind
    /// UTF-16 range in the exact analyzed source snapshot.
    public let range: NSRange

    public init(kind: Kind, range: NSRange) {
        self.kind = kind
        self.range = range
    }
}

/// A section found in an exact source snapshot. All ranges use UTF-16 code units.
public struct LaTeXSection: Equatable, Sendable {
    public let command: String
    /// The unexpanded contents of the mandatory title argument.
    public let title: String
    /// The complete command and title, in the analyzed source.
    public let range: NSRange
    /// The title contents, excluding braces, in the analyzed source.
    public let titleRange: NSRange
    public let isStarred: Bool

    public init(command: String, title: String, range: NSRange, titleRange: NSRange, isStarred: Bool) {
        self.command = command
        self.title = title
        self.range = range
        self.titleRange = titleRange
        self.isStarred = isStarred
    }
}

/// A label or bibliography entry defined in the analyzed source.
public struct LaTeXDefinition: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// `\label{name}`
        case label
        /// `\bibitem{name}` or `\bibitem[text]{name}`
        case bibitem
    }

    public let kind: Kind
    /// The key exactly as written between the braces.
    public let name: String
    /// The key, excluding braces, in the analyzed source.
    public let range: NSRange

    public init(kind: Kind, name: String, range: NSRange) {
        self.kind = kind
        self.name = name
        self.range = range
    }
}

/// A lexical structure problem. Checks do not expand macros, so code that redefines
/// grouping or environments can produce findings that TeX would accept.
public struct LaTeXDiagnostic: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// An opening brace without a matching closing brace. The range is the brace.
        case unclosedGroup
        /// A closing brace without an opening brace. The range is the brace.
        case unexpectedGroupClose
        /// `\begin{name}` without a matching `\end{name}`. The range is the `\begin{name}` command.
        case unclosedEnvironment(String)
        /// `\end{name}` without an open environment of that name. The range is the `\end{name}` command.
        case unexpectedEnvironmentEnd(String)
        /// A literal environment such as `verbatim` whose body runs to the end of the source.
        case unclosedLiteral(String)
    }

    public let kind: Kind
    /// UTF-16 range in the analyzed source.
    public let range: NSRange

    public init(kind: Kind, range: NSRange) {
        self.kind = kind
        self.range = range
    }
}

public struct LaTeXAnalysis: Equatable, Sendable {
    public let highlights: [LaTeXHighlight]
    public let sections: [LaTeXSection]
    /// Labels and bibliography entries in source order.
    public let definitions: [LaTeXDefinition]
    /// Structure problems ordered by location.
    public let diagnostics: [LaTeXDiagnostic]

    public init(highlights: [LaTeXHighlight], sections: [LaTeXSection],
                definitions: [LaTeXDefinition] = [], diagnostics: [LaTeXDiagnostic] = []) {
        self.highlights = highlights
        self.sections = sections
        self.definitions = definitions
        self.diagnostics = diagnostics
    }

    /// Distinct label names in source order, ready for `LaTeXCompletionProvider.labels`.
    public var labels: [String] { names(of: .label) }
    /// Distinct `\bibitem` keys in source order, ready for `LaTeXCompletionProvider.citationKeys`.
    public var citationKeys: [String] { names(of: .bibitem) }

    private func names(of kind: LaTeXDefinition.Kind) -> [String] {
        var seen = Set<String>()
        return definitions.filter { $0.kind == kind && seen.insert($0.name).inserted }.map(\.name)
    }
}

/// A lightweight lexical analysis of a source snapshot. It does not expand TeX macros.
public struct LaTeXAnalyzer: Sendable {
    public init() {}

    /// Returns empty arrays for an empty source or when no matching constructs are found.
    public func analyze(_ source: String) -> LaTeXAnalysis {
        Scanner(source).scan().analysis
    }

    // The adapter renders the same immutable snapshot that the scanner analyzed.
    package func analyzeForRendering(_ source: String) -> (analysis: LaTeXAnalysis, codeUnits: [UInt16]) {
        let scanner = Scanner(source)
        return (scanner.scan().analysis, scanner.codeUnits)
    }
}

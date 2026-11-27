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

public struct LaTeXAnalysis: Equatable, Sendable {
    public let highlights: [LaTeXHighlight]
    public let sections: [LaTeXSection]

    public init(highlights: [LaTeXHighlight], sections: [LaTeXSection]) {
        self.highlights = highlights
        self.sections = sections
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

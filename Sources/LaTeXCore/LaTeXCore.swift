import Foundation

/// All ranges refer to UTF-16 offsets in the exact source string supplied to the analyzer.
public struct LaTeXHighlight: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case command, comment, groupDelimiter, mathDelimiter, literal
    }

    public let kind: Kind
    public let range: NSRange
}

public struct LaTeXSection: Equatable, Sendable {
    public let command: String
    /// The unexpanded contents of the mandatory title argument.
    public let title: String
    /// The complete command and title, in the analyzed source.
    public let range: NSRange
    public let titleRange: NSRange
    public let isStarred: Bool
}

public struct LaTeXAnalysis: Equatable, Sendable {
    public let highlights: [LaTeXHighlight]
    public let sections: [LaTeXSection]
}

/// A lightweight lexical analysis of a source snapshot. It does not expand TeX macros.
public struct LaTeXAnalyzer: Sendable {
    public init() {}

    public func analyze(_ source: String) -> LaTeXAnalysis {
        Scanner(source).scan().analysis
    }
}

/// A command name without its leading backslash and the text inserted on acceptance.
public struct LaTeXCommand: Equatable, Sendable {
    public let name: String
    public let insertedText: String

    public init(name: String, insertedText: String? = nil) {
        self.name = name
        self.insertedText = insertedText ?? "\\" + name
    }
}

public struct LaTeXCompletion: Equatable, Sendable {
    public let label: String
    public let replacementRange: NSRange
    public let insertedText: String
}

public struct LaTeXCompletionProvider: Sendable {
    public static let defaultCommands: [LaTeXCommand] = [
        "begin", "end", "section", "subsection", "subsubsection", "paragraph",
        "textbf", "textit", "emph", "label", "ref", "pageref", "eqref", "autoref", "nameref",
        "cref", "Cref", "vref", "Vref", "cite", "citep", "citet", "citealt", "citealp",
        "citeauthor", "citeyear", "parencite", "textcite", "autocite", "footcite", "smartcite",
        "supercite", "include", "input", "documentclass", "usepackage", "item", "frac", "sqrt"
    ].map { LaTeXCommand(name: $0) }

    /// Environment names used inside `\begin{...}` and `\end{...}`.
    public static let defaultEnvironments: [String] = [
        "document", "abstract", "equation", "equation*", "align", "align*", "gather", "gather*",
        "figure", "figure*", "table", "table*", "tabular", "itemize", "enumerate", "description",
        "theorem", "proof", "quote", "quotation", "center", "verbatim", "verbatim*"
    ]

    public var commands: [LaTeXCommand]
    public var environments: [String]
    /// Project labels offered for reference commands, supplied by the host.
    public var labels: [String]
    /// Bibliography keys offered for citation commands, supplied by the host.
    public var citationKeys: [String]

    public init(commands: [LaTeXCommand] = Self.defaultCommands,
                environments: [String] = Self.defaultEnvironments,
                labels: [String] = [],
                citationKeys: [String] = []) {
        self.commands = commands
        self.environments = environments
        self.labels = labels
        self.citationKeys = citationKeys
    }

    /// Returns command, environment, reference or citation edits at the cursor.
    /// Ranges refer to the exact source snapshot supplied here.
    public func completions(in source: String, atUTF16Offset offset: Int) -> [LaTeXCompletion] {
        let text = source as NSString
        guard offset >= 0, offset <= text.length,
              Range(NSRange(location: offset, length: 0), in: source) != nil else { return [] }

        let result = Scanner(source).scan()
        if let argument = result.symbolRanges.first(where: {
            offset >= $0.range.location && offset <= NSMaxRange($0.range)
        }) {
            let range = argument.range
            let prefix = text.substring(with: NSRange(location: range.location, length: offset - range.location))
            let candidates = argument.kind == .reference ? labels : citationKeys
            return candidates
                .filter { $0.hasPrefix(prefix) }
                .map { LaTeXCompletion(label: $0, replacementRange: range, insertedText: $0) }
                .sorted { $0.label < $1.label }
        }
        if let range = result.environmentRanges.first(where: {
            offset >= $0.location && offset <= NSMaxRange($0)
        }) {
            let prefix = text.substring(with: NSRange(location: range.location, length: offset - range.location))
            return environments
                .filter { $0.hasPrefix(prefix) }
                .map { LaTeXCompletion(label: $0, replacementRange: range, insertedText: $0) }
                .sorted { $0.label < $1.label }
        }
        for range in result.protectedRanges {
            // The end of an unfinished comment or literal is still inside it.
            if offset > range.location && offset < NSMaxRange(range) { return [] }
            if offset == NSMaxRange(range), range.length > 0,
               NSMaxRange(range) == text.length { return [] }
        }

        guard let range = result.commandRanges.first(where: {
            offset > $0.location && offset <= NSMaxRange($0)
        }) else { return [] }
        let prefixRange = NSRange(location: range.location + 1, length: offset - range.location - 1)
        let prefix = text.substring(with: prefixRange)
        guard prefix.utf16.allSatisfy(isLetter) else { return [] }
        // A control symbol includes the next character, but at the position
        // immediately after the backslash it is not part of the typed prefix.
        let replacementRange: NSRange
        if range.length > 1 && !isLetter(text.character(at: range.location + 1)) {
            guard offset == range.location + 1 else { return [] }
            replacementRange = NSRange(location: range.location, length: 1)
        } else {
            replacementRange = range
        }
        return commands
            .filter { $0.name.hasPrefix(prefix) }
            .map { LaTeXCompletion(label: "\\" + $0.name, replacementRange: replacementRange, insertedText: $0.insertedText) }
            .sorted { $0.label < $1.label }
    }
}

private func isLetter(_ c: unichar) -> Bool {
    (65...90).contains(c) || (97...122).contains(c)
}

private enum SymbolKind {
    case reference, citation
}

private struct SymbolRange {
    let kind: SymbolKind
    let range: NSRange
}

private struct ScanResult {
    var highlights: [LaTeXHighlight] = []
    var sections: [LaTeXSection] = []
    var protectedRanges: [NSRange] = []
    var commandRanges: [NSRange] = []
    var environmentRanges: [NSRange] = []
    var symbolRanges: [SymbolRange] = []

    var analysis: LaTeXAnalysis {
        LaTeXAnalysis(highlights: highlights, sections: sections)
    }
}

private struct Scanner {
    let text: NSString
    let length: Int
    private let sectionCommands: Set<String> = [
        "part", "chapter", "section", "subsection", "subsubsection", "paragraph", "subparagraph"
    ]
    private let referenceCommands: Set<String> = [
        "ref", "pageref", "eqref", "autoref", "nameref", "cref", "Cref", "vref", "Vref"
    ]
    private let citationCommands: Set<String> = [
        "cite", "citep", "citet", "citealt", "citealp", "citeauthor", "citeyear",
        "parencite", "textcite", "autocite", "footcite", "smartcite", "supercite"
    ]
    private let literalEnvironments: Set<String> = ["verbatim", "verbatim*", "lstlisting", "minted"]

    init(_ source: String) {
        text = source as NSString
        length = text.length
    }

    func scan() -> ScanResult {
        var result = ScanResult()
        var index = 0
        while index < length {
            let c = text.character(at: index)
            if c == 37 { // %
                let start = index
                while index < length && text.character(at: index) != 10 && text.character(at: index) != 13 {
                    index += 1
                }
                add(.comment, start, index, to: &result, protected: true)
                continue
            }
            if c == 92 { // backslash
                let start = index
                index += 1
                if index < length && isLetter(text.character(at: index)) {
                    while index < length && isLetter(text.character(at: index)) { index += 1 }
                } else if index < length {
                    index += scalarWidth(at: index)
                }
                let command = text.substring(with: NSRange(location: start + 1, length: index - start - 1))
                let commandRange = NSRange(location: start, length: index - start)
                result.commandRanges.append(commandRange)
                let kind: LaTeXHighlight.Kind = ["(", ")", "[", "]"].contains(command) ? .mathDelimiter : .command
                result.highlights.append(LaTeXHighlight(kind: kind, range: commandRange))

                if referenceCommands.contains(command) {
                    result.symbolRanges.append(contentsOf: symbolRanges(afterCommand: index, kind: .reference))
                } else if citationCommands.contains(command) {
                    result.symbolRanges.append(contentsOf: symbolRanges(afterCommand: index, kind: .citation))
                }
                if (command == "begin" || command == "end"),
                   let range = environmentNameRange(afterCommand: index) {
                    result.environmentRanges.append(range)
                }
                if command == "verb", let end = verbEnd(from: index) {
                    add(.literal, index, end, to: &result, protected: true)
                    index = end
                } else if command == "begin", let environment = literalEnvironment(from: index) {
                    add(.groupDelimiter, environment.open, environment.open + 1, to: &result)
                    add(.groupDelimiter, environment.bodyStart - 1, environment.bodyStart, to: &result)
                    add(.literal, environment.bodyStart, environment.bodyEnd, to: &result, protected: true)
                    index = environment.bodyEnd
                } else if sectionCommands.contains(command),
                          let section = section(command: command, start: start, afterCommand: index) {
                    result.sections.append(section)
                }
                continue
            }
            if c == 123 || c == 125 {
                add(.groupDelimiter, index, index + 1, to: &result)
            } else if c == 36 {
                let end = index + ((index + 1 < length && text.character(at: index + 1) == 36) ? 2 : 1)
                add(.mathDelimiter, index, end, to: &result)
                index = end
                continue
            }
            index += 1
        }
        return result
    }

    private func add(_ kind: LaTeXHighlight.Kind, _ start: Int, _ end: Int,
                     to result: inout ScanResult, protected: Bool = false) {
        guard end > start else { return }
        let range = NSRange(location: start, length: end - start)
        result.highlights.append(LaTeXHighlight(kind: kind, range: range))
        if protected { result.protectedRanges.append(range) }
    }

    private func scalarWidth(at position: Int) -> Int {
        // In a Swift string a high surrogate is always followed by a low surrogate.
        (0xD800...0xDBFF).contains(text.character(at: position)) ? 2 : 1
    }

    /// Return the name inside a begin/end group, including an unfinished group.
    private func environmentNameRange(afterCommand: Int) -> NSRange? {
        let open = skipWhitespace(afterCommand)
        guard open < length, text.character(at: open) == 123 else { return nil }
        let start = open + 1
        var end = start
        while end < length {
            let character = text.character(at: end)
            // Structural characters and whitespace end the name. The closing brace is not replaced.
            if [9, 10, 13, 32, 37, 92, 123, 125].contains(Int(character)) { break }
            end += scalarWidth(at: end)
        }
        return NSRange(location: start, length: end - start)
    }

    /// Find key segments in the mandatory argument, including an unfinished group.
    private func symbolRanges(afterCommand start: Int, kind: SymbolKind) -> [SymbolRange] {
        var position = start
        if position < length && text.character(at: position) == 42 { position += 1 }
        position = skipWhitespace(position)
        // Citation commands commonly accept a pre-note and a post-note.
        if kind == .citation {
            for _ in 0..<2 {
                guard position < length && text.character(at: position) == 91 else { break }
                guard let note = group(at: position, open: 91, close: 93) else { return [] }
                position = skipWhitespace(note.end)
            }
        }
        guard position < length && text.character(at: position) == 123 else { return [] }
        position += 1
        var ranges: [SymbolRange] = []
        while true {
            position = skipWhitespace(position)
            let segmentStart = position
            while position < length {
                let c = text.character(at: position)
                if [9, 10, 13, 32, 37, 44, 92, 123, 125].contains(Int(c)) { break }
                position += scalarWidth(at: position)
            }
            ranges.append(SymbolRange(kind: kind, range: NSRange(location: segmentStart, length: position - segmentStart)))
            position = skipWhitespace(position)
            guard position < length && text.character(at: position) == 44 else { break }
            position += 1
        }
        return ranges
    }

    private func verbEnd(from start: Int) -> Int? {
        var position = start
        if position < length && text.character(at: position) == 42 { position += 1 }
        guard position < length else { return nil }
        let delimiterStart = position
        let delimiter = text.character(at: position)
        guard delimiter != 10 && delimiter != 13 else { return nil }
        let delimiterWidth = scalarWidth(at: position)
        position += delimiterWidth
        while position < length {
            let c = text.character(at: position)
            if c == 10 || c == 13 { return position }
            let width = scalarWidth(at: position)
            if c == delimiter &&
                (delimiterWidth == 1 || text.character(at: position + 1) == text.character(at: delimiterStart + 1)) {
                return position + width
            }
            position += width
        }
        return position
    }

    private func literalEnvironment(from afterCommand: Int)
        -> (open: Int, bodyStart: Int, bodyEnd: Int)? {
        let start = skipWhitespace(afterCommand)
        guard start < length, text.character(at: start) == 123,
              let group = group(at: start, open: 123, close: 125) else { return nil }
        let name = text.substring(with: group.content)
        guard literalEnvironments.contains(name) else { return nil }
        let closing = "\\end{\(name)}"
        let found = text.range(of: closing, options: [], range: NSRange(location: group.end, length: length - group.end))
        let closingRange = found.location == NSNotFound ? nil : found
        return (start, group.end, closingRange?.location ?? length)
    }

    private func section(command: String, start: Int, afterCommand: Int) -> LaTeXSection? {
        var position = afterCommand
        let starred = position < length && text.character(at: position) == 42
        if starred { position += 1 }
        position = skipWhitespace(position)
        if position < length && text.character(at: position) == 91 {
            guard let optional = group(at: position, open: 91, close: 93, stopAtParagraph: true) else { return nil }
            position = skipWhitespace(optional.end)
        }
        guard position < length && text.character(at: position) == 123,
              let title = group(at: position, open: 123, close: 125, stopAtParagraph: true) else { return nil }
        return LaTeXSection(command: command, title: text.substring(with: title.content),
                            range: NSRange(location: start, length: title.end - start),
                            titleRange: title.content, isStarred: starred)
    }

    private func skipWhitespace(_ start: Int) -> Int {
        var position = start
        while position < length && [9, 10, 13, 32].contains(Int(text.character(at: position))) {
            position += 1
        }
        return position
    }

    private func group(at start: Int, open: unichar, close: unichar, stopAtParagraph: Bool = false)
        -> (content: NSRange, end: Int)? {
        var position = start + 1
        var depth = 1
        var sawLineBreak = false
        while position < length {
            let c = text.character(at: position)
            if c == 92 {
                let commandStart = position + 1
                var commandEnd = commandStart
                while commandEnd < length && isLetter(text.character(at: commandEnd)) { commandEnd += 1 }
                if commandEnd > commandStart {
                    let command = text.substring(with: NSRange(location: commandStart, length: commandEnd - commandStart))
                    if stopAtParagraph && command == "par" { return nil }
                    if command == "verb", let end = verbEnd(from: commandEnd) {
                        position = end
                        sawLineBreak = false
                        continue
                    }
                    position = commandEnd
                } else {
                    position += 1
                    if position < length { position += scalarWidth(at: position) }
                }
                sawLineBreak = false
                continue
            }
            if c == 37 {
                while position < length && text.character(at: position) != 10 && text.character(at: position) != 13 {
                    position += 1
                }
                // TeX removes the line ending after a comment.
                if position < length {
                    if text.character(at: position) == 13 && position + 1 < length && text.character(at: position + 1) == 10 {
                        position += 1
                    }
                    position += 1
                }
                continue
            }
            if c == 10 || c == 13 {
                if stopAtParagraph && sawLineBreak { return nil }
                sawLineBreak = true
                if c == 13 && position + 1 < length && text.character(at: position + 1) == 10 { position += 1 }
            } else if c != 32 && c != 9 {
                sawLineBreak = false
            }
            if c == open { depth += 1 }
            if c == close {
                depth -= 1
                if depth == 0 {
                    return (NSRange(location: start + 1, length: position - start - 1), position + 1)
                }
            }
            position += 1
        }
        return nil
    }
}

import Foundation

func isCommandLetter(_ c: unichar) -> Bool {
    (65...90).contains(c) || (97...122).contains(c)
}

private func isArgumentWhitespace(_ c: UInt16) -> Bool {
    c == 9 || isLineEnding(c) || c == 32
}

private func isLineEnding(_ c: UInt16) -> Bool {
    c == 10 || c == 13
}

enum SymbolKind {
    case reference, citation
}

struct SymbolRange {
    let kind: SymbolKind
    let range: NSRange
}

/// The name inside `\begin{...}` or `\end{...}`.
struct EnvironmentNameRange {
    let range: NSRange
    let opensEnvironment: Bool
}

struct ScanResult {
    var highlights: [LaTeXHighlight] = []
    var sections: [LaTeXSection] = []
    var definitions: [LaTeXDefinition] = []
    var diagnostics: [LaTeXDiagnostic] = []
    var protectedRanges: [NSRange] = []
    var commandRanges: [NSRange] = []
    var environmentRanges: [EnvironmentNameRange] = []
    var symbolRanges: [SymbolRange] = []

    var analysis: LaTeXAnalysis {
        LaTeXAnalysis(highlights: highlights, sections: sections,
                      definitions: definitions, diagnostics: diagnostics)
    }
}

struct Scanner {
    let source: String
    let codeUnits: [UInt16]
    let length: Int
    private let sectionCommands: Set<String> = [
        "part", "chapter", "section", "subsection", "subsubsection", "paragraph", "subparagraph"
    ]
    private let literalEnvironments: Set<String> = ["verbatim", "verbatim*", "lstlisting", "minted"]

    init(_ source: String) {
        self.source = source
        let string = source as NSString
        let count = string.length
        codeUnits = Array(unsafeUninitializedCapacity: count) { buffer, initializedCount in
            if let baseAddress = buffer.baseAddress {
                string.getCharacters(baseAddress, range: NSRange(location: 0, length: count))
            }
            initializedCount = count
        }
        length = count
    }

    func scan(includeCompletions: Bool = false) -> ScanResult {
        var result = ScanResult()
        // Structure checks run only for analysis; completion scans skip them.
        let checksStructure = !includeCompletions
        var openGroups: [Int] = []
        // Names stay as code-unit ranges until a diagnostic needs them.
        var openEnvironments: [(name: NSRange, range: NSRange)] = []
        var index = 0
        while index < length {
            let c = codeUnits[index]
            if c == 37 { // %
                let start = index
                while index < length && !isLineEnding(codeUnits[index]) {
                    index += 1
                }
                add(.comment, start, index, to: &result, protected: includeCompletions, collectingCompletions: includeCompletions)
                continue
            }
            if c == 92 { // backslash
                let start = index
                index += 1
                if index < length && isCommandLetter(codeUnits[index]) {
                    while index < length && isCommandLetter(codeUnits[index]) { index += 1 }
                } else if index < length {
                    index += scalarWidth(at: index)
                }
                let command = substring(NSRange(location: start + 1, length: index - start - 1))
                let commandRange = NSRange(location: start, length: index - start)
                if includeCompletions { result.commandRanges.append(commandRange) }
                let kind: LaTeXHighlight.Kind = ["(", ")", "[", "]"].contains(command) ? .mathDelimiter : .command
                if !includeCompletions { result.highlights.append(LaTeXHighlight(kind: kind, range: commandRange)) }

                if includeCompletions && CommandCatalog.referenceSet.contains(command) {
                    result.symbolRanges.append(contentsOf: symbolRanges(afterCommand: index, kind: .reference))
                } else if includeCompletions && CommandCatalog.citationSet.contains(command) {
                    result.symbolRanges.append(contentsOf: symbolRanges(afterCommand: index, kind: .citation))
                }
                if includeCompletions && (command == "begin" || command == "end"),
                   let range = environmentNameRange(afterCommand: index) {
                    result.environmentRanges.append(EnvironmentNameRange(range: range, opensEnvironment: command == "begin"))
                }
                if checksStructure, command == "label" || command == "bibitem",
                   let name = definitionName(afterCommand: index, allowsOptional: command == "bibitem") {
                    result.definitions.append(LaTeXDefinition(
                        kind: command == "label" ? .label : .bibitem,
                        name: substring(name), range: name))
                }
                if checksStructure, command == "begin" || command == "end",
                   let name = environmentNameRange(afterCommand: index),
                   NSMaxRange(name) < length, codeUnits[NSMaxRange(name)] == 125 {
                    let range = NSRange(location: start, length: NSMaxRange(name) + 1 - start)
                    if command == "begin" {
                        openEnvironments.append((name, range))
                    } else if let match = openEnvironments.lastIndex(where: { sameText($0.name, name) }) {
                        for unclosed in openEnvironments[(match + 1)...] {
                            result.diagnostics.append(LaTeXDiagnostic(
                                kind: .unclosedEnvironment(substring(unclosed.name)), range: unclosed.range))
                        }
                        openEnvironments.removeSubrange(match...)
                    } else {
                        result.diagnostics.append(LaTeXDiagnostic(
                            kind: .unexpectedEnvironmentEnd(substring(name)), range: range))
                    }
                }
                if command == "verb", let end = verbEnd(from: index) {
                    add(.literal, index, end, to: &result, protected: includeCompletions, collectingCompletions: includeCompletions)
                    index = end
                } else if command == "begin", let environment = literalEnvironment(from: index) {
                    add(.groupDelimiter, environment.open, environment.open + 1, to: &result, collectingCompletions: includeCompletions)
                    add(.groupDelimiter, environment.bodyStart - 1, environment.bodyStart, to: &result, collectingCompletions: includeCompletions)
                    add(.literal, environment.bodyStart, environment.bodyEnd, to: &result, protected: includeCompletions, collectingCompletions: includeCompletions)
                    if checksStructure && environment.bodyEnd == length,
                       let begin = openEnvironments.popLast() {
                        // The literal body runs to the end, so its \end is never scanned.
                        result.diagnostics.append(LaTeXDiagnostic(kind: .unclosedLiteral(substring(begin.name)), range: begin.range))
                    }
                    index = environment.bodyEnd
                } else if !includeCompletions && sectionCommands.contains(command),
                          let section = section(command: command, start: start, afterCommand: index) {
                    result.sections.append(section)
                }
                continue
            }
            if c == 123 || c == 125 {
                add(.groupDelimiter, index, index + 1, to: &result, collectingCompletions: includeCompletions)
                if checksStructure {
                    if c == 123 {
                        openGroups.append(index)
                    } else if openGroups.popLast() == nil {
                        result.diagnostics.append(LaTeXDiagnostic(
                            kind: .unexpectedGroupClose, range: NSRange(location: index, length: 1)))
                    }
                }
            } else if c == 36 {
                let end = index + ((index + 1 < length && codeUnits[index + 1] == 36) ? 2 : 1)
                add(.mathDelimiter, index, end, to: &result, collectingCompletions: includeCompletions)
                index = end
                continue
            }
            index += 1
        }
        if checksStructure {
            for group in openGroups {
                result.diagnostics.append(LaTeXDiagnostic(kind: .unclosedGroup, range: NSRange(location: group, length: 1)))
            }
            for environment in openEnvironments {
                result.diagnostics.append(LaTeXDiagnostic(
                    kind: .unclosedEnvironment(substring(environment.name)), range: environment.range))
            }
            result.diagnostics.sort { $0.range.location < $1.range.location }
        }
        return result
    }

    private func sameText(_ lhs: NSRange, _ rhs: NSRange) -> Bool {
        lhs.length == rhs.length
            && codeUnits[lhs.location..<NSMaxRange(lhs)].elementsEqual(codeUnits[rhs.location..<NSMaxRange(rhs)])
    }

    /// The key inside `\label{key}` or `\bibitem[optional]{key}`, excluding braces.
    /// Keys containing groups, commands, comments or line breaks are not definitions.
    private func definitionName(afterCommand: Int, allowsOptional: Bool) -> NSRange? {
        var position = skipWhitespace(afterCommand)
        if allowsOptional && position < length && codeUnits[position] == 91 {
            guard let optional = group(at: position, open: 91, close: 93, stopAtParagraph: true) else { return nil }
            position = skipWhitespace(optional.end)
        }
        guard position < length, codeUnits[position] == 123 else { return nil }
        let start = position + 1
        var end = start
        while end < length {
            let c = codeUnits[end]
            if c == 125 { break }
            if [10, 13, 37, 92, 123].contains(Int(c)) { return nil }
            end += 1
        }
        guard end < length, end > start else { return nil }
        return NSRange(location: start, length: end - start)
    }

    private func add(_ kind: LaTeXHighlight.Kind, _ start: Int, _ end: Int,
                     to result: inout ScanResult, protected: Bool = false, collectingCompletions: Bool = false) {
        guard end > start else { return }
        let range = NSRange(location: start, length: end - start)
        if !collectingCompletions { result.highlights.append(LaTeXHighlight(kind: kind, range: range)) }
        if protected { result.protectedRanges.append(range) }
    }

    private func substring(_ range: NSRange) -> String {
        String(decoding: codeUnits[range.location..<NSMaxRange(range)], as: UTF16.self)
    }

    private func scalarWidth(at position: Int) -> Int {
        // In a Swift string a high surrogate is always followed by a low surrogate.
        (0xD800...0xDBFF).contains(codeUnits[position]) ? 2 : 1
    }

    /// Return the name inside a begin/end group, including an unfinished group.
    private func environmentNameRange(afterCommand: Int) -> NSRange? {
        let open = skipWhitespace(afterCommand)
        guard open < length, codeUnits[open] == 123 else { return nil }
        let start = open + 1
        var end = start
        while end < length {
            let character = codeUnits[end]
            // Structural characters and whitespace end the name. The closing brace is not replaced.
            if [9, 10, 13, 32, 37, 92, 123, 125].contains(Int(character)) { break }
            end += scalarWidth(at: end)
        }
        return NSRange(location: start, length: end - start)
    }

    /// Find key segments in the mandatory argument, including an unfinished group.
    private func symbolRanges(afterCommand start: Int, kind: SymbolKind) -> [SymbolRange] {
        var position = start
        if position < length && codeUnits[position] == 42 { position += 1 }
        position = skipWhitespace(position)
        // Citation commands commonly accept a pre-note and a post-note.
        if kind == .citation {
            for _ in 0..<2 {
                guard position < length && codeUnits[position] == 91 else { break }
                guard let note = group(at: position, open: 91, close: 93) else { return [] }
                position = skipWhitespace(note.end)
            }
        }
        guard position < length && codeUnits[position] == 123 else { return [] }
        position += 1
        var ranges: [SymbolRange] = []
        while true {
            position = skipWhitespace(position)
            let segmentStart = position
            while position < length {
                let c = codeUnits[position]
                if [9, 10, 13, 32, 37, 44, 92, 123, 125].contains(Int(c)) { break }
                position += scalarWidth(at: position)
            }
            ranges.append(SymbolRange(kind: kind, range: NSRange(location: segmentStart, length: position - segmentStart)))
            position = skipWhitespace(position)
            guard position < length && codeUnits[position] == 44 else { break }
            position += 1
        }
        return ranges
    }

    private func verbEnd(from start: Int) -> Int? {
        var position = start
        if position < length && codeUnits[position] == 42 { position += 1 }
        guard position < length else { return nil }
        let delimiterStart = position
        let delimiter = codeUnits[position]
        guard !isLineEnding(delimiter) else { return nil }
        let delimiterWidth = scalarWidth(at: position)
        position += delimiterWidth
        while position < length {
            let c = codeUnits[position]
            if isLineEnding(c) { return position }
            let width = scalarWidth(at: position)
            if c == delimiter &&
                (delimiterWidth == 1 || codeUnits[position + 1] == codeUnits[delimiterStart + 1]) {
                return position + width
            }
            position += width
        }
        return position
    }

    private func literalEnvironment(from afterCommand: Int)
        -> (open: Int, bodyStart: Int, bodyEnd: Int)? {
        let start = skipWhitespace(afterCommand)
        guard start < length, codeUnits[start] == 123,
              let group = group(at: start, open: 123, close: 125) else { return nil }
        let name = substring(group.content)
        guard literalEnvironments.contains(name) else { return nil }
        let closing = Array("\\end{\(name)}".utf16)
        var position = group.end
        while position <= length - closing.count {
            if codeUnits[position] == 92 && codeUnits[position..<(position + closing.count)].elementsEqual(closing) {
                let end = position + closing.count
                if end == length || codeUnits[end] < 128 {
                    return (start, group.end, position)
                }
                // Foundation's default search observes combining marks after a match.
                // Preserve that behavior when the following scalar is non-ASCII.
                let found = (source as NSString).range(of: String(decoding: closing, as: UTF16.self),
                    options: [], range: NSRange(location: position, length: length - position))
                return (start, group.end, found.location == NSNotFound ? length : found.location)
            }
            position += 1
        }
        return (start, group.end, length)
    }

    private func section(command: String, start: Int, afterCommand: Int) -> LaTeXSection? {
        var position = afterCommand
        let starred = position < length && codeUnits[position] == 42
        if starred { position += 1 }
        position = skipWhitespace(position)
        if position < length && codeUnits[position] == 91 {
            guard let optional = group(at: position, open: 91, close: 93, stopAtParagraph: true) else { return nil }
            position = skipWhitespace(optional.end)
        }
        guard position < length && codeUnits[position] == 123,
              let title = group(at: position, open: 123, close: 125, stopAtParagraph: true) else { return nil }
        return LaTeXSection(command: command, title: substring(title.content),
                            range: NSRange(location: start, length: title.end - start),
                            titleRange: title.content, isStarred: starred)
    }

    private func skipWhitespace(_ start: Int) -> Int {
        var position = start
        while position < length && isArgumentWhitespace(codeUnits[position]) {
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
            let c = codeUnits[position]
            if c == 92 {
                let commandStart = position + 1
                var commandEnd = commandStart
                while commandEnd < length && isCommandLetter(codeUnits[commandEnd]) { commandEnd += 1 }
                if commandEnd > commandStart {
                    let command = substring(NSRange(location: commandStart, length: commandEnd - commandStart))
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
                while position < length && !isLineEnding(codeUnits[position]) {
                    position += 1
                }
                // TeX removes the line ending after a comment.
                if position < length {
                    if codeUnits[position] == 13 && position + 1 < length && codeUnits[position + 1] == 10 {
                        position += 1
                    }
                    position += 1
                }
                continue
            }
            if isLineEnding(c) {
                if stopAtParagraph && sawLineBreak { return nil }
                sawLineBreak = true
                if c == 13 && position + 1 < length && codeUnits[position + 1] == 10 { position += 1 }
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

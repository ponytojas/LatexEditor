import Foundation

/// A command name without its leading backslash and the text inserted on acceptance.
public struct LaTeXCommand: Equatable, Sendable {
    public let name: String
    public let insertedText: String
    /// UTF-16 selection relative to the start of `insertedText` after acceptance.
    /// Defaults to an insertion point at the end. A selection outside `insertedText`
    /// or inside a scalar makes the provider omit this command.
    public let selectionInInsertedText: NSRange
    /// Later insertion points, as UTF-16 offsets in `insertedText`, visited in order with Tab.
    /// An offset outside the text or inside a scalar makes the provider omit this command.
    public let tabStops: [Int]
    /// Optional text shown next to the command, such as what it does.
    public let detail: String?

    public init(name: String, insertedText: String? = nil, selectionInInsertedText: NSRange? = nil,
                tabStops: [Int] = [], detail: String? = nil) {
        self.name = name
        self.detail = detail
        let text = insertedText ?? "\\" + name
        self.insertedText = text
        self.selectionInInsertedText = selectionInInsertedText
            ?? NSRange(location: text.utf16.count, length: 0)
        self.tabStops = tabStops
    }
}

public struct LaTeXCompletion: Equatable, Sendable {
    /// What the edit completes. Adding a case is source-breaking for exhaustive switches
    /// and will be called out in the release notes.
    public enum Kind: Equatable, Sendable {
        case command, environment, label, citation
    }

    public let label: String
    /// UTF-16 range in the exact source snapshot used to request this completion.
    public let replacementRange: NSRange
    public let insertedText: String
    public let kind: Kind
    /// UTF-16 selection relative to the start of `insertedText` after acceptance.
    /// Defaults to an insertion point at the end of `insertedText`.
    public let selectionInInsertedText: NSRange
    /// Later insertion points, as UTF-16 offsets in `insertedText`, for moving through a
    /// snippet with Tab after the initial selection. Empty for plain completions.
    public let tabStops: [Int]
    /// Optional text to show beside the label, such as a bibliography entry's title.
    public let detail: String?

    public init(label: String, replacementRange: NSRange, insertedText: String,
                kind: Kind = .command, selectionInInsertedText: NSRange? = nil, tabStops: [Int] = [],
                detail: String? = nil) {
        self.label = label
        self.detail = detail
        self.replacementRange = replacementRange
        self.insertedText = insertedText
        self.kind = kind
        self.selectionInInsertedText = selectionInInsertedText
            ?? NSRange(location: insertedText.utf16.count, length: 0)
        self.tabStops = tabStops
    }

    /// Applies this edit to the snapshot it was requested for. Returns the edited source and
    /// its UTF-16 selection, or nil when a range does not fit the text or splits a scalar.
    public func applied(to source: String) -> (source: String, selection: NSRange)? {
        guard isValidRange(replacementRange, in: source),
              isValidRange(selectionInInsertedText, in: insertedText) else { return nil }
        let edited = (source as NSString).replacingCharacters(in: replacementRange, with: insertedText)
        let selection = NSRange(location: replacementRange.location + selectionInInsertedText.location,
                                length: selectionInInsertedText.length)
        return (edited, selection)
    }
}

public struct LaTeXCompletionProvider: Sendable {
    public static let defaultCommands: [LaTeXCommand] = ([
        "begin", "end", "section", "subsection", "subsubsection", "paragraph",
        "textbf", "textit", "emph", "label"
    ] + CommandCatalog.reference + CommandCatalog.citation + [
        "include", "input", "documentclass", "usepackage", "item", "frac", "sqrt"
    ]).map { LaTeXCommand(name: $0) }

    /// The default catalog with empty mandatory arguments and the insertion point
    /// in the first group, such as `\section{|}` and `\frac{|}{}`. Tab stops lead to each
    /// later group and then past the command. Opt in by passing it as
    /// `commands`. Before an existing `{`, `[` or `*` only the command name is inserted.
    public static let snippetCommands: [LaTeXCommand] = defaultCommands.map { command in
        switch command.name {
        case "item":
            return command
        case "frac":
            return snippet(command.name, groups: 2)
        default:
            return snippet(command.name, groups: 1)
        }
    }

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
    /// Optional detail for each label, such as the title of the section it names.
    public var labelDetails: [String: String]
    /// Optional detail for each citation key, such as the entry's authors and title.
    public var citationDetails: [String: String]
    /// When true, completing an unfinished `\begin{name` at the end of its line also inserts
    /// the closing brace, an empty body line and `\end{name}`, using the document's line
    /// ending and the `\begin` line's indentation. The insertion point moves to the body.
    public var closesEnvironments: Bool

    public init(commands: [LaTeXCommand] = Self.defaultCommands,
                environments: [String] = Self.defaultEnvironments,
                labels: [String] = [],
                citationKeys: [String] = [],
                labelDetails: [String: String] = [:],
                citationDetails: [String: String] = [:],
                closesEnvironments: Bool = false) {
        self.commands = commands
        self.environments = environments
        self.labels = labels
        self.citationKeys = citationKeys
        self.labelDetails = labelDetails
        self.citationDetails = citationDetails
        self.closesEnvironments = closesEnvironments
    }

    /// Returns command, environment, reference or citation edits at the cursor.
    /// Ranges refer to the exact source snapshot supplied here. Returns an empty array
    /// for an invalid UTF-16 offset (including one inside a scalar), a protected
    /// context, or when no candidates match. Discard edits when the snapshot changes.
    public func completions(in source: String, atUTF16Offset offset: Int) -> [LaTeXCompletion] {
        let text = source as NSString
        guard offset >= 0, offset <= text.length, isScalarBoundary(offset, in: text) else { return [] }

        let result = Scanner(source).scan(includeCompletions: true)
        if let argument = result.symbolRanges.first(where: {
            offset >= $0.range.location && offset <= NSMaxRange($0.range)
        }) {
            let range = argument.range
            let prefix = text.substring(with: NSRange(location: range.location, length: offset - range.location))
            let candidates = argument.kind == .reference ? labels : citationKeys
            let kind: LaTeXCompletion.Kind = argument.kind == .reference ? .label : .citation
            let details = argument.kind == .reference ? labelDetails : citationDetails
            return candidates
                .filter { $0.hasPrefix(prefix) }
                .map { LaTeXCompletion(label: $0, replacementRange: range, insertedText: $0, kind: kind,
                                       detail: details[$0]) }
                .sorted { $0.label < $1.label }
        }
        if let environment = result.environmentRanges.first(where: {
            offset >= $0.range.location && offset <= NSMaxRange($0.range)
        }) {
            let range = environment.range
            let prefix = text.substring(with: NSRange(location: range.location, length: offset - range.location))
            let closing = closesEnvironments && environment.opensEnvironment
                ? environmentClosing(in: text, afterName: range) : nil
            return environments
                .filter { $0.hasPrefix(prefix) }
                .map { name in
                    guard let closing else {
                        return LaTeXCompletion(label: name, replacementRange: range, insertedText: name,
                                               kind: .environment)
                    }
                    let opening = name + "}" + closing.lineEnding + closing.indent
                    let inserted = opening + closing.lineEnding + closing.indent + "\\end{" + name + "}"
                    return LaTeXCompletion(
                        label: name, replacementRange: range, insertedText: inserted, kind: .environment,
                        selectionInInsertedText: NSRange(location: opening.utf16.count, length: 0),
                        tabStops: [inserted.utf16.count]
                    )
                }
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
        guard prefix.utf16.allSatisfy(isCommandLetter) else { return [] }
        // A control symbol includes the next character, but at the position
        // immediately after the backslash it is not part of the typed prefix.
        let replacementRange: NSRange
        if range.length > 1 && !isCommandLetter(text.character(at: range.location + 1)) {
            guard offset == range.location + 1 else { return [] }
            replacementRange = NSRange(location: range.location, length: 1)
        } else {
            replacementRange = range
        }
        // An existing argument or star keeps the command's own arguments out of the edit.
        let next = NSMaxRange(replacementRange) < text.length ? text.character(at: NSMaxRange(replacementRange)) : 0
        let hasArgument = next == 123 || next == 91 || next == 42
        return commands
            .filter { command in
                command.name.hasPrefix(prefix)
                    && isValidRange(command.selectionInInsertedText, in: command.insertedText)
                    && command.tabStops.allSatisfy { isValidRange(NSRange(location: $0, length: 0), in: command.insertedText) }
            }
            .map { command in
                let plain = "\\" + command.name
                if hasArgument && command.insertedText.hasPrefix(plain) && command.insertedText != plain {
                    return LaTeXCompletion(label: plain, replacementRange: replacementRange, insertedText: plain,
                                           detail: command.detail)
                }
                return LaTeXCompletion(label: plain, replacementRange: replacementRange,
                                       insertedText: command.insertedText,
                                       selectionInInsertedText: command.selectionInInsertedText,
                                       tabStops: command.tabStops, detail: command.detail)
            }
            .sorted { $0.label < $1.label }
    }

    private static func snippet(_ name: String, groups: Int) -> LaTeXCommand {
        let head = "\\" + name + "{"
        let text = head + "}" + String(repeating: "{}", count: groups - 1)
        let laterGroups = (1..<groups).map { head.utf16.count + 2 * $0 }
        return LaTeXCommand(name: name, insertedText: text,
                            selectionInInsertedText: NSRange(location: head.utf16.count, length: 0),
                            tabStops: laterGroups + [text.utf16.count])
    }
}

/// The line ending and indentation for closing an unterminated `\begin{name` whose
/// remaining line is blank and whose next non-blank line is not an `\end{`, or nil when
/// the environment should not be closed.
private func environmentClosing(in text: NSString, afterName name: NSRange)
    -> (lineEnding: String, indent: String)? {
    var index = NSMaxRange(name)
    while index < text.length {
        let c = text.character(at: index)
        if c == 10 || c == 13 { break }
        guard c == 32 || c == 9 else { return nil }
        index += 1
    }
    // Keep an existing environment end on the next non-blank line.
    var next = index
    while next < text.length, [9, 10, 13, 32].contains(text.character(at: next)) { next += 1 }
    if next < text.length, text.length - next >= 5,
       text.substring(with: NSRange(location: next, length: 5)) == "\\end{" { return nil }
    let lineStart = text.lineRange(for: NSRange(location: name.location, length: 0)).location
    var indentEnd = lineStart
    while indentEnd < name.location, [9, 32].contains(text.character(at: indentEnd)) { indentEnd += 1 }
    let indent = text.substring(with: NSRange(location: lineStart, length: indentEnd - lineStart))
    let lineEnding = text.range(of: "\r\n").location != NSNotFound ? "\r\n" : "\n"
    return (lineEnding, indent)
}

/// Checks bounds without overflow and rejects either end between a surrogate pair.
/// Foundation's `Range(_:in:)` accepts such offsets.
func isValidRange(_ range: NSRange, in text: String) -> Bool {
    let units = text as NSString
    guard range.location >= 0, range.length >= 0,
          range.location <= units.length - range.length else { return false }
    return isScalarBoundary(range.location, in: units) && isScalarBoundary(NSMaxRange(range), in: units)
}

func isScalarBoundary(_ offset: Int, in text: NSString) -> Bool {
    guard offset > 0, offset < text.length else { return true }
    return !(UTF16.isTrailSurrogate(text.character(at: offset))
        && UTF16.isLeadSurrogate(text.character(at: offset - 1)))
}

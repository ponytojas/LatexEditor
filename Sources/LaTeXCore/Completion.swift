import Foundation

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
    /// UTF-16 range in the exact source snapshot used to request this completion.
    public let replacementRange: NSRange
    public let insertedText: String

    public init(label: String, replacementRange: NSRange, insertedText: String) {
        self.label = label
        self.replacementRange = replacementRange
        self.insertedText = insertedText
    }
}

public struct LaTeXCompletionProvider: Sendable {
    public static let defaultCommands: [LaTeXCommand] = ([
        "begin", "end", "section", "subsection", "subsubsection", "paragraph",
        "textbf", "textit", "emph", "label"
    ] + CommandCatalog.reference + CommandCatalog.citation + [
        "include", "input", "documentclass", "usepackage", "item", "frac", "sqrt"
    ]).map { LaTeXCommand(name: $0) }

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
    /// Ranges refer to the exact source snapshot supplied here. Returns an empty array
    /// for an invalid UTF-16 offset (including one inside a scalar), a protected
    /// context, or when no candidates match. Discard edits when the snapshot changes.
    public func completions(in source: String, atUTF16Offset offset: Int) -> [LaTeXCompletion] {
        let text = source as NSString
        guard offset >= 0, offset <= text.length,
              Range(NSRange(location: offset, length: 0), in: source) != nil else { return [] }

        let result = Scanner(source).scan(includeCompletions: true)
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
        return commands
            .filter { $0.name.hasPrefix(prefix) }
            .map { LaTeXCompletion(label: "\\" + $0.name, replacementRange: replacementRange, insertedText: $0.insertedText) }
            .sorted { $0.label < $1.label }
    }
}

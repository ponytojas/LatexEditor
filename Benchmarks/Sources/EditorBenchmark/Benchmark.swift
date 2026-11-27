import AppKit
import Foundation
import LaTeXCore
import LaTeXEditor

@main
@MainActor
enum EditorBenchmark {
    private static let warmup = 5
    private static let samples = 31
    private static let section = #"""
    \section{Título 😀}
    This section includes \textbf{formatted text}, \eqref{eq:example} and $E=mc^2$.
    \begin{equation}
    a^2 + b^2 = c^2\label{eq:example}
    \end{equation}
    % A comment with \emph{uninterpreted markup}.
    \begin{verbatim}
    {literal content}
    \end{verbatim}
    """#

    static func main() throws {
        _ = NSApplication.shared
        let arguments = Array(CommandLine.arguments.dropFirst())
        print("\(ProcessInfo.processInfo.operatingSystemVersionString), \(warmup) warmups, \(samples) samples")
        if arguments.isEmpty {
            for count in [20, 2_000] {
                run(String(repeating: section + "\n", count: count), label: "\(count) generated sections")
            }
        } else {
            for path in arguments {
                let url = URL(fileURLWithPath: path)
                run(try String(contentsOf: url, encoding: .utf8), label: url.lastPathComponent)
            }
        }
    }

    private static func run(_ source: String, label: String) {
        print("\n\(label), \(source.utf8.count) bytes, \(source.utf16.count) UTF-16 units")
        let size = NSSize(width: 800, height: 600)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
            backing: .buffered, defer: false
        )
        let scroll = NSScrollView(frame: NSRect(origin: .zero, size: size))
        let editor = LaTeXTextView()
        editor.frame = scroll.bounds
        editor.autoresizingMask = [.width]
        scroll.documentView = editor
        window.contentView = scroll
        window.makeFirstResponder(editor)
        defer { withExtendedLifetime(window) {} }

        let analyzer = LaTeXAnalyzer()
        let expected = analyzer.analyze(source)
        measure("Core analysis") {
            let result = analyzer.analyze(source)
            return { precondition(result == expected) }
        }

        editor.setSource(source)
        for (name, index) in [("start", source.startIndex), ("middle", midpoint(of: source)), ("end", source.endIndex)] {
            let offset = index.utf16Offset(in: source)
            let insertion = NSRange(location: offset, length: 0)
            let deletion = NSRange(location: offset, length: 1)
            measure("Insert at \(name)") {
                editor.insertText("x", replacementRange: insertion)
                return { editor.insertText("", replacementRange: deletion) }
            }
            measure("Delete at \(name)") {
                editor.insertText("", replacementRange: deletion)
                return { editor.insertText("x", replacementRange: insertion) }
            } prepare: {
                editor.setSource(source)
                editor.insertText("x", replacementRange: insertion)
            }
            editor.setSource(source)
        }

        let end = NSRange(location: source.utf16.count, length: 0)
        measure("Paste one section") {
            editor.insertText(section, replacementRange: end)
            return {}
        } prepare: { editor.setSource(source) }
        measure("Undo typing") {
            editor.undo(nil)
            return { precondition(editor.string.utf16.elementsEqual(source.utf16)) }
        } prepare: {
            editor.setSource(source)
            editor.insertText("x", replacementRange: end)
        }
        measure("Burst of 8 characters") {
            for offset in 0..<8 {
                editor.insertText("x", replacementRange: NSRange(location: end.location + offset, length: 0))
            }
            return {}
        } prepare: { editor.setSource(source) }

        let draft = source + "\n\\sec"
        let caret = NSRange(location: draft.utf16.count, length: 0)
        editor.setSource(draft)
        editor.setSelectedRange(caret)
        guard let choice = editor.completions().first(where: { $0.insertedText == #"\section"# }) else {
            print("Completion unavailable at end of fixture")
            return
        }
        measure("Present completions") {
            let choices = editor.completions()
            return { precondition(choices.contains(choice)) }
        }
        measure("Accept completion") {
            let applied = editor.applyCompletion(choice, forSource: draft)
            return { precondition(applied) }
        } prepare: {
            editor.setSource(draft)
            editor.setSelectedRange(caret)
        }
    }

    private static func midpoint(of source: String) -> String.Index {
        source.index(source.startIndex, offsetBy: source.count / 2)
    }

    // Keep restoration and correctness checks outside the measured interval.
    private static func measure(
        _ name: String, operation: () -> () -> Void, prepare: () -> Void = {}
    ) {
        let clock = ContinuousClock()
        var times: [Double] = []
        for iteration in 0..<(warmup + samples) {
            autoreleasepool {
                prepare()
                let start = clock.now
                let finish = operation()
                let elapsed = start.duration(to: clock.now).components
                finish()
                if iteration >= warmup {
                    times.append(Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15)
                }
            }
        }
        times.sort()
        let p95 = Int((Double(samples) * 0.95).rounded(.up)) - 1
        print(String(format: "%@: p50 %.3f ms, p95 %.3f ms", name, times[samples / 2], times[p95]))
    }
}

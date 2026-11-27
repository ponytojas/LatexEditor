import AppKit
import Foundation
import LaTeXCore
import LaTeXEditor

@main
@MainActor
enum VisibleEditorBenchmark {
    static let warmups = 3
    static let samples = 11
    static let section = #"""
    \section{Título 😀}
    This section includes \textbf{formatted text}, \eqref{eq:example} and $E=mc^2$.
    \begin{equation}
    a^2 + b^2 = c^2\label{eq:example}
    \end{equation}
    % A comment with \emph{uninterpreted markup}.
    \begin{verbatim}
    {literal content}
    \end{verbatim}
    """# + "\n"

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let source = String(repeating: section, count: 2_000)
        let draft = source + "\\sec"
        let provider = LaTeXCompletionProvider()
        let choice = provider.completions(in: draft, atUTF16Offset: draft.utf16.count)
            .first { $0.insertedText == #"\section"# }!
        print("Visible EOF benchmark: \(source.utf8.count) bytes, \(warmups) warmups, \(samples) samples")
        print("Times are synchronous calls; layout and display are warmed before, not included after, each operation.")
        measure("provider") {
            let choices = provider.completions(in: draft, atUTF16Offset: draft.utf16.count)
            precondition(choices.contains(choice))
        }
        for noncontiguous in [false, true] {
            for kind in ["AppKit", "editor", "editor no highlights"] {
                let editor: NSTextView = kind == "AppKit" ? plainTextView() : LaTeXTextView()
                if let latex = editor as? LaTeXTextView, kind == "editor no highlights" {
                    latex.highlightsEnabled = false
                }
                editor.layoutManager!.allowsNonContiguousLayout = noncontiguous
                let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 800, height: 600),
                                      styleMask: [.titled, .closable], backing: .buffered, defer: false)
                let scroll = NSScrollView(frame: window.contentView!.bounds)
                scroll.autoresizingMask = [.width, .height]
                editor.frame = scroll.bounds
                scroll.documentView = editor
                window.contentView = scroll
                window.makeKeyAndOrderFront(nil)
                window.makeFirstResponder(editor)
                app.activate(ignoringOtherApps: true)
                let label = "\(kind), noncontiguous=\(noncontiguous)"
                func prepare(_ text: String) {
                    if let latex = editor as? LaTeXTextView { latex.setSource(text) } else { editor.string = text }
                    let caret = NSRange(location: text.utf16.count, length: 0)
                    editor.setSelectedRange(caret)
                    editor.scrollRangeToVisible(caret)
                    window.layoutIfNeeded()
                    window.displayIfNeeded()
                }
                measure("\(label): paste", prepare: { prepare(source) }) {
                    editor.insertText(section, replacementRange: NSRange(location: source.utf16.count, length: 0))
                }
                if let latex = editor as? LaTeXTextView {
                    measure("\(label): accept cold", prepare: { prepare(draft) }) {
                        precondition(latex.applyCompletion(choice, forSource: draft))
                    }
                    measure("\(label): accept after presenting choices", prepare: {
                        prepare(draft)
                        precondition(latex.completions().contains(choice))
                    }) {
                        precondition(latex.applyCompletion(choice, forSource: draft))
                    }
                } else {
                    measure("\(label): completion replacement", prepare: { prepare(draft) }) {
                        editor.insertText(choice.insertedText, replacementRange: choice.replacementRange)
                    }
                }
                window.close()
            }
        }
    }

    static func plainTextView() -> NSTextView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let view = NSTextView(frame: .zero, textContainer: container)
        view.isRichText = false
        view.allowsUndo = true
        view.font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        container.widthTracksTextView = true
        return view
    }

    static func measure(_ label: String, prepare: () -> Void = {}, operation: () -> Void) {
        var times: [Double] = []
        let clock = ContinuousClock()
        for iteration in 0..<(warmups + samples) {
            autoreleasepool {
                prepare()
                let start = clock.now
                operation()
                let duration = start.duration(to: clock.now).components
                if iteration >= warmups {
                    times.append(Double(duration.seconds) * 1_000 + Double(duration.attoseconds) / 1e15)
                }
            }
        }
        times.sort()
        let p95 = Int((Double(samples) * 0.95).rounded(.up)) - 1
        print(String(format: "%@: p50 %.3f ms, p95 %.3f ms", label, times[samples / 2], times[p95]))
        fflush(stdout)
    }
}

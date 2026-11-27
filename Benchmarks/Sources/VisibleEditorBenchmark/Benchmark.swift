import AppKit
import Darwin
import Foundation
import LaTeXCore
import LaTeXEditor

/// Measures visible editing workloads in a plain NSTextView and in LaTeXTextView.
/// Pass UTF-8 files to measure them; with no files it uses the generated 530 KB fixture.
@main
@MainActor
enum VisibleEditorBenchmark {
    static let warmups = 3
    static let samples = 11
    static let burst = 8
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
        let paths = CommandLine.arguments.dropFirst()
        let fixtures: [(String, String)] = paths.isEmpty
            ? [("generated", String(repeating: section, count: 2_000))]
            : paths.map { path in
                guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                    fatalError("Cannot read UTF-8 file at \(path)")
                }
                return ((path as NSString).lastPathComponent, text)
            }
        printEnvironment()
        for (name, source) in fixtures {
            describe(name, source)
            for kind in ["AppKit", "editor"] {
                run(kind: kind, source: source, app: app)
            }
        }
    }

    static func run(kind: String, source: String, app: NSApplication) {
        let editor: NSTextView = kind == "AppKit" ? plainTextView() : LaTeXTextView()
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 800, height: 600),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: window.contentView!.bounds)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        editor.frame = scroll.bounds
        editor.autoresizingMask = [.width]
        scroll.documentView = editor
        window.contentView = scroll
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(editor)
        app.activate(ignoringOtherApps: true)
        let memoryBefore = footprint()

        let length = source.utf16.count
        // Middle edits go to the start of a line so that they never split a scalar.
        let middle = (source as NSString).lineRange(for: NSRange(location: length / 2, length: 0)).location
        func prepare(_ text: String, caret: Int) {
            if let latex = editor as? LaTeXTextView { latex.setSource(text) } else { editor.string = text }
            let selection = NSRange(location: caret, length: 0)
            editor.setSelectedRange(selection)
            editor.scrollRangeToVisible(selection)
            window.layoutIfNeeded()
            window.displayIfNeeded()
        }
        func expect(_ text: String) {
            precondition(editor.string == text, "\(kind): unexpected text after workload")
        }
        func inserted(_ text: String, at offset: Int) -> String {
            (source as NSString).replacingCharacters(in: NSRange(location: offset, length: 0), with: text)
        }
        func key(_ character: String) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                         timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: window.windowNumber, context: nil,
                                         characters: character, charactersIgnoringModifiers: character,
                                         isARepeat: false, keyCode: 7)!
            window.sendEvent(event)
        }
        func display() {
            window.layoutIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
        }

        for (place, offset) in [("end", length), ("middle", middle)] {
            measure("\(kind): key at \(place)", prepare: { prepare(source, caret: offset) },
                    operation: { key("x") }, display: display, verify: { expect(inserted("x", at: offset)) })
        }
        measure("\(kind): \(burst)-key burst at middle, per key", divisor: burst,
                prepare: { prepare(source, caret: middle) },
                operation: { for _ in 0..<burst { key("x") } }, display: display,
                verify: { expect(inserted(String(repeating: "x", count: burst), at: middle)) })
        measure("\(kind): paste at middle", prepare: { prepare(source, caret: middle) },
                operation: { editor.insertText(section, replacementRange: NSRange(location: middle, length: 0)) },
                display: display, verify: { expect(inserted(section, at: middle)) })

        let draft = inserted("\\sec", at: middle)
        let caret = middle + 4
        let provider = LaTeXCompletionProvider()
        let choice = provider.completions(in: draft, atUTF16Offset: caret).first { $0.insertedText == #"\section"# }!
        let completed = (draft as NSString).replacingCharacters(in: choice.replacementRange, with: choice.insertedText)
        if let latex = editor as? LaTeXTextView {
            measure("\(kind): accept completion after presenting", prepare: {
                prepare(draft, caret: caret)
                precondition(latex.completions().contains(choice))
            }, operation: { precondition(latex.applyCompletion(choice, forSource: draft)) },
               display: display, verify: { expect(completed) })
        } else {
            measure("\(kind): completion replacement", prepare: { prepare(draft, caret: caret) },
                    operation: { editor.insertText(choice.insertedText, replacementRange: choice.replacementRange) },
                    display: display, verify: { expect(completed) })
        }
        measure("\(kind): scroll to middle", prepare: { prepare(source, caret: length) },
                operation: { editor.scrollRangeToVisible(NSRange(location: middle, length: 0)) },
                display: display, verify: { expect(source) })

        prepare(source, caret: length)
        let memoryAfter = footprint()
        // Alternate documents to expose memory retained across replacements.
        let other = String(repeating: section, count: 20)
        for index in 0..<10 {
            autoreleasepool { prepare(index.isMultiple(of: 2) ? other : source, caret: 0) }
        }
        let memorySwitched = footprint()
        window.close()
        print(String(format: "%@: footprint %.1f → %.1f MB after workloads, %.1f MB after 10 document switches",
                     kind, memoryBefore, memoryAfter, memorySwitched))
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

    /// Reports the synchronous operation and the operation followed by layout and display.
    /// Correctness is checked after each sample, outside the timed interval.
    static func measure(_ label: String, divisor: Int = 1, prepare: () -> Void,
                        operation: () -> Void, display: () -> Void, verify: () -> Void) {
        var operationTimes: [Double] = []
        var displayTimes: [Double] = []
        let clock = ContinuousClock()
        for iteration in 0..<(warmups + samples) {
            autoreleasepool {
                prepare()
                let start = clock.now
                operation()
                let returned = clock.now
                display()
                let drawn = clock.now
                verify()
                if iteration >= warmups {
                    operationTimes.append(milliseconds(start.duration(to: returned)) / Double(divisor))
                    displayTimes.append(milliseconds(start.duration(to: drawn)) / Double(divisor))
                }
            }
        }
        print(String(format: "%@: operation p50/p95 %.3f/%.3f ms, with display %.3f/%.3f ms",
                     label, percentile(operationTimes, 0.5), percentile(operationTimes, 0.95),
                     percentile(displayTimes, 0.5), percentile(displayTimes, 0.95)))
        fflush(stdout)
    }

    static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
    }

    static func percentile(_ values: [Double], _ fraction: Double) -> Double {
        let sorted = values.sorted()
        return sorted[max(0, Int((Double(sorted.count) * fraction).rounded(.up)) - 1)]
    }

    static func describe(_ name: String, _ source: String) {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        let longest = lines.map { $0.utf16.count }.max() ?? 0
        let literals = source.components(separatedBy: "\\begin{verbatim}").count - 1
        print("Fixture \(name): \(source.utf8.count) UTF-8 bytes, \(source.utf16.count) UTF-16 units, "
              + "\(lines.count) lines, longest line \(longest) units, \(literals) verbatim blocks")
    }

    static func printEnvironment() {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &model, &size, nil, 0)
        let fps = NSScreen.main?.maximumFramesPerSecond ?? 0
        let machine = String(decoding: model.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        print("Machine \(machine), macOS \(ProcessInfo.processInfo.operatingSystemVersionString), "
              + "main display \(fps) Hz")
        print("\(warmups) warmups, \(samples) samples per workload (p95 is the slowest sample). "
              + "Key events go through NSWindow.sendEvent; display adds synchronous layout and drawing.")
    }

    /// Physical footprint in megabytes.
    static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}

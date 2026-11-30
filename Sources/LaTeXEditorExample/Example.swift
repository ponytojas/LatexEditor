import AppKit
import LaTeXCore
import LaTeXEditor
import UniformTypeIdentifiers

@main
@MainActor
enum Example {
    static func main() {
        let app = NSApplication.shared
        let controller = ExampleController()
        app.delegate = controller
        app.setActivationPolicy(.regular)
        app.run()
        withExtendedLifetime(controller) {}
    }
}

@MainActor
private final class ExampleController: NSObject, NSApplicationDelegate {
    private let editor = LaTeXTextView()
    private let outline = NSPopUpButton(frame: .zero, pullsDown: true)
    private let problems = NSPopUpButton(frame: .zero, pullsDown: true)
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 800, height: 560),
        styleMask: [.titled, .closable, .resizable, .miniaturizable],
        backing: .buffered,
        defer: false
    )
    private var sections: [LaTeXSection] = []
    private var diagnostics: [LaTeXDiagnostic] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let open = NSButton(title: "Open…", target: self, action: #selector(openFile))
        let complete = NSButton(title: "Complete", target: self, action: #selector(showCompletions))
        outline.target = self
        outline.action = #selector(jumpToSection)
        problems.target = self
        problems.action = #selector(jumpToProblem)

        let toolbar = NSStackView(views: [open, complete, outline, problems])
        toolbar.spacing = 12
        toolbar.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        editor.frame = NSRect(origin: .zero, size: scrollView.contentSize)
        editor.autoresizingMask = [.width]
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.textContainer?.widthTracksTextView = true
        editor.textContainerInset = NSSize(width: 12, height: 12)
        editor.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        scrollView.documentView = editor

        let content = NSView()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(toolbar)
        content.addSubview(scrollView)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: content.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            toolbar.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])

        editor.onSectionsChanged = { [weak self] in self?.updateOutline($0) }
        editor.onDiagnosticsChanged = { [weak self] in self?.updateProblems($0) }
        editor.completionProvider = LaTeXCompletionProvider(
            commands: LaTeXCompletionProvider.snippetCommands, closesEnvironments: true
        )
        // Labels and \bibitem keys come from the open document.
        editor.completesDocumentDefinitions = true
        editor.underlinesDiagnostics = true
        editor.completionList = .whileTyping
        editor.setSource(Self.sample)
        window.isReleasedWhenClosed = false
        installMenu()
        window.title = "LaTeX Editor Example"
        window.contentView = content
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(editor)
        NSApp.activate(ignoringOtherApps: true)

        if let path = CommandLine.arguments.dropFirst().first {
            load(URL(fileURLWithPath: path))
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func installMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Open…", action: #selector(openFile), keyEquivalent: "o").target = self
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: #selector(LaTeXTextView.undo(_:)), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: #selector(LaTeXTextView.redo(_:)), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    @objc private func openFile() {
        let panel = NSOpenPanel()
        if let tex = UTType(filenameExtension: "tex") {
            panel.allowedContentTypes = [tex]
        }
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let url = panel.url {
                self?.load(url)
            }
        }
    }

    private func load(_ url: URL) {
        do {
            let source = try String(contentsOf: url, encoding: .utf8)
            editor.setSource(source)
            window.title = "\(url.lastPathComponent) — LaTeX Editor Example"
            window.makeFirstResponder(editor)
        } catch {
            NSAlert(error: error).beginSheetModal(for: window)
        }
    }

    private func updateOutline(_ sections: [LaTeXSection]) {
        self.sections = sections
        outline.removeAllItems()
        outline.addItem(withTitle: "Sections")
        for section in sections {
            outline.menu?.addItem(NSMenuItem(title: section.title, action: nil, keyEquivalent: ""))
        }
        outline.isEnabled = !sections.isEmpty
    }

    @objc private func jumpToSection() {
        let index = outline.indexOfSelectedItem - 1
        guard sections.indices.contains(index) else { return }
        let range = sections[index].titleRange
        editor.setSelectedRange(range)
        editor.scrollRangeToVisible(range)
        window.makeFirstResponder(editor)
    }

    private func updateProblems(_ diagnostics: [LaTeXDiagnostic]) {
        self.diagnostics = diagnostics
        problems.removeAllItems()
        problems.addItem(withTitle: diagnostics.isEmpty ? "No problems"
                         : diagnostics.count == 1 ? "1 problem" : "\(diagnostics.count) problems")
        let text = editor.string as NSString
        for diagnostic in diagnostics {
            let line = 1 + text.substring(to: diagnostic.range.location).utf16.filter { $0 == 10 }.count
            let item = NSMenuItem(title: "Line \(line): \(Self.describe(diagnostic.kind))", action: nil, keyEquivalent: "")
            problems.menu?.addItem(item)
        }
        problems.isEnabled = !diagnostics.isEmpty
    }

    @objc private func jumpToProblem() {
        let index = problems.indexOfSelectedItem - 1
        guard diagnostics.indices.contains(index) else { return }
        let range = diagnostics[index].range
        editor.setSelectedRange(range)
        editor.scrollRangeToVisible(range)
        window.makeFirstResponder(editor)
    }

    private static func describe(_ kind: LaTeXDiagnostic.Kind) -> String {
        switch kind {
        case .unclosedGroup: "Unclosed brace"
        case .unexpectedGroupClose: "Unexpected closing brace"
        case .unclosedEnvironment(let name): "\\begin{\(name)} is not closed"
        case .unexpectedEnvironmentEnd(let name): "\\end{\(name)} has no matching \\begin"
        case .unclosedLiteral(let name): "\(name) runs to the end of the document"
        }
    }

    @objc private func showCompletions(_ sender: NSButton) {
        let source = editor.string
        let menu = NSMenu()
        let completions = editor.completions()
        guard !completions.isEmpty else {
            NSSound.beep()
            return
        }
        for completion in completions {
            let item = NSMenuItem(title: "\(completion.label) — \(Self.name(of: completion.kind))",
                                  action: #selector(acceptCompletion), keyEquivalent: "")
            item.target = self
            item.representedObject = (completion, source)
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    @objc private func acceptCompletion(_ sender: NSMenuItem) {
        guard let (completion, source) = sender.representedObject as? (LaTeXCompletion, String) else { return }
        window.makeFirstResponder(editor)
        _ = editor.applyCompletion(completion, forSource: source)
    }

    private static func name(of kind: LaTeXCompletion.Kind) -> String {
        switch kind {
        case .command: "Command"
        case .environment: "Environment"
        case .label: "Label"
        case .citation: "Citation"
        }
    }

    private static let sample = #"""
    \documentclass{article}
    \begin{document}

    % Use the Sections menu to jump to a heading.
    \section{Introduction}\label{sec:introduction}
    Unicode text: Título, naïve café 😀.
    An equation with inline math: $E = mc^2$.

    \section{Try completion}
    % Type a command, environment name, reference or citation to see suggestions.
    % Use Up and Down, then Return or Tab; Esc closes or reopens the list.

    \begin{equation}\label{eq:pythagoras}
    a^2 + b^2 = c^2
    \end{equation}

    See equation~\ref{eq:pythagoras} and references~\cite{demoA,demoB}.

    \begin{thebibliography}{9}
    \bibitem{demoA} First example reference.
    \bibitem{demoB} Second example reference.
    \end{thebibliography}
    \end{document}
    """#
}

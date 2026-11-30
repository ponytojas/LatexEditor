import AppKit
import LaTeXCore

/// A borderless list below the insertion point. The text view keeps keyboard focus and
/// forwards navigation; the panel never becomes key. Without a visible parent window the
/// state is kept but nothing is ordered on screen.
@MainActor
final class CompletionList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private(set) var choices: [LaTeXCompletion] = []
    private(set) var selectedIndex = 0
    var onAccept: ((LaTeXCompletion) -> Void)?
    var strings = LaTeXStrings.english {
        didSet {
            table.setAccessibilityLabel(strings.completionListLabel)
            table.reloadData()
        }
    }

    private var panel: NSPanel?
    private let table = NSTableView()
    private let rowHeight: CGFloat = 22
    private let maximumRows = 8

    var isVisible: Bool { !choices.isEmpty }
    var selected: LaTeXCompletion? { choices.indices.contains(selectedIndex) ? choices[selectedIndex] : nil }

    func show(_ choices: [LaTeXCompletion], below caret: NSRect, in parent: NSWindow?) {
        let keepsSelection = selected.flatMap { current in choices.firstIndex { $0.label == current.label } }
        self.choices = choices
        selectedIndex = keepsSelection ?? 0
        table.reloadData()
        table.selectRowIndexes([selectedIndex], byExtendingSelection: false)
        table.scrollRowToVisible(selectedIndex)
        guard let parent, parent.isVisible else { return }
        let panel = self.panel ?? makePanel()
        let height = rowHeight * CGFloat(min(choices.count, maximumRows)) + 8
        let width = max(240, min(520, widestLabel() + 120))
        var frame = NSRect(x: caret.minX, y: caret.minY - height - 2, width: width, height: height)
        if let screen = parent.screen?.visibleFrame {
            if frame.minY < screen.minY { frame.origin.y = caret.maxY + 2 }
            frame.origin.x = min(max(frame.minX, screen.minX), screen.maxX - width)
        }
        panel.setFrame(frame, display: true)
        if panel.parent !== parent {
            panel.parent?.removeChildWindow(panel)
            parent.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
        announceSelection()
    }

    func hide() {
        choices = []
        selectedIndex = 0
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    func move(by delta: Int) {
        guard isVisible else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), choices.count - 1)
        table.selectRowIndexes([selectedIndex], byExtendingSelection: false)
        table.scrollRowToVisible(selectedIndex)
        announceSelection()
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { choices.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let choice = choices[row]
        let text = NSMutableAttributedString(string: choice.label, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
            .foregroundColor: NSColor.labelColor,
        ])
        text.append(NSAttributedString(string: "  " + (choice.detail ?? strings.completionKind(choice.kind)), attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        let field = NSTextField(labelWithAttributedString: text)
        field.lineBreakMode = .byTruncatingTail
        field.setAccessibilityLabel([choice.label, choice.detail, strings.completionKind(choice.kind)]
            .compactMap { $0 }.joined(separator: ", "))
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if table.selectedRow >= 0 { selectedIndex = table.selectedRow }
    }

    @objc private func clicked() {
        guard choices.indices.contains(table.clickedRow) else { return }
        selectedIndex = table.clickedRow
        if let selected { onAccept?(selected) }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.becomesKeyOnlyIfNeeded = true

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("completion"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = rowHeight
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.style = .plain
        table.backgroundColor = .clear
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel(strings.completionListLabel)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let background = NSVisualEffectView()
        background.material = .menu
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 6
        background.layer?.masksToBounds = true
        scroll.frame = background.bounds
        scroll.autoresizingMask = [.width, .height]
        background.addSubview(scroll)
        panel.contentView = background
        table.reloadData()
        self.panel = panel
        return panel
    }

    private func widestLabel() -> CGFloat {
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let detailFont = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        return choices.prefix(50).map { choice in
            (choice.label as NSString).size(withAttributes: [.font: font]).width
                + ((choice.detail ?? "") as NSString).size(withAttributes: [.font: detailFont]).width
        }.max() ?? 0
    }

    private func announceSelection() {
        guard let selected, let panel, panel.isVisible else { return }
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: strings.completionAnnouncement(selected.label, selectedIndex + 1, choices.count),
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}

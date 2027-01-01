import AppKit

/// ⇧⌘P 命令面板：输入关键词直达菜单功能
final class CommandPaletteWindowController: NSWindowController,
                                            NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    struct Command {
        let title: String
        let category: String
        let shortcut: String
        let action: () -> Void
    }

    private var allCommands: [Command] = []
    private var filtered: [Command] = []
    private let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let statusLabel = NSTextField(labelWithString: "")

    private init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 390),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "命令面板".localized
        win.minSize = NSSize(width: 440, height: 280)
        super.init(window: win)
        win.contentView = buildContent()
        NotificationCenter.default.addObserver(
            self, selector: #selector(syncAppearance),
            name: .zhigeThemeDidChange, object: nil
        )
        DistributedNotificationCenter.default.addObserver(
            self, selector: #selector(syncAppearance),
            name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil
        )
    }

    static let shared = CommandPaletteWindowController()

    required init?(coder: NSCoder) { fatalError() }

    @objc private func syncAppearance() { ZhigeThemeSync.apply(to: window) }

    func show(commands: [Command], anchor: NSWindow?) {
        syncAppearance()
        allCommands = commands
        searchField.stringValue = ""
        reload()
        if let anchor = anchor {
            let a = anchor.frame
            let w = window!.frame.width
            let h = window!.frame.height
            window?.setFrame(NSRect(x: a.midX - w / 2,
                                    y: a.midY - h / 2 + 60,
                                    width: w, height: h), display: true)
        } else {
            window?.center()
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        searchField.becomeFirstResponder()
    }

    private func buildContent() -> NSView {
        let root = ThemeWindowBackgroundView()

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.placeholderString = "搜索命令…（↑↓ 选择，回车执行，Esc 关闭）".localized
        searchField.font = AppFonts.font(13)
        searchField.delegate = self
        root.addSubview(searchField)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        root.addSubview(scroll)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 30
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.selectionHighlightStyle = .regular
        tableView.doubleAction = #selector(runSelected)
        tableView.target = self
        tableView.font = AppFonts.font(12)
        scroll.documentView = tableView

        let titles = ["命令".localized, "分类".localized, "快捷键".localized]
        let widths: [CGFloat] = [300, 110, 90]
        for (i, title) in titles.enumerated() {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col\(i)"))
            col.title = title
            col.width = widths[i]
            col.resizingMask = i == 0 ? .autoresizingMask : []
            let cell = NSTextFieldCell()
            cell.font = AppFonts.font(i == 0 ? 12 : 11)
            cell.isEditable = false
            cell.drawsBackground = false
            cell.lineBreakMode = .byTruncatingTail
            col.dataCell = cell
            tableView.addTableColumn(col)
        }

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = AppFonts.font(10.5)
        statusLabel.textColor = .secondaryLabelColor
        root.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            searchField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            scroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            scroll.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -8),

            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            statusLabel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -8)
        ])
        return root
    }

    private func reload() {
        let tokens = searchField.stringValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(separator: " ")
            .map(String.init)
        if tokens.isEmpty {
            filtered = allCommands
        } else {
            let scored: [(Int, Command)] = allCommands.compactMap { cmd in
                let hay = "\(cmd.title) \(cmd.category) \(cmd.shortcut)".lowercased()
                guard tokens.allSatisfy({ hay.contains($0) }) else { return nil }
                let title = cmd.title.lowercased()
                var score = 0
                if title.hasPrefix(tokens[0]) { score += 100 }
                if let r = title.range(of: tokens[0]) { score += 40 - r.lowerBound.utf16Offset(in: title) }
                return (score, cmd)
            }
            filtered = scored.sorted { $0.0 > $1.0 }.map { $0.1 }
        }
        tableView.reloadData()
        if !filtered.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            tableView.scrollRowToVisible(0)
        }
        statusLabel.stringValue = L10n.fmt("共 %@ 条命令（共 %@ 条）", String(filtered.count), String(allCommands.count))
    }

    func numberOfRows(in tableView: NSTableView) -> Int { filtered.count }

    func tableView(_ tableView: NSTableView, objectValueFor column: NSTableColumn?, row: Int) -> Any? {
        guard row < filtered.count else { return nil }
        let cmd = filtered[row]
        switch column?.identifier.rawValue {
        case "col0": return cmd.title
        case "col1": return cmd.category
        case "col2": return cmd.shortcut
        default: return nil
        }
    }

    @objc private func runSelected() {
        let row = tableView.selectedRow
        guard row >= 0 && row < filtered.count else { return }
        let cmd = filtered[row]
        window?.close()
        cmd.action()
    }

    func controlTextDidChange(_ obj: Notification) {
        reload()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)):
            let next = min(filtered.count - 1, tableView.selectedRow + 1)
            if next >= 0 {
                tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
                tableView.scrollRowToVisible(next)
            }
            return true
        case #selector(NSResponder.moveUp(_:)):
            let prev = max(0, tableView.selectedRow - 1)
            tableView.selectRowIndexes(IndexSet(integer: prev), byExtendingSelection: false)
            tableView.scrollRowToVisible(prev)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            runSelected()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            window?.close()
            return true
        default:
            return false
        }
    }
}

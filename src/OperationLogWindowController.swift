import AppKit

/// 「文件操作记录」窗口：查询经枝格执行的文件操作（时间、类型、内容、结果）
final class OperationLogWindowController: NSWindowController,
                                          NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate,
                                          NSSearchFieldDelegate {
    static let shared = OperationLogWindowController()

    var onToggleEnabled: ((Bool) -> Void)?
    private var filtered: [OperationRecord] = []

    private let enableBox = NSButton(checkboxWithTitle: "记录文件操作".localized, target: nil, action: nil)
    private let kindPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let countLabel = NSTextField(labelWithString: "")

    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 560),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "文件操作记录".localized
        win.minSize = NSSize(width: 760, height: 380)
        super.init(window: win)
        win.delegate = self
        win.contentView = buildContent()
        win.center()

        NotificationCenter.default.addObserver(
            self, selector: #selector(reloadFromNotification),
            name: OperationLog.didChangeNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(syncAppearance),
            name: .zhigeThemeDidChange, object: nil
        )
        DistributedNotificationCenter.default.addObserver(
            self, selector: #selector(syncAppearance),
            name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil
        )
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func syncAppearance() { ZhigeThemeSync.apply(to: window) }

    func show(enabled: Bool) {
        syncAppearance()
        enableBox.state = enabled ? .on : .off
        reload()
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func syncEnabled(_ enabled: Bool) {
        enableBox.state = enabled ? .on : .off
    }

    private func buildContent() -> NSView {
        let root = ThemeWindowBackgroundView()

        // 顶部控制条
        let bar = NSView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(bar)

        enableBox.translatesAutoresizingMaskIntoConstraints = false
        enableBox.target = self
        enableBox.action = #selector(toggleEnabled(_:))
        enableBox.font = AppFonts.font(11.5, weight: .medium)
        bar.addSubview(enableBox)

        kindPopup.translatesAutoresizingMaskIntoConstraints = false
        kindPopup.addItems(withTitles: ["全部操作".localized] + OperationKind.allCases.map { $0.rawValue.localized })
        kindPopup.target = self
        kindPopup.action = #selector(reload)
        bar.addSubview(kindPopup)

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.placeholderString = "筛选操作内容或路径".localized
        searchField.font = AppFonts.font(11.5)
        searchField.delegate = self
        bar.addSubview(searchField)

        let clearBtn = NSButton(title: "清空记录".localized, target: self, action: #selector(clearRecords))
        clearBtn.translatesAutoresizingMaskIntoConstraints = false
        clearBtn.bezelStyle = .rounded
        clearBtn.font = AppFonts.font(11.5)
        bar.addSubview(clearBtn)

        let closeBtn = NSButton(title: "关闭".localized, target: self, action: #selector(closeWindow))
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        closeBtn.bezelStyle = .rounded
        closeBtn.font = AppFonts.font(11.5)
        bar.addSubview(closeBtn)

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            bar.heightAnchor.constraint(equalToConstant: 30),

            enableBox.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            enableBox.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            kindPopup.leadingAnchor.constraint(equalTo: enableBox.trailingAnchor, constant: 16),
            kindPopup.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            kindPopup.widthAnchor.constraint(equalToConstant: 116),
            searchField.leadingAnchor.constraint(equalTo: kindPopup.trailingAnchor, constant: 10),
            searchField.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            clearBtn.leadingAnchor.constraint(equalTo: searchField.trailingAnchor, constant: 10),
            clearBtn.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            closeBtn.leadingAnchor.constraint(equalTo: clearBtn.trailingAnchor, constant: 8),
            closeBtn.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            closeBtn.centerYAnchor.constraint(equalTo: bar.centerYAnchor)
        ])

        // 表格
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
        tableView.rowHeight = 26
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = false
        tableView.font = AppFonts.font(11.5)
        scroll.documentView = tableView

        let identifiers = ["time", "kind", "summary", "result"]
        let titles = ["时间".localized, "操作".localized, "内容".localized, "结果".localized]
        let widths: [CGFloat] = [150, 90, 720, 64]
        for (i, id) in identifiers.enumerated() {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = titles[i]
            col.width = widths[i]
            col.resizingMask = id == "summary" ? .autoresizingMask : []
            let cell = NSTextFieldCell()
            cell.font = AppFonts.font(id == "summary" ? 11.5 : 11)
            cell.isEditable = false
            cell.drawsBackground = false
            cell.lineBreakMode = .byTruncatingTail
            col.dataCell = cell
            tableView.addTableColumn(col)
        }

        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.font = AppFonts.font(10.5)
        countLabel.textColor = .secondaryLabelColor
        root.addSubview(countLabel)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: countLabel.topAnchor, constant: -8),

            countLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            countLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            countLabel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10)
        ])
        return root
    }

    // MARK: - 数据

    @objc private func reloadFromNotification() {
        DispatchQueue.main.async { [weak self] in self?.reload() }
    }

    @objc private func reload() {
        let kind = kindPopup.titleOfSelectedItem ?? "全部操作".localized
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        filtered = OperationLog.shared.records.filter { rec in
            if kind != "全部操作".localized && rec.kind != kind { return false }
            guard !query.isEmpty else { return true }
            let hay = ([rec.summary, rec.kind, rec.destination ?? ""] + rec.sources).joined(separator: " ").lowercased()
            return hay.contains(query)
        }
        tableView.reloadData()
        countLabel.stringValue = enableBox.state == .on
            ? L10n.fmt("共 %@ 条记录（记录已开启，最多保留 3000 条）", String(filtered.count))
            : L10n.fmt("共 %@ 条历史记录（记录未开启，当前操作不会写入）", String(filtered.count))
    }

    func numberOfRows(in tableView: NSTableView) -> Int { filtered.count }

    func tableView(_ tableView: NSTableView, objectValueFor column: NSTableColumn?, row: Int) -> Any? {
        guard row < filtered.count else { return nil }
        let rec = filtered[row]
        switch column?.identifier.rawValue {
        case "time": return dateFormatter.string(from: rec.timestamp)
        case "kind": return rec.kind
        case "summary": return rec.summary
        case "result": return rec.succeeded ? "成功".localized : "失败".localized
        default: return nil
        }
    }

    func tableView(_ tableView: NSTableView, toolTipFor cell: NSCell,
                   rect: NSRectPointer, tableColumn: NSTableColumn?,
                   row: Int, mouseLocation: NSPoint) -> String {
        guard row < filtered.count else { return "" }
        let rec = filtered[row]
        let lines = [
            L10n.fmt("时间：%@", String(dateFormatter.string(from: rec.timestamp))),
            L10n.fmt("操作：%@（%@）", String(rec.kind.localized), String(rec.succeeded ? "成功".localized : "失败".localized)),
            L10n.fmt("内容：%@", String(rec.summary)),
            L10n.fmt("源路径：%@", String(rec.sources.joined(separator: "\n"))),
            rec.destination != nil ? L10n.fmt("目标路径：%@", String(rec.destination!)) : nil
        ].compactMap { $0 }
        return lines.joined(separator: "\n")
    }

    // MARK: - 动作

    @objc private func toggleEnabled(_ sender: NSButton) {
        let on = sender.state == .on
        onToggleEnabled?(on)
        reload()
    }

    @objc private func clearRecords() {
        guard !OperationLog.shared.records.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "清空操作记录".localized
        alert.informativeText = L10n.fmt("确定删除全部 %@ 条文件操作记录吗？不会改动任何实际文件。", String(OperationLog.shared.records.count))
        alert.addButton(withTitle: "取消".localized)
        alert.addButton(withTitle: "清空".localized)
        if alert.runModal() == .alertSecondButtonReturn {
            OperationLog.shared.clear()
        }
    }

    @objc private func closeWindow() {
        window?.close()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        reload()
    }
}

extension OperationLogWindowController: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        reload()
    }
}

import AppKit

/// 按路径直接打开卡片：支持 ~ 展开、目录补全与最近使用路径
final class OpenPathWindowController: NSWindowController,
                                     NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onOpen: ((String) -> Void)?

    private let pathField = NSTextField()
    private let tableView = NSTableView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let openButton = NSButton(title: "打开".localized, target: nil, action: nil)
    private let cancelButton = NSButton(title: "取消".localized, target: nil, action: nil)

    private var suggestions: [String] = []
    private var recents: [String] = []
    private var selectedRow = -1

    private init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "打开指定路径".localized
        win.minSize = NSSize(width: 460, height: 280)
        win.isReleasedWhenClosed = false
        super.init(window: win)
        buildUI()
    }

    static let shared = OpenPathWindowController()

    required init?(coder: NSCoder) { fatalError() }

    func show(anchor: NSWindow?, recents: [String], onOpen: @escaping (String) -> Void) {
        self.recents = recents.filter { FileManager.default.fileExists(atPath: $0) }
        self.onOpen = onOpen
        pathField.stringValue = ""
        statusLabel.stringValue = ""
        statusLabel.textColor = .secondaryLabelColor
        selectedRow = -1
        reloadSuggestions()
        if let anchor = anchor {
            let a = anchor.frame
            let w = window!.frame.width
            let h = window!.frame.height
            window?.setFrame(NSRect(x: a.midX - w / 2, y: a.midY - h / 2 + 40,
                                    width: w, height: h), display: true)
        } else {
            window?.center()
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        pathField.becomeFirstResponder()
    }

    private func buildUI() {
        guard let window = window else { return }
        let root = FlippedContainerView()
        root.frame = window.contentView!.bounds
        root.autoresizingMask = [.width, .height]
        window.contentView = root

        let intro = NSTextField(labelWithString: "输入文件夹路径，回车直接打开为卡片；支持 ~ 与 Tab 补全。".localized)
        intro.font = AppFonts.font(11.5)
        intro.textColor = .secondaryLabelColor
        intro.lineBreakMode = .byWordWrapping
        intro.maximumNumberOfLines = 2

        let pathLabel = NSTextField(labelWithString: "路径".localized)
        pathLabel.font = AppFonts.font(12)
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.translatesAutoresizingMaskIntoConstraints = false
        pathLabel.widthAnchor.constraint(equalToConstant: 42).isActive = true

        pathField.font = AppFonts.font(13)
        pathField.placeholderString = "/Users/zz/Documents 或 ~/Documents".localized
        pathField.translatesAutoresizingMaskIntoConstraints = false
        pathField.delegate = self
        pathField.target = self
        pathField.action = #selector(confirm)
        pathField.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let pathRow = NSStackView(views: [pathLabel, pathField])
        pathRow.orientation = .horizontal
        pathRow.alignment = .centerY
        pathRow.spacing = 8
        pathRow.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder

        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 26
        tableView.selectionHighlightStyle = .regular
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.font = AppFonts.font(12)
        tableView.target = self
        tableView.doubleAction = #selector(acceptSelectedSuggestion)
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("path"))
        col.width = 500
        col.resizingMask = .autoresizingMask
        tableView.addTableColumn(col)
        scroll.documentView = tableView

        statusLabel.font = AppFonts.font(11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        openButton.bezelStyle = .rounded
        openButton.keyEquivalent = "\r"
        openButton.target = self
        openButton.action = #selector(confirm)
        openButton.translatesAutoresizingMaskIntoConstraints = false

        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self
        cancelButton.action = #selector(cancel)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        let buttonRow = NSStackView(views: [cancelButton, openButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8
        buttonRow.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(intro)
        root.addSubview(pathRow)
        root.addSubview(scroll)
        root.addSubview(statusLabel)
        root.addSubview(buttonRow)

        intro.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            intro.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            intro.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            intro.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            pathRow.topAnchor.constraint(equalTo: intro.bottomAnchor, constant: 12),
            pathRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            pathRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            scroll.topAnchor.constraint(equalTo: pathRow.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scroll.heightAnchor.constraint(equalToConstant: 150),

            statusLabel.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            buttonRow.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
            buttonRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            buttonRow.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])
    }

    // MARK: - 路径补全

    private func expandPath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if trimmed.isEmpty { return NSHomeDirectory() }
        let expanded = (trimmed as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return (expanded as NSString).standardizingPath }
        return (((NSHomeDirectory() as NSString).appendingPathComponent(expanded)) as NSString).standardizingPath
    }

    private func reloadSuggestions() {
        let raw = pathField.stringValue
        selectedRow = -1
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            suggestions = recents
            statusLabel.stringValue = recents.isEmpty ? "输入路径后自动补全目录。".localized : "最近使用（直接回车打开）".localized
            statusLabel.textColor = .secondaryLabelColor
            tableView.reloadData()
            return
        }
        let expanded = expandPath(raw)
        let isDir = raw.hasSuffix("/")
        let parent = isDir ? expanded : (expanded as NSString).deletingLastPathComponent
        let prefix = isDir ? "" : (expanded as NSString).lastPathComponent.lowercased()

        var matches: [(String, Bool)] = []
        let keys: [URLResourceKey] = [.localizedNameKey]
        let showHidden = Store.shared.showsHiddenFiles
        if let urls = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: parent),
                                                                    includingPropertiesForKeys: keys,
                                                                    options: showHidden ? [] : [.skipsHiddenFiles]) {
            for url in urls {
                var obj: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &obj), obj.boolValue else { continue }
                let name = url.lastPathComponent
                let low = name.lowercased()
                if prefix.isEmpty || low.contains(prefix) {
                    matches.append((url.path, low.hasPrefix(prefix)))
                }
            }
        }
        matches.sort { a, b in
            if a.1 != b.1 { return a.1 }
            return a.0.localizedCaseInsensitiveCompare(b.0) == .orderedAscending
        }
        suggestions = Array(matches.prefix(60).map(\.0))
        statusLabel.stringValue = suggestions.isEmpty ? "未找到匹配目录，可继续输入完整路径。".localized : "↑↓ 选择，Tab 补全，回车打开".localized
        statusLabel.textColor = .secondaryLabelColor
        tableView.reloadData()
    }

    private func highlightRow(_ row: Int) {
        guard !suggestions.isEmpty else { return }
        let clamped = max(0, min(row, suggestions.count - 1))
        selectedRow = clamped
        tableView.selectRowIndexes(IndexSet(integer: clamped), byExtendingSelection: false)
        tableView.scrollRowToVisible(clamped)
    }

    private func fillWithSuggestion(_ path: String) {
        pathField.stringValue = path + "/"
        reloadSuggestions()
        pathField.currentEditor()?.selectedRange = NSRange(location: pathField.stringValue.count, length: 0)
    }

    @objc private func acceptSelectedSuggestion() {
        guard selectedRow >= 0 && selectedRow < suggestions.count else { return }
        fillWithSuggestion(suggestions[selectedRow])
    }

    @objc private func confirm() {
        let raw = pathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            statusLabel.stringValue = "请输入文件夹路径。".localized
            statusLabel.textColor = .systemRed
            return
        }
        let expanded = expandPath(raw)
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir)

        // 有高亮补全项且尚未与输入路径一致时，先补全目录；再次回车才打开
        if !exists, selectedRow >= 0 && selectedRow < suggestions.count,
           suggestions[selectedRow] != expanded {
            fillWithSuggestion(suggestions[selectedRow])
            return
        }
        guard exists else {
            statusLabel.stringValue = L10n.fmt("路径不存在：%@", expanded)
            statusLabel.textColor = .systemRed
            return
        }
        guard isDir.boolValue else {
            statusLabel.stringValue = L10n.fmt("该路径不是文件夹：%@", expanded)
            statusLabel.textColor = .systemRed
            return
        }
        window?.orderOut(nil)
        pathField.stringValue = ""
        onOpen?(expanded)
    }

    @objc private func cancel() {
        window?.orderOut(nil)
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        reloadSuggestions()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)):
            highlightRow(selectedRow + 1)
            return true
        case #selector(NSResponder.moveUp(_:)):
            highlightRow(selectedRow - 1)
            return true
        case #selector(NSResponder.insertTab(_:)):
            acceptSelectedSuggestion()
            return true
        default:
            return false
        }
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int { suggestions.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("PathCell")
        let cell = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView
            ?? {
                let v = NSTableCellView()
                v.identifier = id
                let img = NSImageView()
                img.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)?
                    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
                img.contentTintColor = .systemBlue
                img.translatesAutoresizingMaskIntoConstraints = false
                img.widthAnchor.constraint(equalToConstant: 18).isActive = true
                let label = NSTextField(labelWithString: "")
                label.font = AppFonts.font(12)
                label.lineBreakMode = .byTruncatingMiddle
                label.translatesAutoresizingMaskIntoConstraints = false
                v.addSubview(img)
                v.addSubview(label)
                v.textField = label
                v.imageView = img
                NSLayoutConstraint.activate([
                    img.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 6),
                    img.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                    label.leadingAnchor.constraint(equalTo: img.trailingAnchor, constant: 6),
                    label.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -6),
                    label.centerYAnchor.constraint(equalTo: v.centerYAnchor)
                ])
                return v
            }()
        cell.textField?.stringValue = suggestions[row]
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        selectedRow = tableView.selectedRow
    }
}

import AppKit

/// 批量重命名面板：多种规则实时逐行预览「原名称 → 新名称」，冲突标红，整批可撤销
final class BatchRenameWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSWindowDelegate {
    static let shared = BatchRenameWindowController()

    private enum Mode: Int {
        case replace = 0, sequence, date, caseChange, regex
    }

    private struct RenameRow {
        let url: URL
        let oldName: String
        var newName: String
        var conflict: Bool
        var unchanged: Bool
    }

    private let modeControl = NSSegmentedControl(
        labels: ["替换文本".localized, "序号".localized, "日期".localized, "大小写".localized, "正则".localized],
        trackingMode: .selectOne, target: nil, action: nil
    )
    private let replaceBox = NSView()
    private let sequenceBox = NSView()
    private let dateBox = NSView()
    private let caseBox = NSView()
    private let regexBox = NSView()

    private var findField = NSTextField()
    private var replacementField = NSTextField()
    private let caseSensitiveBtn = NSButton(checkboxWithTitle: "区分大小写".localized, target: nil, action: nil)
    private var prefixField = NSTextField()
    private var startField = NSTextField()
    private let digitsControl = NSSegmentedControl(labels: ["1", "2", "3", "4"], trackingMode: .selectOne, target: nil, action: nil)
    private var suffixField = NSTextField()
    private var datePrefixField = NSTextField()
    private var dateFormatPopup = NSPopUpButton()
    private var dateSuffixField = NSTextField()
    private var casePopup = NSPopUpButton()
    private var regexFindField = NSTextField()
    private var regexReplaceField = NSTextField()
    private let keepExtensionBtn = NSButton(checkboxWithTitle: "保留扩展名".localized, target: nil, action: nil)

    private let tableView = NSTableView()
    private let countLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let cancelButton = NSButton(title: "取消".localized, target: nil, action: nil)
    private let applyButton = NSButton(title: "重命名".localized, target: nil, action: nil)

    private var items: [URL] = []
    private var rows: [RenameRow] = []
    private var onComplete: (([Store.RenameChange]) -> Void)?

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 560),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "批量重命名".localized
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildUI() {
        guard let window = window else { return }
        let root = NSView(frame: window.contentView!.bounds)
        root.autoresizingMask = [.width, .height]
        window.contentView = root

        let heading = NSTextField(labelWithString: "批量重命名".localized)
        heading.font = AppFonts.font(14, weight: .semibold)
        heading.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(heading)

        countLabel.font = AppFonts.font(11)
        countLabel.textColor = .secondaryLabelColor
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(countLabel)
        self.statusLabel.textColor = .secondaryLabelColor
        self.statusLabel.font = AppFonts.font(11)
        self.statusLabel.translatesAutoresizingMaskIntoConstraints = false

        modeControl.selectedSegment = Mode.replace.rawValue
        modeControl.target = self
        modeControl.action = #selector(modeChanged)
        modeControl.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(modeControl)

        let optionsBox = NSView()
        optionsBox.wantsLayer = true
        optionsBox.layer?.cornerRadius = 6
        optionsBox.layer?.borderWidth = 1
        optionsBox.layer?.borderColor = NSColor.separatorColor.cgColor
        optionsBox.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(optionsBox)

        for box in [replaceBox, sequenceBox, dateBox, caseBox, regexBox] {
            box.translatesAutoresizingMaskIntoConstraints = false
            optionsBox.addSubview(box)
            NSLayoutConstraint.activate([
                box.leadingAnchor.constraint(equalTo: optionsBox.leadingAnchor, constant: 10),
                box.trailingAnchor.constraint(equalTo: optionsBox.trailingAnchor, constant: -10),
                box.topAnchor.constraint(equalTo: optionsBox.topAnchor, constant: 8),
                box.bottomAnchor.constraint(equalTo: optionsBox.bottomAnchor, constant: -8)
            ])
        }

        func makeField(_ placeholder: String, width: CGFloat = 150) -> NSTextField {
            let f = NSTextField()
            f.placeholderString = placeholder
            f.font = AppFonts.font(12)
            f.bezelStyle = .roundedBezel
            f.delegate = self
            f.translatesAutoresizingMaskIntoConstraints = false
            f.widthAnchor.constraint(equalToConstant: width).isActive = true
            return f
        }
        func addLabel(_ text: String, to box: NSView) -> NSTextField {
            let l = NSTextField(labelWithString: text)
            l.font = AppFonts.font(11.5)
            l.textColor = .secondaryLabelColor
            l.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(l)
            return l
        }

        // 替换文本
        let rl1 = addLabel("查找".localized, to: replaceBox)
        findField = makeField("要替换的文字".localized)
        replaceBox.addSubview(findField)
        let rl2 = addLabel("替换为".localized, to: replaceBox)
        replacementField = makeField("新文字（可留空）".localized)
        replaceBox.addSubview(replacementField)
        caseSensitiveBtn.target = self
        caseSensitiveBtn.action = #selector(recompute)
        replaceBox.addSubview(caseSensitiveBtn)
        NSLayoutConstraint.activate([
            rl1.leadingAnchor.constraint(equalTo: replaceBox.leadingAnchor),
            rl1.centerYAnchor.constraint(equalTo: findField.centerYAnchor),
            findField.leadingAnchor.constraint(equalTo: rl1.trailingAnchor, constant: 8),
            findField.topAnchor.constraint(equalTo: replaceBox.topAnchor, constant: 4),
            rl2.leadingAnchor.constraint(equalTo: replaceBox.leadingAnchor),
            rl2.centerYAnchor.constraint(equalTo: replacementField.centerYAnchor),
            replacementField.leadingAnchor.constraint(equalTo: rl2.trailingAnchor, constant: 8),
            replacementField.topAnchor.constraint(equalTo: findField.bottomAnchor, constant: 8),
            caseSensitiveBtn.leadingAnchor.constraint(equalTo: replacementField.leadingAnchor),
            caseSensitiveBtn.topAnchor.constraint(equalTo: replacementField.bottomAnchor, constant: 8)
        ])

        // 序号
        let sl1 = addLabel("前缀".localized, to: sequenceBox)
        prefixField = makeField("如 IMG_", width: 110)
        sequenceBox.addSubview(prefixField)
        let sl2 = addLabel("起始".localized, to: sequenceBox)
        startField = makeField("1", width: 56)
        startField.stringValue = "1"
        sequenceBox.addSubview(startField)
        let sl3 = addLabel("位数".localized, to: sequenceBox)
        digitsControl.selectedSegment = 2
        digitsControl.target = self
        digitsControl.action = #selector(recompute)
        digitsControl.translatesAutoresizingMaskIntoConstraints = false
        sequenceBox.addSubview(digitsControl)
        let sl4 = addLabel("后缀".localized, to: sequenceBox)
        suffixField = makeField("可留空", width: 90)
        sequenceBox.addSubview(suffixField)
        NSLayoutConstraint.activate([
            sl1.leadingAnchor.constraint(equalTo: sequenceBox.leadingAnchor),
            sl1.centerYAnchor.constraint(equalTo: prefixField.centerYAnchor),
            prefixField.leadingAnchor.constraint(equalTo: sl1.trailingAnchor, constant: 8),
            prefixField.topAnchor.constraint(equalTo: sequenceBox.topAnchor, constant: 4),
            sl2.leadingAnchor.constraint(equalTo: prefixField.trailingAnchor, constant: 16),
            sl2.centerYAnchor.constraint(equalTo: startField.centerYAnchor),
            startField.leadingAnchor.constraint(equalTo: sl2.trailingAnchor, constant: 8),
            sl2.topAnchor.constraint(equalTo: sequenceBox.topAnchor, constant: 4),
            sl3.leadingAnchor.constraint(equalTo: sequenceBox.leadingAnchor),
            sl3.centerYAnchor.constraint(equalTo: digitsControl.centerYAnchor),
            digitsControl.leadingAnchor.constraint(equalTo: sl3.trailingAnchor, constant: 8),
            digitsControl.topAnchor.constraint(equalTo: prefixField.bottomAnchor, constant: 8),
            sl4.leadingAnchor.constraint(equalTo: digitsControl.trailingAnchor, constant: 16),
            sl4.centerYAnchor.constraint(equalTo: suffixField.centerYAnchor),
            suffixField.leadingAnchor.constraint(equalTo: sl4.trailingAnchor, constant: 8),
            suffixField.topAnchor.constraint(equalTo: digitsControl.topAnchor)
        ])

        // 日期
        let dl1 = addLabel("前缀".localized, to: dateBox)
        datePrefixField = makeField("可留空", width: 100)
        dateBox.addSubview(datePrefixField)
        let dl2 = addLabel("格式".localized, to: dateBox)
        dateFormatPopup.addItems(withTitles: ["yyyyMMdd", "yyyy-MM-dd", "yyyyMMdd-HHmm", "yyyy-MM-dd HHmm"])
        dateFormatPopup.font = AppFonts.font(11.5)
        dateFormatPopup.target = self
        dateFormatPopup.action = #selector(recompute)
        dateFormatPopup.translatesAutoresizingMaskIntoConstraints = false
        dateBox.addSubview(dateFormatPopup)
        let dl3 = addLabel("后缀".localized, to: dateBox)
        dateSuffixField = makeField("可留空", width: 90)
        dateBox.addSubview(dateSuffixField)
        NSLayoutConstraint.activate([
            dl1.leadingAnchor.constraint(equalTo: dateBox.leadingAnchor),
            dl1.centerYAnchor.constraint(equalTo: datePrefixField.centerYAnchor),
            datePrefixField.leadingAnchor.constraint(equalTo: dl1.trailingAnchor, constant: 8),
            datePrefixField.topAnchor.constraint(equalTo: dateBox.topAnchor, constant: 4),
            dl2.leadingAnchor.constraint(equalTo: datePrefixField.trailingAnchor, constant: 16),
            dl2.centerYAnchor.constraint(equalTo: dateFormatPopup.centerYAnchor),
            dateFormatPopup.leadingAnchor.constraint(equalTo: dl2.trailingAnchor, constant: 8),
            dateFormatPopup.topAnchor.constraint(equalTo: dateBox.topAnchor, constant: 4),
            dl3.leadingAnchor.constraint(equalTo: dateFormatPopup.trailingAnchor, constant: 16),
            dl3.centerYAnchor.constraint(equalTo: dateSuffixField.centerYAnchor),
            dateSuffixField.leadingAnchor.constraint(equalTo: dl3.trailingAnchor, constant: 8),
            dateSuffixField.topAnchor.constraint(equalTo: dateBox.topAnchor, constant: 4)
        ])

        // 大小写
        let cl1 = addLabel("转换方式".localized, to: caseBox)
        casePopup.addItems(withTitles: ["小写".localized, "大写".localized, "首字母大写".localized, "标题式".localized])
        casePopup.font = AppFonts.font(11.5)
        casePopup.target = self
        casePopup.action = #selector(recompute)
        casePopup.translatesAutoresizingMaskIntoConstraints = false
        caseBox.addSubview(casePopup)
        NSLayoutConstraint.activate([
            cl1.leadingAnchor.constraint(equalTo: caseBox.leadingAnchor),
            cl1.centerYAnchor.constraint(equalTo: casePopup.centerYAnchor),
            casePopup.leadingAnchor.constraint(equalTo: cl1.trailingAnchor, constant: 8),
            casePopup.topAnchor.constraint(equalTo: caseBox.topAnchor, constant: 4)
        ])

        // 正则
        let gl1 = addLabel("正则".localized, to: regexBox)
        regexFindField = makeField("正则表达式".localized)
        regexBox.addSubview(regexFindField)
        let gl2 = addLabel("替换为".localized, to: regexBox)
        regexReplaceField = makeField("支持 $1 等捕获组".localized)
        regexBox.addSubview(regexReplaceField)
        NSLayoutConstraint.activate([
            gl1.leadingAnchor.constraint(equalTo: regexBox.leadingAnchor),
            gl1.centerYAnchor.constraint(equalTo: regexFindField.centerYAnchor),
            regexFindField.leadingAnchor.constraint(equalTo: gl1.trailingAnchor, constant: 8),
            regexFindField.topAnchor.constraint(equalTo: regexBox.topAnchor, constant: 4),
            gl2.leadingAnchor.constraint(equalTo: regexBox.leadingAnchor),
            gl2.centerYAnchor.constraint(equalTo: regexReplaceField.centerYAnchor),
            regexReplaceField.leadingAnchor.constraint(equalTo: gl2.trailingAnchor, constant: 8),
            regexReplaceField.topAnchor.constraint(equalTo: regexFindField.bottomAnchor, constant: 8)
        ])

        keepExtensionBtn.target = self
        keepExtensionBtn.action = #selector(recompute)
        keepExtensionBtn.state = .on
        keepExtensionBtn.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(keepExtensionBtn)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.documentView = tableView
        tableView.rowHeight = 26
        tableView.dataSource = self
        tableView.delegate = self
        let col1 = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(rawValue: "old"))
        col1.title = "原名称".localized
        let col2 = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(rawValue: "new"))
        col2.title = "新名称".localized
        tableView.addTableColumn(col1)
        tableView.addTableColumn(col2)
        root.addSubview(scroll)

        cancelButton.bezelStyle = .rounded
        cancelButton.target = self
        cancelButton.action = #selector(cancelTapped)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        applyButton.bezelStyle = .rounded
        applyButton.keyEquivalent = "\r"
        applyButton.target = self
        applyButton.action = #selector(applyTapped)
        applyButton.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(statusLabel)
        root.addSubview(cancelButton)
        root.addSubview(applyButton)

        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            heading.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            countLabel.centerYAnchor.constraint(equalTo: heading.centerYAnchor),
            countLabel.leadingAnchor.constraint(equalTo: heading.trailingAnchor, constant: 10),

            modeControl.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 12),
            modeControl.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            modeControl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            optionsBox.topAnchor.constraint(equalTo: modeControl.bottomAnchor, constant: 8),
            optionsBox.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            optionsBox.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            optionsBox.heightAnchor.constraint(equalToConstant: 100),

            keepExtensionBtn.topAnchor.constraint(equalTo: optionsBox.bottomAnchor, constant: 10),
            keepExtensionBtn.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),

            scroll.topAnchor.constraint(equalTo: keepExtensionBtn.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -10),

            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            statusLabel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            applyButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            applyButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            cancelButton.trailingAnchor.constraint(equalTo: applyButton.leadingAnchor, constant: -8),
            cancelButton.bottomAnchor.constraint(equalTo: applyButton.bottomAnchor)
        ])
        syncMode()
    }

    func run(with urls: [URL], completion: @escaping ([Store.RenameChange]) -> Void) {
        items = urls
        onComplete = completion
        countLabel.stringValue = L10n.fmt("共 %@ 项", String(urls.count))
        findField.stringValue = ""
        replacementField.stringValue = ""
        prefixField.stringValue = ""
        startField.stringValue = "1"
        suffixField.stringValue = ""
        datePrefixField.stringValue = ""
        dateSuffixField.stringValue = ""
        regexFindField.stringValue = ""
        regexReplaceField.stringValue = ""
        modeControl.selectedSegment = Mode.replace.rawValue
        syncMode()
        recompute()
        guard let window = window else { return }
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        window.setFrameOrigin(NSPoint(x: screen.midX - window.frame.width / 2,
                                      y: screen.midY - window.frame.height / 2))
        NSApp.runModal(for: window)
    }

    private func closePanel() {
        window?.orderOut(nil)
        NSApp.stopModal()
        onComplete = nil
    }

    func windowWillClose(_ notification: Notification) {
        if NSApp.modalWindow === window { NSApp.stopModal() }
    }

    @objc private func cancelTapped() { closePanel() }

    @objc private func modeChanged() { syncMode(); recompute() }

    private func syncMode() {
        guard let mode = Mode(rawValue: modeControl.selectedSegment) else { return }
        replaceBox.isHidden = mode != .replace
        sequenceBox.isHidden = mode != .sequence
        dateBox.isHidden = mode != .date
        caseBox.isHidden = mode != .caseChange
        regexBox.isHidden = mode != .regex
    }

    func controlTextDidChange(_ obj: Notification) { recompute() }

    @objc private func recompute() {
        let mode = Mode(rawValue: modeControl.selectedSegment) ?? .replace
        let keepExt = keepExtensionBtn.state == .on
        let existing = Set(items.map { $0.lastPathComponent })
        var computed: [RenameRow] = []
        var regexError: String?
        var regex: NSRegularExpression?
        if mode == .regex {
            do {
                regex = try NSRegularExpression(pattern: regexFindField.stringValue,
                                                options: caseSensitiveBtn.state == .on ? [] : [.caseInsensitive])
            } catch {
                regexError = error.localizedDescription
            }
        }

        for (idx, url) in items.enumerated() {
            let oldName = url.lastPathComponent
            let ext = keepExt ? url.pathExtension : ""
            let stem = keepExt
                ? url.deletingPathExtension().lastPathComponent
                : oldName
            var newStem = stem
            switch mode {
            case .replace:
                let find = findField.stringValue
                if !find.isEmpty {
                    let opts: NSString.CompareOptions = caseSensitiveBtn.state == .on ? [] : [.caseInsensitive]
                    newStem = stem.replacingOccurrences(of: find, with: replacementField.stringValue, options: opts)
                }
            case .sequence:
                let start = Int(startField.stringValue) ?? 1
                let digits = digitsControl.selectedSegment + 1
                newStem = prefixField.stringValue + String(format: "%0*d", digits, start + idx) + suffixField.stringValue
            case .date:
                let fmt = DateFormatter()
                fmt.locale = Locale(identifier: "en_US_POSIX")
                fmt.dateFormat = dateFormatPopup.titleOfSelectedItem ?? "yyyyMMdd"
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let date = (attrs?[.modificationDate] as? Date) ?? Date()
                newStem = datePrefixField.stringValue + fmt.string(from: date) + dateSuffixField.stringValue
            case .caseChange:
                switch casePopup.indexOfSelectedItem {
                case 0: newStem = stem.lowercased()
                case 1: newStem = stem.uppercased()
                case 2: newStem = stem.prefix(1).uppercased() + stem.dropFirst().lowercased()
                default: newStem = stem.capitalized
                }
            case .regex:
                if let regex = regex {
                    let range = NSRange(stem.startIndex..<stem.endIndex, in: stem)
                    newStem = regex.stringByReplacingMatches(in: stem, options: [], range: range,
                                                             withTemplate: regexReplaceField.stringValue)
                }
            }
            let newName = ext.isEmpty ? newStem : newStem + "." + ext
            let unchanged = newName == oldName
            let invalid = newName.isEmpty || newName == "." || newName == ".." || newName.contains("/")
            computed.append(RenameRow(url: url, oldName: oldName, newName: newName,
                                      conflict: invalid, unchanged: unchanged))
        }
        // 检查与磁盘现有文件及批内其他目标的冲突
        for i in computed.indices where !computed[i].conflict && !computed[i].unchanged {
            let target = computed[i].url.deletingLastPathComponent().appendingPathComponent(computed[i].newName)
            var isDir: ObjCBool = false
            let existsOnDisk = FileManager.default.fileExists(atPath: target.path, isDirectory: &isDir)
            let otherExists = existing.contains(computed[i].newName)
            let duplicateInBatch = computed.enumerated().contains { j, row in
                j != i && !row.unchanged && row.newName == computed[i].newName
            }
            if (existsOnDisk && target.path != computed[i].url.path) || otherExists || duplicateInBatch {
                computed[i].conflict = true
            }
        }
        rows = computed
        tableView.reloadData()
        let ready = rows.filter { !$0.conflict && !$0.unchanged }.count
        let conflicts = rows.filter { $0.conflict }.count
        if let err = regexError {
            statusLabel.stringValue = L10n.fmt("正则表达式无效：%@", String(err))
            statusLabel.textColor = .systemRed
        } else {
            let text = L10n.fmt("%@ 项将重命名 · %@ 项跳过", String(ready), String(conflicts))
            statusLabel.stringValue = text
            statusLabel.textColor = conflicts > 0 ? .systemOrange : .secondaryLabelColor
        }
        applyButton.title = ready > 0 ? L10n.fmt("重命名 %@ 项", String(ready)) : "重命名".localized
        applyButton.isEnabled = ready > 0
    }

    @objc private func applyTapped() {
        let pairs = rows.filter { !$0.conflict && !$0.unchanged }.map { ($0.url, $0.newName) }
        guard !pairs.isEmpty else { return }
        let (changes, failures) = Store.shared.batchRename(pairs)
        let completion = onComplete
        closePanel()
        completion?(changes)
        if !failures.isEmpty {
            let alert = NSAlert()
            alert.messageText = "部分项目未能重命名".localized
            alert.informativeText = failures.prefix(6).joined(separator: "\n")
            alert.addButton(withTitle: "确定".localized)
            alert.runModal()
        }
    }

    // MARK: - 表格

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < rows.count else { return nil }
        let id = NSUserInterfaceItemIdentifier(rawValue: tableColumn?.identifier.rawValue ?? "old")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView) ?? {
            let c = NSTableCellView()
            c.identifier = id
            let tf = NSTextField(labelWithString: "")
            tf.font = AppFonts.font(11.5)
            tf.lineBreakMode = .byTruncatingMiddle
            tf.translatesAutoresizingMaskIntoConstraints = false
            c.addSubview(tf)
            c.textField = tf
            NSLayoutConstraint.activate([
                tf.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 8),
                tf.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -8),
                tf.centerYAnchor.constraint(equalTo: c.centerYAnchor)
            ])
            return c
        }()
        let entry = rows[row]
        let isNew = tableColumn?.identifier.rawValue == "new"
        cell.textField?.stringValue = isNew ? entry.newName : entry.oldName
        cell.textField?.textColor = isNew
            ? (entry.conflict ? .systemRed : (entry.unchanged ? .tertiaryLabelColor : .labelColor))
            : .secondaryLabelColor
        return cell
    }
}

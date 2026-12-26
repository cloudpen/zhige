import AppKit

/// 新建文件类型模板的编辑窗口
final class NewFileTemplateEditorController: NSWindowController {
    var onSave: ((NewFileTemplate) -> Void)?

    private let nameField = NSTextField()
    private let extField = NSTextField()
    private let ruleField = NSTextField()
    private let kindControl = NSSegmentedControl(
        labels: ["空文件".localized, "文本内容".localized, "模板文件".localized],
        trackingMode: .selectOne, target: nil, action: nil
    )
    private let contentScroll = NSScrollView()
    private let contentText = NSTextView()
    private let fileRow = NSStackView()
    private let fileLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")

    private var editing: NewFileTemplate?
    private var templateFileURL: URL?
    private var isBuiltinTemplate = false
    private var saveButton = NSButton()

    init(editing template: NewFileTemplate? = nil) {
        self.editing = template
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 430),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false
        )
        win.title = template == nil ? "添加文件类型".localized : "编辑文件类型".localized
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 440, height: 400)
        super.init(window: win)
        buildUI()
        fill(template)
        win.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildUI() {
        guard let window = window else { return }
        let root = FlippedContainerView(frame: window.contentView!.bounds)
        root.autoresizingMask = [.width, .height]
        window.contentView = root

        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16)
        ])

        func fieldRow(_ title: String, _ field: NSTextField, placeholder: String = "", width: CGFloat = 420) -> NSView {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 10
            row.translatesAutoresizingMaskIntoConstraints = false
            let label = NSTextField(labelWithString: title)
            label.font = AppFonts.font(12.5)
            label.widthAnchor.constraint(equalToConstant: 76).isActive = true
            field.font = AppFonts.font(12.5)
            field.placeholderString = placeholder
            field.translatesAutoresizingMaskIntoConstraints = false
            row.addArrangedSubview(label)
            row.addArrangedSubview(field)
            NSLayoutConstraint.activate([
                field.widthAnchor.constraint(equalToConstant: width),
                row.widthAnchor.constraint(equalTo: stack.widthAnchor)
            ])
            return row
        }

        nameField.placeholderString = "例如：文本文档".localized
        extField.placeholderString = "txt"
        ruleField.placeholderString = "留空则使用全局默认命名规则".localized

        stack.addArrangedSubview(fieldRow("类型名称".localized, nameField, placeholder: "例如：文本文档".localized))
        stack.addArrangedSubview(fieldRow("文件后缀".localized, extField, placeholder: "txt / docx / md"))
        stack.addArrangedSubview(fieldRow("名称规则".localized, ruleField, placeholder: "例如：新建文本文档 $date(yyyyMMdd)"))

        let kindLabel = NSTextField(labelWithString: "内容模板".localized)
        kindLabel.font = AppFonts.font(12.5)
        kindLabel.widthAnchor.constraint(equalToConstant: 76).isActive = true
        kindControl.selectedSegment = 0
        for (i, width) in [100, 110, 110].enumerated() { kindControl.setWidth(CGFloat(width), forSegment: i) }
        kindControl.target = self
        kindControl.action = #selector(kindChanged)
        let kindRow = NSStackView(views: [kindLabel, kindControl])
        kindRow.orientation = .horizontal
        kindRow.alignment = .centerY
        kindRow.spacing = 10
        kindRow.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(kindRow)

        contentScroll.translatesAutoresizingMaskIntoConstraints = false
        contentScroll.drawsBackground = true
        contentScroll.hasVerticalScroller = true
        contentScroll.borderType = .bezelBorder
        contentScroll.documentView = contentText
        contentText.isRichText = false
        contentText.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        contentText.autoresizingMask = [.width]
        contentText.minSize = NSSize(width: contentScroll.bounds.width, height: 120)
        contentScroll.heightAnchor.constraint(equalToConstant: 130).isActive = true
        contentScroll.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.addArrangedSubview(contentScroll)

        fileRow.orientation = .horizontal
        fileRow.alignment = .centerY
        fileRow.spacing = 10
        fileRow.translatesAutoresizingMaskIntoConstraints = false
        fileLabel.font = AppFonts.font(11.5)
        fileLabel.textColor = .secondaryLabelColor
        fileLabel.lineBreakMode = .byTruncatingMiddle
        let choose = NSButton(title: "选择模板文件…".localized, target: self, action: #selector(chooseTemplateFile))
        choose.bezelStyle = .rounded
        choose.font = AppFonts.font(12)
        fileRow.addArrangedSubview(fileLabel)
        fileRow.addArrangedSubview(choose)
        stack.addArrangedSubview(fileRow)

        statusLabel.font = AppFonts.font(11.5)
        statusLabel.textColor = .systemRed
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(statusLabel)

        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = 10
        buttons.translatesAutoresizingMaskIntoConstraints = false
        let cancel = NSButton(title: "取消".localized, target: self, action: #selector(cancelTapped))
        cancel.bezelStyle = .rounded
        cancel.font = AppFonts.font(12.5)
        saveButton = NSButton(title: "保存".localized, target: self, action: #selector(saveTapped))
        saveButton.bezelStyle = .rounded
        saveButton.font = AppFonts.font(12.5)
        saveButton.keyEquivalent = "\r"
        buttons.addArrangedSubview(NSView())
        buttons.addArrangedSubview(cancel)
        buttons.addArrangedSubview(saveButton)
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.addArrangedSubview(buttons)

        kindChanged()
    }

    private func fill(_ template: NewFileTemplate?) {
        guard let template else { return }
        nameField.stringValue = template.name
        extField.stringValue = template.ext
        ruleField.stringValue = template.nameRule
        contentText.string = template.contentKind == .text ? template.content : ""
        isBuiltinTemplate = false
        switch template.contentKind {
        case .empty: kindControl.selectedSegment = 0
        case .text: kindControl.selectedSegment = 1
        case .builtin:
            kindControl.selectedSegment = 2
            isBuiltinTemplate = true
            templateFileURL = template.builtinResource.flatMap { resource in
                Bundle.main.resourceURL?
                    .appendingPathComponent("NewFileTemplates", isDirectory: true)
                    .appendingPathComponent(resource)
            }
        case .templateFile:
            kindControl.selectedSegment = 2
            isBuiltinTemplate = false
            templateFileURL = template.hasTemplateFile ? template.templateFileURL : nil
        }
        refreshFileLabel()
        kindChanged()
    }

    private func refreshFileLabel() {
        guard let url = templateFileURL else {
            fileLabel.stringValue = "尚未选择模板文件".localized
            return
        }
        fileLabel.stringValue = isBuiltinTemplate
            ? L10n.fmt("内置模板：%@", url.lastPathComponent)
            : L10n.fmt("已选择：%@", url.lastPathComponent)
    }

    @objc private func kindChanged() {
        let kind = kindControl.selectedSegment
        contentScroll.isHidden = kind != 1
        fileRow.isHidden = kind != 2
        statusLabel.stringValue = ""
    }

    @objc private func chooseTemplateFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.title = "选择内容模板文件".localized
        guard panel.runModal() == .OK, let url = panel.url else { return }
        templateFileURL = url
        isBuiltinTemplate = false
        refreshFileLabel()
    }

    @objc private func cancelTapped() {
        NSApp.stopModal()
        close()
    }

    @objc private func saveTapped() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = extField.stringValue.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            statusLabel.stringValue = "请输入类型名称。".localized
            return
        }
        guard !ext.contains("/") else {
            statusLabel.stringValue = "文件后缀不能包含斜杠。".localized
            return
        }
        let kind: NewFileTemplate.ContentKind
        switch kindControl.selectedSegment {
        case 1: kind = .text
        case 2:
            guard let url = templateFileURL else {
                statusLabel.stringValue = "请先选择内容模板文件。".localized
                return
            }
            kind = .templateFile
            _ = url
        default: kind = .empty
        }

        var template = editing ?? NewFileTemplate(name: name, ext: ext)
        template.name = name
        template.ext = ext
        template.nameRule = ruleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        template.contentKind = kind
        template.content = kind == .text ? contentText.string : ""
        template.builtinResource = nil

        if kind == .templateFile, let url = templateFileURL {
            if isBuiltinTemplate {
                template.contentKind = .builtin
                template.builtinResource = url.lastPathComponent
            } else {
                do {
                    let data = try Data(contentsOf: url)
                    try data.write(to: template.templateFileURL, options: .atomic)
                } catch {
                    statusLabel.stringValue = L10n.fmt("无法读取模板文件：%@", error.localizedDescription)
                    return
                }
            }
        }
        onSave?(template)
        NSApp.stopModal()
        close()
    }

    func runModal() {
        guard let win = window else { return }
        NSApp.runModal(for: win)
    }
}

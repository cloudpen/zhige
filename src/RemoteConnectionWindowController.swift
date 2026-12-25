import AppKit

/// 连接 SMB / SSH 服务器的表单窗口
final class RemoteConnectionWindowController: NSWindowController {
    var onConnected: ((RemoteConnection) -> Void)?

    private let protocolControl = NSSegmentedControl(
        labels: ["SMB", "SSH / SFTP".localized],
        trackingMode: .selectOne, target: nil, action: nil
    )
    private let nameField = NSTextField()
    private let hostField = NSTextField()
    private let portField = NSTextField()
    private let shareField = NSTextField()
    private let domainField = NSTextField()
    private let remotePathField = NSTextField()
    private let usernameField = NSTextField()
    private let passwordField = NSSecureTextField()
    private let identityField = NSTextField()
    private let rememberCheck = NSButton(checkboxWithTitle: "记住密码到钥匙串".localized, target: nil, action: nil)
    private let autoConnectCheck = NSButton(checkboxWithTitle: "启动时自动连接".localized, target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private let connectButton = NSButton(title: "连接".localized, target: nil, action: nil)
    private let cancelButton = NSButton(title: "取消".localized, target: nil, action: nil)

    private var smbRows: [NSView] = []
    private var sshRows: [NSView] = []
    private var editing: RemoteConnection?
    private var isBusy = false

    init(editing: RemoteConnection? = nil) {
        self.editing = editing
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 470, height: 500),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false
        )
        window.title = editing == nil ? "连接远程服务器".localized : "编辑远程连接".localized
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 450, height: 460)
        super.init(window: window)
        buildUI()
        fill(editing)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildUI() {
        guard let window = window else { return }
        let root = NSView(frame: window.contentView!.bounds)
        root.autoresizingMask = [.width, .height]
        window.contentView = root

        protocolControl.selectedSegment = 0
        protocolControl.target = self
        protocolControl.action = #selector(protocolChanged)
        for (i, width) in [150, 160].enumerated() {
            protocolControl.setWidth(CGFloat(width), forSegment: i)
        }

        nameField.placeholderString = "例如：工作室 NAS".localized
        hostField.placeholderString = "192.168.1.10 或 nas.local".localized
        portField.placeholderString = "445".localized
        shareField.placeholderString = "共享名，如 Documents".localized
        domainField.placeholderString = "可选".localized
        remotePathField.placeholderString = "~".localized
        usernameField.placeholderString = "用户名".localized
        passwordField.placeholderString = "密码（可选）".localized
        identityField.placeholderString = "~/.ssh/id_ed25519（可选）".localized

        for field in [nameField, hostField, portField, shareField, domainField,
                      remotePathField, usernameField, passwordField, identityField] {
            field.font = .systemFont(ofSize: 13)
            field.translatesAutoresizingMaskIntoConstraints = false
            field.heightAnchor.constraint(equalToConstant: 26).isActive = true
        }
        portField.widthAnchor.constraint(equalToConstant: 90).isActive = true

        let intro = NSTextField(labelWithString: "远程目录将挂载或镜像到本地，供画布中的卡片直接浏览。".localized)
        intro.font = .systemFont(ofSize: 11.5)
        intro.textColor = .secondaryLabelColor
        intro.lineBreakMode = .byWordWrapping
        intro.maximumNumberOfLines = 2

        let protocolRow = labeledRow("协议".localized, protocolControl)
        let nameRow = labeledRow("名称".localized, nameField)
        let hostRow = labeledRow("服务器".localized, hostField)
        let portRow = labeledRow("端口".localized, portField)
        let shareRow = labeledRow("共享名".localized, shareField)
        let domainRow = labeledRow("域".localized, domainField)
        let remotePathRow = labeledRow("远程路径".localized, remotePathField)
        let userRow = labeledRow("用户名".localized, usernameField)
        let passRow = labeledRow("密码".localized, passwordField)
        let identityRow = labeledRow("私钥".localized, identityField)

        smbRows = [shareRow, domainRow]
        sshRows = [remotePathRow, identityRow]

        let hint = NSTextField(labelWithString: "SSH 默认使用密钥或 ssh-agent 认证；未安装 sshfs 时以镜像方式同步，可在侧栏右键上传或拉取。".localized)
        hint.font = .systemFont(ofSize: 10.5)
        hint.textColor = .secondaryLabelColor
        hint.lineBreakMode = .byWordWrapping
        hint.maximumNumberOfLines = 3
        hint.isHidden = true
        sshRows.append(hint)

        let stack = NSStackView(views: [
            intro, protocolRow, nameRow, hostRow, portRow,
            shareRow, domainRow, remotePathRow, userRow, passRow, identityRow, hint,
            rememberCheck, autoConnectCheck
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        statusLabel.font = .systemFont(ofSize: 11.5)
        statusLabel.textColor = .systemRed
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(statusLabel)

        connectButton.bezelStyle = .rounded
        connectButton.keyEquivalent = "\r"
        connectButton.target = self
        connectButton.action = #selector(connectAction)
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self
        cancelButton.action = #selector(cancelAction)
        let buttons = NSStackView(views: [cancelButton, connectButton])
        buttons.orientation = .horizontal
        buttons.spacing = 10
        buttons.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(buttons)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            intro.widthAnchor.constraint(equalToConstant: 420),
            hint.widthAnchor.constraint(equalToConstant: 420),
            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            statusLabel.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 10),
            buttons.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18)
        ])
        protocolChanged()
    }

    private func labeledRow(_ title: String, _ control: NSView) -> NSStackView {
        let label = NSTextField(labelWithString: title + "：")
        label.font = .systemFont(ofSize: 12.5)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 86).isActive = true
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        if control is NSTextField {
            control.widthAnchor.constraint(equalToConstant: 320).isActive = true
        }
        return row
    }

    private func fill(_ conn: RemoteConnection?) {
        guard let conn else {
            protocolControl.selectedSegment = 0
            portField.stringValue = ""
            return
        }
        protocolControl.selectedSegment = conn.protocolKind == .smb ? 0 : 1
        nameField.stringValue = conn.name
        hostField.stringValue = conn.host
        portField.stringValue = conn.port.map(String.init) ?? ""
        shareField.stringValue = conn.share
        domainField.stringValue = conn.domain
        remotePathField.stringValue = conn.remotePath
        usernameField.stringValue = conn.username
        identityField.stringValue = conn.identityFile
        rememberCheck.state = conn.rememberPassword ? .on : .off
        autoConnectCheck.state = conn.autoConnect ? .on : .off
        passwordField.stringValue = conn.rememberPassword ? (RemoteKeychain.password(for: conn.id) ?? "") : ""
        protocolChanged()
    }

    @objc private func protocolChanged() {
        let isSMB = protocolControl.selectedSegment == 0
        for v in smbRows { v.isHidden = !isSMB }
        for v in sshRows { v.isHidden = isSMB }
        portField.placeholderString = isSMB ? "445" : "22"
        if let win = window {
            let targetHeight: CGFloat = isSMB ? 500 : 590
            if abs(win.frame.height - targetHeight) > 1 {
                let f = win.frame
                win.setFrame(NSRect(x: f.minX, y: f.maxY - targetHeight, width: f.width, height: targetHeight),
                             display: true)
            }
            win.title = (editing == nil ? "连接远程服务器" : "编辑远程连接").localized
        }
    }

    private func makeConnection() -> RemoteConnection? {
        var conn = editing ?? RemoteConnection()
        conn.name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        conn.protocolKind = protocolControl.selectedSegment == 0 ? .smb : .ssh
        conn.host = hostField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let portText = portField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        conn.port = portText.isEmpty ? nil : Int(portText)
        conn.share = shareField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        conn.domain = domainField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let rp = remotePathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        conn.remotePath = rp.isEmpty ? "~" : rp
        conn.username = usernameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        conn.identityFile = identityField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        conn.rememberPassword = rememberCheck.state == .on
        conn.autoConnect = autoConnectCheck.state == .on
        if conn.name.isEmpty { conn.name = conn.host }
        return conn
    }

    @objc private func connectAction() {
        guard !isBusy, let conn = makeConnection() else { return }
        if let port = conn.port, (port < 1 || port > 65535) {
            statusLabel.stringValue = "端口需在 1–65535 之间".localized
            return
        }
        if conn.host.isEmpty {
            statusLabel.stringValue = "请填写服务器地址".localized
            return
        }
        if conn.protocolKind == .smb && conn.share.isEmpty {
            statusLabel.stringValue = "请填写 SMB 共享名".localized
            return
        }
        if conn.protocolKind == .ssh && conn.username.isEmpty {
            statusLabel.stringValue = "请填写 SSH 用户名".localized
            return
        }

        let pwd = passwordField.stringValue
        isBusy = true
        connectButton.isEnabled = false
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = "正在连接…".localized

        RemoteConnectionManager.shared.connect(conn, password: pwd.isEmpty ? nil : pwd) { [weak self] result in
            guard let self else { return }
            self.isBusy = false
            self.connectButton.isEnabled = true
            switch result {
            case .success:
                if conn.rememberPassword {
                    RemoteKeychain.setPassword(pwd, for: conn.id)
                } else {
                    RemoteKeychain.deletePassword(for: conn.id)
                }
                self.onConnected?(conn)
                self.close()
            case .failure(let failure):
                self.statusLabel.textColor = .systemRed
                self.statusLabel.stringValue = failure.message
            }
        }
    }

    @objc private func cancelAction() { close() }
}

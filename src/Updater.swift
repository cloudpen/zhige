import AppKit

/// GitHub Release 附带的安装包
private struct GitHubAsset: Codable {
    let name: String
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

private struct GitHubRelease: Codable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: String
    let prerelease: Bool
    let draft: Bool
    let assets: [GitHubAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case prerelease
        case draft
        case assets
    }
}

struct UpdateInfo {
    let version: String
    let title: String
    let notes: String
    let pageURL: URL
    let downloadURL: URL
    let assetName: String
}

enum UpdateCheckOutcome {
    case available(UpdateInfo)
    case upToDate(current: String)
}

enum UpdateError: LocalizedError {
    case invalidResponse
    case noInstaller
    case mountFailed(String)
    case scriptFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "无法解析 GitHub 发布信息".localized
        case .noInstaller: return "最新版本中没有找到 DMG 安装包".localized
        case .mountFailed(let msg): return L10n.fmt("挂载升级包失败：%@", String(msg))
        case .scriptFailed(let msg): return L10n.fmt("准备升级失败：%@", String(msg))
        }
    }
}

/// 版本字符串比较，支持 v1.0.2 / 1.0.2 这类形式
func isNewerVersion(_ remote: String, than local: String) -> Bool {
    func parts(_ s: String) -> [Int] {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^v", with: "", options: .regularExpression)
            .split(separator: ".")
            .map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }
    let a = parts(remote), b = parts(local)
    let n = max(a.count, b.count)
    for i in 0..<n {
        let x = i < a.count ? a[i] : 0
        let y = i < b.count ? b[i] : 0
        if x != y { return x > y }
    }
    return false
}

final class UpdateChecker {
    static let shared = UpdateChecker()

    private static let releasesAPI = "https://api.github.com/repos/cloudpen/zhige/releases/latest"
    private static let autoCheckKey = "BranchCanvasAutoCheckUpdates"
    private static let lastCheckKey = "BranchCanvasLastUpdateCheck"
    private static let skippedKey = "BranchCanvasSkippedUpdateVersion"
    private let defaults = UserDefaults.standard

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.2"
    }

    var autoCheckEnabled: Bool {
        get { defaults.object(forKey: Self.autoCheckKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.autoCheckKey) }
    }

    private var lastCheckDate: Date? {
        get { defaults.object(forKey: Self.lastCheckKey) as? Date }
        set { defaults.set(newValue, forKey: Self.lastCheckKey) }
    }

    var skippedVersion: String? {
        get { defaults.string(forKey: Self.skippedKey) }
        set {
            if let v = newValue { defaults.set(v, forKey: Self.skippedKey) }
            else { defaults.removeObject(forKey: Self.skippedKey) }
        }
    }

    private init() {}

    /// 启动时自动检查：12 小时内不重复请求，静默忽略网络错误
    func checkAutomatically() {
        guard autoCheckEnabled else { return }
        if let last = lastCheckDate, Date().timeIntervalSince(last) < 12 * 3600 { return }
        lastCheckDate = Date()
        check(manual: false) { result in
            guard case .success(let outcome) = result else { return }
            if case .available(let info) = outcome, info.version != self.skippedVersion {
                UpdateWindowController.shared.show(info: info, checker: self)
            }
        }
    }

    /// 从 GitHub 最新 Release 检查更新
    func check(manual: Bool, completion: @escaping (Result<UpdateCheckOutcome, Error>) -> Void) {
        guard let url = URL(string: Self.releasesAPI) else {
            completion(.failure(UpdateError.invalidResponse))
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("Zhige/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { data, response, error in
            let finish: (Result<UpdateCheckOutcome, Error>) -> Void = { res in
                DispatchQueue.main.async { completion(res) }
            }
            if let error = error { finish(.failure(error)); return }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let data = data else {
                finish(.failure(UpdateError.invalidResponse))
                return
            }
            guard let release = try? JSONDecoder().decode(GitHubRelease.self, from: data),
                  !release.draft, !release.prerelease else {
                finish(.failure(UpdateError.invalidResponse))
                return
            }
            self.lastCheckDate = Date()
            guard isNewerVersion(release.tagName, than: self.currentVersion) else {
                finish(.success(.upToDate(current: self.currentVersion)))
                return
            }
            guard let asset = release.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") }),
                  let downloadURL = URL(string: asset.browserDownloadURL),
                  let pageURL = URL(string: release.htmlURL) else {
                finish(.failure(UpdateError.noInstaller))
                return
            }
            let info = UpdateInfo(
                version: release.tagName,
                title: release.name ?? L10n.fmt("枝格 %@", String(release.tagName)),
                notes: release.body ?? "",
                pageURL: pageURL,
                downloadURL: downloadURL,
                assetName: asset.name
            )
            finish(.success(.available(info)))
        }.resume()
    }

    /// 下载 GitHub Release 中的 DMG，返回本地缓存路径
    func download(_ info: UpdateInfo,
                  progress: @escaping (Double) -> Void,
                  completion: @escaping (Result<URL, Error>) -> Void) {
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("BranchCanvas", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let safeName = info.version.replacingOccurrences(of: "/", with: "_")
        let dest = cacheDir.appendingPathComponent("Zhige-\(safeName).dmg")
        if FileManager.default.fileExists(atPath: dest.path) {
            progress(1)
            completion(.success(dest))
            return
        }
        var req = URLRequest(url: info.downloadURL)
        req.timeoutInterval = 120
        req.setValue("Zhige/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let delegate = DownloadProgressDelegate(dest: dest, onProgress: progress, completion: completion)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: .main)
        DownloadProgressDelegate.activeSessions.append(session)
        let task = session.dataTask(with: req)
        task.resume()
    }

    /// 挂载 DMG、复制新应用，并启动延迟替换脚本；调用方随后退出当前应用
    func install(_ dmgURL: URL, completion: @escaping (Result<Void, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let attach = Process()
            attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            attach.arguments = ["attach", "-nobrowse", "-readonly", "-plist", dmgURL.path]
            let outPipe = Pipe()
            let errPipe = Pipe()
            attach.standardOutput = outPipe
            attach.standardError = errPipe
            do { try attach.run() } catch {
                DispatchQueue.main.async { completion(.failure(UpdateError.mountFailed(error.localizedDescription))); return }
            }
            attach.waitUntilExit()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let diagnostic = errText.split(separator: "\n")
                .filter { !$0.contains("WARNING:") && !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .joined(separator: "\n")
            let mountPath = Self.mountPoint(fromAttachOutput: outData)
            guard attach.terminationStatus == 0,
                  let mountPath,
                  FileManager.default.fileExists(atPath: mountPath) else {
                let detail = diagnostic.isEmpty ? "hdiutil 退出码 \(attach.terminationStatus)" : diagnostic
                DispatchQueue.main.async { completion(.failure(UpdateError.mountFailed(detail))) }
                return
            }
            let volume = URL(fileURLWithPath: mountPath)
            let newApp = volume.appendingPathComponent("枝格.app")
            guard FileManager.default.fileExists(atPath: newApp.appendingPathComponent("Contents/MacOS/Zhige").path) else {
                try? FileManager.default.defaultManagerDetach(volume)
                DispatchQueue.main.async { completion(.failure(UpdateError.noInstaller)) }
                return
            }
            let currentApp = Bundle.main.bundleURL
            let targetDir = currentApp.deletingLastPathComponent()
            let stagedApp = targetDir.appendingPathComponent(".ZhigeUpdate.app")
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = [newApp.path, stagedApp.path]
            do { try ditto.run() } catch {
                try? FileManager.default.defaultManagerDetach(volume)
                DispatchQueue.main.async { completion(.failure(UpdateError.scriptFailed(error.localizedDescription))) }
                return
            }
            ditto.waitUntilExit()
            try? FileManager.default.defaultManagerDetach(volume)
            guard ditto.terminationStatus == 0 else {
                try? FileManager.default.removeItem(at: stagedApp)
                DispatchQueue.main.async { completion(.failure(UpdateError.scriptFailed(L10n.fmt("ditto 退出码 %@", String(ditto.terminationStatus))))) }
                return
            }
            let script = Self.makeReplaceScript(currentApp: currentApp, stagedApp: stagedApp,
                                                dmgURL: dmgURL, oldPID: ProcessInfo.processInfo.processIdentifier)
            do { try script.write(toFile: "/tmp/zhige_install_update.sh", atomically: true, encoding: .utf8) } catch {
                try? FileManager.default.removeItem(at: stagedApp)
                DispatchQueue.main.async { completion(.failure(UpdateError.scriptFailed(error.localizedDescription))); return }
            }
            let runner = Process()
            runner.executableURL = URL(fileURLWithPath: "/bin/sh")
            runner.arguments = ["/tmp/zhige_install_update.sh"]
            do { try runner.run() } catch {
                try? FileManager.default.removeItem(at: stagedApp)
                DispatchQueue.main.async { completion(.failure(UpdateError.scriptFailed(error.localizedDescription))); return }
            }
            DispatchQueue.main.async { completion(.success(())) }
        }
    }

    /// 从 `hdiutil attach -plist` 输出解析挂载点；兼容旧版纯文本输出
    private static func mountPoint(fromAttachOutput data: Data) -> String? {
        if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let entities = plist["system-entities"] as? [[String: Any]] {
            for entity in entities {
                if let path = entity["mount-point"] as? String, path.hasPrefix("/Volumes/") {
                    return path
                }
            }
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        for line in text.split(separator: "\n") where line.contains("/Volumes/") && !line.contains("WARNING:") {
            if let field = line.split(separator: "\t").last(where: { $0.hasPrefix("/Volumes/") }) {
                return String(field)
            }
        }
        return nil
    }

    private static func shellQuote(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func makeReplaceScript(currentApp: URL, stagedApp: URL, dmgURL: URL, oldPID: Int32) -> String {
        let dst = shellQuote(currentApp.path)
        let src = shellQuote(stagedApp.path)
        let dmg = shellQuote(dmgURL.path)
        return """
        #!/bin/sh
        trap '' HUP
        kill -TERM \(oldPID) 2>/dev/null || true
        i=0
        while kill -0 \(oldPID) 2>/dev/null; do
          i=$((i+1))
          [ $i -gt 40 ] && break
          sleep 0.25
        done
        sleep 0.4
        rm -rf \(dst)
        mv \(src) \(dst)
        xattr -dr com.apple.quarantine \(dst) 2>/dev/null || true
        rm -f \(dmg)
        open -a \(dst)
        rm -f /tmp/zhige_install_update.sh
        """
    }
}

private extension FileManager {
    func defaultManagerDetach(_ volume: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        p.arguments = ["detach", volume.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDataDelegate {
    static var activeSessions: [URLSession] = []
    private let dest: URL
    private let onProgress: (Double) -> Void
    private let completion: (Result<URL, Error>) -> Void
    private var expected: Int64 = 0
    private var received: Int64 = 0
    private var buffer = Data()
    private var statusCode = 0

    init(dest: URL, onProgress: @escaping (Double) -> Void,
         completion: @escaping (Result<URL, Error>) -> Void) {
        self.dest = dest
        self.onProgress = onProgress
        self.completion = completion
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let r = response as? HTTPURLResponse {
            statusCode = r.statusCode
            if let lenStr = r.value(forHTTPHeaderField: "Content-Length"),
               let len = Int64(lenStr), len > 0 {
                expected = len
            }
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        buffer.append(data)
        received += Int64(data.count)
        if expected > 0 { onProgress(min(1, Double(received) / Double(expected))) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        Self.activeSessions.removeAll { $0 === session }
        session.finishTasksAndInvalidate()
        if let error = error { completion(.failure(error)); return }
        guard (200..<300).contains(statusCode), !buffer.isEmpty else {
            completion(.failure(UpdateError.invalidResponse))
            return
        }
        do {
            try buffer.write(to: dest, options: .atomic)
            onProgress(1)
            completion(.success(dest))
        } catch {
            completion(.failure(error))
        }
    }
}

final class UpdateWindowController: NSWindowController, NSTextViewDelegate {
    static let shared = UpdateWindowController()

    private var info: UpdateInfo?
    private weak var checker: UpdateChecker?
    private let titleLabel = NSTextField(labelWithString: "")
    private let versionLabel = NSTextField(labelWithString: "")
    private let notesView = NSTextView()
    private let progress = NSProgressIndicator()
    private let statusLabel = NSTextField(labelWithString: "")
    private let installBtn = NSButton(title: "下载并更新".localized, target: nil, action: nil)
    private let skipBtn = NSButton(title: "跳过此版本".localized, target: nil, action: nil)
    private let laterBtn = NSButton(title: "稍后".localized, target: nil, action: nil)
    private var busy = false

    private init() {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 420),
                           styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.title = "检查更新".localized
        win.isReleasedWhenClosed = false
        win.center()
        super.init(window: win)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        guard let win = window else { return }
        let root = NSView(frame: win.contentView!.bounds)
        root.autoresizingMask = [.width, .height]
        win.contentView = root

        titleLabel.font = AppFonts.font(16, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        versionLabel.font = AppFonts.font(12)
        versionLabel.textColor = .secondaryLabelColor
        versionLabel.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        notesView.isEditable = false
        notesView.isSelectable = true
        notesView.font = AppFonts.font(12)
        notesView.textColor = .labelColor
        notesView.backgroundColor = .clear
        notesView.textContainerInset = NSSize(width: 4, height: 4)
        notesView.isVerticallyResizable = true
        notesView.isHorizontallyResizable = false
        notesView.autoresizingMask = [.width]
        notesView.textContainer?.widthTracksTextView = true
        scroll.documentView = notesView

        progress.style = .bar
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 1
        progress.doubleValue = 0
        progress.isHidden = true
        progress.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = AppFonts.font(11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        for btn in [installBtn, skipBtn, laterBtn] {
            btn.bezelStyle = .rounded
            btn.translatesAutoresizingMaskIntoConstraints = false
        }
        installBtn.target = self
        installBtn.action = #selector(installTapped)
        skipBtn.target = self
        skipBtn.action = #selector(skipTapped)
        laterBtn.target = self
        laterBtn.action = #selector(laterTapped)

        root.addSubview(titleLabel)
        root.addSubview(versionLabel)
        root.addSubview(scroll)
        root.addSubview(progress)
        root.addSubview(statusLabel)
        root.addSubview(installBtn)
        root.addSubview(skipBtn)
        root.addSubview(laterBtn)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            titleLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),

            versionLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            versionLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            versionLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),

            scroll.topAnchor.constraint(equalTo: versionLabel.bottomAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            scroll.heightAnchor.constraint(equalToConstant: 210),

            progress.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            progress.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            progress.heightAnchor.constraint(equalToConstant: 8),

            statusLabel.topAnchor.constraint(equalTo: progress.bottomAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),

            laterBtn.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            laterBtn.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            skipBtn.trailingAnchor.constraint(equalTo: laterBtn.leadingAnchor, constant: -10),
            skipBtn.bottomAnchor.constraint(equalTo: laterBtn.bottomAnchor),
            installBtn.trailingAnchor.constraint(equalTo: skipBtn.leadingAnchor, constant: -10),
            installBtn.bottomAnchor.constraint(equalTo: laterBtn.bottomAnchor)
        ])
    }

    func show(info: UpdateInfo, checker: UpdateChecker) {
        self.info = info
        self.checker = checker
        busy = false
        titleLabel.stringValue = L10n.fmt("发现新版本：%@", String(info.title))
        versionLabel.stringValue = L10n.fmt("当前版本 %@  →  最新版本 %@", String(checker.currentVersion), String(info.version))
        notesView.string = info.notes.isEmpty ? "暂无版本说明。".localized : info.notes
        notesView.setSelectedRange(NSRange(location: 0, length: 0))
        progress.isHidden = true
        progress.doubleValue = 0
        statusLabel.stringValue = L10n.fmt("升级包来自 GitHub：%@", String(info.assetName))
        installBtn.title = "下载并更新".localized
        installBtn.isEnabled = true
        skipBtn.isHidden = false
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func laterTapped() { window?.close() }

    @objc private func skipTapped() {
        if let v = info?.version { checker?.skippedVersion = v }
        window?.close()
    }

    @objc private func installTapped() {
        guard let info = info, let checker = checker, !busy else { return }
        busy = true
        installBtn.isEnabled = false
        skipBtn.isHidden = true
        progress.isHidden = false
        progress.doubleValue = 0
        statusLabel.stringValue = L10n.fmt("正在从 GitHub 下载 %@…", String(info.assetName))
        checker.download(info, progress: { [weak self] p in
            self?.progress.doubleValue = p
            if p >= 1 { self?.statusLabel.stringValue = "正在准备安装，应用即将重启…".localized }
        }) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let err):
                self.busy = false
                self.installBtn.isEnabled = true
                self.skipBtn.isHidden = false
                self.progress.isHidden = true
                self.statusLabel.stringValue = L10n.fmt("下载失败：%@", String(err.localizedDescription))
            case .success(let dmg):
                self.statusLabel.stringValue = "正在安装新版本，应用即将重启…".localized
                checker.install(dmg) { installResult in
                    switch installResult {
                    case .failure(let err):
                        self.busy = false
                        self.installBtn.isEnabled = true
                        self.skipBtn.isHidden = false
                        self.progress.isHidden = true
                        self.statusLabel.stringValue = L10n.fmt("安装失败：%@", String(err.localizedDescription))
                    case .success:
                        self.window?.close()
                        NSApp.terminate(nil)
                    }
                }
            }
        }
    }
}

import AppKit
import Darwin
import Security

// MARK: - 远程连接模型

enum RemoteProtocol: String, Codable, CaseIterable {
    case smb = "SMB"
    case ssh = "SSH / SFTP"

    var defaultPort: Int { self == .smb ? 445 : 22 }
}

struct RemoteConnection: Codable, Identifiable {
    var id: UUID = UUID()
    var name: String = ""
    var protocolKind: RemoteProtocol = .smb
    var host: String = ""
    var port: Int? = nil
    var share: String = ""          // SMB 共享名
    var remotePath: String = "~"    // SSH/SFTP 远程目录
    var username: String = ""
    var domain: String = ""         // SMB 域（可选）
    var identityFile: String = ""   // SSH 私钥（可选）
    var rememberPassword: Bool = false
    var autoConnect: Bool = true
    var createdAt: Date = Date()

    var effectivePort: Int { port ?? protocolKind.defaultPort }

    /// 固定的本地挂载 / 镜像目录：卡片路径引用此目录，重连后自然恢复
    var localPath: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("BranchCanvas/Remote", isDirectory: true)
        let stem = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = stem.isEmpty ? "server" : stem.replacingOccurrences(
            of: "[^A-Za-z0-9\\u4e00-\\u9fa5_-]", with: "_", options: .regularExpression)
        let slug = "\(safe)-\(id.uuidString.prefix(6))"
        return base.appendingPathComponent(slug, isDirectory: true).path
    }

    var addressLabel: String {
        let suffix = (port == nil || port == protocolKind.defaultPort) ? "" : ":\(effectivePort)"
        switch protocolKind {
        case .smb:
            return "smb://\(host)\(suffix)/\(share)"
        case .ssh:
            return "\(username.isEmpty ? "" : username + "@")\(host)\(suffix):\(remotePath)"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, protocolKind, host, port, share, remotePath
        case username, domain, identityFile, rememberPassword, autoConnect, createdAt
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        protocolKind = try c.decodeIfPresent(RemoteProtocol.self, forKey: .protocolKind) ?? .smb
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port)
        share = try c.decodeIfPresent(String.self, forKey: .share) ?? ""
        remotePath = try c.decodeIfPresent(String.self, forKey: .remotePath) ?? "~"
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        domain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ""
        identityFile = try c.decodeIfPresent(String.self, forKey: .identityFile) ?? ""
        rememberPassword = try c.decodeIfPresent(Bool.self, forKey: .rememberPassword) ?? false
        autoConnect = try c.decodeIfPresent(Bool.self, forKey: .autoConnect) ?? true
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

// MARK: - 钥匙串（仅存密码，配置 JSON 中不保存明文）

enum RemoteKeychain {
    private static let service = "com.zhige.remote"

    private static func baseQuery(_ id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]
    }

    static func setPassword(_ password: String, for id: UUID) {
        deletePassword(for: id)
        guard !password.isEmpty else { return }
        var q = baseQuery(id)
        q[kSecValueData as String] = password.data(using: .utf8)!
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func password(for id: UUID) -> String? {
        var q = baseQuery(id)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func deletePassword(for id: UUID) {
        SecItemDelete(baseQuery(id) as CFDictionary)
    }
}

// MARK: - 会话状态

enum RemoteSessionMode: String {
    case smbMount = "SMB 挂载"
    case sshfsMount = "SSHFS 挂载"
    case sftpMirror = "SFTP 镜像"
}

enum RemoteSessionState: Equatable {
    case disconnected
    case connecting
    case connected
    case error(String)
}

struct RemoteSession {
    var state: RemoteSessionState = .disconnected
    var mode: RemoteSessionMode? = nil
    var localPath: String = ""
    var lastSyncedAt: Date? = nil

    var isConnected: Bool { state == .connected }
}

extension Notification.Name {
    static let remoteConnectionChanged = Notification.Name("RemoteConnectionChanged")
}

// MARK: - 进程执行（支持 PTY 密码注入，避免密码出现在命令行参数中）

private struct CommandResult {
    let status: Int32
    let output: String
}

struct RemoteFailure: Error {
    let message: String
}

private enum RemoteRunner {
    /// 执行命令；提供 askpassScript 时由 OpenSSH 通过 SSH_ASKPASS 读取密码，
    /// 避免 rsync/sshfs 的协议流与密码提示共用伪终端而损坏。
    static func run(_ executable: String, args: [String],
                    password: String? = nil, timeout: TimeInterval = 90,
                    askpassScript: String? = nil) -> CommandResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        if let askpassScript {
            var env = ProcessInfo.processInfo.environment
            env["SSH_ASKPASS"] = askpassScript
            env["SSH_ASKPASS_REQUIRE"] = "force"
            env["DISPLAY"] = ":0"
            proc.environment = env
        }

        if let password = password, !password.isEmpty, askpassScript == nil {
            return runWithPTY(proc, password: password, timeout: timeout)
        }

        let pipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
        } catch {
            return CommandResult(status: -1, output: error.localizedDescription)
        }
        let deadline = Date().addingTimeInterval(timeout)
        var data = Data()
        while Date() < deadline && proc.isRunning {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        if proc.isRunning { proc.terminate() }
        proc.waitUntilExit()
        let rest = pipe.fileHandleForReading.readDataToEndOfFile()
        data.append(rest)
        return CommandResult(status: proc.terminationStatus,
                             output: String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? "")
    }

    private static func runWithPTY(_ proc: Process, password: String, timeout: TimeInterval) -> CommandResult {
        var master: Int32 = -1
        var slave: Int32 = -1
        guard openpty(&master, &slave, nil, nil, nil) == 0 else {
            return CommandResult(status: -1, output: "无法创建终端会话".localized)
        }
        let slaveHandle = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        proc.standardInput = slaveHandle
        proc.standardOutput = slaveHandle
        proc.standardError = slaveHandle
        do {
            try proc.run()
        } catch {
            close(master)
            return CommandResult(status: -1, output: error.localizedDescription)
        }
        close(slave)

        let deadline = Date().addingTimeInterval(timeout)
        var output = Data()
        var sentPassword = false
        var buffer = Data()

        while Date() < deadline {
            var pfd = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pfd, 1, 200)
            if ready > 0 {
                var chunk = [UInt8](repeating: 0, count: 4096)
                let n = read(master, &chunk, chunk.count)
                if n <= 0 { break }
                let d = Data(chunk[0..<n])
                output.append(d)
                buffer.append(d)
                if !sentPassword, let text = String(data: buffer, encoding: .utf8) ?? String(data: buffer, encoding: .isoLatin1),
                   text.lowercased().contains("password:") {
                    let line = Data((password + "\n").utf8)
                    _ = line.withUnsafeBytes { write(master, $0.baseAddress, line.count) }
                    sentPassword = true
                    buffer.removeAll()
                }
                if buffer.count > 8192 { buffer.removeAll(keepingCapacity: true) }
            }
            if !proc.isRunning {
                // 排空剩余输出
                while true {
                    var chunk = [UInt8](repeating: 0, count: 4096)
                    let n = read(master, &chunk, chunk.count)
                    if n <= 0 { break }
                    output.append(Data(chunk[0..<n]))
                }
                break
            }
        }
        if proc.isRunning { proc.terminate() }
        proc.waitUntilExit()
        close(master)
        return CommandResult(status: proc.terminationStatus,
                             output: String(data: output, encoding: .utf8) ?? String(data: output, encoding: .isoLatin1) ?? "")
    }
}

// MARK: - 连接管理器

final class RemoteConnectionManager {
    static let shared = RemoteConnectionManager()

    private let queue = DispatchQueue(label: "com.zhige.remote", qos: .userInitiated)
    private var sessions: [UUID: RemoteSession] = [:]
    private var connectingIDs: Set<UUID> = []

    private init() {}

    func session(for id: UUID) -> RemoteSession? { sessions[id] }

    func isConnected(_ id: UUID) -> Bool { sessions[id]?.isConnected ?? false }

    func localPath(for id: UUID) -> String? {
        sessions[id]?.isConnected == true ? sessions[id]?.localPath : nil
    }

    /// 判断路径是否位于某个已连接的远程目录内
    func connection(forPath path: String) -> RemoteConnection? {
        for (id, session) in sessions where session.isConnected {
            let p = path.hasSuffix("/") ? path : path + "/"
            let root = session.localPath.hasSuffix("/") ? session.localPath : session.localPath + "/"
            if path == session.localPath || p.hasPrefix(root) {
                return configuredConnections.first(where: { $0.id == id })
            }
        }
        return nil
    }

    /// 若路径位于某个「SSH/rsync 本地镜像」内，返回对应连接（移动/复制不会自动同步到服务器）
    func mirrorConnection(forPath path: String) -> RemoteConnection? {
        for (id, session) in sessions where session.isConnected && session.mode == .sftpMirror {
            let p = path.hasSuffix("/") ? path : path + "/"
            let root = session.localPath.hasSuffix("/") ? session.localPath : session.localPath + "/"
            if path == session.localPath || p.hasPrefix(root) {
                return configuredConnections.first(where: { $0.id == id })
            }
        }
        return nil
    }

    /// 由 MainWindowController 注入当前已保存的连接列表
    var configuredConnections: [RemoteConnection] = []

    func updateConfiguredConnections(_ list: [RemoteConnection]) {
        configuredConnections = list
        let valid = Set(list.map(\.id))
        var removed = false
        for id in Array(sessions.keys) where !valid.contains(id) {
            sessions.removeValue(forKey: id)
            removed = true
        }
        // 仅当会话被剔除时才通知；配置注入本身由调用方刷新界面，
        // 若此处无条件通知会与 MainWindowController.refreshSidebar() 形成无限回调
        if removed { notify() }
    }

    private func notify() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .remoteConnectionChanged, object: nil)
        }
    }

    private func setSession(_ session: RemoteSession, for id: UUID) {
        sessions[id] = session
        notify()
    }

    // MARK: 连接

    func connect(_ conn: RemoteConnection, password: String? = nil,
                 completion: @escaping (Result<RemoteSession, RemoteFailure>) -> Void) {
        guard !conn.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            DispatchQueue.main.async { completion(.failure(RemoteFailure(message: "请填写服务器地址".localized))) }
            return
        }
        if conn.protocolKind == .smb && conn.share.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            DispatchQueue.main.async { completion(.failure(RemoteFailure(message: "请填写 SMB 共享名".localized))) }
            return
        }
        if conn.protocolKind == .ssh && conn.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            DispatchQueue.main.async { completion(.failure(RemoteFailure(message: "请填写 SSH 用户名".localized))) }
            return
        }

        queue.async {
            guard !self.connectingIDs.contains(conn.id) else { return }
            self.connectingIDs.insert(conn.id)
            self.setSession(RemoteSession(state: .connecting, localPath: conn.localPath), for: conn.id)
            let pwd = password ?? (conn.rememberPassword ? RemoteKeychain.password(for: conn.id) : nil)
            let result: Result<RemoteSession, RemoteFailure>
            switch conn.protocolKind {
            case .smb:
                result = self.connectSMB(conn, password: pwd)
            case .ssh:
                result = self.connectSSH(conn, password: pwd)
            }
            self.connectingIDs.remove(conn.id)
            var sessionToNotify: RemoteSession
            switch result {
            case .success(var session):
                session.lastSyncedAt = Date()
                self.sessions[conn.id] = session
                sessionToNotify = session
            case .failure(let failure):
                sessionToNotify = RemoteSession(state: .error(failure.message), localPath: conn.localPath)
                self.sessions[conn.id] = sessionToNotify
            }
            self.notify()
            // 回调涉及窗口、菜单与 NSAlert，必须在主线程执行
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func connectSMB(_ conn: RemoteConnection, password: String?) -> Result<RemoteSession, RemoteFailure> {
        let fm = FileManager.default
        let mountPath = conn.localPath
        // 复用已存在的同服务器挂载，避免重复挂载报 "File exists"
        if let existing = mountInfo(at: mountPath), existing.type == "smbfs" {
            let from = existing.from.lowercased()
            let host = conn.host.lowercased()
            let share = conn.share.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if from.contains(host) && (share.isEmpty || from.hasSuffix("/" + share)) {
                return .success(RemoteSession(state: .connected, mode: .smbMount, localPath: mountPath))
            }
            let unmount = unmount(at: mountPath)
            guard unmount.status == 0 else {
                return .failure(remoteError(unmount.output, fallback: "无法卸载旧挂载点".localized))
            }
        } else if isMounted(at: mountPath) {
            let unmount = unmount(at: mountPath)
            guard unmount.status == 0 else {
                return .failure(remoteError(unmount.output, fallback: "无法卸载旧挂载点".localized))
            }
        }
        try? fm.createDirectory(atPath: mountPath, withIntermediateDirectories: true)

        let user = smbEscape(conn.username)
        let pass = password.map { ":" + smbEscape($0) } ?? ""
        let domain = conn.domain.trimmingCharacters(in: .whitespacesAndNewlines)
        let domainPart = domain.isEmpty ? "" : domain + ";"
        let portPart = conn.effectivePort == 445 ? "" : ":\(conn.effectivePort)"
        let share = conn.share.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = "//\(domainPart)\(user)\(pass)@\(conn.host)\(portPart)/\(share)"

        let res = RemoteRunner.run("/sbin/mount_smbfs",
                                   args: ["-o", "nobrowse,nopassprompt", url, mountPath],
                                   password: nil, timeout: 45)
        guard res.status == 0 else {
            return .failure(remoteError(res.output, fallback: "无法挂载 SMB 共享".localized))
        }
        guard fm.fileExists(atPath: mountPath) else {
            return .failure(RemoteFailure(message: "挂载成功但无法访问目录".localized))
        }
        return .success(RemoteSession(state: .connected, mode: .smbMount, localPath: mountPath))
    }

    private func connectSSH(_ conn: RemoteConnection, password: String?) -> Result<RemoteSession, RemoteFailure> {
        let fm = FileManager.default
        let localPath = conn.localPath
        let sshOptions = sshCommandOptions(conn)
        let remote = sshRemoteSpec(conn)

        // 优先使用 sshfs（需 macFUSE）实时挂载；未安装时自动使用 rsync 镜像
        if let sshfs = findSSHFS() {
            if isMounted(at: localPath) {
                _ = unmount(at: localPath)
            }
            try? fm.createDirectory(atPath: localPath, withIntermediateDirectories: true)
            var args = ["-o", "volname=\(conn.name),reconnect,ServerAliveInterval=15"]
            if !conn.identityFile.isEmpty { args += ["-o", "IdentityFile=\(conn.identityFile)"] }
            args += ["-p", "\(conn.effectivePort)", remote, localPath]
            let res = runWithAskpass(sshfs, args: args, password: password, timeout: 45)
            if res.status == 0 && fm.fileExists(atPath: localPath) {
                return .success(RemoteSession(state: .connected, mode: .sshfsMount, localPath: localPath))
            }
            // sshfs 失败时降级为镜像模式，确保开箱可用
        }

        try? fm.createDirectory(atPath: localPath, withIntermediateDirectories: true)
        let res = runWithAskpass("/usr/bin/rsync",
                                 args: ["-a", "--delete", "-e", sshOptions, remote + "/", localPath + "/"],
                                 password: password, timeout: 180)
        guard res.status == 0 else {
            return .failure(remoteError(res.output, fallback: "无法通过 SSH 同步目录".localized))
        }
        return .success(RemoteSession(state: .connected, mode: .sftpMirror, localPath: localPath))
    }

    /// 通过临时 askpass 脚本向 OpenSSH 提供密码，密码不出现在命令行参数中，
    /// 也不会与 rsync/sshfs 的协议流争用伪终端。
    private func runWithAskpass(_ executable: String, args: [String],
                                password: String?, timeout: TimeInterval) -> CommandResult {
        guard let password, !password.isEmpty else {
            return RemoteRunner.run(executable, args: args, timeout: timeout)
        }
        let fm = FileManager.default
        let dir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("BranchCanvas/Remote/Askpass", isDirectory: true)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let token = UUID().uuidString
            let passFile = dir.appendingPathComponent("\(token).pass")
            let script = dir.appendingPathComponent("\(token).sh")
            try password.write(to: passFile, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: passFile.path)
            let escaped = passFile.path.replacingOccurrences(of: "'", with: "'\\''")
            let scriptText = "#!/bin/sh\nprintf '%s' \"$(cat '\(escaped)')\"\n"
            try scriptText.write(to: script, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            defer {
                try? fm.removeItem(at: passFile)
                try? fm.removeItem(at: script)
            }
            return RemoteRunner.run(executable, args: args, timeout: timeout, askpassScript: script.path)
        } catch {
            return RemoteRunner.run(executable, args: args, password: password, timeout: timeout)
        }
    }

    // MARK: 断开与同步

    func disconnect(_ conn: RemoteConnection, completion: (() -> Void)? = nil) {
        queue.async {
            let session = self.sessions[conn.id]
            if let mode = session?.mode, mode != .sftpMirror, let path = session?.localPath, self.isMounted(at: path) {
                _ = self.unmount(at: path)
            }
            self.sessions[conn.id] = RemoteSession(state: .disconnected, localPath: conn.localPath)
            self.notify()
            if let completion {
                DispatchQueue.main.async { completion() }
            }
        }
    }

    /// 镜像模式下把本地改动上传回服务器
    func syncToServer(_ conn: RemoteConnection, completion: @escaping (Result<Void, RemoteFailure>) -> Void) {
        queue.async {
            guard self.sessions[conn.id]?.mode == .sftpMirror else {
                DispatchQueue.main.async { completion(.success(())) }
                return
            }
            let pwd = conn.rememberPassword ? RemoteKeychain.password(for: conn.id) : nil
            let res = self.runWithAskpass("/usr/bin/rsync",
                                          args: ["-a", "--delete", "-e", self.sshCommandOptions(conn),
                                                 conn.localPath + "/", self.sshRemoteSpec(conn) + "/"],
                                          password: pwd, timeout: 180)
            guard res.status == 0 else {
                let failure = self.remoteError(res.output, fallback: "上传更改失败".localized)
                DispatchQueue.main.async { completion(.failure(failure)) }
                return
            }
            var s = self.sessions[conn.id] ?? RemoteSession()
            s.lastSyncedAt = Date()
            self.setSession(s, for: conn.id)
            DispatchQueue.main.async { completion(.success(())) }
        }
    }

    /// 镜像模式下重新从服务器拉取
    func pullFromServer(_ conn: RemoteConnection, completion: @escaping (Result<Void, RemoteFailure>) -> Void) {
        queue.async {
            let pwd = conn.rememberPassword ? RemoteKeychain.password(for: conn.id) : nil
            let res = self.runWithAskpass("/usr/bin/rsync",
                                          args: ["-a", "--delete", "-e", self.sshCommandOptions(conn),
                                                 self.sshRemoteSpec(conn) + "/", conn.localPath + "/"],
                                          password: pwd, timeout: 180)
            guard res.status == 0 else {
                let failure = self.remoteError(res.output, fallback: "拉取服务器文件失败".localized)
                DispatchQueue.main.async { completion(.failure(failure)) }
                return
            }
            var s = self.sessions[conn.id] ?? RemoteSession()
            s.lastSyncedAt = Date()
            self.setSession(s, for: conn.id)
            DispatchQueue.main.async { completion(.success(())) }
        }
    }

    /// 启动时自动重连
    func autoConnect(connections: [RemoteConnection]) {
        updateConfiguredConnections(connections)
        for conn in connections where conn.autoConnect {
            let hasPwd = RemoteKeychain.password(for: conn.id) != nil
            if conn.protocolKind == .ssh && conn.identityFile.isEmpty && !hasPwd {
                // 无密钥也无已存密码时不弹认证，避免启动干扰
                continue
            }
            connect(conn) { _ in }
        }
    }

    // MARK: 辅助

    private func isMounted(at path: String) -> Bool {
        // 通过 statfs 判断挂载点是否与父目录处于同一文件系统
        var s = statfs()
        var p = statfs()
        guard statfs(path, &s) == 0, statfs((path as NSString).deletingLastPathComponent, &p) == 0 else {
            return false
        }
        return s.f_fsid.val.0 != p.f_fsid.val.0 || s.f_fsid.val.1 != p.f_fsid.val.1
    }

    private struct MountInfo {
        let from: String
        let type: String
    }

    /// 读取挂载点来源与文件系统类型（用于识别残留挂载）
    private func mountInfo(at path: String) -> MountInfo? {
        let res = RemoteRunner.run("/sbin/mount", args: [], timeout: 10)
        guard res.status == 0 else { return nil }
        let normalized = (path as NSString).standardizingPath
        for line in res.output.split(separator: "\n") {
            let text = String(line)
            guard let onRange = text.range(of: " on ") else { continue }
            let from = String(text[..<onRange.lowerBound])
            let rest = text[onRange.upperBound...]
            guard let paren = rest.firstIndex(of: "(") else { continue }
            let dir = String(rest[..<paren]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard (dir as NSString).standardizingPath == normalized else { continue }
            let type = rest[rest.index(after: paren)...].split(separator: ",").first.map(String.init) ?? ""
            return MountInfo(from: from, type: type)
        }
        return nil
    }

    /// macOS 上 umount 位于 /sbin/umount，而非 /usr/bin/umount
    private func unmount(at path: String) -> CommandResult {
        let res = RemoteRunner.run("/sbin/umount", args: [path], timeout: 20)
        if res.status != 0 {
            let forced = RemoteRunner.run("/sbin/umount", args: ["-f", path], timeout: 20)
            return forced.status == 0 ? forced : res
        }
        return res
    }

    private func findSSHFS() -> String? {
        for path in ["/usr/local/bin/sshfs", "/opt/homebrew/bin/sshfs", "/usr/bin/sshfs"] {
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    private func sshCommandOptions(_ conn: RemoteConnection) -> String {
        var opts = "ssh -p \(conn.effectivePort) -o ConnectTimeout=12 -o NumberOfPasswordPrompts=1 -o StrictHostKeyChecking=accept-new"
        if !conn.identityFile.isEmpty {
            opts += " -i '\(conn.identityFile.replacingOccurrences(of: "'", with: "'\\''"))'"
        }
        return opts
    }

    private func sshRemoteSpec(_ conn: RemoteConnection) -> String {
        let remote = conn.remotePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let escaped = remote.isEmpty ? "~" : remote.replacingOccurrences(of: " ", with: "\\ ")
        return "\(conn.username)@\(conn.host):\(escaped)"
    }

    private func smbEscape(_ value: String) -> String {
        var out = ""
        for ch in value {
            if "%;@:/?#[]\\".contains(ch) {
                for scalar in String(ch).unicodeScalars {
                    out += String(format: "%%%02X", scalar.value)
                }
            } else {
                out.append(ch)
            }
        }
        return out
    }

    private func remoteError(_ output: String, fallback: String) -> RemoteFailure {
        let lines = output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.lowercased().contains("password:") }
        let preferred = lines.first { line in
            let l = line.lowercased()
            return l.contains("permission denied") || l.contains("connection refused") ||
                   l.contains("timed out") || l.contains("no such file") ||
                   l.contains("authentication failed") || l.contains("invalid argument")
        }
        let message = preferred ?? lines.first ?? fallback
        if message.lowercased().contains("permission denied") {
            let hint = "认证失败：请检查用户名与密码，或确认服务器允许密码登录（也可改用 SSH 私钥）。".localized
            return RemoteFailure(message: hint + "\n" + message)
        }
        return RemoteFailure(message: message)
    }
}

import Foundation

/// 拖拽落点风险：用于悬停预览与松手前的安全确认
enum DropRisk: Equatable {
    case normal
    /// 系统目录或卷根（/System、/Library、/Applications、/usr 等）
    case systemDirectory
    /// 远程连接（SSH/rsync）的本地镜像目录：改动不会自动同步到服务器
    case remoteMirror(String)
    /// 压缩包卡片：内容位于只读缓存，不能作为落点
    case readOnlyArchive
    /// 搜索结果卡片：只读列表，不能作为落点
    case readOnlySearchCard

    var isWarning: Bool { self != .normal }

    var isRejected: Bool {
        switch self {
        case .readOnlyArchive, .readOnlySearchCard: return true
        default: return false
        }
    }
}

enum DropSafety {
    /// 移动或复制进这些目录会影响系统或其他应用
    private static let systemRoots: [String] = [
        "/System", "/Library", "/Applications", "/bin", "/sbin", "/usr",
        "/etc", "/private", "/var", "/opt", "/cores", "/dev"
    ]

    static func risk(for dest: URL) -> DropRisk {
        let path = dest.standardizedFileURL.path
        if path == "/" { return .systemDirectory }
        for root in systemRoots where path == root || path.hasPrefix(root + "/") {
            return .systemDirectory
        }
        if let conn = RemoteConnectionManager.shared.mirrorConnection(forPath: path) {
            let name = conn.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return .remoteMirror(name.isEmpty ? conn.addressLabel : name)
        }
        return .normal
    }

    /// 松手确认框中的风险说明（正常目标返回 nil）
    static func confirmNote(for risk: DropRisk) -> String? {
        switch risk {
        case .systemDirectory:
            return "注意：目标是系统目录，移动或改动其中的文件可能影响系统或其他应用，请确认后再继续。".localized
        case .remoteMirror(let name):
            return L10n.fmt("注意：目标是远程镜像“%@”，改动仅作用于本地镜像；需在侧栏右键该连接并选择「上传本地更改到服务器」后才会同步。", name)
        case .normal, .readOnlyArchive, .readOnlySearchCard:
            return nil
        }
    }
}

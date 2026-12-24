import AppKit

final class Store {
    static let shared = Store()

    private let supportDir: URL
    private let collectionFile: URL
    private let legacyFile: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        supportDir = base.appendingPathComponent("BranchCanvas", isDirectory: true)
        collectionFile = supportDir.appendingPathComponent("workspaces.json")
        legacyFile = supportDir.appendingPathComponent("workspace.json")
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
    }

    // MARK: - 多工作区持久化

    func loadCollection() -> WorkspaceCollection {
        if let data = try? Data(contentsOf: collectionFile),
           let col = try? JSONDecoder().decode(WorkspaceCollection.self, from: data),
           !col.workspaces.isEmpty {
            return col
        }
        // 迁移旧版单工作区文件
        if let data = try? Data(contentsOf: legacyFile),
           let ws = try? JSONDecoder().decode(Workspace.self, from: data) {
            return WorkspaceCollection(workspaces: [ws], activeIndex: 0)
        }
        return WorkspaceCollection(workspaces: [defaultWorkspace()], activeIndex: 0)
    }

    func saveCollection(_ collection: WorkspaceCollection) {
        guard let data = try? JSONEncoder().encode(collection) else { return }
        try? data.write(to: collectionFile, options: .atomic)
    }

    private func defaultWorkspace() -> Workspace {
        var ws = Workspace()
        ws.nodes = [CanvasNode(path: NSHomeDirectory(), x: 80, y: 120, colorIndex: 0, parentID: nil)]
        return ws
    }

    // MARK: - 目录读取与排序

    func entries(in path: String, sortField: SortField = .date, ascending: Bool = false) -> [FileEntry] {
        let url = URL(fileURLWithPath: path)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.localizedNameKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var list = urls.map { FileEntry(url: $0) }
        list.sort { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            switch sortField {
            case .name:
                let r = a.name.localizedCaseInsensitiveCompare(b.name)
                return ascending ? r == .orderedAscending : r == .orderedDescending
            case .size:
                let sa = a.size ?? 0, sb = b.size ?? 0
                return ascending ? sa < sb : sa > sb
            case .date:
                let da = a.modified ?? .distantPast, db = b.modified ?? .distantPast
                return ascending ? da < db : da > db
            }
        }
        return list
    }

    func directorySize(_ path: String) -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        guard let subpaths = try? fm.subpathsOfDirectory(atPath: path) else { return 0 }
        for sub in subpaths {
            let full = (path as NSString).appendingPathComponent(sub)
            if let attrs = try? fm.attributesOfItem(atPath: full),
               let size = (attrs[.size] as? NSNumber)?.int64Value {
                total += size
            }
        }
        return total
    }

    // MARK: - 文件操作

    @discardableResult
    func uniqueDestination(for src: URL, in directory: URL) -> URL {
        let base = src.deletingPathExtension().lastPathComponent
        let ext = src.pathExtension
        let candidate = { (suffix: String) -> URL in
            let name = ext.isEmpty ? base + suffix : base + suffix + "." + ext
            return directory.appendingPathComponent(name)
        }
        if !FileManager.default.fileExists(atPath: candidate("").path) { return candidate("") }
        for i in 2...9999 {
            let url = candidate(" 副本\(i == 2 ? "" : " \(i)")")
            if !FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return candidate(" 副本")
    }

    func move(urls: [URL], into directory: URL) -> [(URL, Error)] {
        var failures: [(URL, Error)] = []
        let fm = FileManager.default
        for url in urls {
            if url.deletingLastPathComponent().path == directory.path { continue }
            let dest = uniqueDestination(for: url, in: directory)
            do {
                try fm.moveItem(at: url, to: dest)
                OperationLog.shared.record(.move, sources: [url], destination: dest)
            } catch {
                failures.append((url, error))
                OperationLog.shared.record(.move, sources: [url], destination: dest, succeeded: false)
            }
        }
        return failures
    }

    func copy(urls: [URL], into directory: URL) -> [(URL, Error)] {
        var failures: [(URL, Error)] = []
        let fm = FileManager.default
        for url in urls {
            let dest = uniqueDestination(for: url, in: directory)
            do {
                try fm.copyItem(at: url, to: dest)
                OperationLog.shared.record(.copy, sources: [url], destination: dest)
            } catch {
                failures.append((url, error))
                OperationLog.shared.record(.copy, sources: [url], destination: dest, succeeded: false)
            }
        }
        return failures
    }

    func createFolder(in directory: URL, named name: String = "未命名文件夹") -> URL? {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(name)
        var i = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(name) \(i)")
            i += 1
        }
        do {
            try fm.createDirectory(at: candidate, withIntermediateDirectories: false)
            OperationLog.shared.record(.createFolder, sources: [candidate], destination: candidate)
            return candidate
        } catch {
            OperationLog.shared.record(.createFolder, sources: [candidate], destination: candidate, succeeded: false)
            return nil
        }
    }

    func rename(_ url: URL, to newName: String) -> Bool {
        guard !newName.isEmpty, newName != "/" else { return false }
        let dest = url.deletingLastPathComponent().appendingPathComponent(newName)
        guard dest.path != url.path else { return true }
        guard !FileManager.default.fileExists(atPath: dest.path) else {
            OperationLog.shared.record(.rename, sources: [url], destination: dest, succeeded: false)
            return false
        }
        do {
            try FileManager.default.moveItem(at: url, to: dest)
            OperationLog.shared.record(.rename, sources: [url], destination: dest)
            return true
        } catch {
            OperationLog.shared.record(.rename, sources: [url], destination: dest, succeeded: false)
            return false
        }
    }

    func trash(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return true }
        let fm = FileManager.default
        var allOK = true
        for url in urls {
            do {
                // 同步移入废纸篓，保证返回时文件已从原目录消失
                try fm.trashItem(at: url, resultingItemURL: nil)
                OperationLog.shared.record(.trash, sources: [url])
            } catch {
                allOK = false
                // 个别卷不支持 trashItem 时交给系统废纸篓
                NSWorkspace.shared.recycle([url])
                OperationLog.shared.record(.trash, sources: [url])
            }
        }
        return allOK
    }

    // MARK: - 搜索

    struct SearchHit {
        let url: URL
        let nodeID: UUID
        let name: String
    }

    func search(query: String, in nodes: [CanvasNode]) -> [SearchHit] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        var hits: [SearchHit] = []
        for node in nodes {
            for entry in entries(in: node.path) {
                if entry.name.lowercased().contains(q) {
                    hits.append(SearchHit(url: entry.url, nodeID: node.id, name: entry.name))
                }
            }
        }
        return hits
    }
}

import AppKit

final class Store {
    static let shared = Store()

    private let supportDir: URL
    private let collectionFile: URL
    private let legacyFile: URL
    private(set) var currentCollection: WorkspaceCollection?

    /// 右键「新建」菜单读取的当前模板配置
    var newFileTemplates: [NewFileTemplate] { currentCollection?.newFileTemplates ?? NewFileTemplate.defaults }
    var newFileNameRule: String { currentCollection?.newFileNameRule ?? "$name $date(yyyyMMdd)" }
    var newFolderNameRule: String { currentCollection?.newFolderNameRule ?? "未命名文件夹" }
    var newFileMenuShowsIcons: Bool { currentCollection?.newFileMenuShowsIcons ?? true }
    var newFileMenuExpanded: Bool { currentCollection?.newFileMenuExpanded ?? false }
    /// 卡片列表与搜索是否包含隐藏文件；由工具栏按钮切换并同步自 workspaces.json
    var showsHiddenFiles: Bool = false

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
            currentCollection = col
            return col
        }
        // 迁移旧版单工作区文件
        if let data = try? Data(contentsOf: legacyFile),
           let ws = try? JSONDecoder().decode(Workspace.self, from: data) {
            let col = WorkspaceCollection(workspaces: [ws], activeIndex: 0)
            currentCollection = col
            return col
        }
        let col = WorkspaceCollection(workspaces: [defaultWorkspace()], activeIndex: 0)
        currentCollection = col
        return col
    }

    func saveCollection(_ collection: WorkspaceCollection) {
        currentCollection = collection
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
        let options: FileManager.DirectoryEnumerationOptions = showsHiddenFiles ? [] : [.skipsHiddenFiles]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.localizedNameKey],
            options: options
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
            let url = candidate(L10n.fmt(" 副本%@", String(i == 2 ? "" : " \(i)")))
            if !FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return candidate(" 副本".localized)
    }

    // MARK: - 撤销 / 重做底层原语

    /// 移动单个项目，目标冲突时自动改名；返回实际路径迁移供画布同步
    @discardableResult
    func applyMove(from src: URL, to dst: URL) -> UndoResult {
        let fm = FileManager.default
        guard fm.fileExists(atPath: src.path) else {
            return UndoResult(errors: [L10n.fmt("“%@”已不在原位置，无法移动。", String(src.lastPathComponent))])
        }
        let parent = dst.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        } catch {
            return UndoResult(errors: [L10n.fmt("无法创建目标目录“%@”：%@", String(parent.path), String(error.localizedDescription))])
        }
        let actual = fm.fileExists(atPath: dst.path)
            ? uniqueDestination(for: src, in: parent)
            : dst
        do {
            try fm.moveItem(at: src, to: actual)
            return UndoResult(relocations: [(src.path, actual.path)])
        } catch {
            return UndoResult(errors: [L10n.fmt("无法移动“%@”：%@", String(src.lastPathComponent), String(error.localizedDescription))])
        }
    }

    /// 将新建/复制出的项目移入废纸篓，返回废纸篓中的实际位置供重做使用
    func applyTrashCreated(_ url: URL) -> (UndoResult, URL?) {
        var resulting: NSURL?
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
            return (UndoResult(), resulting as URL?)
        } catch {
            return (UndoResult(errors: [L10n.fmt("无法移除“%@”：%@", String(url.lastPathComponent), String(error.localizedDescription))]), nil)
        }
    }

    func move(urls: [URL], into directory: URL) -> [(URL, Error)] {
        guard !urls.isEmpty else { return [] }
        var failures: [(URL, Error)] = []
        let fm = FileManager.default
        var moved = 0
        OperationProgressCenter.shared.begin()
        for (index, url) in urls.enumerated() {
            if url.deletingLastPathComponent().path == directory.path { continue }
            OperationProgressCenter.shared.step(.move, index: index + 1, total: urls.count, name: url.lastPathComponent)
            let dest = uniqueDestination(for: url, in: directory)
            do {
                try fm.moveItem(at: url, to: dest)
                moved += 1
                OperationLog.shared.record(.move, sources: [url], destination: dest)
                var backURL = url
                UndoStack.shared.push(UndoEntry(
                    label: L10n.fmt("移动“%@”", String(url.lastPathComponent)),
                    undo: {
                        let r = Store.shared.applyMove(from: dest, to: backURL)
                        if let reloc = r.relocations.first { backURL = URL(fileURLWithPath: reloc.to) }
                        return r
                    },
                    redo: { Store.shared.applyMove(from: backURL, to: dest) }
                ))
            } catch {
                failures.append((url, error))
                OperationLog.shared.record(.move, sources: [url], destination: dest, succeeded: false)
            }
            FolderSizeCache.shared.invalidate(url.deletingLastPathComponent().path)
        }
        FolderSizeCache.shared.invalidate(directory.path)
        OperationProgressCenter.shared.finish(.move, succeeded: moved, failed: failures.count,
                                              singleName: urls.count == 1 ? urls[0].lastPathComponent : nil)
        return failures
    }

    /// 批量移动：整批压入一次撤销/重做，供「待放置」卡片一次性放置使用
    @discardableResult
    func moveBatch(urls: [URL], into directory: URL,
                   onUndo: (() -> Void)? = nil, onRedo: (() -> Void)? = nil)
        -> (failures: [(URL, Error)], relocations: [(from: String, to: String)]) {
        var failures: [(URL, Error)] = []
        var pairs: [(from: URL, to: URL)] = []
        let fm = FileManager.default
        guard !urls.isEmpty else { return (failures, []) }
        OperationProgressCenter.shared.begin()
        for (index, url) in urls.enumerated() {
            if url.deletingLastPathComponent().path == directory.path { continue }
            OperationProgressCenter.shared.step(.move, index: index + 1, total: urls.count, name: url.lastPathComponent)
            let dest = uniqueDestination(for: url, in: directory)
            do {
                try fm.moveItem(at: url, to: dest)
                OperationLog.shared.record(.move, sources: [url], destination: dest)
                pairs.append((url, dest))
                FolderSizeCache.shared.invalidate(url.deletingLastPathComponent().path)
            } catch {
                failures.append((url, error))
                OperationLog.shared.record(.move, sources: [url], destination: dest, succeeded: false)
            }
        }
        FolderSizeCache.shared.invalidate(directory.path)
        OperationProgressCenter.shared.finish(.move, succeeded: pairs.count, failed: failures.count,
                                              singleName: urls.count == 1 ? urls[0].lastPathComponent : nil)
        if !pairs.isEmpty {
            let label = L10n.fmt("批量放置 %@ 项", String(pairs.count))
            UndoStack.shared.push(UndoEntry(
                label: label,
                undo: {
                    var result = UndoResult()
                    for p in pairs.reversed() {
                        let r = Store.shared.applyMove(from: p.to, to: p.from)
                        result.errors.append(contentsOf: r.errors)
                        result.relocations.append(contentsOf: r.relocations)
                    }
                    onUndo?()
                    return result
                },
                redo: {
                    var result = UndoResult()
                    for p in pairs {
                        let r = Store.shared.applyMove(from: p.from, to: p.to)
                        result.errors.append(contentsOf: r.errors)
                        result.relocations.append(contentsOf: r.relocations)
                    }
                    onRedo?()
                    return result
                }
            ))
        }
        return (failures, pairs.map { ($0.from.path, $0.to.path) })
    }

    func copy(urls: [URL], into directory: URL) -> [(URL, Error)] {
        guard !urls.isEmpty else { return [] }
        var failures: [(URL, Error)] = []
        let fm = FileManager.default
        OperationProgressCenter.shared.begin()
        for (index, url) in urls.enumerated() {
            OperationProgressCenter.shared.step(.copy, index: index + 1, total: urls.count, name: url.lastPathComponent)
            let dest = uniqueDestination(for: url, in: directory)
            do {
                try fm.copyItem(at: url, to: dest)
                OperationLog.shared.record(.copy, sources: [url], destination: dest)
                pushRemovalUndo(label: L10n.fmt("复制“%@”", String(url.lastPathComponent)), created: dest)
            } catch {
                failures.append((url, error))
                OperationLog.shared.record(.copy, sources: [url], destination: dest, succeeded: false)
            }
        }
        FolderSizeCache.shared.invalidate(directory.path)
        OperationProgressCenter.shared.finish(.copy, succeeded: urls.count - failures.count, failed: failures.count,
                                              singleName: urls.count == 1 ? urls[0].lastPathComponent : nil)
        return failures
    }

    func createFolder(in directory: URL, named name: String? = nil) -> URL? {
        let fm = FileManager.default
        let folderName: String
        if let name {
            folderName = name
        } else {
            let rule = newFolderNameRule.isEmpty ? "未命名文件夹".localized : newFolderNameRule
            folderName = NewFileNameResolver.makeUniqueFileName(
                rule: rule, templateName: "未命名文件夹".localized, ext: "", directory: directory)
        }
        var candidate = directory.appendingPathComponent(folderName)
        var i = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(folderName) \(i)")
            i += 1
        }
        do {
            try fm.createDirectory(at: candidate, withIntermediateDirectories: false)
            OperationLog.shared.record(.createFolder, sources: [candidate], destination: candidate)
            pushRemovalUndo(label: L10n.fmt("新建文件夹“%@”", String(candidate.lastPathComponent)), created: candidate)
            return candidate
        } catch {
            OperationLog.shared.record(.createFolder, sources: [candidate], destination: candidate, succeeded: false)
            return nil
        }
    }

    /// 按模板与命名规则新建文件，写入模板内容并纳入撤销与操作记录
    @discardableResult
    func createFile(in directory: URL, template: NewFileTemplate) -> URL? {
        let ext = template.ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let rule = template.nameRule.isEmpty ? newFileNameRule : template.nameRule
        let fileName = NewFileNameResolver.makeUniqueFileName(
            rule: rule, templateName: template.displayName, ext: ext, directory: directory)
        let dest = directory.appendingPathComponent(fileName)
        let context = NewFileNameResolver.Context(
            templateName: template.displayName, ext: ext, directory: directory, rule: rule, sequence: nil)
        let data = template.contentData(context: context)
        do {
            try data.write(to: dest)
            OperationLog.shared.record(.createFile, sources: [dest], destination: dest)
            pushRemovalUndo(label: L10n.fmt("新建文件“%@”", fileName), created: dest)
            return dest
        } catch {
            OperationLog.shared.record(.createFile, sources: [dest], destination: dest, succeeded: false)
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
            var backURL = url
            UndoStack.shared.push(UndoEntry(
                label: L10n.fmt("重命名“%@”", String(url.lastPathComponent)),
                undo: {
                    let r = Store.shared.applyMove(from: dest, to: backURL)
                    if let reloc = r.relocations.first { backURL = URL(fileURLWithPath: reloc.to) }
                    return r
                },
                redo: { Store.shared.applyMove(from: backURL, to: dest) }
            ))
            return true
        } catch {
            OperationLog.shared.record(.rename, sources: [url], destination: dest, succeeded: false)
            return false
        }
    }

    /// 批量重命名：整批压入一次撤销/重做，冲突或无效名称跳过并返回失败原因
    struct RenameChange {
        let from: URL
        let to: URL
    }

    @discardableResult
    func batchRename(_ pairs: [(url: URL, newName: String)]) -> (changes: [RenameChange], failures: [String]) {
        var changes: [RenameChange] = []
        var failures: [String] = []
        let fm = FileManager.default
        for pair in pairs {
            let name = pair.newName.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || name == "." || name == ".." || name.contains("/") {
                failures.append(L10n.fmt("“%@”的新名称无效。", String(pair.url.lastPathComponent)))
                continue
            }
            let dest = pair.url.deletingLastPathComponent().appendingPathComponent(name)
            guard dest.path != pair.url.path else { continue }
            guard !fm.fileExists(atPath: dest.path) else {
                failures.append(L10n.fmt("“%@”已存在，已跳过。", String(name)))
                OperationLog.shared.record(.rename, sources: [pair.url], destination: dest, succeeded: false)
                continue
            }
            do {
                try fm.moveItem(at: pair.url, to: dest)
                changes.append(RenameChange(from: pair.url, to: dest))
                OperationLog.shared.record(.rename, sources: [pair.url], destination: dest)
            } catch {
                failures.append(L10n.fmt("“%@”重命名失败：%@", String(pair.url.lastPathComponent), String(error.localizedDescription)))
                OperationLog.shared.record(.rename, sources: [pair.url], destination: dest, succeeded: false)
            }
        }
        if !changes.isEmpty {
            let label = L10n.fmt("批量重命名 %@ 项", String(changes.count))
            UndoStack.shared.push(UndoEntry(
                label: label,
                undo: {
                    for c in changes.reversed() {
                        _ = Store.shared.applyMove(from: c.to, to: c.from)
                    }
                    return UndoResult()
                },
                redo: {
                    for c in changes {
                        _ = Store.shared.applyMove(from: c.from, to: c.to)
                    }
                    return UndoResult()
                }
            ))
        }
        return (changes, failures)
    }

    func trash(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return true }
        let fm = FileManager.default
        var allOK = true
        OperationProgressCenter.shared.begin()
        for (index, url) in urls.enumerated() {
            OperationProgressCenter.shared.step(.trash, index: index + 1, total: urls.count, name: url.lastPathComponent)
            var resulting: NSURL?
            do {
                // 同步移入废纸篓，保证返回时文件已从原目录消失
                try fm.trashItem(at: url, resultingItemURL: &resulting)
                OperationLog.shared.record(.trash, sources: [url])
                pushTrashUndo(label: L10n.fmt("移到废纸篓“%@”", String(url.lastPathComponent)), original: url, trashed: resulting as URL?)
            } catch {
                allOK = false
                // 个别卷不支持 trashItem 时交给系统废纸篓
                NSWorkspace.shared.recycle([url])
                OperationLog.shared.record(.trash, sources: [url])
            }
            FolderSizeCache.shared.invalidate(url.deletingLastPathComponent().path)
        }
        OperationProgressCenter.shared.finish(.trash, succeeded: urls.count, failed: 0,
                                              singleName: urls.count == 1 ? urls[0].lastPathComponent : nil)
        return allOK
    }

    /// 复制与新建的逆操作：把创建的项目移入废纸篓，重做时再从废纸篓移回
    private func pushRemovalUndo(label: String, created: URL) {
        var trashed: URL?
        UndoStack.shared.push(UndoEntry(
            label: label,
            undo: {
                let (result, dst) = Store.shared.applyTrashCreated(created)
                trashed = dst
                return result
            },
            redo: {
                guard let t = trashed else {
                    return UndoResult(errors: ["无法重做：已移除的项目不在废纸篓中。".localized])
                }
                return Store.shared.applyMove(from: t, to: created)
            }
        ))
    }

    /// 废纸篓操作的逆操作：从废纸篓移回原位置
    private func pushTrashUndo(label: String, original: URL, trashed: URL?) {
        var trashedURL = trashed
        UndoStack.shared.push(UndoEntry(
            label: label,
            undo: {
                guard let t = trashedURL else {
                    return UndoResult(errors: ["无法撤销：未获取到废纸篓中的项目位置，请从废纸篓手动还原。".localized])
                }
                return Store.shared.applyMove(from: t, to: original)
            },
            redo: {
                let (result, dst) = Store.shared.applyTrashCreated(original)
                trashedURL = dst
                return result
            }
        ))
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

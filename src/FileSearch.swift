import AppKit
import UniformTypeIdentifiers

// MARK: - 搜索范围与结果

enum FileSearchScope: String, CaseIterable {
    case currentCard = "当前卡片"
    case openCards = "已打开目录"
    case wholeDisk = "全盘 Spotlight"
}

struct FileSearchHit {
    let url: URL
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64?
    let modified: Date?
    let score: Int
    let highlight: NSRange?
}

/// 解析后的查询条件，借鉴 oil-find / everythingByMdfind 的检索语法
struct FileSearchParsed {
    var terms: [String] = []
    var excluded: [String] = []
    var extensions: Set<String> = []
    var kinds: Set<String> = []
    var tags: [String] = []
    var minSize: Int64?
    var maxSize: Int64?
    var minDate: Date?
    var foldersOnly = false
    var filesOnly = false

    var isEmpty: Bool {
        terms.isEmpty && excluded.isEmpty && extensions.isEmpty && kinds.isEmpty && tags.isEmpty
            && minSize == nil && maxSize == nil && minDate == nil && !foldersOnly && !filesOnly
    }
}

// MARK: - 查询解析

enum FileSearchParser {
    static func parse(_ raw: String) -> FileSearchParsed {
        var out = FileSearchParsed()
        let tokens = tokenize(raw)
        for token in tokens {
            var body = token
            var negated = false
            if body.hasPrefix("-") || body.hasPrefix("!") {
                negated = true
                body.removeFirst()
            }
            guard !body.isEmpty else { continue }

            if let colon = body.firstIndex(of: ":"), colon > body.startIndex {
                let key = String(body[..<colon]).lowercased()
                let value = String(body[body.index(after: colon)...])
                switch key {
                case "ext":
                    let parts = value.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "，" })
                        .map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    if !parts.isEmpty {
                        out.extensions.formUnion(parts)
                        continue
                    }
                case "kind":
                    let parts = value.split(whereSeparator: { $0 == "," || $0 == "|" || $0 == "，" })
                        .map { $0.lowercased() }
                    let valid = Set(["image", "doc", "video", "audio", "archive", "app", "folder", "code"])
                    let hits = parts.filter { valid.contains($0) }
                    if !hits.isEmpty {
                        out.kinds.formUnion(hits)
                        continue
                    }
                case "size":
                    if let (lo, hi) = parseSize(value) {
                        out.minSize = lo
                        out.maxSize = hi
                        continue
                    }
                case "dm":
                    if let date = parseDate(value) {
                        out.minDate = date
                        continue
                    }
                case "file":
                    out.filesOnly = true
                    if !value.isEmpty {
                        if negated { out.excluded.append(value.lowercased()) } else { out.terms.append(value.lowercased()) }
                    }
                    continue
                case "folder":
                    out.foldersOnly = true
                    if !value.isEmpty {
                        if negated { out.excluded.append(value.lowercased()) } else { out.terms.append(value.lowercased()) }
                    }
                    continue
                case "tag", "tags":
                    if !value.isEmpty { out.tags.append(value.lowercased()) }
                    continue
                case "name", "case":
                    if !value.isEmpty {
                        if negated { out.excluded.append(value.lowercased()) } else { out.terms.append(value.lowercased()) }
                    }
                    continue
                default:
                    break
                }
            }
            if negated { out.excluded.append(body.lowercased()) } else { out.terms.append(body.lowercased()) }
        }
        return out
    }

    private static func tokenize(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuote = false
        for ch in text {
            if ch == "\"" {
                inQuote.toggle()
                continue
            }
            if !inQuote && ch.isWhitespace {
                if !current.isEmpty { result.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private static func parseBytes(_ s: String) -> Int64? {
        let t = s.lowercased().trimmingCharacters(in: .whitespaces)
        let suffixes: [(String, Double)] = [("gb", 1_000_000_000), ("mb", 1_000_000), ("kb", 1_000), ("b", 1)]
        var multiplier: Double = 1
        var number = t
        for (suffix, m) in suffixes where t.hasSuffix(suffix) {
            multiplier = m
            number = String(t.dropLast(suffix.count))
            break
        }
        guard let d = Double(number), d >= 0, d.isFinite else { return nil }
        return Int64((d * multiplier).rounded(.towardZero))
    }

    private static func parseSize(_ s: String) -> (Int64?, Int64?)? {
        let t = s.lowercased()
        if t.hasPrefix(">"), let n = parseBytes(String(t.dropFirst())) { return (n + 1, nil) }
        if t.hasPrefix("<"), let n = parseBytes(String(t.dropFirst())) { return (nil, max(0, n - 1)) }
        if let r = t.range(of: ".."), let a = parseBytes(String(t[..<r.lowerBound])), let b = parseBytes(String(t[r.upperBound...])) {
            return (min(a, b), max(a, b))
        }
        if let n = parseBytes(t) { return (n, n) }
        return nil
    }

    private static func parseDate(_ s: String) -> Date? {
        let t = s.lowercased()
        let cal = Calendar.current
        let now = Date()
        switch t {
        case "today": return cal.startOfDay(for: now)
        case "yesterday": return cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))
        case "week": return cal.dateInterval(of: .weekOfYear, for: now)?.start
        case "month": return cal.dateInterval(of: .month, for: now)?.start
        case "year": return cal.dateInterval(of: .year, for: now)?.start
        default: break
        }
        if let unit = t.last, ["h", "d", "w", "m"].contains(unit), let n = Int(t.dropLast()), n >= 0 {
            let seconds = n * (unit == "h" ? 3600 : unit == "d" ? 86400 : unit == "w" ? 604800 : 2592000)
            return now.addingTimeInterval(-TimeInterval(seconds))
        }
        let parts = t.split(separator: "-").compactMap { Int($0) }
        var c = DateComponents()
        if parts.count >= 1 { c.year = parts[0] }
        if parts.count >= 2 { c.month = parts[1] }
        if parts.count >= 3 { c.day = parts[2] }
        return cal.date(from: c)
    }
}

// MARK: - 检索引擎

final class FileSearchEngine {
    static let shared = FileSearchEngine()

    private var generation: UInt64 = 0
    private var activeProcess: Process?
    private let workQueue = DispatchQueue(label: "local.zhige.search", qos: .userInitiated, attributes: .concurrent)

    func cancel() {
        generation &+= 1
        if let p = activeProcess {
            if p.isRunning { p.terminate() }
            activeProcess = nil
        }
    }

    /// 统一检索入口，结果通过 completion 回到主线程
    func search(query raw: String,
                scope: FileSearchScope,
                roots: [URL],
                includeContent: Bool = false,
                cancelPrevious: Bool = true,
                completion: @escaping ([FileSearchHit], TimeInterval) -> Void) {
        if cancelPrevious { cancel() }
        let gen = generation
        let started = Date()
        let parsed = FileSearchParser.parse(raw)
        guard !parsed.isEmpty else {
            DispatchQueue.main.async { completion([], 0) }
            return
        }

        if scope == .wholeDisk {
            spotlightSearch(parsed: parsed, includeContent: includeContent, generation: gen, started: started, completion: completion)
        } else {
            directorySearch(parsed: parsed, roots: roots, includeContent: includeContent, generation: gen, started: started, completion: completion)
        }
    }

    // MARK: Spotlight 全盘检索（基于系统 mdfind，参考 everythingByMdfind）

    private func spotlightSearch(parsed: FileSearchParsed,
                                 includeContent: Bool,
                                 generation: UInt64,
                                 started: Date,
                                 completion: @escaping ([FileSearchHit], TimeInterval) -> Void) {
        let expr = spotlightExpression(parsed: parsed, includeContent: includeContent)
        guard !expr.isEmpty else {
            DispatchQueue.main.async { completion([], 0) }
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        var args = ["-0"]
        for scope in spotlightScopes() { args += ["-onlyin", scope.path] }
        args.append(expr)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        activeProcess = process

        let lock = NSLock()
        var buffer = Data()
        var paths: [String] = []
        var finished = false

        func deliver(terminate: Bool) {
            guard generation == self.generation else { return }
            if terminate && process.isRunning { process.terminate() }
            if terminate && self.activeProcess === process { self.activeProcess = nil }
            let snapshot: [String] = lock.withLock { paths }
            let hits = self.rank(paths: snapshot, parsed: parsed)
            DispatchQueue.main.async {
                guard generation == self.generation else { return }
                completion(hits, Date().timeIntervalSince(started))
            }
        }

        let readHandle = pipe.fileHandleForReading
        readHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            lock.withLock {
                buffer.append(chunk)
                while let zero = buffer.firstIndex(of: 0) {
                    let part = buffer.prefix(upTo: zero)
                    if let s = String(data: part, encoding: .utf8), !s.isEmpty { paths.append(s) }
                    buffer.removeSubrange(...zero)
                }
            }
        }
        process.terminationHandler = { _ in
            readHandle.readabilityHandler = nil
            lock.withLock {
                if !buffer.isEmpty, let s = String(data: buffer, encoding: .utf8), !s.isEmpty { paths.append(s) }
                buffer.removeAll()
                finished = true
            }
            deliver(terminate: false)
        }
        do {
            try process.run()
        } catch {
            activeProcess = nil
            DispatchQueue.main.async { completion([], 0) }
            return
        }
        // 有部分结果时先展示，mdfind 结束后再交付完整结果，不按时间或数量截断
        workQueue.asyncAfter(deadline: .now() + 0.45) {
            let done = lock.withLock { finished }
            let arrived = lock.withLock { !paths.isEmpty }
            if !done && arrived && generation == self.generation { deliver(terminate: false) }
        }
    }

    private func spotlightExpression(parsed: FileSearchParsed, includeContent: Bool) -> String {
        var clauses: [String] = []
        for term in parsed.terms {
            let pattern = spotlightPattern(term)
            // 文件名与所在目录名均做全文子串匹配，不局限于开头
            var subs = ["kMDItemFSName == \"\(pattern)\"", "kMDItemPath == \"\(pattern)\""]
            if includeContent { subs.append("kMDItemTextContent == \"\(pattern)\"") }
            clauses.append("(\(subs.joined(separator: " || ")))")
        }
        for ex in parsed.excluded {
            clauses.append("!(kMDItemFSName == \"\(spotlightPattern(ex))\")")
        }
        if !parsed.extensions.isEmpty {
            let subs = parsed.extensions.map { "kMDItemFSName == \"*.\($0)\"" }
            clauses.append("(\(subs.joined(separator: " || ")))")
        }
        if !parsed.kinds.isEmpty {
            let subs = parsed.kinds.flatMap { kindExpressions($0) }
            if !subs.isEmpty { clauses.append("(\(subs.joined(separator: " || ")))") }
        }
        for tag in parsed.tags {
            let escaped = tag.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            clauses.append("kMDItemUserTags == \"\(escaped)\"")
        }
        if let lo = parsed.minSize { clauses.append("kMDItemFSSize >= \(lo)") }
        if let hi = parsed.maxSize { clauses.append("kMDItemFSSize <= \(hi)") }
        if let date = parsed.minDate {
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd"
            clauses.append("kMDItemContentModificationDate >= \"\(fmt.string(from: date))\"")
        }
        if parsed.foldersOnly { clauses.append("kMDItemContentType == \"public.folder\"") }
        return clauses.joined(separator: " && ")
    }

    private func spotlightPattern(_ term: String) -> String {
        let escaped = term.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        if escaped.contains("*") || escaped.contains("?") { return escaped }
        return "*\(escaped)*"
    }

    private func spotlightScopes() -> [URL] {
        var scopes = [URL(fileURLWithPath: NSHomeDirectory())]
        if let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) {
            for url in volumes where url.path != "/" && !url.path.hasPrefix("/System") {
                if !scopes.contains(where: { $0.path == url.path }) { scopes.append(url) }
            }
        }
        return scopes
    }

    private func kindExpressions(_ kind: String) -> [String] {
        switch kind {
        case "image": return ["kMDItemContentTypeTree == \"public.image\""]
        case "video": return ["kMDItemContentTypeTree == \"public.movie\""]
        case "audio": return ["kMDItemContentTypeTree == \"public.audio\""]
        case "archive": return ["kMDItemContentTypeTree == \"public.archive\""]
        case "doc": return ["kMDItemContentTypeTree == \"public.text\"", "kMDItemContentType == \"com.adobe.pdf\""]
        case "app": return ["kMDItemContentType == \"com.apple.application-bundle\""]
        case "folder": return ["kMDItemContentType == \"public.folder\""]
        case "code": return ["kMDItemFSName == \"*.swift\"", "kMDItemFSName == \"*.py\"", "kMDItemFSName == \"*.js\"", "kMDItemFSName == \"*.ts\"", "kMDItemFSName == \"*.c\"", "kMDItemFSName == \"*.h\"", "kMDItemFSName == \"*.json\""]
        default: return []
        }
    }

    private func rank(paths: [String], parsed: FileSearchParsed) -> [FileSearchHit] {
        let keys: Set<URLResourceKey> = [.nameKey, .fileSizeKey, .contentModificationDateKey, .isDirectoryKey]
        var hits: [FileSearchHit] = []
        for path in paths {
            let url = URL(fileURLWithPath: path)
            let values = try? url.resourceValues(forKeys: keys)
            let name = values?.name ?? (path as NSString).lastPathComponent
            guard let hit = score(url: url, name: name, path: path, isDirectory: values?.isDirectory ?? false,
                                  size: (values?.fileSize).map { Int64($0) },
                                  modified: values?.contentModificationDate, parsed: parsed) else { continue }
            hits.append(hit)
        }
        return finalize(hits)
    }

    // MARK: 目录递归检索（当前卡片 / 已打开目录）

    private func directorySearch(parsed: FileSearchParsed,
                                 roots: [URL],
                                 includeContent: Bool,
                                 generation: UInt64,
                                 started: Date,
                                 completion: @escaping ([FileSearchHit], TimeInterval) -> Void) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.nameKey, .fileSizeKey, .contentModificationDateKey, .isDirectoryKey]
        workQueue.async { [weak self] in
            guard let self = self else { return }
            var hits: [FileSearchHit] = []
            for root in roots {
                if generation != self.generation { return }
                guard fm.fileExists(atPath: root.path) else { continue }
                // 根目录自身也参与匹配
                if let scored = self.score(url: root, name: root.lastPathComponent, path: root.path,
                                           isDirectory: true, size: nil, modified: nil, parsed: parsed) {
                    hits.append(scored)
                }
                var enumOptions: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
                if !Store.shared.showsHiddenFiles { enumOptions.insert(.skipsHiddenFiles) }
                guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                                     options: enumOptions,
                                                     errorHandler: nil) else { continue }
                for case let url as URL in enumerator {
                    if generation != self.generation { return }
                    let values = try? url.resourceValues(forKeys: Set(keys))
                    let isDir = values?.isDirectory ?? false
                    let name = values?.name ?? url.lastPathComponent
                    let size = (values?.fileSize).map { Int64($0) }
                    var hit = self.score(url: url, name: name, path: url.path, isDirectory: isDir,
                                         size: size, modified: values?.contentModificationDate, parsed: parsed)
                    // 内容检索：仅对体积较小的文本类文件做扫描
                    if hit == nil && includeContent && !isDir,
                       let s = size, s > 0, s < 512_000, self.isTextLike(url) {
                        if let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                           let text = String(data: data.prefix(200_000), encoding: .utf8)?.lowercased(),
                           parsed.terms.allSatisfy({ text.contains($0) }) {
                            hit = FileSearchHit(url: url, name: name, path: url.path, isDirectory: false,
                                                size: size, modified: values?.contentModificationDate,
                                                score: 60, highlight: nil)
                        }
                    }
                    if let hit = hit { hits.append(hit) }
                    // 目录自身的过滤在 score 中完成，此处无需手动 skipDescendants
                }
            }
            let final = self.finalize(hits)
            DispatchQueue.main.async {
                guard generation == self.generation else { return }
                completion(final, Date().timeIntervalSince(started))
            }
        }
    }

    private func isTextLike(_ url: URL) -> Bool {
        let exts: Set<String> = ["txt", "md", "json", "swift", "py", "js", "ts", "html", "css", "xml", "csv", "log", "yaml", "yml", "sh", "objc", "cpp", "c", "h", "rtf"]
        return exts.contains(url.pathExtension.lowercased())
    }

    // MARK: 条件判定与相关度评分

    private func score(url: URL, name: String, path: String, isDirectory: Bool,
                       size: Int64?, modified: Date?, parsed: FileSearchParsed) -> FileSearchHit? {
        if parsed.foldersOnly && !isDirectory { return nil }
        if parsed.filesOnly && isDirectory { return nil }
        if !parsed.extensions.isEmpty {
            let ext = url.pathExtension.lowercased()
            guard parsed.extensions.contains(ext) else { return nil }
        }
        if !parsed.kinds.isEmpty {
            guard matchesKind(url: url, isDirectory: isDirectory, kinds: parsed.kinds) else { return nil }
        }
        if let lo = parsed.minSize, (size ?? 0) < lo { return nil }
        if let hi = parsed.maxSize, (size ?? 0) > hi { return nil }
        if let date = parsed.minDate, let m = modified, m < date { return nil }

        let lowerName = name.lowercased()
        let lowerPath = path.lowercased()
        for bad in parsed.excluded {
            if lowerName.contains(bad) || lowerPath.contains("/\(bad)/") { return nil }
        }
        if !parsed.tags.isEmpty {
            let names = FinderColors.tagNames(for: url).map { $0.lowercased() }
            guard parsed.tags.allSatisfy({ wanted in names.contains { $0 == wanted || $0.contains(wanted) } }) else {
                return nil
            }
        }
        guard !parsed.terms.isEmpty else {
            return FileSearchHit(url: url, name: name, path: path, isDirectory: isDirectory,
                                 size: size, modified: modified, score: isDirectory ? 30 : 10, highlight: nil)
        }

        var total = 0
        var firstHighlight: NSRange?
        for (idx, term) in parsed.terms.enumerated() {
            // 只接受文件名或目录名中的连续全文匹配，不做前缀限定与离散字符猜测
            if let (s, range) = matchScore(term: term, text: lowerName) {
                total += s
                if idx == 0 { firstHighlight = range }
            } else if matchScore(term: term, text: lowerPath) != nil {
                total += 480
            } else {
                return nil
            }
        }
        if isDirectory { total += 25 }
        if modified != nil { total += Int(max(0, min(10, modified!.timeIntervalSinceNow / -86400 / 30))) }
        return FileSearchHit(url: url, name: name, path: path, isDirectory: isDirectory,
                             size: size, modified: modified, score: total, highlight: firstHighlight)
    }

    /// 全文连续匹配：精确 > 前缀 > 词首 > 任意位置包含 > 通配符；权重差距收敛，避免中段命中被挤出前排
    private func matchScore(term: String, text: String) -> (Int, NSRange)? {
        if term.contains("*") || term.contains("?") {
            let pattern = "^" + term.map { ch -> String in
                if ch == "*" { return ".*" }
                if ch == "?" { return "." }
                return NSRegularExpression.escapedPattern(for: String(ch))
            }.joined() + "$"
            if let regex = try? NSRegularExpression(pattern: pattern),
               let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
                return (620, m.range)
            }
            return nil
        }
        guard let r = text.range(of: term) else { return nil }
        let nsRange = NSRange(r, in: text)
        if text == term { return (1000, nsRange) }
        if r.lowerBound == text.startIndex { return (720, nsRange) }
        let prev = text[text.index(before: r.lowerBound)]
        if prev == " " || prev == "_" || prev == "-" || prev == "." || prev == "/" { return (640, nsRange) }
        return (580, nsRange)
    }

    private func matchesKind(url: URL, isDirectory: Bool, kinds: Set<String>) -> Bool {
        for kind in kinds {
            switch kind {
            case "folder": if isDirectory { return true }
            case "app": if url.pathExtension.lowercased() == "app" { return true }
            default: break
            }
            let ext = url.pathExtension.lowercased()
            let type = UTType(filenameExtension: ext)
            switch kind {
            case "image": if type?.conforms(to: .image) == true || ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "bmp", "svg"].contains(ext) { return true }
            case "video": if type?.conforms(to: .movie) == true || ["mp4", "mov", "mkv", "avi", "m4v"].contains(ext) { return true }
            case "audio": if type?.conforms(to: .audio) == true || ["mp3", "wav", "aac", "flac", "m4a"].contains(ext) { return true }
            case "archive": if ["zip", "rar", "7z", "tar", "gz", "dmg"].contains(ext) { return true }
            case "doc": if type?.conforms(to: .text) == true || type?.conforms(to: .pdf) == true || ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "md", "rtf"].contains(ext) { return true }
            case "code": if ["swift", "py", "js", "ts", "c", "h", "cpp", "java", "go", "rs", "html", "css", "json", "xml", "sh", "sql"].contains(ext) { return true }
            default: break
            }
        }
        return false
    }

    private func finalize(_ hits: [FileSearchHit]) -> [FileSearchHit] {
        hits.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            if let x = a.modified, let y = b.modified, x != y { return x > y }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}

// MARK: - 搜索结果列表 UI（斑马纹、无分隔线）

final class SearchPanelRowView: NSTableRowView {
    var stripe = false
    var colors: ThemeColors?

    override func drawBackground(in dirtyRect: NSRect) {
        guard let c = colors else { return }
        c.card.setFill()
        bounds.fill()
        if stripe { c.rowStripe.setFill(); bounds.fill() }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard let c = colors else { return }
        c.rowSelected.setFill()
        bounds.fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        drawBackground(in: dirtyRect)
        if isSelected { drawSelection(in: dirtyRect) }
    }
}

final class SearchResultCellView: NSTableCellView {
    let iconView = NSImageView()
    let nameLabel = NSTextField(labelWithAttributedString: NSAttributedString())
    let pathLabel = NSTextField(labelWithString: "")
    let sizeLabel = NSTextField(labelWithString: "")
    let dateLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        iconView.imageScaling = .scaleProportionallyDown
        nameLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.lineBreakMode = .byTruncatingMiddle
        sizeLabel.alignment = .right
        for v in [iconView, nameLabel, pathLabel, sizeLabel, dateLabel] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let w = bounds.width
        let y = (bounds.height - 18) / 2
        let nameW = max(140, w * 0.32)
        let pathW = max(80, w * 0.28)
        let nameEnd: CGFloat = 36 + nameW
        let pathEnd = nameEnd + 10 + pathW
        let sizeEnd = pathEnd + 10 + 66
        iconView.frame = NSRect(x: 10, y: y, width: 18, height: 18)
        nameLabel.frame = NSRect(x: 36, y: y - 1, width: nameW, height: 20)
        pathLabel.frame = NSRect(x: nameEnd + 10, y: y - 1, width: pathW, height: 20)
        sizeLabel.frame = NSRect(x: pathEnd + 10, y: y - 1, width: 66, height: 20)
        dateLabel.frame = NSRect(x: sizeEnd + 8, y: y - 1, width: max(40, w - sizeEnd - 14), height: 20)
    }

    func apply(_ hit: FileSearchHit, colors: ThemeColors, accent: NSColor) {
        iconView.image = IconCache.shared.icon(for: hit.url, isDirectory: hit.isDirectory)
        let base = AppFonts.font(12.5)
        let attr = NSMutableAttributedString(string: hit.name, attributes: [
            .font: base, .foregroundColor: colors.primary
        ])
        if let r = hit.highlight, r.location + r.length <= hit.name.utf16.count {
            attr.addAttributes([.font: AppFonts.font(12.5, weight: .semibold), .foregroundColor: accent], range: r)
        }
        nameLabel.attributedStringValue = attr
        pathLabel.stringValue = hit.url.deletingLastPathComponent().path
        pathLabel.font = AppFonts.font(11)
        pathLabel.textColor = colors.secondary
        sizeLabel.stringValue = hit.isDirectory ? "--" : (hit.size.map { Formatters.byteCount($0) } ?? "--")
        sizeLabel.font = AppFonts.font(11)
        sizeLabel.textColor = colors.secondary
        dateLabel.stringValue = hit.modified.map { Formatters.absoluteDate($0) } ?? ""
        dateLabel.font = AppFonts.font(11)
        dateLabel.textColor = colors.secondary
    }
}

final class SearchPanelTableView: NSTableView {
    enum Action { case open, quickLook, revealInCanvas, close }
    var onCommand: ((Action) -> Void)?
    private(set) var contextRow: Int = -1

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        contextRow = -1
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        contextRow = row(at: p)
        if contextRow >= 0 && !selectedRowIndexes.contains(contextRow) {
            selectRowIndexes(IndexSet(integer: contextRow), byExtendingSelection: false)
        }
        super.rightMouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76:
            onCommand?(event.modifierFlags.contains(.option) ? .revealInCanvas : .open)
            return                                  // ⌥ Return / Enter 显示所在目录，否则打开
        case 49: onCommand?(.quickLook); return     // Space
        case 53: onCommand?(.close); return         // Escape
        default: break
        }
        super.keyDown(with: event)
    }
}

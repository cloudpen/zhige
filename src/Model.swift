import AppKit

// MARK: - 外观与排布枚举

enum LayoutMode: String, Codable, CaseIterable {
    case treeRight = "向右展开"
    case treeDown = "向下展开"
    case radial = "星形放射"
    case manual = "手动摆放"
}

enum AppearanceStyle: String, Codable, CaseIterable {
    case classic = "经典"
    case floating = "悬浮"
    case sunken = "嵌合"
    case crisp = "清爽"
}

enum CanvasTheme: String, Codable, CaseIterable {
    case system = "跟随系统"
    case dark = "深色"
    case light = "浅色"

    /// 实际生效的明暗模式；跟随系统时按当前系统外观解析
    var resolvedIsDark: Bool {
        switch self {
        case .dark: return true
        case .light: return false
        case .system:
            let appearance = NSApp?.effectiveAppearance ?? NSAppearance.currentDrawing()
            return appearance.name.rawValue.localizedCaseInsensitiveContains("dark")
        }
    }
}

enum BackgroundPattern: String, Codable, CaseIterable {
    case dots = "点阵"
    case grid = "网格"
    case crosses = "十字"
}

/// 雅白：浅色主题的画布底色，极淡中性冷白，让纯白卡片自然浮起
let ivoryCanvasColor = NSColor(srgbRed: 0.965, green: 0.969, blue: 0.976, alpha: 1)

/// 画布背景色方案（默认跟随主题，浅色主题下为雅白；可自选莫兰迪色或自定义颜色）
enum CanvasBackground: String, Codable, CaseIterable {
    case theme = "跟随主题"
    case ivory = "雅白"
    case paper = "宣纸"
    case mist = "雾蓝"
    case celadon = "青瓷"
    case sand = "砂岩"
    case ink = "墨玉"
    case charcoal = "玄灰"
    case custom = "自定义…"

    /// 预设背景色；跟随主题与自定义返回 nil
    var presetColor: NSColor? {
        switch self {
        case .ivory: return ivoryCanvasColor
        case .paper: return NSColor(srgbRed: 0.945, green: 0.929, blue: 0.902, alpha: 1)
        case .mist: return NSColor(srgbRed: 0.867, green: 0.894, blue: 0.914, alpha: 1)
        case .celadon: return NSColor(srgbRed: 0.867, green: 0.902, blue: 0.878, alpha: 1)
        case .sand: return NSColor(srgbRed: 0.910, green: 0.875, blue: 0.820, alpha: 1)
        case .ink: return NSColor(srgbRed: 0.149, green: 0.165, blue: 0.180, alpha: 1)
        case .charcoal: return NSColor(srgbRed: 0.110, green: 0.118, blue: 0.133, alpha: 1)
        case .theme, .custom: return nil
        }
    }
}

/// 解析 #RRGGBB 格式的 sRGB 颜色
func colorFromHex(_ hex: String) -> NSColor? {
    let s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    guard s.hasPrefix("#"), s.count == 7,
          let v = UInt(s.dropFirst(), radix: 16) else { return nil }
    return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                   green: CGFloat((v >> 8) & 0xFF) / 255,
                   blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

/// 将颜色序列化为 #RRGGBB
func hexFromColor(_ color: NSColor) -> String {
    let c = color.usingColorSpace(.sRGB) ?? color
    return String(format: "#%02X%02X%02X",
                  Int((c.redComponent * 255).rounded()),
                  Int((c.greenComponent * 255).rounded()),
                  Int((c.blueComponent * 255).rounded()))
}

/// 卡片配色方案（在明暗主题基础上叠加色调，雅白为默认）
enum CardPalette: String, Codable, CaseIterable {
    case paper = "雅白"
    case xuanPaper = "宣纸"
    case mist = "雾蓝"
    case celadon = "青瓷"
    case mauve = "藕荷"
    case sandstone = "砂岩"
    case slate = "岩灰"
    case ink = "墨玉"

    /// 浅色 / 深色下的 (色调, 卡片混合比, 表头混合比, 画布混合比)
    var tints: (light: (NSColor, CGFloat, CGFloat, CGFloat),
                dark: (NSColor, CGFloat, CGFloat, CGFloat)) {
        switch self {
        case .paper:
            return ((.clear, 0, 0, 0), (.clear, 0, 0, 0))
        case .xuanPaper:
            // 完整暖纸配色由 colorForTheme 的 xuanPaperColors 提供
            return ((.clear, 0, 0, 0), (.clear, 0, 0, 0))
        case .mist:
            return ((NSColor(srgbRed: 0.72, green: 0.82, blue: 0.92, alpha: 1), 0.58, 0.72, 0.18),
                    (NSColor(srgbRed: 0.16, green: 0.27, blue: 0.39, alpha: 1), 0.52, 0.62, 0.16))
        case .celadon:
            return ((NSColor(srgbRed: 0.78, green: 0.89, blue: 0.82, alpha: 1), 0.55, 0.68, 0.16),
                    (NSColor(srgbRed: 0.16, green: 0.31, blue: 0.24, alpha: 1), 0.50, 0.60, 0.14))
        case .mauve:
            return ((NSColor(srgbRed: 0.90, green: 0.80, blue: 0.88, alpha: 1), 0.52, 0.66, 0.16),
                    (NSColor(srgbRed: 0.31, green: 0.21, blue: 0.30, alpha: 1), 0.48, 0.58, 0.14))
        case .sandstone:
            return ((NSColor(srgbRed: 0.94, green: 0.85, blue: 0.72, alpha: 1), 0.55, 0.68, 0.18),
                    (NSColor(srgbRed: 0.34, green: 0.26, blue: 0.18, alpha: 1), 0.48, 0.58, 0.14))
        case .slate:
            return ((NSColor(srgbRed: 0.82, green: 0.84, blue: 0.86, alpha: 1), 0.60, 0.72, 0.20),
                    (NSColor(srgbRed: 0.21, green: 0.23, blue: 0.26, alpha: 1), 0.50, 0.60, 0.15))
        case .ink:
            return ((NSColor(srgbRed: 0.13, green: 0.15, blue: 0.17, alpha: 1), 0.96, 0.96, 0.06),
                    (NSColor(srgbRed: 0.09, green: 0.14, blue: 0.14, alpha: 1), 0.92, 0.92, 0.10))
        }
    }
}

enum SortField: String, Codable, CaseIterable {
    case name = "Name"
    case size = "Size"
    case date = "Date Modified"
}

enum FileFilterKind: String, Codable, CaseIterable {
    case all = "全部"
    case folders = "文件夹"
    case images = "图片"
    case documents = "文档"
    case media = "音视频"
    case archives = "压缩包"
    case code = "代码"
    case other = "其他"

    func matches(_ entry: FileEntry) -> Bool {
        switch self {
        case .all: return true
        case .folders: return entry.isDirectory
        default:
            if entry.isDirectory { return false }
            let ext = entry.url.pathExtension.lowercased()
            switch self {
            case .images:
                return ["jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "tif", "tiff",
                        "bmp", "svg", "ico", "avif", "psd", "ai", "eps"].contains(ext)
            case .documents:
                return ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md",
                        "rtf", "pages", "numbers", "keynote", "csv", "epub", "odt", "ods",
                        "odp", "tex", "log"].contains(ext)
            case .media:
                return ["mp4", "mov", "m4v", "mkv", "avi", "webm", "flv", "wmv", "mp3",
                        "wav", "aac", "flac", "m4a", "ogg", "aiff", "aif", "opus", "mid", "midi"].contains(ext)
            case .archives:
                return ["zip", "7z", "rar", "tar", "gz", "bz2", "xz", "tgz", "dmg", "iso", "pkg", "deb", "apk"].contains(ext)
            case .code:
                return ["swift", "m", "mm", "h", "c", "cpp", "cc", "hpp", "java", "kt", "py",
                        "js", "jsx", "ts", "tsx", "html", "htm", "css", "scss", "less", "json",
                        "jsonc", "xml", "plist", "yaml", "yml", "toml", "ini", "conf", "sh",
                        "zsh", "bash", "sql", "go", "rb", "php", "rs", "vue", "svelte", "gradle",
                        "dockerfile", "makefile", "ipynb", "r", "lua", "scala", "dart"].contains(ext)
            case .other:
                return true
            case .all, .folders:
                return false
            }
        }
    }
}

// MARK: - 分支色板（莫兰迪色系，贴近参考图的橙与蓝）

struct Palette {
    /// 以晴蓝起始，按色相错开排列，保证相邻分支颜色辨识度
    static let colors: [(String, NSColor)] = [
        ("晴蓝", NSColor(srgbRed: 0.27, green: 0.53, blue: 0.82, alpha: 1)),
        ("青瓷", NSColor(srgbRed: 0.35, green: 0.66, blue: 0.60, alpha: 1)),
        ("陶土橙", NSColor(srgbRed: 0.81, green: 0.49, blue: 0.27, alpha: 1)),
        ("藕荷", NSColor(srgbRed: 0.65, green: 0.50, blue: 0.72, alpha: 1)),
        ("苔绿", NSColor(srgbRed: 0.47, green: 0.64, blue: 0.43, alpha: 1)),
        ("绛红", NSColor(srgbRed: 0.79, green: 0.38, blue: 0.42, alpha: 1)),
        ("赭石", NSColor(srgbRed: 0.73, green: 0.59, blue: 0.35, alpha: 1)),
        ("靛青", NSColor(srgbRed: 0.32, green: 0.42, blue: 0.70, alpha: 1)),
        ("玫瑰", NSColor(srgbRed: 0.85, green: 0.52, blue: 0.62, alpha: 1)),
        ("湖绿", NSColor(srgbRed: 0.31, green: 0.62, blue: 0.54, alpha: 1)),
        ("琥珀", NSColor(srgbRed: 0.87, green: 0.64, blue: 0.29, alpha: 1)),
        ("丁香", NSColor(srgbRed: 0.56, green: 0.53, blue: 0.78, alpha: 1)),
        ("石青", NSColor(srgbRed: 0.25, green: 0.60, blue: 0.74, alpha: 1)),
        ("橄榄", NSColor(srgbRed: 0.56, green: 0.62, blue: 0.37, alpha: 1)),
        ("栗棕", NSColor(srgbRed: 0.61, green: 0.44, blue: 0.34, alpha: 1)),
        ("雾蓝", NSColor(srgbRed: 0.46, green: 0.69, blue: 0.88, alpha: 1))
    ]

    static func color(_ index: Int) -> NSColor {
        colors[abs(index) % colors.count].1
    }
}

// MARK: - 节点、工作区与多工作区容器

struct CanvasNode: Codable, Identifiable {
    var id: UUID = UUID()
    var path: String
    var x: Double
    var y: Double
    var colorIndex: Int
    var parentID: UUID?
    var pinned: Bool = false
    var width: Double = 456
    var height: Double = 432
    var filterKind: FileFilterKind = .all
    var filterExtension: String? = nil
    var sizeColumnWidth: Double? = nil
    var dateColumnWidth: Double? = nil
    /// 非空表示该卡片展示压缩包内容，path 指向隐藏缓存目录，archivePath 为原始压缩包路径
    var archivePath: String? = nil
    /// 非空表示该卡片为「搜索结果卡片」，内容为检索命中列表而非目录条目
    var searchQuery: String? = nil
    var searchScope: String? = nil
    var searchRoots: [String] = []
    var includeContent: Bool = false
    /// 搜索卡片最小化后以图标形式停留在画布上
    var minimized: Bool = false
    /// 是否由卡片内容自动决定高度；手动拖动调整大小后改为 false
    var autoHeight: Bool = true
    /// 卡片便签与标记色（仅存于应用侧车配置，不写入磁盘目录）
    var note: String = ""
    var noteColor: String = ""
    /// 卡片是否以缩略图视图展示文件列表（图片 / 视频封面 / PDF 首页直接可见）
    var thumbnailMode: Bool = false

    var isSearchCard: Bool { searchQuery != nil }

    var url: URL { URL(fileURLWithPath: path) }
    var name: String {
        if let archivePath {
            let u = URL(fileURLWithPath: archivePath)
            return u.lastPathComponent.isEmpty ? archivePath : u.lastPathComponent
        }
        return url.lastPathComponent.isEmpty ? path : url.lastPathComponent
    }
    var size: NSSize { NSSize(width: CGFloat(width), height: CGFloat(height)) }

    init(path: String, x: Double = 80, y: Double = 80, colorIndex: Int = 0, parentID: UUID? = nil) {
        self.path = path
        self.x = x
        self.y = y
        self.colorIndex = colorIndex
        self.parentID = parentID
    }

    enum CodingKeys: String, CodingKey {
        case id, path, x, y, colorIndex, parentID, pinned, width, height
        case filterKind, filterExtension, sizeColumnWidth, dateColumnWidth
        case searchQuery, searchScope, searchRoots, includeContent, minimized, autoHeight
        case note, noteColor, archivePath, thumbnailMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        path = try c.decode(String.self, forKey: .path)
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 80
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 80
        colorIndex = try c.decodeIfPresent(Int.self, forKey: .colorIndex) ?? 0
        parentID = try c.decodeIfPresent(UUID.self, forKey: .parentID)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 456
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? 432
        filterKind = try c.decodeIfPresent(FileFilterKind.self, forKey: .filterKind) ?? .all
        filterExtension = try c.decodeIfPresent(String.self, forKey: .filterExtension)
        sizeColumnWidth = try c.decodeIfPresent(Double.self, forKey: .sizeColumnWidth)
        dateColumnWidth = try c.decodeIfPresent(Double.self, forKey: .dateColumnWidth)
        searchQuery = try c.decodeIfPresent(String.self, forKey: .searchQuery)
        searchScope = try c.decodeIfPresent(String.self, forKey: .searchScope)
        searchRoots = try c.decodeIfPresent([String].self, forKey: .searchRoots) ?? []
        includeContent = try c.decodeIfPresent(Bool.self, forKey: .includeContent) ?? false
        minimized = try c.decodeIfPresent(Bool.self, forKey: .minimized) ?? false
        autoHeight = try c.decodeIfPresent(Bool.self, forKey: .autoHeight) ?? true
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        noteColor = try c.decodeIfPresent(String.self, forKey: .noteColor) ?? ""
        archivePath = try c.decodeIfPresent(String.self, forKey: .archivePath)
        thumbnailMode = try c.decodeIfPresent(Bool.self, forKey: .thumbnailMode) ?? false
    }
}

/// 按目录路径保存的便签，独立于卡片生命周期（关闭卡片后仍保留）
struct CardNoteData: Codable {
    var text: String = ""
    var colorHex: String = ""
    /// 最近编辑时间；旧版本工作区没有该字段，解码时回退为 distantPast
    var updatedAt: Date = .distantPast

    enum CodingKeys: String, CodingKey {
        case text, colorHex, updatedAt
    }

    init(text: String = "", colorHex: String = "", updatedAt: Date = .distantPast) {
        self.text = text
        self.colorHex = colorHex
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? ""
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(text, forKey: .text)
        try c.encode(colorHex, forKey: .colorHex)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

/// 「待放置」中转项：仅保存源路径引用，不创建真实中转目录、不改动磁盘
struct StagingItem: Codable, Identifiable {
    var id: UUID = UUID()
    var sourcePath: String
    var stagedAt: Date = Date()

    var url: URL { URL(fileURLWithPath: sourcePath) }
    var name: String {
        let n = url.lastPathComponent
        return n.isEmpty ? sourcePath : n
    }
    var sourceDirectory: String {
        let parent = (sourcePath as NSString).deletingLastPathComponent
        return parent.isEmpty ? "/" : parent
    }
    var exists: Bool { FileManager.default.fileExists(atPath: sourcePath) }
}

/// 虚拟选集条目：仅保存源路径引用，不移动、不复制原文件
struct CollectionItem: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var sourcePath: String
    var addedAt: Date = Date()

    var url: URL { URL(fileURLWithPath: sourcePath) }
    var name: String {
        let n = url.lastPathComponent
        return n.isEmpty ? sourcePath : n
    }
    var sourceDirectory: String {
        let parent = (sourcePath as NSString).deletingLastPathComponent
        return parent.isEmpty ? "/" : parent
    }
    var exists: Bool { FileManager.default.fileExists(atPath: sourcePath) }
}

enum CollectionFilterStatus: String, Codable {
    case all, valid, missing
}

/// 虚拟选集：跨目录的持久路径引用集合，解决「这些文件属于同一件事」
struct VirtualCollection: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var items: [CollectionItem] = []
    var collapsed: Bool = false
    /// 画布逻辑坐标，随平移缩放；不参与目录树导线
    var x: Double = 80
    var y: Double = 120
    var createdAt: Date = Date()
    var minimized: Bool = false
    var maximized: Bool = false
    var restoreX: Double = 80
    var restoreY: Double = 120
    var thumbnailMode: Bool = false
    var filterStatus: CollectionFilterStatus = .all
    var filterExtension: String = ""
    var filterName: String = ""
    /// 最近一次加入文件的时间，用于右键「加入选集」排序
    var lastUsedAt: Date? = nil

    init(id: UUID = UUID(), name: String, items: [CollectionItem] = [],
         collapsed: Bool = false, x: Double = 80, y: Double = 120,
         createdAt: Date = Date(), minimized: Bool = false, maximized: Bool = false,
         restoreX: Double = 80, restoreY: Double = 120, thumbnailMode: Bool = false,
         filterStatus: CollectionFilterStatus = .all, filterExtension: String = "",
         filterName: String = "", lastUsedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.items = items
        self.collapsed = collapsed
        self.x = x
        self.y = y
        self.createdAt = createdAt
        self.minimized = minimized
        self.maximized = maximized
        self.restoreX = restoreX
        self.restoreY = restoreY
        self.thumbnailMode = thumbnailMode
        self.filterStatus = filterStatus
        self.filterExtension = filterExtension
        self.filterName = filterName
        self.lastUsedAt = lastUsedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, items, collapsed, x, y, createdAt, minimized, maximized
        case restoreX, restoreY, thumbnailMode, filterStatus, filterExtension, filterName, lastUsedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        items = try c.decodeIfPresent([CollectionItem].self, forKey: .items) ?? []
        collapsed = try c.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 80
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 120
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        minimized = try c.decodeIfPresent(Bool.self, forKey: .minimized) ?? false
        maximized = try c.decodeIfPresent(Bool.self, forKey: .maximized) ?? false
        restoreX = try c.decodeIfPresent(Double.self, forKey: .restoreX) ?? 80
        restoreY = try c.decodeIfPresent(Double.self, forKey: .restoreY) ?? 120
        thumbnailMode = try c.decodeIfPresent(Bool.self, forKey: .thumbnailMode) ?? false
        filterStatus = try c.decodeIfPresent(CollectionFilterStatus.self, forKey: .filterStatus) ?? .all
        filterExtension = try c.decodeIfPresent(String.self, forKey: .filterExtension) ?? ""
        filterName = try c.decodeIfPresent(String.self, forKey: .filterName) ?? ""
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt)
    }
}

struct Workspace: Codable {
    var id: UUID = UUID()
    var name: String = "Workspace 1"
    var nodes: [CanvasNode] = []
    var cardNotes: [String: CardNoteData] = [:]
    /// 文件轻量标记（按文件绝对路径保存）：值 "todo" 待处理 / "done" 已处理，仅存于工作区
    var fileMarks: [String: String] = [:]
    /// 待放置中转项（按工作区隔离，仅记录源路径引用）
    var stagingItems: [StagingItem] = []
    var stagingCollapsed: Bool = false
    /// 虚拟选集（按工作区隔离，仅记录路径引用，不改动原文件）
    var collections: [VirtualCollection] = []
    var panX: Double = 0
    var panY: Double = 0
    var zoom: Double = 1
    var layoutMode: LayoutMode = .treeRight
    var appearance: AppearanceStyle = .classic
    var theme: CanvasTheme = .dark
    var cardPalette: CardPalette = .paper
    var pattern: BackgroundPattern = .dots
    var canvasBackground: CanvasBackground = .theme
    var customCanvasColor: String = ""
    var tintSubfolders: Bool = false
    var allowFinderColors: Bool = false
    var favorites: [String] = []
    var recents: [String] = []
    var sortField: SortField = .date
    var sortAscending: Bool = false
    var updatedAt: Date = Date()

    init() {}

    enum CodingKeys: String, CodingKey {
        case id, name, nodes, cardNotes, fileMarks, stagingItems, stagingCollapsed, collections
        case panX, panY, zoom, layoutMode, appearance, theme, cardPalette, pattern
        case canvasBackground, customCanvasColor
        case tintSubfolders, allowFinderColors, favorites, recents, sortField, sortAscending, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Workspace 1"
        nodes = try c.decodeIfPresent([CanvasNode].self, forKey: .nodes) ?? []
        cardNotes = try c.decodeIfPresent([String: CardNoteData].self, forKey: .cardNotes) ?? [:]
        fileMarks = try c.decodeIfPresent([String: String].self, forKey: .fileMarks) ?? [:]
        stagingItems = try c.decodeIfPresent([StagingItem].self, forKey: .stagingItems) ?? []
        stagingCollapsed = try c.decodeIfPresent(Bool.self, forKey: .stagingCollapsed) ?? false
        collections = try c.decodeIfPresent([VirtualCollection].self, forKey: .collections) ?? []
        // 兼容旧版：将节点上的便签迁移到按路径保存的侧车表
        for node in nodes where !node.isSearchCard {
            if cardNotes[node.path] == nil, !node.note.isEmpty || !node.noteColor.isEmpty {
                cardNotes[node.path] = CardNoteData(text: node.note, colorHex: node.noteColor)
            }
        }
        panX = try c.decodeIfPresent(Double.self, forKey: .panX) ?? 0
        panY = try c.decodeIfPresent(Double.self, forKey: .panY) ?? 0
        zoom = try c.decodeIfPresent(Double.self, forKey: .zoom) ?? 1
        layoutMode = try c.decodeIfPresent(LayoutMode.self, forKey: .layoutMode) ?? .treeRight
        appearance = try c.decodeIfPresent(AppearanceStyle.self, forKey: .appearance) ?? .classic
        theme = try c.decodeIfPresent(CanvasTheme.self, forKey: .theme) ?? .dark
        // 兼容旧配置中的「宣纸原色」：恢复为「宣纸」配色
        let paletteRaw = try c.decodeIfPresent(String.self, forKey: .cardPalette)
        if paletteRaw == "宣纸原色" {
            cardPalette = .xuanPaper
        } else {
            cardPalette = paletteRaw.flatMap(CardPalette.init(rawValue:)) ?? .paper
        }
        pattern = try c.decodeIfPresent(BackgroundPattern.self, forKey: .pattern) ?? .dots
        canvasBackground = try c.decodeIfPresent(CanvasBackground.self, forKey: .canvasBackground) ?? .theme
        customCanvasColor = try c.decodeIfPresent(String.self, forKey: .customCanvasColor) ?? ""
        tintSubfolders = try c.decodeIfPresent(Bool.self, forKey: .tintSubfolders) ?? false
        allowFinderColors = try c.decodeIfPresent(Bool.self, forKey: .allowFinderColors) ?? false
        favorites = try c.decodeIfPresent([String].self, forKey: .favorites) ?? []
        recents = try c.decodeIfPresent([String].self, forKey: .recents) ?? []
        sortField = try c.decodeIfPresent(SortField.self, forKey: .sortField) ?? .date
        sortAscending = try c.decodeIfPresent(Bool.self, forKey: .sortAscending) ?? false
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
}

/// 左侧边栏显示项目配置（应用级偏好，持久化于 workspaces.json）
struct SidebarItems: Codable {
    static let defaults: [String: Bool] = [
        "workspaces": true, "folderViews": true, "shared": true,
        "favorites": true, "collections": true, "locations": true, "tags": true,
        "recents": true, "favHome": true, "favDesktop": true, "favDocuments": true,
        "favDownloads": true, "favPictures": true, "favMovies": true,
        "favMusic": true, "favApplications": true, "customFavorites": true,
        "locICloud": true, "locHome": true, "locDisks": true, "locTrash": true,
        "locRecovery": true, "remoteServers": true
    ]

    var flags: [String: Bool] = [:]

    subscript(key: String) -> Bool {
        get { flags[key] ?? Self.defaults[key] ?? true }
        set { flags[key] = newValue }
    }

    mutating func reset() { flags.removeAll() }

    enum CodingKeys: String, CodingKey { case flags }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        flags = try c.decodeIfPresent([String: Bool].self, forKey: .flags) ?? [:]
    }
}

/// 画布快照：保存某一时刻打开的卡片、位置、缩放与排布方式（不改动实际文件）
struct CanvasSnapshot: Codable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var createdAt: Date = Date()
    var nodes: [CanvasNode]
    var collections: [VirtualCollection] = []
    var panX: Double
    var panY: Double
    var zoom: Double
    var layoutMode: LayoutMode

    enum CodingKeys: String, CodingKey {
        case id, name, createdAt, nodes, collections, panX, panY, zoom, layoutMode
    }

    init(id: UUID = UUID(), name: String, createdAt: Date = Date(),
         nodes: [CanvasNode], collections: [VirtualCollection] = [],
         panX: Double, panY: Double, zoom: Double, layoutMode: LayoutMode) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.nodes = nodes
        self.collections = collections
        self.panX = panX
        self.panY = panY
        self.zoom = zoom
        self.layoutMode = layoutMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        nodes = try c.decode([CanvasNode].self, forKey: .nodes)
        collections = try c.decodeIfPresent([VirtualCollection].self, forKey: .collections) ?? []
        panX = try c.decode(Double.self, forKey: .panX)
        panY = try c.decode(Double.self, forKey: .panY)
        zoom = try c.decode(Double.self, forKey: .zoom)
        layoutMode = try c.decodeIfPresent(LayoutMode.self, forKey: .layoutMode) ?? .manual
    }
}

struct WorkspaceCollection: Codable {
    var workspaces: [Workspace] = []
    var activeIndex: Int = 0
    var fontSize: Double = 11
    var sidebarVisible: Bool = true
    var sidebarItems: SidebarItems = SidebarItems()
    var logFileOperations: Bool = false
    var autoCardHeight: Bool = true
    var snapshots: [CanvasSnapshot] = []
    /// 已保存的 SMB / SSH 远程连接（密码不写入此文件，存于钥匙串）
    var remoteConnections: [RemoteConnection] = []
    /// 右键「新建」中的文件类型模板
    var newFileTemplates: [NewFileTemplate] = NewFileTemplate.defaults
    /// 全局默认命名规则（模板未单独指定时使用）
    var newFileNameRule: String = "$name $date(yyyyMMdd)"
    /// 新建文件夹命名规则
    var newFolderNameRule: String = "未命名文件夹"
    /// 右键菜单中显示文件类型图标
    var newFileMenuShowsIcons: Bool = true
    /// 右键「新建」中平铺展开文件类型（否则使用「新建文件」子菜单）
    var newFileMenuExpanded: Bool = false
    /// 是否显示以点开头的隐藏文件与文件夹（工具栏按钮控制，应用级偏好）
    var showsHiddenFiles: Bool = false
    /// 是否开启 Finder 右键「在枝格中打开」（设置 → 通用）
    var finderContextMenu: Bool = true
    /// 是否显示底部状态栏（显示菜单 → 显示状态栏）
    var statusBarVisible: Bool = true
    /// 文件列表：选中条目时在行首显示复选框，便于多选（设置 → 通用）
    var checkboxSelection: Bool = true
    /// 最小化与还原是否同时应用到分枝上的所有子卡片（设置 → 画布与快照）
    var minimizeIncludesSubcards: Bool = false
    /// 卡片最大化时是否托出为独立窗口；关闭则回到画布内最大化（设置 → 画布与快照）
    var standaloneMaximizeEnabled: Bool = true

    enum CodingKeys: String, CodingKey {
        case workspaces, activeIndex, fontSize, sidebarVisible, sidebarItems, logFileOperations
        case autoCardHeight, snapshots, remoteConnections
        case newFileTemplates, newFileNameRule, newFolderNameRule, newFileMenuShowsIcons, newFileMenuExpanded
        case showsHiddenFiles, finderContextMenu, statusBarVisible, checkboxSelection, minimizeIncludesSubcards
        case standaloneMaximizeEnabled
    }

    init() {}

    init(workspaces: [Workspace], activeIndex: Int = 0, fontSize: Double = 11,
         sidebarVisible: Bool = true, logFileOperations: Bool = false) {
        self.workspaces = workspaces
        self.activeIndex = activeIndex
        self.fontSize = fontSize
        self.sidebarVisible = sidebarVisible
        self.logFileOperations = logFileOperations
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        workspaces = try c.decodeIfPresent([Workspace].self, forKey: .workspaces) ?? []
        activeIndex = try c.decodeIfPresent(Int.self, forKey: .activeIndex) ?? 0
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 11
        sidebarVisible = try c.decodeIfPresent(Bool.self, forKey: .sidebarVisible) ?? true
        sidebarItems = try c.decodeIfPresent(SidebarItems.self, forKey: .sidebarItems) ?? SidebarItems()
        logFileOperations = try c.decodeIfPresent(Bool.self, forKey: .logFileOperations) ?? false
        autoCardHeight = try c.decodeIfPresent(Bool.self, forKey: .autoCardHeight) ?? true
        snapshots = try c.decodeIfPresent([CanvasSnapshot].self, forKey: .snapshots) ?? []
        remoteConnections = try c.decodeIfPresent([RemoteConnection].self, forKey: .remoteConnections) ?? []
        newFileTemplates = try c.decodeIfPresent([NewFileTemplate].self, forKey: .newFileTemplates) ?? NewFileTemplate.defaults
        newFileNameRule = try c.decodeIfPresent(String.self, forKey: .newFileNameRule) ?? "$name $date(yyyyMMdd)"
        newFolderNameRule = try c.decodeIfPresent(String.self, forKey: .newFolderNameRule) ?? "未命名文件夹"
        newFileMenuShowsIcons = try c.decodeIfPresent(Bool.self, forKey: .newFileMenuShowsIcons) ?? true
        newFileMenuExpanded = try c.decodeIfPresent(Bool.self, forKey: .newFileMenuExpanded) ?? false
        showsHiddenFiles = try c.decodeIfPresent(Bool.self, forKey: .showsHiddenFiles) ?? false
        finderContextMenu = try c.decodeIfPresent(Bool.self, forKey: .finderContextMenu) ?? true
        statusBarVisible = try c.decodeIfPresent(Bool.self, forKey: .statusBarVisible) ?? true
        checkboxSelection = try c.decodeIfPresent(Bool.self, forKey: .checkboxSelection) ?? true
        minimizeIncludesSubcards = try c.decodeIfPresent(Bool.self, forKey: .minimizeIncludesSubcards) ?? false
        standaloneMaximizeEnabled = try c.decodeIfPresent(Bool.self, forKey: .standaloneMaximizeEnabled) ?? true
    }
}

/// 全局字号：以 12pt 为基准按比例缩放到各文本位置
enum AppFonts {
    static var base: CGFloat = 11
    static let reference: CGFloat = 12

    static func set(_ size: Double) {
        base = max(8, min(20, CGFloat(size)))
    }

    static func font(_ nominalSize: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: max(7.5, nominalSize * base / reference), weight: weight)
    }
}

// MARK: - 文件项

struct FileEntry {
    let url: URL
    let name: String
    let isDirectory: Bool
    let size: Int64?
    let modified: Date?

    init(url: URL) {
        self.url = url
        self.name = url.lastPathComponent
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        self.isDirectory = isDir.boolValue
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        self.size = (attrs?[.size] as? NSNumber)?.int64Value
        self.modified = attrs?[.modificationDate] as? Date
    }

    init(url: URL, name: String, isDirectory: Bool, size: Int64?, modified: Date?) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
    }
}

// MARK: - 通用工具

enum Formatters {
    static func byteCount(_ value: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        return formatter.string(fromByteCount: value)
    }

    static func absoluteDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/MM/dd, HH:mm"
        return f.string(from: date)
    }

    private static func mix(_ a: NSColor, _ b: NSColor, _ fraction: CGFloat) -> NSColor {
        guard let ca = a.usingColorSpace(.deviceRGB), let cb = b.usingColorSpace(.deviceRGB) else { return a }
        return NSColor(srgbRed: ca.redComponent + (cb.redComponent - ca.redComponent) * fraction,
                       green: ca.greenComponent + (cb.greenComponent - ca.greenComponent) * fraction,
                       blue: ca.blueComponent + (cb.blueComponent - ca.blueComponent) * fraction,
                       alpha: 1)
    }

    static func colorForTheme(_ theme: CanvasTheme, palette: CardPalette = .paper,
                              style: AppearanceStyle = .classic) -> ThemeColors {
        // 墨玉在浅色主题下也使用深色卡片，需按深色基调取文字与分隔色
        let baseTheme: CanvasTheme = (palette == .ink && !theme.resolvedIsDark) ? .dark : theme
        let isDark = baseTheme.resolvedIsDark
        let base = (style == .crisp) ? crispColors(isDark: isDark) : baseColors(for: baseTheme)
        guard palette != .paper else { return base }
        if palette == .xuanPaper {
            return xuanPaperColors(isDark: isDark, base: base, crisp: style == .crisp)
        }

        let t = palette.tints
        let (tint, cardMix, headerMix, canvasMix) = baseTheme.resolvedIsDark ? t.dark : t.light
        let canvas: NSColor
        if palette == .ink && !theme.resolvedIsDark {
            canvas = mix(NSColor.white, tint, canvasMix)
        } else {
            canvas = mix(base.canvas, tint, canvasMix)
        }
        return ThemeColors(
            canvas: canvas,
            sidebar: base.sidebar,
            card: mix(base.card, tint, cardMix),
            cardHeader: mix(base.cardHeader, tint, headerMix),
            separator: base.separator,
            primary: base.primary,
            secondary: base.secondary,
            dot: base.dot,
            rowSelected: base.rowSelected,
            rowStripe: base.rowStripe,
            rowHover: base.rowHover,
            sidebarSelected: base.sidebarSelected,
            sidebarTint: base.sidebarTint,
            branchRowAlpha: base.branchRowAlpha,
            connectionAlpha: base.connectionAlpha
        )
    }

    /// 宣纸配色：复刻旧版「宣纸原色」的暖米纸质感——暖白卡片、米色表头、暖灰交替行与宣纸底画布
    private static func xuanPaperColors(isDark: Bool, base: ThemeColors, crisp: Bool) -> ThemeColors {
        if isDark {
            return ThemeColors(
                canvas: NSColor(srgbRed: 0.118, green: 0.110, blue: 0.100, alpha: 1),
                sidebar: NSColor(srgbRed: 0.140, green: 0.132, blue: 0.120, alpha: 1),
                card: NSColor(srgbRed: 0.168, green: 0.157, blue: 0.142, alpha: 1),
                cardHeader: NSColor(srgbRed: 0.188, green: 0.176, blue: 0.158, alpha: 1),
                separator: base.separator,
                primary: NSColor(srgbRed: 0.93, green: 0.91, blue: 0.87, alpha: 1),
                secondary: NSColor(srgbRed: 0.64, green: 0.61, blue: 0.56, alpha: 1),
                dot: base.dot,
                rowSelected: base.rowSelected,
                rowStripe: NSColor(srgbRed: 1.0, green: 0.96, blue: 0.88, alpha: 0.035),
                rowHover: base.rowHover,
                sidebarSelected: base.sidebarSelected,
                sidebarTint: base.sidebarTint,
                branchRowAlpha: base.branchRowAlpha,
                connectionAlpha: base.connectionAlpha
            )
        }
        return ThemeColors(
            canvas: NSColor(srgbRed: 0.945, green: 0.929, blue: 0.902, alpha: 1),
            sidebar: NSColor(srgbRed: 0.973, green: 0.965, blue: 0.948, alpha: 1),
            card: NSColor(srgbRed: 0.985, green: 0.980, blue: 0.965, alpha: 1),
            cardHeader: NSColor(srgbRed: 0.960, green: 0.950, blue: 0.930, alpha: 1),
            separator: crisp ? NSColor(white: 0, alpha: 0.08) : NSColor(white: 0, alpha: 0.10),
            primary: NSColor(srgbRed: 0.18, green: 0.18, blue: 0.17, alpha: 1),
            secondary: NSColor(srgbRed: 0.46, green: 0.45, blue: 0.43, alpha: 1),
            dot: crisp ? NSColor(white: 0, alpha: 0.07) : NSColor(white: 0, alpha: 0.11),
            rowSelected: base.rowSelected,
            rowStripe: NSColor(srgbRed: 0.935, green: 0.932, blue: 0.922, alpha: 1),
            rowHover: base.rowHover,
            sidebarSelected: base.sidebarSelected,
            sidebarTint: base.sidebarTint,
            branchRowAlpha: base.branchRowAlpha,
            connectionAlpha: base.connectionAlpha
        )
    }

    /// 清爽主题：纯白卡片与标题栏、冷灰交替行、柔和分支高亮与细导线
    private static func crispColors(isDark: Bool) -> ThemeColors {
        if isDark {
            return ThemeColors(
                canvas: NSColor(srgbRed: 0.095, green: 0.105, blue: 0.120, alpha: 1),
                sidebar: NSColor(srgbRed: 0.112, green: 0.122, blue: 0.140, alpha: 1),
                card: NSColor(srgbRed: 0.125, green: 0.135, blue: 0.152, alpha: 1),
                cardHeader: NSColor(srgbRed: 0.125, green: 0.135, blue: 0.152, alpha: 1),
                separator: NSColor(white: 1, alpha: 0.08),
                primary: NSColor(srgbRed: 0.93, green: 0.94, blue: 0.96, alpha: 1),
                secondary: NSColor(srgbRed: 0.58, green: 0.61, blue: 0.66, alpha: 1),
                dot: NSColor(white: 1, alpha: 0.08),
                rowSelected: NSColor(srgbRed: 0.25, green: 0.45, blue: 0.70, alpha: 0.36),
                rowStripe: NSColor(white: 1, alpha: 0.035),
                rowHover: NSColor(white: 1, alpha: 0.05),
                sidebarSelected: NSColor(srgbRed: 0.25, green: 0.45, blue: 0.70, alpha: 0.32),
                sidebarTint: NSColor(srgbRed: 0.45, green: 0.28, blue: 0.18, alpha: 1),
                branchRowAlpha: 0.22,
                connectionAlpha: 0.78
            )
        }
        return ThemeColors(
            canvas: ivoryCanvasColor,
            sidebar: NSColor(srgbRed: 0.958, green: 0.964, blue: 0.974, alpha: 1),
            card: .white,
            cardHeader: .white,
            separator: NSColor(white: 0, alpha: 0.07),
            primary: NSColor(srgbRed: 0.14, green: 0.16, blue: 0.19, alpha: 1),
            secondary: NSColor(srgbRed: 0.44, green: 0.47, blue: 0.52, alpha: 1),
            dot: NSColor(white: 0, alpha: 0.07),
            rowSelected: NSColor(srgbRed: 0.30, green: 0.55, blue: 0.88, alpha: 0.18),
            rowStripe: NSColor(srgbRed: 0.960, green: 0.968, blue: 0.980, alpha: 1),
            rowHover: NSColor(white: 0, alpha: 0.03),
            sidebarSelected: NSColor(srgbRed: 0.30, green: 0.55, blue: 0.88, alpha: 0.16),
            sidebarTint: NSColor(srgbRed: 0.55, green: 0.65, blue: 0.78, alpha: 0.25),
            branchRowAlpha: 0.16,
            connectionAlpha: 0.78
        )
    }

    private static func baseColors(for theme: CanvasTheme) -> ThemeColors {
        switch theme.resolvedIsDark {
        case true:
            return ThemeColors(
                canvas: NSColor(srgbRed: 0.115, green: 0.120, blue: 0.130, alpha: 1),
                sidebar: NSColor(srgbRed: 0.135, green: 0.140, blue: 0.150, alpha: 1),
                card: NSColor(srgbRed: 0.135, green: 0.140, blue: 0.150, alpha: 1),
                cardHeader: NSColor(srgbRed: 0.155, green: 0.160, blue: 0.172, alpha: 1),
                separator: NSColor(white: 1, alpha: 0.09),
                primary: NSColor(srgbRed: 0.92, green: 0.92, blue: 0.91, alpha: 1),
                secondary: NSColor(srgbRed: 0.60, green: 0.61, blue: 0.63, alpha: 1),
                dot: NSColor(white: 1, alpha: 0.11),
                rowSelected: NSColor(srgbRed: 0.16, green: 0.29, blue: 0.44, alpha: 1),
                rowStripe: NSColor(white: 1, alpha: 0.045),
                rowHover: NSColor(white: 1, alpha: 0.05),
                sidebarSelected: NSColor(srgbRed: 0.16, green: 0.29, blue: 0.44, alpha: 1),
                sidebarTint: NSColor(srgbRed: 0.45, green: 0.28, blue: 0.18, alpha: 1),
                branchRowAlpha: 0.28,
                connectionAlpha: 0.90
            )
        case false:
            // 默认浅色主题：雅白画布与纯白卡片，不含宣纸暖黄，仅以极淡冷灰区分层次
            return ThemeColors(
                canvas: ivoryCanvasColor,
                sidebar: NSColor(srgbRed: 0.973, green: 0.976, blue: 0.980, alpha: 1),
                card: .white,
                cardHeader: .white,
                separator: NSColor(white: 0, alpha: 0.08),
                primary: NSColor(srgbRed: 0.13, green: 0.14, blue: 0.16, alpha: 1),
                secondary: NSColor(srgbRed: 0.43, green: 0.45, blue: 0.49, alpha: 1),
                dot: NSColor(white: 0, alpha: 0.09),
                rowSelected: NSColor(srgbRed: 0.30, green: 0.55, blue: 0.88, alpha: 0.18),
                rowStripe: NSColor(srgbRed: 0.964, green: 0.970, blue: 0.978, alpha: 1),
                rowHover: NSColor(white: 0, alpha: 0.03),
                sidebarSelected: NSColor(srgbRed: 0.30, green: 0.55, blue: 0.88, alpha: 0.16),
                sidebarTint: NSColor(srgbRed: 0.55, green: 0.65, blue: 0.78, alpha: 0.25),
                branchRowAlpha: 0.20,
                connectionAlpha: 0.90
            )
        }
    }
}

struct ThemeColors: Equatable {
    let canvas: NSColor
    let sidebar: NSColor
    let card: NSColor
    let cardHeader: NSColor
    let separator: NSColor
    let primary: NSColor
    let secondary: NSColor
    let dot: NSColor
    let rowSelected: NSColor
    let rowStripe: NSColor
    let rowHover: NSColor
    let sidebarSelected: NSColor
    let sidebarTint: NSColor
    /// 已展开目录行的分支色铺底透明度
    let branchRowAlpha: CGFloat
    /// 分支导线透明度
    let connectionAlpha: CGFloat
}

let internalDragType = NSPasteboard.PasteboardType("local.branchcanvas.nodefile")

import AppKit
import UniformTypeIdentifiers

/// 新建文件模板：菜单中的文件类型、名称规则与内容模板均可自定义
struct NewFileTemplate: Codable, Identifiable {
    enum ContentKind: String, Codable {
        case empty = "empty"
        case text = "text"
        case builtin = "builtin"
        case templateFile = "file"
    }

    var id: UUID = UUID()
    var name: String
    var ext: String
    /// 为空时沿用全局默认命名规则
    var nameRule: String = ""
    var contentKind: ContentKind = .empty
    var content: String = ""
    /// 内置空白模板资源名（位于 Resources/NewFileTemplates/）
    var builtinResource: String? = nil
    var enabled: Bool = true

    enum CodingKeys: String, CodingKey {
        case id, name, ext, nameRule, contentKind, content, builtinResource, enabled
    }

    init(id: UUID = UUID(), name: String, ext: String, nameRule: String = "",
         contentKind: ContentKind = .empty, content: String = "",
         builtinResource: String? = nil, enabled: Bool = true) {
        self.id = id
        self.name = name
        self.ext = ext
        self.nameRule = nameRule
        self.contentKind = contentKind
        self.content = content
        self.builtinResource = builtinResource
        self.enabled = enabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "新建文件"
        ext = try c.decodeIfPresent(String.self, forKey: .ext) ?? "txt"
        nameRule = try c.decodeIfPresent(String.self, forKey: .nameRule) ?? ""
        contentKind = try c.decodeIfPresent(ContentKind.self, forKey: .contentKind) ?? .empty
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        builtinResource = try c.decodeIfPresent(String.self, forKey: .builtinResource)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }

    /// 菜单显示名：内置模板随界面语言切换，自定义名称原样显示
    var displayName: String { name.localized }

    /// 按后缀获取系统文件类型图标
    static func icon(forExtension ext: String) -> NSImage? {
        guard !ext.isEmpty else { return nil }
        let full = NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data)
        let pixels = 32
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        full.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let small = NSImage(size: NSSize(width: 16, height: 16))
        small.addRepresentation(rep)
        return small
    }

    /// 用户选定模板文件的存放路径
    var templateFileURL: URL {
        NewFileTemplate.supportDirectory.appendingPathComponent(id.uuidString)
    }

    var hasTemplateFile: Bool {
        contentKind == .templateFile && FileManager.default.fileExists(atPath: templateFileURL.path)
    }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("BranchCanvas/NewFileTemplates", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// 新建文件内容数据（变量在命名规则解析后统一替换）
    func contentData(context: NewFileNameResolver.Context) -> Data {
        switch contentKind {
        case .empty:
            return Data()
        case .text:
            return NewFileNameResolver.resolve(content, context: context).data(using: .utf8) ?? Data()
        case .builtin:
            guard let resource = builtinResource else { return Data() }
            let url = Bundle.main.resourceURL?
                .appendingPathComponent("NewFileTemplates", isDirectory: true)
                .appendingPathComponent(resource)
            if let url, let data = try? Data(contentsOf: url) { return data }
            return Data()
        case .templateFile:
            return (try? Data(contentsOf: templateFileURL)) ?? Data()
        }
    }

    /// 默认模板：常用文本、标记语言与 Office 空白文档
    static var defaults: [NewFileTemplate] {
        [
            NewFileTemplate(name: "文本文档", ext: "txt"),
            NewFileTemplate(name: "Markdown 文档", ext: "md", contentKind: .text,
                            content: "# $name\n\n"),
            NewFileTemplate(name: "富文本文档", ext: "rtf", contentKind: .text,
                            content: "{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Helvetica;}}\\f0\\fs24 }"),
            NewFileTemplate(name: "CSV 表格", ext: "csv"),
            NewFileTemplate(name: "JSON 文件", ext: "json", contentKind: .text,
                            content: "{\n  \n}\n"),
            NewFileTemplate(name: "Word 文档", ext: "docx", contentKind: .builtin,
                            builtinResource: "blank.docx"),
            NewFileTemplate(name: "Excel 表格", ext: "xlsx", contentKind: .builtin,
                            builtinResource: "blank.xlsx"),
            NewFileTemplate(name: "PowerPoint 演示文稿", ext: "pptx", contentKind: .builtin,
                            builtinResource: "blank.pptx"),
            NewFileTemplate(name: "HTML 网页", ext: "html", contentKind: .text,
                            content: "<!DOCTYPE html>\n<html lang=\"zh-CN\">\n<head>\n<meta charset=\"UTF-8\">\n<title>$name</title>\n</head>\n<body>\n\n</body>\n</html>\n"),
            NewFileTemplate(name: "Shell 脚本", ext: "sh", contentKind: .text,
                            content: "#!/bin/zsh\n\n")
        ]
    }
}

/// 命名规则解析：参考 QSpace 的 `$date(format)` 变量，并扩展常用变量
enum NewFileNameResolver {
    struct Context {
        let templateName: String
        let ext: String
        let directory: URL
        let rule: String
        let sequence: Int?
    }

    /// 支持 `$date(format)`、`$name`、`$ext`、`$folder`、`$clipboard`、`$seq`/`$n`、`$$`
    static let variableHelp: [(String, String)] = [
        ("$date(yyyyMMdd)", "当前日期（标准日期格式字符）"),
        ("$name", "模板名称"),
        ("$ext", "文件后缀"),
        ("$folder", "所在文件夹名"),
        ("$clipboard", "剪贴板首行文本"),
        ("$seq", "自动递增序号"),
        ("$$", "输出一个 $ 字符")
    ]

    static func resolve(_ pattern: String, context: Context) -> String {
        var s = pattern
        // $date(format)：format 使用 DateFormatter 的 Unicode 日期格式字符
        while let range = s.range(of: "\\$date\\(([^)]*)\\)", options: .regularExpression) {
            let raw = String(s[range])
            let format = String(raw.dropFirst(6).dropLast())
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = format.isEmpty ? "yyyyMMdd" : format
            s.replaceSubrange(range, with: df.string(from: Date()))
        }
        // 先转义 $$，防止后续替换被二次解析
        s = s.replacingOccurrences(of: "$$", with: "\u{01}")
        let seq = String(context.sequence ?? 1)
        let replacements: [(String, String)] = [
            ("$clipboard", clipboardText()),
            ("$folder", context.directory.lastPathComponent),
            ("$name", context.templateName),
            ("$ext", context.ext),
            ("$seq", seq)
        ]
        for (key, value) in replacements {
            s = s.replacingOccurrences(of: key, with: value)
        }
        // $n 需独立成词，避免误伤 $name
        s = s.replacingOccurrences(of: "\\$n\\b", with: seq, options: .regularExpression)
        s = s.replacingOccurrences(of: "\u{01}", with: "$")
        return sanitize(s)
    }

    /// 生成不与目录中现有项目冲突的完整文件名（含后缀）
    static func makeUniqueFileName(rule: String, templateName: String, ext: String, directory: URL) -> String {
        let effectiveRule = rule.isEmpty ? "$name" : rule
        let hasSequence = effectiveRule.range(of: "\\$(seq|n)\\b", options: .regularExpression) != nil
        let fm = FileManager.default

        func candidate(_ seq: Int?) -> String {
            let ctx = Context(templateName: templateName, ext: ext, directory: directory,
                              rule: effectiveRule, sequence: seq)
            let stem = resolve(effectiveRule, context: ctx)
            return ext.isEmpty ? stem : "\(stem).\(ext)"
        }

        if hasSequence {
            for seq in 1...999 {
                let name = candidate(seq)
                if !fm.fileExists(atPath: directory.appendingPathComponent(name).path) { return name }
            }
            return candidate(nil)
        }

        let base = candidate(nil)
        if !fm.fileExists(atPath: directory.appendingPathComponent(base).path) { return base }
        let ns = base as NSString
        let stem = ns.deletingPathExtension
        let pathExt = ns.pathExtension
        for i in 2...999 {
            let name = pathExt.isEmpty ? "\(stem) \(i)" : "\(stem) \(i).\(pathExt)"
            if !fm.fileExists(atPath: directory.appendingPathComponent(name).path) { return name }
        }
        return base
    }

    /// 用于设置页展示的命名预览
    static func preview(rule: String, templateName: String, ext: String, directory: URL) -> String {
        makeUniqueFileName(rule: rule, templateName: templateName, ext: ext, directory: directory)
    }

    private static func sanitize(_ raw: String) -> String {
        var s = raw
        for ch in ["/", ":", "*", "?", "\"", "<", ">", "|"] {
            s = s.replacingOccurrences(of: ch, with: "-")
        }
        s = s.filter { !$0.isControlCharacter }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix(".") || s.hasSuffix(" ") { s = String(s.dropLast()) }
        while s.hasPrefix(".") { s = String(s.dropFirst()) }
        if s.count > 180 { s = String(s.prefix(180)) }
        return s.isEmpty ? "新建文件" : s
    }

    private static func clipboardText() -> String {
        guard let text = NSPasteboard.general.string(forType: .string) else { return "" }
        let line = text.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let cleaned = sanitize(line)
        return String(cleaned.prefix(60))
    }
}

private extension Character {
    var isControlCharacter: Bool {
        guard let scalar = unicodeScalars.first, unicodeScalars.count == 1 else { return false }
        return scalar.value < 0x20 || scalar.value == 0x7F
    }
}

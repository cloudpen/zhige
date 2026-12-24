import AppKit

/// macOS Finder 标签颜色读取与映射
enum FinderColors {
    /// 是否启用 Finder 标签颜色（与工作区 allowFinderColors 同步）
    static var enabled = false

    /// Finder 七种标准标签色（编号 1 灰、2 绿、3 紫、4 蓝、5 黄、6 红、7 橙）
    private static let tagPalette: [Int: NSColor] = [
        1: NSColor(srgbRed: 0.557, green: 0.557, blue: 0.576, alpha: 1),
        2: NSColor(srgbRed: 0.204, green: 0.784, blue: 0.349, alpha: 1),
        3: NSColor(srgbRed: 0.686, green: 0.322, blue: 0.871, alpha: 1),
        4: NSColor(srgbRed: 0.000, green: 0.478, blue: 1.000, alpha: 1),
        5: NSColor(srgbRed: 1.000, green: 0.800, blue: 0.000, alpha: 1),
        6: NSColor(srgbRed: 1.000, green: 0.231, blue: 0.188, alpha: 1),
        7: NSColor(srgbRed: 1.000, green: 0.584, blue: 0.000, alpha: 1),
    ]

    private static func color(forName name: String) -> NSColor? {
        let n = name.lowercased()
        if n.contains("red") || n.contains("红") { return tagPalette[6] }
        if n.contains("orange") || n.contains("橙") { return tagPalette[7] }
        if n.contains("yellow") || n.contains("黄") { return tagPalette[5] }
        if n.contains("green") || n.contains("绿") { return tagPalette[2] }
        if n.contains("blue") || n.contains("蓝") { return tagPalette[4] }
        if n.contains("purple") || n.contains("紫") { return tagPalette[3] }
        if n.contains("gray") || n.contains("grey") || n.contains("灰") { return tagPalette[1] }
        return nil
    }

    /// Finder 偏好中已定义的标签及其颜色
    static var definedTags: [(String, NSColor)] {
        let path = NSHomeDirectory() + "/Library/Preferences/com.apple.finder.plist"
        var names: [String] = []
        if let dict = NSDictionary(contentsOfFile: path),
           let favorites = dict["FavoriteTagNames"] as? [String] {
            names = favorites.filter { !$0.isEmpty }
        }
        if names.isEmpty {
            names = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray"]
        }
        return names.compactMap { name in color(forName: name).map { (name, $0) } }
    }

    /// 文件或目录的 Finder 标签名
    static func tagNames(for url: URL) -> [String] {
        var out: [String] = []
        if let data = extendedAttributeData(for: url),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) {
            if let arr = plist as? [Any] {
                for item in arr {
                    if let s = item as? String { out.append(splitTagName(s).name) }
                    else if let pair = item as? [Any], let first = pair.first as? String {
                        out.append(splitTagName(first).name)
                    }
                }
            } else if let str = plist as? String {
                out.append(splitTagName(str).name)
            }
        }
        if out.isEmpty, let names = try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames {
            out = names
        }
        return out
    }

    /// 文件或目录的 Finder 标签颜色（按标签顺序）
    static func colors(for url: URL) -> [NSColor] {
        var result: [NSColor] = []
        if let data = extendedAttributeData(for: url),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let arr = plist as? [Any] {
            for item in arr {
                let name: String
                var code: Int?
                if let s = item as? String {
                    let parsed = splitTagName(s)
                    name = parsed.name
                    code = parsed.code
                } else if let pair = item as? [Any], let first = pair.first as? String {
                    let parsed = splitTagName(first)
                    name = parsed.name
                    code = parsed.code
                    if code == nil, pair.count > 1, let c = Int(String(describing: pair[1])) { code = c }
                } else {
                    continue
                }
                if let c = code, let color = tagPalette[c] { result.append(color) }
                else if let color = color(forName: name) { result.append(color) }
            }
        }
        if result.isEmpty {
            for name in tagNames(for: url) {
                if let color = color(forName: name) { result.append(color) }
            }
        }
        return result
    }

    static func primaryColor(for url: URL) -> NSColor? { colors(for: url).first }

    private static func splitTagName(_ raw: String) -> (name: String, code: Int?) {
        let parts = raw.split(separator: "\n", omittingEmptySubsequences: false)
        let name = parts.first.map(String.init) ?? raw
        let code = parts.count > 1 ? Int(parts.last!) : nil
        return (name, code)
    }

    private static func extendedAttributeData(for url: URL) -> Data? {
        let attr = "com.apple.metadata:_kMDItemUserTags"
        let size = url.path.withCString { getxattr($0, attr, nil, 0, 0, 0) }
        guard size > 0, size < 1_000_000 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        let read = url.path.withCString { getxattr($0, attr, &buffer, size, 0, 0) }
        guard read > 0 else { return nil }
        return Data(buffer.prefix(read))
    }
}

import AppKit
import Foundation
import SwiftUI

struct CatalogStats: Decodable, Equatable {
    let groups: Int
    let models: Int
    let issues: Int
}

struct CatalogSceneInfo: Decodable, Equatable {
    let imageCount: Int
    let meshCount: Int
    let placement: String?
}

struct CatalogModel: Decodable, Identifiable, Equatable {
    let id: String
    let kind: String
    let label: String
    let outfit: String?
    let outfitId: String?
    let mediaType: String
    let format: String?
    let spineVersion: String?
    let textureCount: Int?
    let width: Int?
    let height: Int?
    let imageUrl: String?
    let alphaUrl: String?
    let scene: CatalogSceneInfo?

    var kindLabel: String {
        switch kind {
        case "StaticE1": return "精英一立绘"
        case "StaticE2": return "精英二立绘"
        case "StaticSkin": return "皮肤立绘"
        case "DynIllust": return "动态立绘"
        case "DynPortrait": return "动态头像"
        case "DynIllustStart": return "入场动画"
        case "BattleFront": return "战斗前景"
        case "BattleBack": return "战斗背景"
        default: return kind
        }
    }

    var kindShortBadge: String {
        switch kind {
        case "StaticE1": return "精一"
        case "StaticE2": return "精二"
        case "StaticSkin": return "皮肤"
        case "DynIllust": return "动态立绘"
        case "DynPortrait": return "动态头像"
        case "DynIllustStart": return "入场"
        case "BattleFront": return "战斗前"
        case "BattleBack": return "战斗后"
        default: return kind
        }
    }

    var isDynamic: Bool { mediaType != "image" }

    var technicalSummary: String {
        if mediaType == "image" {
            if let width, let height {
                return "静态图 · \(width) × \(height)"
            }
            return "静态立绘"
        }
        let ver = spineVersion.map { "Spine \($0)" } ?? "Spine"
        let pages = textureCount.map { $0 > 1 ? " · \($0) 页纹理" : "" } ?? ""
        return "\(ver)\(pages)"
    }
}

struct CatalogGroup: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let skinName: String
    let aliases: [String]?
    let outfits: [String]?
    let models: [CatalogModel]

    var preferredModel: CatalogModel? {
        models.first(where: { $0.kind == "DynIllust" })
            ?? models.first(where: { $0.kind == "StaticE2" })
            ?? models.first(where: { $0.kind == "StaticE1" })
            ?? models.first
    }

    var searchableText: String {
        let parts = [id, name, skinName] + (aliases ?? []) + (outfits ?? [])
            + models.flatMap { [$0.id, $0.outfit ?? "", $0.kindLabel] }
        return parts.joined(separator: " ").lowercased()
    }
}

struct CatalogResponse: Decodable {
    let stats: CatalogStats
    let groups: [CatalogGroup]
}

struct WallpaperBackground: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let imageUrls: [String]
}

struct WallpaperBackgroundCatalog: Decodable {
    let backgrounds: [WallpaperBackground]
}

struct BackgroundFamily: Identifiable, Equatable {
    let id: String
    let displayName: String
    let hdBackground: WallpaperBackground?
    let blurBackground: WallpaperBackground?

    var previewRelativeURL: String? {
        if let blurURL = blurBackground?.imageUrls.first {
            return blurURL
        }
        return hdBackground?.imageUrls.first
    }

    static func group(from backgrounds: [WallpaperBackground]) -> [BackgroundFamily] {
        var order: [String] = []
        var hdMap: [String: WallpaperBackground] = [:]
        var blurMap: [String: WallpaperBackground] = [:]
        var names: [String: String] = [:]

        for item in backgrounds {
            let baseID: String
            let isHD: Bool
            if item.id.hasSuffix(":hd") {
                baseID = String(item.id.dropLast(3))
                isHD = true
            } else if item.id.hasSuffix(":blur") {
                baseID = String(item.id.dropLast(5))
                isHD = false
            } else {
                baseID = item.id
                isHD = true
            }
            if !order.contains(baseID) { order.append(baseID) }
            let cleanName = item.name
                .replacingOccurrences(of: " · 高清", with: "")
                .replacingOccurrences(of: " · 模糊", with: "")
            names[baseID] = cleanName
            if isHD { hdMap[baseID] = item } else { blurMap[baseID] = item }
        }

        return order.map { baseID in
            BackgroundFamily(
                id: baseID,
                displayName: names[baseID] ?? baseID,
                hdBackground: hdMap[baseID],
                blurBackground: blurMap[baseID]
            )
        }
    }
}

enum ModelKindFilter: String, CaseIterable, Identifiable {
    case all
    case dynIllust
    case staticArt
    case dynPortrait
    case dynStart
    case battle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .dynIllust: return "动态立绘"
        case .staticArt: return "静态立绘"
        case .dynPortrait: return "动态头像"
        case .dynStart: return "入场动画"
        case .battle: return "战斗"
        }
    }

    func matches(_ model: CatalogModel) -> Bool {
        switch self {
        case .all: return true
        case .dynIllust: return model.kind == "DynIllust"
        case .staticArt: return model.kind.hasPrefix("Static")
        case .dynPortrait: return model.kind == "DynPortrait"
        case .dynStart: return model.kind == "DynIllustStart"
        case .battle: return model.kind.hasPrefix("Battle")
        }
    }
}

enum FitMode: String, CaseIterable, Identifiable {
    case cover
    case contain
    case width
    case height
    case stretch

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .cover: return "覆盖"
        case .contain: return "适应"
        case .width: return "宽铺"
        case .height: return "高铺"
        case .stretch: return "拉伸"
        }
    }

    var fullTitle: String {
        switch self {
        case .cover: return "覆盖屏幕（自动裁切）"
        case .contain: return "适应屏幕（完整显示）"
        case .width: return "宽度铺满（裁切上下）"
        case .height: return "高度铺满（裁切左右）"
        case .stretch: return "拉伸铺满（非等比）"
        }
    }

    var symbol: String {
        switch self {
        case .cover: return "aspectratio.fill"
        case .contain: return "rectangle.inset.filled"
        case .width: return "arrow.left.and.right.square"
        case .height: return "arrow.up.and.down.square"
        case .stretch: return "arrow.up.left.and.arrow.down.right.square"
        }
    }
}

enum ClockThemeCategory: String, CaseIterable {
    case liquidGlass = "macOS 液态玻璃"
    case arknights = "明日方舟主题"
}

enum ClockTheme: String, CaseIterable, Identifiable {
    case liquidGlass = "liquid-glass"
    case liquidClear = "liquid-clear"
    case rhodesGlass = "rhodes-glass"
    case rhodes = "rhodes"
    case lonetrail = "lonetrail"
    case rainbowsix = "rainbowsix"
    case volcano = "volcano"
    case monochrome = "monochrome"

    var id: String { rawValue }

    var category: ClockThemeCategory {
        switch self {
        case .liquidGlass, .liquidClear, .rhodesGlass:
            return .liquidGlass
        case .rhodes, .lonetrail, .rainbowsix, .volcano, .monochrome:
            return .arknights
        }
    }

    var title: String {
        switch self {
        case .liquidGlass: return "液态玻璃"
        case .liquidClear: return "晶透浮雕"
        case .rhodesGlass: return "罗德岛·液态"
        case .rhodes: return "罗德岛终端"
        case .lonetrail: return "孤星轨道"
        case .rainbowsix: return "彩虹六号终端"
        case .volcano: return "火山假日"
        case .monochrome: return "纯文字重字"
        }
    }

    var subtitle: String {
        switch self {
        case .liquidGlass: return "原生折射玻璃卡片"
        case .liquidClear: return "锁屏极简透明排版"
        case .rhodesGlass: return "PRTS 棱线 × 液态玻璃"
        case .rhodes: return "经典深色战术终端"
        case .lonetrail: return "星际轨道暖白面板"
        case .rainbowsix: return "切角战术点阵"
        case .volcano: return "海岛暖阳渐变"
        case .monochrome: return "随角落定向阴影重字"
        }
    }

    var accentColor: Color {
        switch self {
        case .liquidGlass: return Color(red: 0.46, green: 0.80, blue: 1.0)
        case .liquidClear: return .white
        case .rhodesGlass, .rhodes: return Color(red: 0.094, green: 0.82, blue: 1.0)
        case .lonetrail: return Color(red: 0.945, green: 0.776, blue: 0.349)
        case .rainbowsix: return Color(red: 0.957, green: 0.765, blue: 0.0)
        case .volcano: return Color(red: 1.0, green: 0.455, blue: 0.435)
        case .monochrome: return .white
        }
    }
}

enum ClockPerspective: String, CaseIterable, Identifiable {
    case none
    case left
    case right

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "平面"
        case .left: return "左倾"
        case .right: return "右倾"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "rectangle"
        case .left: return "skew"
        case .right: return "skew"
        }
    }
}

struct ClockPositionPreset: Identifiable {
    let id: String
    let label: String
    let x: Double
    let y: Double

    static let grid: [ClockPositionPreset] = [
        ClockPositionPreset(id: "tl", label: "左上", x: 14, y: 16),
        ClockPositionPreset(id: "tc", label: "中上", x: 50, y: 16),
        ClockPositionPreset(id: "tr", label: "右上", x: 86, y: 16),
        ClockPositionPreset(id: "ml", label: "左中", x: 14, y: 50),
        ClockPositionPreset(id: "mc", label: "居中", x: 50, y: 50),
        ClockPositionPreset(id: "mr", label: "右中", x: 86, y: 50),
        ClockPositionPreset(id: "bl", label: "左下", x: 14, y: 84),
        ClockPositionPreset(id: "bc", label: "中下", x: 50, y: 84),
        ClockPositionPreset(id: "br", label: "右下", x: 86, y: 84),
    ]
}

enum StudioTab: String, CaseIterable, Identifiable {
    case gallery
    case canvas
    case clock
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gallery: return "干员与壁纸"
        case .canvas: return "画布与背景"
        case .clock: return "桌面时钟"
        case .system: return "系统与诊断"
        }
    }

    var symbol: String {
        switch self {
        case .gallery: return "sparkles.rectangle.stack"
        case .canvas: return "photo.artframe"
        case .clock: return "clock.badge.checkmark"
        case .system: return "gearshape.2"
        }
    }
}

enum ServerConnectionState: Equatable {
    case connecting
    case connected
    case failed(String)

    var label: String {
        switch self {
        case .connecting: return "连接本地服务…"
        case .connected: return "服务在线"
        case .failed(let message): return message
        }
    }

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

struct DisplayInfo: Identifiable, Equatable {
    let id: UInt32
    let name: String
    let width: Int
    let height: Int
    let scaleFactor: Double
    let isMain: Bool
}

struct SwatchPreset: Identifiable {
    let id: String
    let name: String
    let hex: String
}

enum ColorHexHelper {
    static let presets: [SwatchPreset] = [
        SwatchPreset(id: "obsidian", name: "深邃黑", hex: "#000000"),
        SwatchPreset(id: "rhodes-dark", name: "罗德岛深灰", hex: "#0B0E10"),
        SwatchPreset(id: "midnight", name: "寒夜蓝", hex: "#0A1420"),
        SwatchPreset(id: "slate", name: "暗青石", hex: "#141D24"),
        SwatchPreset(id: "ivory", name: "星轨浅灰", hex: "#E5EAE6"),
        SwatchPreset(id: "white", name: "纯白", hex: "#FFFFFF"),
    ]

    static func sanitizeHex(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else {
            return "#000000"
        }
        return trimmed.uppercased()
    }

    static func nsColor(from hex: String) -> NSColor {
        let clean = sanitizeHex(hex)
        var value: UInt64 = 0
        Scanner(string: clean.replacingOccurrences(of: "#", with: "")).scanHexInt64(&value)
        return NSColor(
            srgbRed: CGFloat((value >> 16) & 0xff) / 255.0,
            green: CGFloat((value >> 8) & 0xff) / 255.0,
            blue: CGFloat(value & 0xff) / 255.0,
            alpha: 1.0
        )
    }

    static func color(from hex: String) -> Color {
        Color(nsColor: nsColor(from: hex))
    }

    static func hex(from color: NSColor) -> String {
        guard let rgb = color.usingColorSpace(.sRGB) else { return "#000000" }
        return String(
            format: "#%02X%02X%02X",
            Int(round(rgb.redComponent * 255.0)),
            Int(round(rgb.greenComponent * 255.0)),
            Int(round(rgb.blueComponent * 255.0))
        )
    }

    static func hex(from color: Color) -> String {
        hex(from: NSColor(color))
    }
}

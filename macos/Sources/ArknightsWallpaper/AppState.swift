import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
final class ClockPointerState: ObservableObject {
    @Published var rotateX: Double = 0
    @Published var rotateY: Double = 0

    private var targetX: Double = 0
    private var targetY: Double = 0
    private var timer: Timer?
    private var lastTick: TimeInterval = 0

    func aimAt(pointerX: Double, pointerY: Double, clockXPercent: Double, clockYPercent: Double, viewportWidth: Double, viewportHeight: Double, active: Bool) {
        if !active {
            setTarget(x: 0, y: 0)
            return
        }
        let width = max(1, viewportWidth)
        let height = max(1, viewportHeight)
        let cx = width * min(100, max(0, clockXPercent)) / 100.0
        let cy = height * min(100, max(0, clockYPercent)) / 100.0
        let depth = max(width, height) * 1.7
        let degrees = 180.0 / Double.pi
        let rx = min(9.0, max(-9.0, atan2(cy - pointerY, depth) * degrees))
        let ry = min(13.0, max(-13.0, atan2(pointerX - cx, depth) * degrees))
        setTarget(x: rx, y: ry)
    }

    func resetImmediately() {
        timer?.invalidate()
        timer = nil
        targetX = 0
        targetY = 0
        rotateX = 0
        rotateY = 0
    }

    func setTarget(x: Double, y: Double) {
        targetX = x
        targetY = y
        if timer == nil {
            lastTick = ProcessInfo.processInfo.systemUptime
            let scheduled = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.step()
                }
            }
            RunLoop.main.add(scheduled, forMode: .common)
            timer = scheduled
        }
    }

    private func step() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.064, max(0, now - lastTick))
        lastTick = now
        let blend = 1.0 - exp(-dt / 0.085)
        rotateX += (targetX - rotateX) * blend
        rotateY += (targetY - rotateY) * blend

        if abs(targetX - rotateX) <= 0.01 && abs(targetY - rotateY) <= 0.01 {
            rotateX = targetX
            rotateY = targetY
            timer?.invalidate()
            timer = nil
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    // MARK: - Connection & Catalog
    @Published var serverState: ServerConnectionState = .connecting
    @Published var serverURL: URL = URL(string: "http://127.0.0.1:8791")!
    @Published var catalogGroups: [CatalogGroup] = []
    @Published var catalogStats: CatalogStats?
    @Published var backgrounds: [WallpaperBackground] = []
    @Published var backgroundFamilies: [BackgroundFamily] = []
    @Published var clockAssetImages: [String: NSImage] = [:]
    @Published var displays: [DisplayInfo] = []
    @Published var isRefreshingCatalog = false

    // MARK: - Live Runtime State
    @Published var interactionEnabled = false
    @Published var paused = false
    @Published var selectedTab: StudioTab = .gallery

    // MARK: - Persisted Settings
    @Published var modelID: String
    @Published var fitMode: FitMode
    @Published var scale: Double
    @Published var offsetX: Double
    @Published var offsetY: Double
    @Published var layoutLocked: Bool
    @Published var backgroundColorHex: String
    @Published var backgroundImageID: String
    @Published var clockEnabled: Bool
    @Published var clockTheme: ClockTheme
    @Published var clockScale: Double
    @Published var clockX: Double
    @Published var clockY: Double
    @Published var clockLocked: Bool
    @Published var clockPerspective: ClockPerspective
    @Published var clockPointerPerspective: Bool
    @Published var clockShowSeconds: Bool
    @Published var diagnosticsEnabled: Bool

    // MARK: - Host Action Callbacks
    var onModelChanged: ((String) -> Void)?
    var onLayoutChanged: (() -> Void)?
    var onBackgroundChanged: (() -> Void)?
    var onClockPointerSettingsChanged: (() -> Void)?
    var onClockWindowChanged: (() -> Void)?
    var onToggleInteraction: (() -> Void)?
    var onTogglePause: (() -> Void)?
    var onToggleDiagnostics: ((Bool) -> Void)?
    var onReloadWallpapers: (() -> Void)?
    var onRefreshCatalog: (() -> Void)?
    var onOpenStudio: ((StudioTab?) -> Void)?
    var onOpenViewer: (() -> Void)?
    var onOpenResources: (() -> Void)?
    var onShowProject: (() -> Void)?
    var onOpenDiagnosticLog: (() -> Void)?
    var onQuit: (() -> Void)?

    static let defaultClockX: Double = 86.0
    static let defaultClockY: Double = 84.0

    private let defaults = UserDefaults.standard

    init() {
        let defaults = UserDefaults.standard
        self.modelID = defaults.string(forKey: "modelID") ?? ""
        self.fitMode = FitMode(rawValue: defaults.string(forKey: "fitMode") ?? "cover") ?? .cover
        let storedScale = defaults.object(forKey: "scale") == nil ? 1.0 : defaults.double(forKey: "scale")
        self.scale = min(3.0, max(0.25, storedScale))
        self.offsetX = min(100.0, max(-100.0, defaults.double(forKey: "offsetX")))
        self.offsetY = min(100.0, max(-100.0, defaults.double(forKey: "offsetY")))
        self.layoutLocked = defaults.object(forKey: "layoutLocked") == nil ? true : defaults.bool(forKey: "layoutLocked")
        self.backgroundColorHex = ColorHexHelper.sanitizeHex(defaults.string(forKey: "backgroundColor") ?? "#000000")
        self.backgroundImageID = defaults.string(forKey: "backgroundImageID") ?? ""
        self.clockEnabled = defaults.object(forKey: "clockEnabled") == nil ? true : defaults.bool(forKey: "clockEnabled")

        if let savedTheme = defaults.string(forKey: "clockTheme"), let parsed = ClockTheme(rawValue: savedTheme) {
            self.clockTheme = parsed
        } else {
            self.clockTheme = .liquidGlass
        }

        let storedClockScale = defaults.object(forKey: "clockScale") == nil ? 1.0 : defaults.double(forKey: "clockScale")
        self.clockScale = min(2.0, max(0.5, storedClockScale))

        let hasStoredX = defaults.object(forKey: "clockX") != nil
        let hasStoredY = defaults.object(forKey: "clockY") != nil
        var initialClockX = hasStoredX ? defaults.double(forKey: "clockX") : Self.defaultClockX
        var initialClockY = hasStoredY ? defaults.double(forKey: "clockY") : Self.defaultClockY
        if !defaults.bool(forKey: "clockBottomRightDefaultMigrated") {
            let isLegacyTopRightDefault = (!hasStoredX && !hasStoredY)
                || (abs(initialClockX - 82.0) < 0.5 && abs(initialClockY - 18.0) < 0.5)
            if isLegacyTopRightDefault {
                initialClockX = Self.defaultClockX
                initialClockY = Self.defaultClockY
                defaults.set(initialClockX, forKey: "clockX")
                defaults.set(initialClockY, forKey: "clockY")
            }
            defaults.set(true, forKey: "clockBottomRightDefaultMigrated")
        }
        self.clockX = min(96.0, max(4.0, initialClockX))
        self.clockY = min(94.0, max(6.0, initialClockY))
        self.clockLocked = defaults.object(forKey: "clockLocked") == nil ? true : defaults.bool(forKey: "clockLocked")

        if let rawPerspective = defaults.object(forKey: "clockPerspective") as? String, let parsed = ClockPerspective(rawValue: rawPerspective) {
            self.clockPerspective = parsed
        } else if defaults.bool(forKey: "clockPerspective") {
            self.clockPerspective = .left
        } else {
            self.clockPerspective = .none
        }

        self.clockPointerPerspective = defaults.bool(forKey: "clockPointerPerspective")
        self.clockShowSeconds = defaults.object(forKey: "clockShowSeconds") == nil ? true : defaults.bool(forKey: "clockShowSeconds")
        self.diagnosticsEnabled = defaults.bool(forKey: "diagnosticsEnabled")
    }

    // MARK: - Computed Helpers
    var backgroundImageURLs: [String] {
        backgrounds.first(where: { $0.id == backgroundImageID })?.imageUrls ?? []
    }

    var activePair: (group: CatalogGroup, model: CatalogModel)? {
        if !modelID.isEmpty {
            for group in catalogGroups {
                if let model = group.models.first(where: { $0.id == modelID }) {
                    return (group, model)
                }
            }
        }
        for group in catalogGroups {
            if let dyn = group.models.first(where: { $0.kind == "DynIllust" }) {
                return (group, dyn)
            }
        }
        if let firstGroup = catalogGroups.first, let firstModel = firstGroup.models.first {
            return (firstGroup, firstModel)
        }
        return nil
    }

    var activeModelDisplayTitle: String {
        if let pair = activePair {
            return pair.group.name
        }
        if !modelID.isEmpty {
            return modelID
        }
        return "自动选择首个模型"
    }

    var activeModelSubtitle: String {
        if let pair = activePair {
            let outfit = (pair.model.outfit?.isEmpty == false) ? pair.model.outfit! : pair.group.skinName
            if !outfit.isEmpty {
                return "\(outfit) · \(pair.model.kindLabel)"
            }
            return pair.model.kindLabel
        }
        return modelID.isEmpty ? "跟随资源目录默认项" : "自定义资源 ID"
    }

    var activeBackgroundName: String {
        backgrounds.first(where: { $0.id == backgroundImageID })?.name ?? "纯色背景 (\(backgroundColorHex))"
    }

    func absoluteURL(for relativePath: String) -> URL? {
        guard !relativePath.isEmpty else { return nil }
        if relativePath.hasPrefix("http://") || relativePath.hasPrefix("https://") {
            return URL(string: relativePath)
        }
        return URL(string: relativePath, relativeTo: serverURL)?.absoluteURL
    }

    // MARK: - Setting Mutators (Persist + Notify Host)
    func selectModel(id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.isEmpty || trimmed.range(of: "^[0-9a-f]{16}$", options: .regularExpression) != nil else {
            NSSound.beep()
            return
        }
        modelID = trimmed
        defaults.set(trimmed, forKey: "modelID")
        onModelChanged?(trimmed)
    }

    func setFitMode(_ mode: FitMode) {
        fitMode = mode
        defaults.set(mode.rawValue, forKey: "fitMode")
        onLayoutChanged?()
    }

    func setScale(_ value: Double) {
        let clamped = min(3.0, max(0.25, value))
        scale = clamped
        defaults.set(clamped, forKey: "scale")
        onLayoutChanged?()
    }

    func setOffsetX(_ value: Double) {
        let clamped = min(100.0, max(-100.0, value))
        offsetX = clamped
        defaults.set(clamped, forKey: "offsetX")
        onLayoutChanged?()
    }

    func setOffsetY(_ value: Double) {
        let clamped = min(100.0, max(-100.0, value))
        offsetY = clamped
        defaults.set(clamped, forKey: "offsetY")
        onLayoutChanged?()
    }

    func setLayoutLocked(_ locked: Bool) {
        layoutLocked = locked
        defaults.set(locked, forKey: "layoutLocked")
        onLayoutChanged?()
    }

    func applyTransformFromWeb(scale newScale: Double?, offsetX newX: Double?, offsetY newY: Double?) {
        if let newScale {
            let clamped = min(3.0, max(0.25, newScale))
            scale = clamped
            defaults.set(clamped, forKey: "scale")
        }
        if let newX {
            let clamped = min(100.0, max(-100.0, newX))
            offsetX = clamped
            defaults.set(clamped, forKey: "offsetX")
        }
        if let newY {
            let clamped = min(100.0, max(-100.0, newY))
            offsetY = clamped
            defaults.set(clamped, forKey: "offsetY")
        }
    }

    func setBackgroundColor(hex: String) {
        let clean = ColorHexHelper.sanitizeHex(hex)
        guard clean != backgroundColorHex else { return }
        backgroundColorHex = clean
        defaults.set(clean, forKey: "backgroundColor")
        onBackgroundChanged?()
    }

    func setBackgroundImageID(_ id: String) {
        backgroundImageID = id
        defaults.set(id, forKey: "backgroundImageID")
        onBackgroundChanged?()
    }

    func setClockEnabled(_ enabled: Bool) {
        clockEnabled = enabled
        defaults.set(enabled, forKey: "clockEnabled")
        onClockWindowChanged?()
        onClockPointerSettingsChanged?()
    }

    func setClockTheme(_ theme: ClockTheme) {
        clockTheme = theme
        defaults.set(theme.rawValue, forKey: "clockTheme")
        onClockWindowChanged?()
    }

    func setClockScale(_ value: Double) {
        let clamped = min(2.0, max(0.5, value))
        clockScale = clamped
        defaults.set(clamped, forKey: "clockScale")
        onClockWindowChanged?()
    }

    func setClockPosition(x: Double, y: Double, persist: Bool) {
        let cx = min(96.0, max(4.0, x))
        let cy = min(94.0, max(6.0, y))
        clockX = cx
        clockY = cy
        if persist {
            defaults.set(cx, forKey: "clockX")
            defaults.set(cy, forKey: "clockY")
        }
        onClockWindowChanged?()
    }

    func setClockLocked(_ locked: Bool) {
        clockLocked = locked
        defaults.set(locked, forKey: "clockLocked")
        onClockWindowChanged?()
    }

    func setClockPerspective(_ perspective: ClockPerspective) {
        clockPerspective = perspective
        defaults.set(perspective.rawValue, forKey: "clockPerspective")
    }

    func setClockPointerPerspective(_ enabled: Bool) {
        clockPointerPerspective = enabled
        defaults.set(enabled, forKey: "clockPointerPerspective")
        onClockPointerSettingsChanged?()
    }

    func setClockShowSeconds(_ show: Bool) {
        clockShowSeconds = show
        defaults.set(show, forKey: "clockShowSeconds")
    }

    func setDiagnosticsEnabled(_ enabled: Bool) {
        diagnosticsEnabled = enabled
        defaults.set(enabled, forKey: "diagnosticsEnabled")
        onToggleDiagnostics?(enabled)
    }

    func resetLayoutOnly() {
        fitMode = .cover
        scale = 1.0
        offsetX = 0.0
        offsetY = 0.0
        layoutLocked = true
        defaults.set(fitMode.rawValue, forKey: "fitMode")
        defaults.set(scale, forKey: "scale")
        defaults.set(offsetX, forKey: "offsetX")
        defaults.set(offsetY, forKey: "offsetY")
        defaults.set(layoutLocked, forKey: "layoutLocked")
        onLayoutChanged?()
    }

    func resetClockOnly() {
        clockEnabled = true
        clockTheme = .liquidGlass
        clockScale = 1.0
        clockX = Self.defaultClockX
        clockY = Self.defaultClockY
        clockLocked = true
        clockPerspective = .none
        clockPointerPerspective = false
        clockShowSeconds = true
        defaults.set(clockEnabled, forKey: "clockEnabled")
        defaults.set(clockTheme.rawValue, forKey: "clockTheme")
        defaults.set(clockScale, forKey: "clockScale")
        defaults.set(clockX, forKey: "clockX")
        defaults.set(clockY, forKey: "clockY")
        defaults.set(clockLocked, forKey: "clockLocked")
        defaults.set(clockPerspective.rawValue, forKey: "clockPerspective")
        defaults.set(clockPointerPerspective, forKey: "clockPointerPerspective")
        defaults.set(clockShowSeconds, forKey: "clockShowSeconds")
        onClockWindowChanged?()
        onClockPointerSettingsChanged?()
    }

    func resetAllSettings() {
        resetLayoutOnly()
        backgroundColorHex = "#000000"
        backgroundImageID = ""
        defaults.set(backgroundColorHex, forKey: "backgroundColor")
        defaults.set(backgroundImageID, forKey: "backgroundImageID")
        onBackgroundChanged?()
        resetClockOnly()
    }

    func updateBackgrounds(_ list: [WallpaperBackground]) {
        backgrounds = list
        backgroundFamilies = BackgroundFamily.group(from: list)
    }

    func updateDisplays() {
        let mainID = (NSScreen.main?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        displays = NSScreen.screens.enumerated().map { index, screen in
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? UInt32(index)
            let name = screen.localizedName.isEmpty ? "显示器 \(index + 1)" : screen.localizedName
            return DisplayInfo(
                id: id,
                name: name,
                width: Int(screen.frame.width),
                height: Int(screen.frame.height),
                scaleFactor: Double(screen.backingScaleFactor),
                isMain: id == mainID
            )
        }
    }
}

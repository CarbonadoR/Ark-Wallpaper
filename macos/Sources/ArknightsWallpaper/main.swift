import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import WebKit

final class WallpaperWindow: NSWindow {
    var interactionActive = false
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { interactionActive }
    override var canBecomeMain: Bool { interactionActive }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onEscapePressed?()
            return
        }
        super.keyDown(with: event)
    }
}

final class PassiveOverlayWindow: NSWindow {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscapePressed?()
            return
        }
        super.keyDown(with: event)
    }
}

final class InteractionHUDPanel: NSPanel {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscapePressed?()
            return
        }
        super.keyDown(with: event)
    }
}

@MainActor
private final class WallpaperScreenEntry {
    let displayID: UInt32
    let window: WallpaperWindow
    let clockWindow: PassiveOverlayWindow
    let webView: WKWebView
    let pointerState: ClockPointerState
    let dragState: ClockWindowDragState

    init(
        displayID: UInt32,
        window: WallpaperWindow,
        clockWindow: PassiveOverlayWindow,
        webView: WKWebView,
        pointerState: ClockPointerState,
        dragState: ClockWindowDragState
    ) {
        self.displayID = displayID
        self.window = window
        self.clockWindow = clockWindow
        self.webView = webView
        self.pointerState = pointerState
        self.dragState = dragState
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate {
    private let appState = AppState()

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var studioWindow: NSWindow?
    private var interactionHUDWindow: InteractionHUDPanel?
    private var appNapActivity: NSObjectProtocol?

    private var screenEntries: [WallpaperScreenEntry] = []
    private var serverProcess: Process?
    private var clockPointerGlobalMonitor: Any?
    private var clockPointerLocalMonitor: Any?
    private var lastClockPointerUpdate = 0.0
    private var workspaceDiagnosticsRegistered = false
    private var lastScreenSignature = ""
    private var diagnosticWebViews: Set<ObjectIdentifier> = []
    private var webViewLabels: [ObjectIdentifier: String] = [:]
    private var pendingNavigationReasons: [ObjectIdentifier: String] = [:]
    private var lastWebContentRecovery: [ObjectIdentifier: TimeInterval] = [:]

    private let clockAssetIDs = [
        "rhodes-pattern",
        "rhodes-time",
        "lonetrail-orbit",
        "lonetrail-mark",
        "rainbowsix-grid",
        "rainbowsix-title",
        "volcano-pattern",
        "volcano-title",
    ]

    private var projectRoot: String {
        ProcessInfo.processInfo.environment["ARKNIGHTS_WALLPAPER_PROJECT_ROOT"]
            ?? Bundle.main.object(forInfoDictionaryKey: "AKProjectRoot") as? String
            ?? ""
    }

    private var npmPath: String {
        ProcessInfo.processInfo.environment["ARKNIGHTS_WALLPAPER_NPM"]
            ?? Bundle.main.object(forInfoDictionaryKey: "AKNpmPath") as? String
            ?? "/opt/homebrew/bin/npm"
    }

    private var serverURL: URL {
        let value = ProcessInfo.processInfo.environment["ARKNIGHTS_WALLPAPER_SERVER_URL"]
            ?? Bundle.main.object(forInfoDictionaryKey: "AKServerURL") as? String
            ?? "http://127.0.0.1:8791"
        return URL(string: value)!
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        appState.serverURL = serverURL
        appState.updateDisplays()
        bindStateActions()

        DiagnosticLog.shared.setEnabled(appState.diagnosticsEnabled)
        configureStatusBarAndPopover()
        setWorkspaceDiagnosticsEnabled(appState.diagnosticsEnabled)
        diagnose("app.launch", ["diagnostics": appState.diagnosticsEnabled ? "on" : "off", "screens": screenSignature()])

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        Task {
            appState.serverState = .connecting
            if !(await serverReady()) {
                diagnose("server.unavailable-at-launch")
                launchServer()
                guard await waitForServer() else {
                    diagnose("server.start-timeout")
                    appState.serverState = .failed("服务启动失败")
                    showStartupError()
                    return
                }
            } else {
                diagnose("server.reused")
            }

            appState.serverState = .connected
            await loadServerResources(refresh: false)
            rebuildWindows(reason: "startup")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        diagnose("app.will-terminate")
        DiagnosticLog.shared.flush()
        NotificationCenter.default.removeObserver(self)
        setWorkspaceDiagnosticsEnabled(false)
        stopClockPointerMonitoring()
        endAppNapActivity()
        if serverProcess?.isRunning == true {
            serverProcess?.terminate()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { diagnose("app.did-become-active") }
    func applicationDidResignActive(_ notification: Notification) { diagnose("app.did-resign-active") }
    func applicationDidHide(_ notification: Notification) { diagnose("app.did-hide") }
    func applicationDidUnhide(_ notification: Notification) { diagnose("app.did-unhide") }

    // MARK: - State Binding

    private func bindStateActions() {
        appState.onModelChanged = { [weak self] _ in
            self?.reloadViews(reason: "model-selection")
        }
        appState.onLayoutChanged = { [weak self] in
            self?.applyLayoutToWebViews()
        }
        appState.onBackgroundChanged = { [weak self] in
            self?.applyBackgroundToWebViews()
        }
        appState.onClockPointerSettingsChanged = { [weak self] in
            self?.updateClockPointerMonitoring()
        }
        appState.onClockWindowChanged = { [weak self] in
            self?.updateClockWindows()
        }
        appState.onToggleInteraction = { [weak self] in
            self?.toggleInteraction()
        }
        appState.onTogglePause = { [weak self] in
            self?.togglePause()
        }
        appState.onToggleDiagnostics = { [weak self] enabled in
            self?.applyDiagnosticsEnabled(enabled)
        }
        appState.onReloadWallpapers = { [weak self] in
            self?.reload()
        }
        appState.onRefreshCatalog = { [weak self] in
            self?.refreshCatalog()
        }
        appState.onOpenStudio = { [weak self] tab in
            self?.openStudioWindow(tab: tab)
        }
        appState.onOpenViewer = { [weak self] in
            self?.openViewer()
        }
        appState.onOpenResources = { [weak self] in
            self?.openResources()
        }
        appState.onShowProject = { [weak self] in
            self?.showProject()
        }
        appState.onOpenDiagnosticLog = { [weak self] in
            self?.openDiagnosticLog()
        }
        appState.onQuit = { [weak self] in
            self?.quit()
        }
    }

    // MARK: - Menu Bar & Liquid Glass Popover

    private func configureStatusBarAndPopover() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            if let symbol = NSImage(systemSymbolName: "diamond.inset.filled", accessibilityDescription: "Ark Wallpaper") {
                symbol.isTemplate = true
                button.image = symbol
                button.imagePosition = .imageOnly
            } else {
                button.title = "AK ◇"
            }
            button.toolTip = "Arknights Dynamic Wallpaper · 左键控制中心 / 右键快捷菜单"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let contentView = MenuBarPopoverView(appState: appState) { [weak self] in
            self?.popover?.performClose(nil)
        }
        let controller = NSHostingController(rootView: contentView)
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        self.popover = popover
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)

        if isRightClick {
            if popover.isShown { popover.performClose(nil) }
            showQuickContextMenu(from: sender)
            return
        }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            appState.updateDisplays()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showQuickContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()

        let header = NSMenuItem(title: "\(appState.activeModelDisplayTitle) · \(appState.serverState.label)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let studioItem = NSMenuItem(title: "打开壁纸控制中心…", action: #selector(openStudioFromMenu), keyEquivalent: ",")
        studioItem.target = self
        menu.addItem(studioItem)

        let interactionItem = NSMenuItem(title: appState.interactionEnabled ? "结束壁纸交互" : "启用壁纸交互", action: #selector(toggleInteractionAction), keyEquivalent: "i")
        interactionItem.state = appState.interactionEnabled ? .on : .off
        interactionItem.target = self
        menu.addItem(interactionItem)

        let pauseItem = NSMenuItem(title: appState.paused ? "继续壁纸" : "暂停壁纸", action: #selector(togglePauseAction), keyEquivalent: "p")
        pauseItem.state = appState.paused ? .on : .off
        pauseItem.target = self
        menu.addItem(pauseItem)

        let reloadItem = NSMenuItem(title: "重新加载壁纸", action: #selector(reloadAction), keyEquivalent: "r")
        reloadItem.target = self
        menu.addItem(reloadItem)

        menu.addItem(.separator())

        let viewerItem = NSMenuItem(title: "打开完整网页查看器", action: #selector(openViewerAction), keyEquivalent: "o")
        viewerItem.target = self
        menu.addItem(viewerItem)

        let resourcesItem = NSMenuItem(title: "资源下载与更新…", action: #selector(openResourcesAction), keyEquivalent: "")
        resourcesItem.target = self
        menu.addItem(resourcesItem)

        let quitItem = NSMenuItem(title: "退出 Ark Wallpaper", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    // MARK: - Studio Control Window

    private func openStudioWindow(tab: StudioTab? = nil) {
        if let tab {
            appState.selectedTab = tab
        }
        appState.updateDisplays()

        if let studioWindow {
            NSApp.activate(ignoringOtherApps: true)
            studioWindow.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Ark Wallpaper 控制中心"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 820, height: 580)
        window.collectionBehavior = [.fullScreenNone]
        window.contentViewController = NSHostingController(rootView: StudioWindowView(appState: appState))
        window.center()

        studioWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Server Process & Resource Fetching

    private func launchServer() {
        guard !projectRoot.isEmpty else {
            diagnose("server.launch-skipped", ["reason": "missing-project-root"])
            return
        }
        diagnose("server.launch-requested")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: npmPath)
        process.arguments = ["run", "start"]
        process.currentDirectoryURL = URL(fileURLWithPath: projectRoot, isDirectory: true)
        var environment = ProcessInfo.processInfo.environment
        for key in ["HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy"] {
            environment.removeValue(forKey: key)
        }
        environment["NO_PROXY"] = "127.0.0.1,localhost"
        environment["PATH"] = "\(URL(fileURLWithPath: npmPath).deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { process in
            DiagnosticLog.shared.record("server.exited", fields: [
                "reason": process.terminationReason == .exit ? "exit" : "signal",
                "status": String(process.terminationStatus),
            ])
        }
        do {
            try process.run()
            serverProcess = process
            diagnose("server.launched", ["pid": String(process.processIdentifier)])
        } catch {
            appState.serverState = .failed("服务启动失败")
            let value = error as NSError
            diagnose("server.launch-failed", ["domain": value.domain, "code": String(value.code)])
        }
    }

    private func serverReady() async -> Bool {
        var request = URLRequest(url: serverURL.appendingPathComponent("api/status"))
        request.timeoutInterval = 1
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    private func waitForServer() async -> Bool {
        for _ in 0..<40 {
            if await serverReady() { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    private func loadServerResources(refresh: Bool) async {
        await loadCatalog(refresh: refresh)
        await loadBackgrounds()
        await loadClockAssets()
    }

    private func loadCatalog(refresh: Bool) async {
        var components = URLComponents(url: serverURL.appendingPathComponent("api/catalog"), resolvingAgainstBaseURL: false)!
        if refresh {
            components.queryItems = [URLQueryItem(name: "refresh", value: "1")]
        }
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 8
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                diagnose("catalog.load-failed", ["reason": "http-status"])
                return
            }
            let decoded = try JSONDecoder().decode(CatalogResponse.self, from: data)
            appState.catalogStats = decoded.stats
            appState.catalogGroups = decoded.groups
            diagnose("catalog.loaded", ["groups": String(decoded.stats.groups), "models": String(decoded.stats.models)])
        } catch {
            let value = error as NSError
            diagnose("catalog.load-failed", ["domain": value.domain, "code": String(value.code)])
        }
    }

    private func loadBackgrounds() async {
        var request = URLRequest(url: serverURL.appendingPathComponent("api/backgrounds"))
        request.timeoutInterval = 3
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                appState.updateBackgrounds([])
                diagnose("backgrounds.load-failed", ["reason": "http-status"])
                return
            }
            let list = try JSONDecoder().decode(WallpaperBackgroundCatalog.self, from: data).backgrounds
            appState.updateBackgrounds(list)
            diagnose("backgrounds.loaded", ["count": String(list.count)])
        } catch {
            appState.updateBackgrounds([])
            let value = error as NSError
            diagnose("backgrounds.load-failed", ["domain": value.domain, "code": String(value.code)])
        }
    }

    private func loadClockAssets() async {
        var loaded: [String: NSImage] = [:]
        for assetID in clockAssetIDs {
            let url = serverURL.appendingPathComponent("api/clock/assets/\(assetID)")
            var request = URLRequest(url: url)
            request.timeoutInterval = 2
            if let (data, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200,
               let image = NSImage(data: data) {
                loaded[assetID] = image
            }
        }
        appState.clockAssetImages = loaded
    }

    private func refreshCatalog() {
        guard !appState.isRefreshingCatalog else { return }
        appState.isRefreshingCatalog = true
        Task {
            if !(await serverReady()) {
                launchServer()
                _ = await waitForServer()
            }
            await loadServerResources(refresh: true)
            appState.isRefreshingCatalog = false
        }
    }

    // MARK: - Wallpaper URL & Windows

    private func wallpaperURL() -> URL {
        var parts = URLComponents(url: serverURL, resolvingAgainstBaseURL: false)!
        // Native macOS Liquid Glass overlay renders the desktop clock directly above WKWebView,
        // so pass clock=0 to prevent duplicate HTML clock rendering inside WebKit.
        var items = [
            URLQueryItem(name: "wallpaper", value: "1"),
            URLQueryItem(name: "fit", value: appState.fitMode.rawValue),
            URLQueryItem(name: "scale", value: String(appState.scale)),
            URLQueryItem(name: "x", value: String(appState.offsetX)),
            URLQueryItem(name: "y", value: String(appState.offsetY)),
            URLQueryItem(name: "locked", value: appState.layoutLocked ? "1" : "0"),
            URLQueryItem(name: "background", value: appState.backgroundColorHex),
            URLQueryItem(name: "clock", value: "0"),
        ]
        let bgURLs = appState.backgroundImageURLs
        if bgURLs.count == 1 {
            items.append(URLQueryItem(name: "backgroundImage", value: bgURLs[0]))
        } else if bgURLs.count == 2 {
            items.append(URLQueryItem(name: "backgroundImageLeft", value: bgURLs[0]))
            items.append(URLQueryItem(name: "backgroundImageRight", value: bgURLs[1]))
        }
        if !appState.modelID.isEmpty {
            items.append(URLQueryItem(name: "model", value: appState.modelID))
        }
        parts.queryItems = items
        return parts.url!
    }

    private func desktopLevel() -> NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
    }

    private func displayID(for screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    private func screenSignature() -> String {
        NSScreen.screens.map { screen in
            let frame = screen.frame
            return String(
                format: "%u:%.0f,%.0f,%.0fx%.0f@%.2f",
                displayID(for: screen),
                frame.origin.x,
                frame.origin.y,
                frame.width,
                frame.height,
                screen.backingScaleFactor
            )
        }.sorted().joined(separator: ";")
    }

    private func updateAppNapActivity() {
        if appState.paused {
            endAppNapActivity()
        } else if appNapActivity == nil {
            appNapActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                reason: "Arknights Dynamic Wallpaper live rendering"
            )
        }
    }

    private func endAppNapActivity() {
        if let token = appNapActivity {
            ProcessInfo.processInfo.endActivity(token)
            appNapActivity = nil
        }
    }

    private func clockFrame(for screenFrame: NSRect) -> NSRect {
        let scale = CGFloat(appState.clockScale)
        let width = ceil(272.0 * scale + 96.0)
        let height = ceil(140.0 * scale + 104.0)
        let centerX = screenFrame.minX + screenFrame.width * CGFloat(appState.clockX / 100.0)
        let centerY = screenFrame.maxY - screenFrame.height * CGFloat(appState.clockY / 100.0)
        return NSRect(x: round(centerX - width / 2.0), y: round(centerY - height / 2.0), width: width, height: height)
    }

    private func updateClockWindows() {
        let shouldShow = appState.clockEnabled && !appState.paused
        let targetLevel = appState.interactionEnabled ? NSWindow.Level.normal : desktopLevel()
        let allowDrag = appState.interactionEnabled && appState.clockEnabled && !appState.clockLocked

        for entry in screenEntries {
            let clockWindow = entry.clockWindow
            if !shouldShow {
                if clockWindow.parent === entry.window {
                    entry.window.removeChildWindow(clockWindow)
                }
                clockWindow.orderOut(nil)
                continue
            }

            let targetFrame = clockFrame(for: entry.window.frame)
            if clockWindow.frame != targetFrame {
                clockWindow.setFrame(targetFrame, display: true)
            }
            clockWindow.level = targetLevel
            clockWindow.ignoresMouseEvents = !allowDrag
            if clockWindow.parent !== entry.window {
                entry.window.addChildWindow(clockWindow, ordered: .above)
            }
            clockWindow.order(.above, relativeTo: entry.window.windowNumber)
        }
    }

    private func updateInteractionHUD() {
        guard appState.interactionEnabled && !appState.paused else {
            interactionHUDWindow?.orderOut(nil)
            return
        }

        let primaryFrame = NSScreen.main?.frame ?? NSScreen.screens.first?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let hudWindow: InteractionHUDPanel
        if let existing = interactionHUDWindow {
            hudWindow = existing
        } else {
            let created = InteractionHUDPanel(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 68),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isFloatingPanel = true
            created.hidesOnDeactivate = false
            created.level = .floating
            created.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
            created.backgroundColor = .clear
            created.isOpaque = false
            created.hasShadow = false
            created.isReleasedWhenClosed = false
            created.onEscapePressed = { [weak self] in
                guard let self, self.appState.interactionEnabled else { return }
                self.toggleInteraction()
            }
            let controller = NSHostingController(rootView: InteractionHUDView(appState: appState))
            controller.sizingOptions = [.preferredContentSize]
            controller.view.wantsLayer = true
            controller.view.layer?.backgroundColor = NSColor.clear.cgColor
            created.contentViewController = controller
            interactionHUDWindow = created
            hudWindow = created
        }

        let fitting = hudWindow.contentViewController?.view.fittingSize ?? NSSize(width: 520, height: 68)
        let size = NSSize(width: max(360, ceil(fitting.width)), height: max(56, ceil(fitting.height)))
        let origin = NSPoint(
            x: round(primaryFrame.midX - size.width / 2.0),
            y: round(primaryFrame.minY + 24.0)
        )
        hudWindow.setFrame(NSRect(origin: origin, size: size), display: true)
        hudWindow.orderFrontRegardless()
    }

    private func makeWebView(frame: NSRect, label: String, reason: String) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.userContentController.add(self, name: "wallpaperTransform")
        configuration.userContentController.add(self, name: "wallpaperClock")
        let view = WKWebView(frame: frame, configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        view.autoresizingMask = [.width, .height]
        view.navigationDelegate = self
        let identifier = ObjectIdentifier(view)
        webViewLabels[identifier] = label
        pendingNavigationReasons[identifier] = reason
        attachDiagnostics(to: view)
        diagnose("webview.created", ["view": label, "reason": reason])
        view.load(URLRequest(url: wallpaperURL()))
        return view
    }

    private func rebuildWindows(reason: String) {
        let signature = screenSignature()
        diagnose("windows.rebuild-begin", ["reason": reason, "old-count": String(screenEntries.count), "screens": signature])

        for entry in screenEntries {
            entry.pointerState.resetImmediately()
            detachDiagnostics(from: entry.webView)
            if entry.clockWindow.parent === entry.window {
                entry.window.removeChildWindow(entry.clockWindow)
            }
            entry.clockWindow.close()
            entry.window.close()
        }
        screenEntries.removeAll()
        diagnosticWebViews.removeAll()
        webViewLabels.removeAll()
        pendingNavigationReasons.removeAll()
        lastWebContentRecovery.removeAll()

        let nativeColor = ColorHexHelper.nsColor(from: appState.backgroundColorHex)
        let targetLevel = appState.interactionEnabled ? NSWindow.Level.normal : desktopLevel()

        for screen in NSScreen.screens {
            let sid = displayID(for: screen)
            let label = "display-\(sid)"
            let window = WallpaperWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false,
                screen: screen
            )
            window.interactionActive = appState.interactionEnabled
            window.setFrame(screen.frame, display: true)
            window.level = targetLevel
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.backgroundColor = nativeColor
            window.isOpaque = true
            window.hasShadow = false
            window.ignoresMouseEvents = !appState.interactionEnabled
            window.acceptsMouseMovedEvents = appState.interactionEnabled
            window.isReleasedWhenClosed = false
            window.delegate = appState.diagnosticsEnabled ? self : nil
            window.onEscapePressed = { [weak self] in
                guard let self, self.appState.interactionEnabled else { return }
                self.toggleInteraction()
            }

            // Keep WallpaperWindow's contentView as pure WKWebView so WebGL/IOSurface
            // compositing is never occluded or disrupted by sibling SwiftUI/glass views.
            let bounds = NSRect(origin: .zero, size: screen.frame.size)
            let webView = makeWebView(frame: bounds, label: label, reason: "window-rebuild:\(reason)")
            window.contentView = webView

            let pointerState = ClockPointerState()
            let dragState = ClockWindowDragState()
            let initialClockRect = clockFrame(for: screen.frame)
            let clockWindow = PassiveOverlayWindow(
                contentRect: initialClockRect,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false,
                screen: screen
            )
            clockWindow.level = targetLevel
            clockWindow.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            clockWindow.backgroundColor = .clear
            clockWindow.isOpaque = false
            clockWindow.hasShadow = false
            clockWindow.ignoresMouseEvents = !(appState.interactionEnabled && appState.clockEnabled && !appState.clockLocked)
            clockWindow.isReleasedWhenClosed = false
            clockWindow.onEscapePressed = { [weak self] in
                guard let self, self.appState.interactionEnabled else { return }
                self.toggleInteraction()
            }

            let clockView = DesktopClockWindowView(
                appState: appState,
                pointerState: pointerState,
                dragState: dragState
            )
            let hostingView = ClockDragHostingView(
                rootView: clockView,
                appState: appState,
                dragState: dragState,
                screenFrameProvider: { [weak window] in window?.frame ?? screen.frame }
            )
            hostingView.frame = NSRect(origin: .zero, size: initialClockRect.size)
            hostingView.autoresizingMask = [.width, .height]
            clockWindow.contentView = hostingView

            if !appState.paused {
                window.orderFrontRegardless()
            }

            screenEntries.append(WallpaperScreenEntry(
                displayID: sid,
                window: window,
                clockWindow: clockWindow,
                webView: webView,
                pointerState: pointerState,
                dragState: dragState
            ))
        }

        lastScreenSignature = signature
        appState.updateDisplays()
        updateAppNapActivity()
        updateClockWindows()
        updateInteractionHUD()
        updateClockPointerMonitoring()
        diagnose("windows.rebuild-end", ["reason": reason, "new-count": String(screenEntries.count)])
    }

    // MARK: - Live JS Bridge Updates

    private func applyLayoutToWebViews() {
        let values: [String: Any] = [
            "fit": appState.fitMode.rawValue,
            "scale": appState.scale,
            "offsetX": appState.offsetX,
            "offsetY": appState.offsetY,
            "locked": appState.layoutLocked,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: values),
              let json = String(data: data, encoding: .utf8) else { return }
        screenEntries.forEach { $0.webView.evaluateJavaScript("window.__setWallpaperTransform?.(\(json))") }
    }

    private func applyBackgroundToWebViews() {
        let urls = appState.backgroundImageURLs
        let values: [String: Any] = [
            "color": appState.backgroundColorHex,
            "imageUrl": urls.count == 1 ? urls[0] : "",
            "imageUrls": urls,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: values),
              let json = String(data: data, encoding: .utf8) else { return }
        screenEntries.forEach { $0.webView.evaluateJavaScript("window.__setWallpaperBackground?.(\(json))") }
        let nativeColor = ColorHexHelper.nsColor(from: appState.backgroundColorHex)
        screenEntries.forEach { $0.window.backgroundColor = nativeColor }
    }

    private func reloadViews(reason: String) {
        diagnose("views.reload-requested", ["reason": reason, "count": String(screenEntries.count)])
        let request = URLRequest(url: wallpaperURL(), cachePolicy: .reloadIgnoringLocalCacheData)
        for entry in screenEntries {
            pendingNavigationReasons[ObjectIdentifier(entry.webView)] = reason
            entry.webView.load(request)
        }
    }

    // MARK: - Native Clock Pointer Perspective Monitoring

    private func updateClockPointerMonitoring() {
        guard appState.clockEnabled, appState.clockPointerPerspective, !appState.paused else {
            stopClockPointerMonitoring()
            for entry in screenEntries {
                entry.pointerState.setTarget(x: 0, y: 0)
            }
            return
        }

        if clockPointerGlobalMonitor == nil {
            clockPointerGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]) { [weak self] _ in
                Task { @MainActor [weak self] in self?.updateNativeClockPointer() }
            }
        }
        if clockPointerLocalMonitor == nil {
            clockPointerLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]) { [weak self] event in
                Task { @MainActor [weak self] in self?.updateNativeClockPointer() }
                return event
            }
        }
        updateNativeClockPointer(force: true)
    }

    private func stopClockPointerMonitoring() {
        if let monitor = clockPointerGlobalMonitor {
            NSEvent.removeMonitor(monitor)
            clockPointerGlobalMonitor = nil
        }
        if let monitor = clockPointerLocalMonitor {
            NSEvent.removeMonitor(monitor)
            clockPointerLocalMonitor = nil
        }
    }

    private func updateNativeClockPointer(force: Bool = false) {
        guard appState.clockEnabled, appState.clockPointerPerspective, !appState.paused else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - lastClockPointerUpdate >= 1.0 / 60.0 else { return }
        lastClockPointerUpdate = now
        let pointer = NSEvent.mouseLocation
        for entry in screenEntries {
            let frame = entry.window.frame
            let active = frame.contains(pointer)
            let x = Double(pointer.x - frame.minX)
            let y = Double(frame.maxY - pointer.y)
            entry.pointerState.aimAt(
                pointerX: x,
                pointerY: y,
                clockXPercent: appState.clockX,
                clockYPercent: appState.clockY,
                viewportWidth: Double(frame.width),
                viewportHeight: Double(frame.height),
                active: active
            )
        }
    }

    // MARK: - Interaction, Pause & Screen Topology

    private func toggleInteraction() {
        appState.interactionEnabled.toggle()
        let enabled = appState.interactionEnabled
        diagnose("interaction.changed", ["enabled": enabled ? "true" : "false"])

        if !enabled {
            interactionHUDWindow?.orderOut(nil)
        }

        for entry in screenEntries {
            entry.window.interactionActive = enabled
            if !enabled {
                entry.window.makeFirstResponder(nil)
                entry.window.resignKey()
                entry.window.resignMain()
            }
            entry.window.ignoresMouseEvents = !enabled
            entry.window.acceptsMouseMovedEvents = enabled
            entry.window.level = enabled ? .normal : desktopLevel()
            if !appState.paused {
                if enabled {
                    entry.window.makeKeyAndOrderFront(nil)
                } else {
                    entry.window.orderFrontRegardless()
                    entry.webView.needsDisplay = true
                    entry.webView.layer?.setNeedsDisplay()
                }
            }
        }

        updateClockWindows()
        updateInteractionHUD()

        if enabled {
            NSApp.activate(ignoringOtherApps: true)
        } else {
            verifyWebViewsAnimatingAfterExit()
        }
    }

    private func verifyWebViewsAnimatingAfterExit() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !self.appState.paused, !self.appState.interactionEnabled else { return }
            for entry in self.screenEntries {
                guard entry.window.occlusionState.contains(.visible) else { continue }
                let probeScript = """
                (() => {
                    window.__akAnimCheck = 0;
                    const bump = () => { window.__akAnimCheck++; };
                    requestAnimationFrame(bump);
                    requestAnimationFrame(() => requestAnimationFrame(bump));
                    return document.visibilityState;
                })()
                """
                _ = try? await entry.webView.evaluateJavaScript(probeScript)
                try? await Task.sleep(for: .milliseconds(220))
                guard !self.appState.paused, !self.appState.interactionEnabled,
                      entry.window.occlusionState.contains(.visible) else { continue }
                let ticks = (try? await entry.webView.evaluateJavaScript("window.__akAnimCheck || 0") as? NSNumber)?.intValue ?? 1
                if ticks == 0 {
                    self.diagnose("webview.animation-stalled-recover", ["view": self.label(for: entry.webView)])
                    // Force WindowServer & WebKit to re-emit visibility and restart CADisplayLink without reloading.
                    entry.window.orderOut(nil)
                    entry.window.orderFrontRegardless()
                    entry.webView.needsDisplay = true
                    self.updateClockWindows()
                }
            }
        }
    }

    private func togglePause() {
        appState.paused.toggle()
        let paused = appState.paused
        diagnose("pause.changed", ["paused": paused ? "true" : "false"])
        if paused {
            interactionHUDWindow?.orderOut(nil)
            for entry in screenEntries {
                if entry.clockWindow.parent === entry.window {
                    entry.window.removeChildWindow(entry.clockWindow)
                }
                entry.clockWindow.orderOut(nil)
                entry.window.orderOut(nil)
            }
        } else {
            screenEntries.forEach { $0.window.orderFrontRegardless() }
            updateClockWindows()
            updateInteractionHUD()
        }
        updateAppNapActivity()
        updateClockPointerMonitoring()
    }

    private func reload() {
        diagnose("menu.reload-selected")
        Task {
            if !(await serverReady()) {
                launchServer()
                _ = await waitForServer()
            }
            appState.serverState = .connected
            await loadServerResources(refresh: false)
            if screenEntries.isEmpty {
                rebuildWindows(reason: "manual-reload-empty")
            } else {
                reloadViews(reason: "manual-menu")
            }
        }
    }

    @objc private func screensChanged() {
        let current = screenSignature()
        diagnose("screens.parameters-notification", ["before": lastScreenSignature, "after": current])
        guard lastScreenSignature.isEmpty || current != lastScreenSignature else {
            diagnose("screens.rebuild-skipped", ["reason": "unchanged-signature"])
            return
        }
        rebuildWindows(reason: "screen-parameters-changed")
    }

    // MARK: - Diagnostics

    private func diagnose(_ event: String, _ fields: [String: String] = [:]) {
        guard appState.diagnosticsEnabled else { return }
        DiagnosticLog.shared.record(event, fields: fields)
    }

    private func setWorkspaceDiagnosticsEnabled(_ enabled: Bool) {
        guard enabled != workspaceDiagnosticsRegistered else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.willSleepNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        if enabled {
            names.forEach { center.addObserver(self, selector: #selector(workspaceEvent(_:)), name: $0, object: nil) }
        } else {
            names.forEach { center.removeObserver(self, name: $0, object: nil) }
        }
        workspaceDiagnosticsRegistered = enabled
    }

    @objc private func workspaceEvent(_ notification: Notification) {
        diagnose("workspace.notification", ["name": notification.name.rawValue])
    }

    private func attachDiagnostics(to view: WKWebView) {
        let identifier = ObjectIdentifier(view)
        guard appState.diagnosticsEnabled, diagnosticWebViews.insert(identifier).inserted else { return }
        let controller = view.configuration.userContentController
        controller.add(self, name: "wallpaperDiagnostics")
        controller.addUserScript(WKUserScript(source: WallpaperPageDiagnostics.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        view.navigationDelegate = self
        if view.url != nil {
            view.evaluateJavaScript(WallpaperPageDiagnostics.script) { _, error in
                guard let error else { return }
                let value = error as NSError
                DiagnosticLog.shared.record("diagnostics.script-injection-failed", fields: ["domain": value.domain, "code": String(value.code)])
            }
        }
    }

    private func detachDiagnostics(from view: WKWebView) {
        let identifier = ObjectIdentifier(view)
        guard diagnosticWebViews.remove(identifier) != nil else { return }
        let controller = view.configuration.userContentController
        view.evaluateJavaScript("window.__arkWallpaperDiagnosticsCleanup?.()")
        controller.removeScriptMessageHandler(forName: "wallpaperDiagnostics")
        controller.removeAllUserScripts()
    }

    private func applyDiagnosticsEnabled(_ enabled: Bool) {
        if enabled {
            DiagnosticLog.shared.setEnabled(true)
            setWorkspaceDiagnosticsEnabled(true)
            screenEntries.forEach { entry in
                entry.window.delegate = self
                attachDiagnostics(to: entry.webView)
            }
            diagnose("diagnostics.enabled", ["screens": screenSignature(), "views": String(screenEntries.count)])
        } else {
            diagnose("diagnostics.disabled")
            setWorkspaceDiagnosticsEnabled(false)
            screenEntries.forEach { entry in
                entry.window.delegate = nil
                detachDiagnostics(from: entry.webView)
            }
            DiagnosticLog.shared.flush()
            DiagnosticLog.shared.setEnabled(false)
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let values = message.body as? [String: Any] else { return }
        if message.name == "wallpaperDiagnostics" {
            guard appState.diagnosticsEnabled,
                  let event = values["event"] as? String,
                  WallpaperPageDiagnostics.allowedEvents.contains(event) else { return }
            var fields: [String: String] = ["view": message.webView.map { webViewLabels[ObjectIdentifier($0)] ?? "unknown" } ?? "unknown"]
            for key in ["navigationType", "visibility", "persisted", "prevented"] {
                if let value = values[key] { fields[key] = String(describing: value) }
            }
            diagnose("page.\(event)", fields)
            return
        }
        if message.name == "wallpaperClock" {
            let x = (values["x"] as? NSNumber)?.doubleValue ?? appState.clockX
            let y = (values["y"] as? NSNumber)?.doubleValue ?? appState.clockY
            appState.setClockPosition(x: x, y: y, persist: true)
            return
        }
        guard message.name == "wallpaperTransform" else { return }
        appState.applyTransformFromWeb(
            scale: (values["scale"] as? NSNumber)?.doubleValue,
            offsetX: (values["offsetX"] as? NSNumber)?.doubleValue,
            offsetY: (values["offsetY"] as? NSNumber)?.doubleValue
        )
    }

    // MARK: - WKNavigationDelegate & NSWindowDelegate

    private func label(for webView: WKWebView) -> String {
        webViewLabels[ObjectIdentifier(webView)] ?? "unknown"
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        let identifier = ObjectIdentifier(webView)
        let reason = pendingNavigationReasons.removeValue(forKey: identifier) ?? "external-or-webkit"
        diagnose("navigation.started", ["view": label(for: webView), "reason": reason])
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        diagnose("navigation.redirected", ["view": label(for: webView)])
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        diagnose("navigation.committed", ["view": label(for: webView)])
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        diagnose("navigation.finished", ["view": label(for: webView)])
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let value = error as NSError
        diagnose("navigation.provisional-failed", ["view": label(for: webView), "domain": value.domain, "code": String(value.code)])
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let value = error as NSError
        diagnose("navigation.failed", ["view": label(for: webView), "domain": value.domain, "code": String(value.code)])
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        diagnose("webview.content-process-terminated", ["view": label(for: webView)])
        let identifier = ObjectIdentifier(webView)
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastWebContentRecovery[identifier], now - last < 5.0 {
            return
        }
        lastWebContentRecovery[identifier] = now
        pendingNavigationReasons[identifier] = "content-process-recovery"
        webView.load(URLRequest(url: wallpaperURL(), cachePolicy: .reloadIgnoringLocalCacheData))
    }

    func windowDidBecomeKey(_ notification: Notification) { diagnoseWindow("window.did-become-key", notification) }
    func windowDidResignKey(_ notification: Notification) { diagnoseWindow("window.did-resign-key", notification) }
    func windowDidChangeScreen(_ notification: Notification) { diagnoseWindow("window.did-change-screen", notification) }
    func windowDidChangeOcclusionState(_ notification: Notification) { diagnoseWindow("window.occlusion-changed", notification) }
    func windowWillClose(_ notification: Notification) { diagnoseWindow("window.will-close", notification) }

    private func diagnoseWindow(_ event: String, _ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        diagnose(event, [
            "number": String(window.windowNumber),
            "occlusion": String(window.occlusionState.rawValue),
            "visible": window.isVisible ? "true" : "false",
        ])
    }

    // MARK: - Utility Actions

    private func openDiagnosticLog() {
        let url = DiagnosticLog.shared.fileURL
        DiagnosticLog.shared.flush()
        guard FileManager.default.fileExists(atPath: url.path) else {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "尚无诊断日志"
            alert.informativeText = "请先在「系统与诊断」中启用诊断模式并复现问题。诊断模式默认关闭。"
            alert.runModal()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func openViewer() {
        NSWorkspace.shared.open(serverURL)
    }

    private func openResources() {
        var components = URLComponents(url: serverURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "resources", value: "1")]
        if let target = components.url {
            NSWorkspace.shared.open(target)
        }
    }

    private func showProject() {
        guard !projectRoot.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: projectRoot, isDirectory: true)])
    }

    private func showStartupError() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "无法启动 Arknights 本地查看器"
        alert.informativeText = "请确认工程目录和 config/runtime.local.json 中的资源路径有效。"
        alert.alertStyle = .critical
        alert.runModal()
    }

    private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Right-Click Context Menu Selectors

    @objc private func openStudioFromMenu() { openStudioWindow(tab: nil) }
    @objc private func toggleInteractionAction() { toggleInteraction() }
    @objc private func togglePauseAction() { togglePause() }
    @objc private func reloadAction() { reload() }
    @objc private func openViewerAction() { openViewer() }
    @objc private func openResourcesAction() { openResources() }
    @objc private func quitAction() { quit() }
}

@main
struct ArknightsWallpaperApp {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }
}

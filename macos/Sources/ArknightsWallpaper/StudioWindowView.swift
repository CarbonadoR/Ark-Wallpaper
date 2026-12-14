import AppKit
import Combine
import SwiftUI

struct StudioWindowView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 205, ideal: 220, max: 245)
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 820, minHeight: 580)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    appState.onReloadWallpapers?()
                } label: {
                    Label("刷新壁纸", systemImage: "arrow.clockwise")
                }
                .help("重新加载所有屏幕壁纸")

                Button {
                    appState.onOpenViewer?()
                } label: {
                    Label("网页查看器", systemImage: "safari")
                }
                .help("在浏览器中打开完整查看器")
            }
        }
    }

    // MARK: - Sidebar
    private var sidebar: some View {
        VStack(spacing: 0) {
            // App Brand Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.094, green: 0.82, blue: 1.0), Color(red: 0.16, green: 0.45, blue: 0.92)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 32, height: 32)
                    Image(systemName: "diamond.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Ark Wallpaper")
                        .font(.system(size: 13.5, weight: .bold))
                    HStack(spacing: 5) {
                        Circle()
                            .fill(appState.serverState.isConnected ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                        Text(appState.serverState.label)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 12)

            // Navigation Tabs
            List(StudioTab.allCases, selection: $appState.selectedTab) { tab in
                Label(tab.title, systemImage: tab.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .tag(tab)
            }
            .listStyle(.sidebar)

            Divider()
                .padding(.horizontal, 12)

            // Sidebar Bottom Live Controls
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("当前壁纸")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    Text(appState.activeModelDisplayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(appState.activeModelSubtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 4)

                HStack(spacing: 6) {
                    Button {
                        appState.onToggleInteraction?()
                    } label: {
                        Label(appState.interactionEnabled ? "结束交互" : "交互", systemImage: appState.interactionEnabled ? "hand.tap.fill" : "hand.tap")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .arkGlassButtonStyle(prominent: appState.interactionEnabled)
                    .controlSize(.small)

                    Button {
                        appState.onTogglePause?()
                    } label: {
                        Image(systemName: appState.paused ? "play.fill" : "pause.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 24)
                    }
                    .arkGlassButtonStyle(prominent: false)
                    .controlSize(.small)
                    .help(appState.paused ? "继续壁纸" : "暂停壁纸")
                }
            }
            .padding(12)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch appState.selectedTab {
        case .gallery:
            GalleryTabView(appState: appState)
        case .canvas:
            CanvasTabView(appState: appState)
        case .clock:
            ClockStudioTabView(appState: appState)
        case .system:
            SystemTabView(appState: appState)
        }
    }
}

// MARK: - Tab 1: Operator & Model Gallery

struct GalleryTabView: View {
    @ObservedObject var appState: AppState

    @State private var query = ""
    @State private var kindFilter: ModelKindFilter = .all
    @State private var selectedGroupID: String?
    @State private var showManualIDPopover = false
    @State private var manualIDInput = ""
    @State private var copiedModelID: String?

    private var filteredGroups: [CatalogGroup] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.catalogGroups.filter { group in
            group.models.contains(where: { kindFilter.matches($0) })
                && (needle.isEmpty || group.searchableText.contains(needle))
        }
    }

    private var currentGroup: CatalogGroup? {
        if let selectedGroupID, let match = filteredGroups.first(where: { $0.id == selectedGroupID }) {
            return match
        }
        if let activeGroupID = appState.activePair?.group.id,
           let match = filteredGroups.first(where: { $0.id == activeGroupID }) {
            return match
        }
        return filteredGroups.first
    }

    var body: some View {
        VStack(spacing: 0) {
            galleryHeader
            Divider()
            if appState.catalogGroups.isEmpty {
                emptyCatalogState
            } else {
                HSplitView {
                    groupListColumn
                        .frame(minWidth: 230, idealWidth: 260, maxWidth: 310)
                    modelDetailColumn
                        .frame(minWidth: 360, maxWidth: .infinity)
                }
            }
        }
        .onAppear {
            if selectedGroupID == nil {
                selectedGroupID = appState.activePair?.group.id ?? appState.catalogGroups.first?.id
            }
        }
    }

    private var galleryHeader: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    TextField("搜索干员名称、皮肤或 16 位资源 ID…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )

                Button {
                    manualIDInput = appState.modelID
                    showManualIDPopover = true
                } label: {
                    Label("资源 ID", systemImage: "number")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .arkGlassButtonStyle(prominent: false)
                .controlSize(.small)
                .popover(isPresented: $showManualIDPopover, arrowEdge: .bottom) {
                    manualIDPopover
                }

                Button {
                    appState.onRefreshCatalog?()
                } label: {
                    if appState.isRefreshingCatalog {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .arkGlassButtonStyle(prominent: false)
                .controlSize(.small)
                .help("重新扫描本地资源目录")
            }

            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(ModelKindFilter.allCases) { filter in
                            let selected = kindFilter == filter
                            Button {
                                kindFilter = filter
                            } label: {
                                Text(filter.title)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? .white : .secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        Capsule()
                                            .fill(selected ? Color.accentColor : Color.primary.opacity(0.06))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer(minLength: 8)

                Text("\(filteredGroups.count) 位干员")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var manualIDPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("指定 16 位资源 ID")
                .font(.system(size: 13, weight: .semibold))
            Text("粘贴完整查看器中的 16 位模型 ID，留空则自动选择首个动态立绘。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("例如 a1b2c3d4e5f60718", text: $manualIDInput)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
            HStack {
                Button("自动选择") {
                    appState.selectModel(id: "")
                    showManualIDPopover = false
                }
                .controlSize(.small)
                Spacer()
                Button("取消") {
                    showManualIDPopover = false
                }
                .controlSize(.small)
                Button("应用") {
                    appState.selectModel(id: manualIDInput)
                    showManualIDPopover = false
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private var groupListColumn: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(filteredGroups) { group in
                    let isSelected = currentGroup?.id == group.id
                    let isActiveWallpaper = appState.activePair?.group.id == group.id
                    let avatarURL = group.models.compactMap(\.imageUrl).first.flatMap { appState.absoluteURL(for: $0) }

                    Button {
                        selectedGroupID = group.id
                    } label: {
                        HStack(spacing: 9) {
                            ZStack(alignment: .bottomTrailing) {
                                if let avatarURL {
                                    AsyncLocalImage(url: avatarURL, contentMode: .fill)
                                        .frame(width: 30, height: 30)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                } else {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.accentColor.opacity(isSelected ? 0.22 : 0.10))
                                        .frame(width: 30, height: 30)
                                        .overlay(
                                            Image(systemName: "sparkles")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                        )
                                }

                                if isActiveWallpaper {
                                    Circle()
                                        .fill(Color(red: 0.094, green: 0.82, blue: 1.0))
                                        .frame(width: 8, height: 8)
                                        .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 1))
                                        .offset(x: 2, y: 2)
                                }
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.name)
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(group.skinName.isEmpty ? group.id : group.skinName)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)

                            Text("\(group.models.count)")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
        }
    }

    private var modelDetailColumn: some View {
        ScrollView {
            if let group = currentGroup {
                let matching = group.models.filter { kindFilter.matches($0) }
                let models = matching.isEmpty ? group.models : matching

                VStack(alignment: .leading, spacing: 16) {
                    // Operator Header
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(group.name)
                                .font(.system(size: 20, weight: .bold))
                            HStack(spacing: 8) {
                                Text(group.id)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                if !group.skinName.isEmpty {
                                    Text("·")
                                        .foregroundStyle(.tertiary)
                                    Text(group.skinName)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        Spacer()
                        Text("\(models.count) 项可用资源")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }

                    // Model Cards Grid
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 12)], spacing: 12) {
                        ForEach(models) { model in
                            modelCard(model, in: group)
                        }
                    }
                }
                .padding(18)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("没有匹配的干员资源")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Button("清除筛选条件") {
                        query = ""
                        kindFilter = .all
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, minHeight: 360)
            }
        }
    }

    private func modelCard(_ model: CatalogModel, in group: CatalogGroup) -> some View {
        let isActive = appState.activePair?.model.id == model.id
        let title = (model.outfit?.isEmpty == false) ? model.outfit! : model.kindLabel

        return VStack(alignment: .leading, spacing: 10) {
            // Visual Banner
            ZStack(alignment: .topLeading) {
                if let relative = model.imageUrl, let url = appState.absoluteURL(for: relative) {
                    AsyncLocalImage(url: url, contentMode: .fill)
                        .frame(height: 112)
                        .clipped()
                } else {
                    LinearGradient(
                        colors: model.isDynamic
                            ? [Color(red: 0.06, green: 0.14, blue: 0.19), Color(red: 0.04, green: 0.07, blue: 0.11)]
                            : [Color(red: 0.10, green: 0.11, blue: 0.14), Color(red: 0.06, green: 0.06, blue: 0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(height: 112)
                    .overlay(
                        VStack(spacing: 6) {
                            Image(systemName: model.isDynamic ? "sparkles.tv" : "photo.artframe")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(model.isDynamic ? Color(red: 0.094, green: 0.82, blue: 1.0) : .secondary)
                            Text(model.technicalSummary)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.68))
                        }
                    )
                }

                HStack {
                    Text(model.kindShortBadge)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.55)))

                    Spacer()

                    if isActive {
                        Label("使用中", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.green.opacity(0.85)))
                    }
                }
                .padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text("\(model.kindLabel) · \(model.technicalSummary)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                Text(model.id)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.id, forType: .string)
                    copiedModelID = model.id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        if copiedModelID == model.id { copiedModelID = nil }
                    }
                } label: {
                    Image(systemName: copiedModelID == model.id ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10))
                        .foregroundStyle(copiedModelID == model.id ? .green : .secondary)
                }
                .buttonStyle(.plain)
                .help("复制 16 位资源 ID")

                Spacer()

                Button {
                    appState.selectModel(id: model.id)
                } label: {
                    Text(isActive ? "重新载入" : "设为壁纸")
                        .font(.system(size: 11, weight: .semibold))
                }
                .arkGlassButtonStyle(prominent: !isActive)
                .controlSize(.small)
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(.regularMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(
                            isActive ? Color(red: 0.094, green: 0.82, blue: 1.0).opacity(0.65) : Color.primary.opacity(0.08),
                            lineWidth: isActive ? 1.5 : 0.75
                        )
                )
        )
    }

    private var emptyCatalogState: some View {
        VStack(spacing: 12) {
            Image(systemName: appState.serverState.isConnected ? "tray" : "bolt.horizontal.circle")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)
            Text(appState.serverState.isConnected ? "尚未扫描到美术资源" : appState.serverState.label)
                .font(.system(size: 14, weight: .semibold))
            Text("请确认 config/runtime.local.json 中的资源路径有效，或点击刷新重新加载。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("重新扫描资源") {
                    appState.onRefreshCatalog?()
                }
                .arkGlassButtonStyle(prominent: true)
                .controlSize(.regular)

                Button {
                    appState.onOpenResources?()
                } label: {
                    Label("资源下载与更新", systemImage: "arrow.down.circle")
                }
                .arkGlassButtonStyle(prominent: false)
                .controlSize(.regular)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Tab 2: Canvas & Background

struct CanvasTabView: View {
    @ObservedObject var appState: AppState

    private var currentBackgroundIsBlur: Bool {
        appState.backgroundImageID.hasSuffix(":blur")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Card 1: Fit, Scale & Offset
                GlassSectionCard(
                    title: "画面填充与位置",
                    subtitle: "实时热更新到所有屏幕，无需重载模型",
                    symbol: "arrow.up.left.and.arrow.down.right",
                    trailing: {
                        Button("重置布局") {
                            appState.resetLayoutOnly()
                        }
                        .arkGlassButtonStyle(prominent: false)
                        .controlSize(.small)
                    }
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Visual 5-button Fit Mode Picker
                        HStack(spacing: 8) {
                            ForEach(FitMode.allCases) { mode in
                                let selected = appState.fitMode == mode
                                Button {
                                    appState.setFitMode(mode)
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: mode.symbol)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(selected ? Color.accentColor : .secondary)
                                        Text(mode.shortTitle)
                                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                            .foregroundStyle(selected ? .primary : .secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .background(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                    .strokeBorder(selected ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1)
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                                .help(mode.fullTitle)
                            }
                        }

                        Divider()

                        PrecisionSliderRow(
                            title: "缩放比例",
                            symbol: "plus.magnifyingglass",
                            value: Binding(
                                get: { appState.scale },
                                set: { appState.setScale($0) }
                            ),
                            range: 0.25...3.0,
                            formattedValue: String(format: "%.0f%%", appState.scale * 100),
                            defaultValue: 1.0
                        )

                        PrecisionSliderRow(
                            title: "水平偏移",
                            symbol: "arrow.left.and.right",
                            value: Binding(
                                get: { appState.offsetX },
                                set: { appState.setOffsetX($0) }
                            ),
                            range: -100...100,
                            formattedValue: String(format: "%+.0f%%", appState.offsetX),
                            defaultValue: 0.0
                        )

                        PrecisionSliderRow(
                            title: "垂直偏移",
                            symbol: "arrow.up.and.down",
                            value: Binding(
                                get: { appState.offsetY },
                                set: { appState.setOffsetY($0) }
                            ),
                            range: -100...100,
                            formattedValue: String(format: "%+.0f%%", appState.offsetY),
                            defaultValue: 0.0
                        )

                        Divider()

                        HStack {
                            Toggle(isOn: Binding(
                                get: { appState.layoutLocked },
                                set: { appState.setLayoutLocked($0) }
                            )) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("锁定壁纸尺寸与位置")
                                        .font(.system(size: 12.5, weight: .medium))
                                    Text("开启后可在交互模式中安心点击角色触发动作，不会误拖动画面")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            Spacer(minLength: 10)

                            Button {
                                if appState.layoutLocked { appState.setLayoutLocked(false) }
                                if !appState.interactionEnabled { appState.onToggleInteraction?() }
                            } label: {
                                Label("进入桌面拖动", systemImage: "hand.draw")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .arkGlassButtonStyle(prominent: false)
                            .controlSize(.small)
                        }
                    }
                }

                // Card 2: Background Scene & Color
                GlassSectionCard(
                    title: "背景场景与底色",
                    subtitle: "当前：\(appState.activeBackgroundName)",
                    symbol: "photo.on.rectangle.angled"
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Color Row
                        HStack(spacing: 12) {
                            ColorPicker(
                                "底色",
                                selection: Binding(
                                    get: { ColorHexHelper.color(from: appState.backgroundColorHex) },
                                    set: { appState.setBackgroundColor(hex: ColorHexHelper.hex(from: $0)) }
                                ),
                                supportsOpacity: false
                            )
                            .font(.system(size: 12.5, weight: .medium))
                            .fixedSize()

                            Text(appState.backgroundColorHex)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))

                            Spacer()

                            HStack(spacing: 6) {
                                ForEach(ColorHexHelper.presets) { preset in
                                    let active = appState.backgroundColorHex == preset.hex
                                    Button {
                                        appState.setBackgroundColor(hex: preset.hex)
                                    } label: {
                                        Circle()
                                            .fill(ColorHexHelper.color(from: preset.hex))
                                            .frame(width: 20, height: 20)
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(active ? Color.accentColor : Color.primary.opacity(0.25), lineWidth: active ? 2 : 0.75)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .help("\(preset.name) (\(preset.hex))")
                                }
                            }
                        }

                        Divider()

                        // Background Scenes Thumbnail Grid
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 190), spacing: 10)], spacing: 10) {
                            // Pure Color Tile
                            pureColorBackgroundTile

                            ForEach(appState.backgroundFamilies) { family in
                                backgroundFamilyTile(family)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private var pureColorBackgroundTile: some View {
        let selected = appState.backgroundImageID.isEmpty
        return Button {
            appState.setBackgroundImageID("")
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(ColorHexHelper.color(from: appState.backgroundColorHex))
                    .frame(height: 78)
                    .overlay(
                        VStack(spacing: 4) {
                            Image(systemName: "paintpalette")
                                .font(.system(size: 18, weight: .light))
                                .foregroundStyle(.white.opacity(0.75))
                            Text("仅背景色")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 2 : 0.75)
                    )

                HStack {
                    Text("无背景图")
                        .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.tint)
                    }
                }
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.03))
            )
        }
        .buttonStyle(.plain)
    }

    private func backgroundFamilyTile(_ family: BackgroundFamily) -> some View {
        let isHDSelected = family.hdBackground?.id == appState.backgroundImageID
        let isBlurSelected = family.blurBackground?.id == appState.backgroundImageID
        let isSelected = isHDSelected || isBlurSelected
        let previewURL = family.previewRelativeURL.flatMap { appState.absoluteURL(for: $0) }

        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                AsyncLocalImage(url: previewURL, contentMode: .fill)
                    .frame(height: 78)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: isSelected ? 2 : 0.75)
                    )
                    .onTapGesture {
                        if let hd = family.hdBackground {
                            appState.setBackgroundImageID(hd.id)
                        } else if let blur = family.blurBackground {
                            appState.setBackgroundImageID(blur.id)
                        }
                    }

                // HD / Blur quick chips
                HStack(spacing: 4) {
                    if let hd = family.hdBackground {
                        Button("高清") {
                            appState.setBackgroundImageID(hd.id)
                        }
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(isHDSelected ? .white : .white.opacity(0.82))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(isHDSelected ? Color.accentColor : Color.black.opacity(0.55)))
                        .buttonStyle(.plain)
                    }
                    if let blur = family.blurBackground {
                        Button("模糊") {
                            appState.setBackgroundImageID(blur.id)
                        }
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(isBlurSelected ? .white : .white.opacity(0.82))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(isBlurSelected ? Color.accentColor : Color.black.opacity(0.55)))
                        .buttonStyle(.plain)
                    }
                }
                .padding(5)
            }

            HStack {
                Text(family.displayName)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tint)
                }
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.03))
        )
    }
}

// MARK: - Tab 3: Desktop Clock Studio

struct ClockStudioTabView: View {
    @ObservedObject var appState: AppState
    @State private var previewSnapshot = ClockTimeSnapshot.current()
    @State private var hoverRotateX: Double = 0
    @State private var hoverRotateY: Double = 0

    private let previewTicker = Timer.publish(every: 1.0, tolerance: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                livePreviewStage

                // Card 1: Theme Gallery
                GlassSectionCard(
                    title: "时钟主题与材质",
                    subtitle: "液态玻璃主题直接折射桌面动态立绘，同时完整保留明日方舟终端风格",
                    symbol: "sparkles",
                    trailing: {
                        Button("恢复默认") {
                            appState.resetClockOnly()
                        }
                        .arkGlassButtonStyle(prominent: false)
                        .controlSize(.small)
                    }
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(ClockThemeCategory.allCases, id: \.self) { category in
                            let themes = ClockTheme.allCases.filter { $0.category == category }
                            VStack(alignment: .leading, spacing: 8) {
                                Text(category.rawValue)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.secondary)

                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 155, maximum: 220), spacing: 10)], spacing: 10) {
                                    ForEach(themes) { theme in
                                        clockThemeTile(theme)
                                    }
                                }
                            }
                        }
                    }
                }

                // Card 2: Size, Position & Quick Snap Grid
                GlassSectionCard(
                    title: "尺寸、坐标与停靠",
                    subtitle: "支持精细坐标滑动、九宫格一键停靠，或在桌面交互模式下直接拖动",
                    symbol: "rectangle.3.group"
                ) {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(spacing: 12) {
                            PrecisionSliderRow(
                                title: "时钟尺寸",
                                symbol: "textformat.size",
                                value: Binding(
                                    get: { appState.clockScale },
                                    set: { appState.setClockScale($0) }
                                ),
                                range: 0.5...2.0,
                                formattedValue: String(format: "%.0f%%", appState.clockScale * 100),
                                defaultValue: 1.0
                            )

                            PrecisionSliderRow(
                                title: "水平位置 (X)",
                                symbol: "arrow.left.and.right",
                                value: Binding(
                                    get: { appState.clockX },
                                    set: { appState.setClockPosition(x: $0, y: appState.clockY, persist: true) }
                                ),
                                range: 4...96,
                                formattedValue: String(format: "%.0f%%", appState.clockX),
                                defaultValue: AppState.defaultClockX
                            )

                            PrecisionSliderRow(
                                title: "垂直位置 (Y)",
                                symbol: "arrow.up.and.down",
                                value: Binding(
                                    get: { appState.clockY },
                                    set: { appState.setClockPosition(x: appState.clockX, y: $0, persist: true) }
                                ),
                                range: 6...94,
                                formattedValue: String(format: "%.0f%%", appState.clockY),
                                defaultValue: AppState.defaultClockY
                            )

                            Divider()

                            HStack(spacing: 16) {
                                Toggle("显示秒数", isOn: Binding(
                                    get: { appState.clockShowSeconds },
                                    set: { appState.setClockShowSeconds($0) }
                                ))
                                .toggleStyle(.switch)
                                .controlSize(.small)

                                Toggle("锁定位置", isOn: Binding(
                                    get: { appState.clockLocked },
                                    set: { appState.setClockLocked($0) }
                                ))
                                .toggleStyle(.switch)
                                .controlSize(.small)

                                Spacer()
                            }
                            .font(.system(size: 12, weight: .medium))
                        }

                        // 9-Point Anchor Snap Pad
                        VStack(spacing: 8) {
                            Text("快捷停靠")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)

                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(42), spacing: 6), count: 3), spacing: 6) {
                                ForEach(ClockPositionPreset.grid) { preset in
                                    let isNear = abs(appState.clockX - preset.x) < 6 && abs(appState.clockY - preset.y) < 6
                                    Button {
                                        appState.setClockPosition(x: preset.x, y: preset.y, persist: true)
                                    } label: {
                                        Text(preset.label)
                                            .font(.system(size: 10.5, weight: isNear ? .semibold : .medium))
                                            .foregroundStyle(isNear ? .white : .secondary)
                                            .frame(width: 42, height: 32)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(isNear ? Color.accentColor : Color.primary.opacity(0.06))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                                    )
                            )
                        }
                    }
                }

                // Card 3: 3D Perspective & Pointer Tracking
                GlassSectionCard(
                    title: "3D 空间透视与视线跟随",
                    subtitle: "原生 60fps 阻尼跟踪，关闭后自动释放系统监听与计时器",
                    symbol: "cube.transparent"
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("固定倾斜角度")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            Picker("固定透视", selection: Binding(
                                get: { appState.clockPerspective },
                                set: { appState.setClockPerspective($0) }
                            )) {
                                ForEach(ClockPerspective.allCases) { p in
                                    Text(p.title).tag(p)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 210)
                        }

                        Divider()

                        Toggle(isOn: Binding(
                            get: { appState.clockPointerPerspective },
                            set: { appState.setClockPointerPerspective($0) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("透视随鼠标移动")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("即使在桌面点击穿透与锁定时仍平滑响应光标方位（上限 ±9° / ±13°）")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                }
            }
            .padding(20)
        }
        .onReceive(previewTicker) { date in
            previewSnapshot = ClockTimeSnapshot.current(from: date)
        }
    }

    private var livePreviewStage: some View {
        ZStack {
            // Atmospheric Preview Backdrop
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.09, blue: 0.14),
                    Color(red: 0.11, green: 0.16, blue: 0.24),
                    Color(red: 0.06, green: 0.08, blue: 0.12),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Ambient light orbs so Liquid Glass refraction is vividly visible in preview
            Circle()
                .fill(appState.clockTheme.accentColor.opacity(0.32))
                .frame(width: 220, height: 220)
                .blur(radius: 56)
                .offset(x: -120, y: -40)

            Circle()
                .fill(Color(red: 0.35, green: 0.48, blue: 0.96).opacity(0.28))
                .frame(width: 200, height: 200)
                .blur(radius: 52)
                .offset(x: 140, y: 50)

            if appState.clockEnabled {
                DesktopClockCard(
                    theme: appState.clockTheme,
                    snapshot: previewSnapshot,
                    showSeconds: appState.clockShowSeconds,
                    perspective: appState.clockPerspective,
                    pointerRotateX: appState.clockPointerPerspective ? hoverRotateX : 0,
                    pointerRotateY: appState.clockPointerPerspective ? hoverRotateY : 0,
                    scale: min(1.15, max(0.62, appState.clockScale)),
                    clockX: appState.clockX,
                    clockY: appState.clockY,
                    isMovable: false,
                    isDragging: false,
                    assets: appState.clockAssetImages
                )
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "clock.badge.xmark")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.white.opacity(0.5))
                    Text("桌面时钟已隐藏")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }

            // Stage Overlay Header Controls
            VStack {
                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(appState.clockTheme.accentColor)
                            .frame(width: 7, height: 7)
                        Text("实时预览 · \(appState.clockTheme.title)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .arkGlassCapsule(clear: true, tint: nil, interactive: false)

                    Spacer()

                    Toggle(isOn: Binding(
                        get: { appState.clockEnabled },
                        set: { appState.setClockEnabled($0) }
                    )) {
                        Text("显示时钟")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .arkGlassCapsule(clear: true, tint: nil, interactive: false)
                }
                Spacer()
                if appState.clockEnabled && appState.clockPointerPerspective {
                    Text("移动鼠标悬停此处可预览动态透视效果")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .padding(12)
        }
        .frame(height: 224)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 0.75)
        )
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                guard appState.clockPointerPerspective else { return }
                let cx = 280.0
                let cy = 112.0
                withAnimation(.interactiveSpring(response: 0.25, dampingFraction: 0.82)) {
                    hoverRotateY = min(13, max(-13, (location.x - cx) / 22.0))
                    hoverRotateX = min(9, max(-9, (cy - location.y) / 16.0))
                }
            case .ended:
                withAnimation(.easeOut(duration: 0.35)) {
                    hoverRotateX = 0
                    hoverRotateY = 0
                }
            }
        }
    }

    private func clockThemeTile(_ theme: ClockTheme) -> some View {
        let selected = appState.clockTheme == theme
        return Button {
            appState.setClockTheme(theme)
            if !appState.clockEnabled { appState.setClockEnabled(true) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                // Miniature stylized swatch
                ZStack(alignment: .leading) {
                    themeSwatchBackground(theme)
                        .frame(height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack(spacing: 6) {
                        if theme != .liquidClear && theme != .monochrome {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(theme.accentColor)
                                .frame(width: 2.5, height: 26)
                        }
                        Text("12:05")
                            .font(
                                theme == .monochrome
                                    ? .custom("AvenirNext-Heavy", size: 20)
                                    : .system(size: 20, weight: theme == .liquidClear ? .thin : .medium, design: theme == .liquidGlass || theme == .liquidClear ? .rounded : .monospaced)
                            )
                            .foregroundStyle(theme == .lonetrail || theme == .volcano ? Color(red: 0.14, green: 0.2, blue: 0.28) : .white)
                        Spacer()
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(theme.accentColor)
                        }
                    }
                    .padding(.horizontal, 12)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(theme.subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(8)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selected ? theme.accentColor.opacity(0.14) : Color.primary.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(selected ? theme.accentColor.opacity(0.75) : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 0.75)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func themeSwatchBackground(_ theme: ClockTheme) -> some View {
        switch theme {
        case .liquidGlass:
            LinearGradient(colors: [Color(red: 0.22, green: 0.34, blue: 0.48), Color(red: 0.14, green: 0.20, blue: 0.30)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.32), lineWidth: 0.75))
        case .liquidClear:
            LinearGradient(colors: [Color(red: 0.12, green: 0.16, blue: 0.26), Color(red: 0.22, green: 0.26, blue: 0.36)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .rhodesGlass:
            LinearGradient(colors: [Color(red: 0.05, green: 0.18, blue: 0.24), Color(red: 0.06, green: 0.10, blue: 0.15)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.cyan.opacity(0.42), lineWidth: 0.75))
        case .rhodes:
            LinearGradient(colors: [Color(red: 0.02, green: 0.04, blue: 0.05), Color(red: 0.05, green: 0.09, blue: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .lonetrail:
            LinearGradient(colors: [Color(red: 0.92, green: 0.94, blue: 0.92), Color(red: 0.70, green: 0.79, blue: 0.80)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .rainbowsix:
            LinearGradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.05), Color(red: 0.12, green: 0.13, blue: 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .volcano:
            LinearGradient(colors: [Color(red: 1.0, green: 0.96, blue: 0.88), Color(red: 0.74, green: 0.89, blue: 0.92)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .monochrome:
            LinearGradient(colors: [Color(red: 0.18, green: 0.19, blue: 0.21), Color(red: 0.08, green: 0.09, blue: 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

// MARK: - Tab 4: System, Displays & Diagnostics

struct SystemTabView: View {
    @ObservedObject var appState: AppState
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Card 1: Local Server & Resource Stats
                GlassSectionCard(
                    title: "本地资源服务",
                    subtitle: appState.serverURL.absoluteString,
                    symbol: "server.rack",
                    trailing: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(appState.serverState.isConnected ? Color.green : Color.orange)
                                .frame(width: 7, height: 7)
                            Text(appState.serverState.label)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(appState.serverState.isConnected ? .green : .orange)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                ) {
                    VStack(spacing: 14) {
                        HStack(spacing: 10) {
                            statBadge(label: "干员组", value: "\(appState.catalogStats?.groups ?? 0)", symbol: "person.2")
                            statBadge(label: "资源模型", value: "\(appState.catalogStats?.models ?? 0)", symbol: "sparkles")
                            statBadge(label: "背景场景", value: "\(appState.backgroundFamilies.count)", symbol: "photo.stack")
                            statBadge(label: "资源异常", value: "\(appState.catalogStats?.issues ?? 0)", symbol: "exclamationmark.triangle")
                        }

                        HStack(spacing: 10) {
                            Button {
                                appState.onRefreshCatalog?()
                            } label: {
                                Label("重新扫描资源目录", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .arkGlassButtonStyle(prominent: false)
                            .controlSize(.regular)

                            Button {
                                appState.onReloadWallpapers?()
                            } label: {
                                Label("重新加载全部壁纸", systemImage: "arrow.clockwise")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .arkGlassButtonStyle(prominent: false)
                            .controlSize(.regular)

                            Spacer()
                        }
                    }
                }

                // Card 2: Displays Topology
                GlassSectionCard(
                    title: "显示器拓扑",
                    subtitle: "检测到 \(appState.displays.count) 块屏幕，仅在显示器参数变化时重建窗口",
                    symbol: "display.2"
                ) {
                    VStack(spacing: 8) {
                        ForEach(appState.displays) { display in
                            HStack {
                                Image(systemName: "display")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 6) {
                                        Text(display.name)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        if display.isMain {
                                            Text("主显示器")
                                                .font(.system(size: 9.5, weight: .semibold))
                                                .foregroundStyle(.tint)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1.5)
                                                .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                                        }
                                    }
                                    Text("ID \(display.id)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                Spacer()
                                Text("\(display.width) × \(display.height) · \(String(format: "%.0fx", display.scaleFactor))")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
                        }
                    }
                }

                // Card 3: Tools & Diagnostics
                GlassSectionCard(
                    title: "工具与诊断日志",
                    subtitle: "诊断模式默认关闭，关闭时不注册系统观察者或写入日志",
                    symbol: "stethoscope"
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle(isOn: Binding(
                            get: { appState.diagnosticsEnabled },
                            set: { appState.setDiagnosticsEnabled($0) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("启用低开销诊断模式")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("记录屏幕拓扑、导航生命周期与 WebGL 上下文事件至 ~/Library/Logs/Ark-Wallpaper/")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        Divider()

                        HStack(spacing: 10) {
                            Button {
                                appState.onOpenViewer?()
                            } label: {
                                Label("打开完整网页查看器", systemImage: "safari")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .arkGlassButtonStyle(prominent: false)

                            Button {
                                appState.onOpenResources?()
                            } label: {
                                Label("资源下载与更新", systemImage: "arrow.down.circle")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .arkGlassButtonStyle(prominent: false)

                            Button {
                                appState.onShowProject?()
                            } label: {
                                Label("在访达中显示工程", systemImage: "folder")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .arkGlassButtonStyle(prominent: false)

                            Button {
                                appState.onOpenDiagnosticLog?()
                            } label: {
                                Label("查看日志", systemImage: "doc.text.magnifyingglass")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .arkGlassButtonStyle(prominent: false)

                            Spacer()
                        }
                    }
                }

                // Card 4: Reset
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("恢复出厂外观配置")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("重置画布缩放偏移、背景与桌面时钟设置（保留当前所选干员 ID）")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("恢复全部默认", role: .destructive) {
                        confirmReset = true
                    }
                    .arkGlassButtonStyle(prominent: false)
                    .controlSize(.regular)
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.regularMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.red.opacity(0.18), lineWidth: 0.75)
                        )
                )
                .alert("恢复全部默认设置？", isPresented: $confirmReset) {
                    Button("取消", role: .cancel) {}
                    Button("恢复默认", role: .destructive) {
                        appState.resetAllSettings()
                    }
                } message: {
                    Text("将重置壁纸填充缩放、背景色调以及桌面时钟的位置与主题。")
                }
            }
            .padding(20)
        }
    }

    private func statBadge(label: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))
    }
}

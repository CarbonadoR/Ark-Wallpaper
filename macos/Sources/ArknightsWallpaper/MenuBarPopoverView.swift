import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var appState: AppState
    let closePopover: () -> Void

    private var bothLocked: Bool {
        appState.layoutLocked && appState.clockLocked
    }

    var body: some View {
        VStack(spacing: 12) {
            heroCard
            controlTiles
            if appState.clockEnabled {
                quickClockThemeStrip
            }
            footerActions
        }
        .padding(14)
        .frame(width: 348)
    }

    // MARK: - Hero Status Card
    private var heroCard: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.094, green: 0.82, blue: 1.0).opacity(0.28),
                                Color(red: 0.16, green: 0.36, blue: 0.65).opacity(0.24),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 44, height: 44)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(.white.opacity(0.22), lineWidth: 0.75)
                    )

                if let pair = appState.activePair,
                   let imgUrl = pair.model.imageUrl,
                   let absolute = appState.absoluteURL(for: imgUrl) {
                    AsyncLocalImage(url: absolute, contentMode: .fill)
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    Image(systemName: appState.activePair?.model.isDynamic == false ? "photo.fill" : "sparkles")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(red: 0.094, green: 0.82, blue: 1.0))
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(appState.activeModelDisplayTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)

                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 6.5, height: 6.5)
                        .help(appState.serverState.label)
                }

                Text(appState.serverState.isConnected ? appState.activeModelSubtitle : appState.serverState.label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                closePopover()
                appState.onOpenStudio?(.gallery)
            } label: {
                Text("更换")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .arkGlassButtonStyle(prominent: false)
            .controlSize(.small)
        }
        .padding(11)
        .arkGlassSurface(cornerRadius: 16, clear: false, tint: nil, interactive: false)
    }

    private var statusDotColor: Color {
        switch appState.serverState {
        case .connected: return .green
        case .connecting: return .orange
        case .failed: return .red
        }
    }

    // MARK: - 2x2 Control Center Tiles
    private var controlTiles: some View {
        arkGlassContainer(spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                GlassControlTile(
                    title: "壁纸交互",
                    subtitle: appState.interactionEnabled ? "正在交互" : "点击启用",
                    symbol: appState.interactionEnabled ? "hand.tap.fill" : "hand.tap",
                    isActive: appState.interactionEnabled,
                    accent: Color(red: 0.094, green: 0.72, blue: 0.96)
                ) {
                    closePopover()
                    appState.onToggleInteraction?()
                }

                GlassControlTile(
                    title: appState.paused ? "壁纸已暂停" : "壁纸显示",
                    subtitle: appState.paused ? "点击继续" : "\(max(1, appState.displays.count)) 块屏幕",
                    symbol: appState.paused ? "pause.fill" : "play.fill",
                    isActive: !appState.paused,
                    accent: .green
                ) {
                    appState.onTogglePause?()
                }

                GlassControlTile(
                    title: "桌面时钟",
                    subtitle: appState.clockEnabled ? appState.clockTheme.title : "已关闭",
                    symbol: appState.clockEnabled ? "clock.fill" : "clock",
                    isActive: appState.clockEnabled,
                    accent: Color(red: 0.36, green: 0.62, blue: 1.0)
                ) {
                    appState.setClockEnabled(!appState.clockEnabled)
                }

                GlassControlTile(
                    title: "布局锁定",
                    subtitle: bothLocked ? "已防误触" : "自由拖动",
                    symbol: bothLocked ? "lock.fill" : "lock.open.fill",
                    isActive: bothLocked,
                    accent: .orange
                ) {
                    let target = !bothLocked
                    appState.setLayoutLocked(target)
                    appState.setClockLocked(target)
                }
            }
        }
    }

    // MARK: - Quick Clock Theme Strip
    private var quickClockThemeStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("快捷时钟样式", systemImage: "wand.and.stars")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    closePopover()
                    appState.onOpenStudio?(.clock)
                } label: {
                    HStack(spacing: 2) {
                        Text("工坊")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ClockTheme.allCases) { theme in
                        let selected = appState.clockTheme == theme
                        Button {
                            appState.setClockTheme(theme)
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(theme.accentColor)
                                    .frame(width: 6.5, height: 6.5)
                                Text(theme.title)
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? .primary : .secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .arkGlassCapsule(
                                clear: !selected,
                                tint: selected ? theme.accentColor.opacity(0.24) : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .arkGlassSurface(cornerRadius: 15, clear: false, tint: nil, interactive: false)
    }

    // MARK: - Footer Actions
    private var footerActions: some View {
        VStack(spacing: 8) {
            Button {
                closePopover()
                appState.onOpenStudio?(nil)
            } label: {
                HStack {
                    Image(systemName: "slider.horizontal.3")
                    Text("打开壁纸控制中心")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }
            .arkGlassButtonStyle(prominent: true)
            .controlSize(.large)

            HStack(spacing: 6) {
                utilityIconButton(symbol: "arrow.clockwise", label: "刷新壁纸") {
                    appState.onReloadWallpapers?()
                }
                utilityIconButton(symbol: "safari", label: "网页查看器") {
                    closePopover()
                    appState.onOpenViewer?()
                }
                utilityIconButton(symbol: "arrow.down.circle", label: "资源下载与更新") {
                    closePopover()
                    appState.onOpenResources?()
                }
                utilityIconButton(symbol: "folder", label: "工程目录") {
                    closePopover()
                    appState.onShowProject?()
                }
                utilityIconButton(
                    symbol: appState.diagnosticsEnabled ? "stethoscope.circle.fill" : "stethoscope",
                    label: appState.diagnosticsEnabled ? "诊断已开" : "诊断模式",
                    active: appState.diagnosticsEnabled
                ) {
                    appState.setDiagnosticsEnabled(!appState.diagnosticsEnabled)
                }
                Spacer(minLength: 2)
                utilityIconButton(symbol: "power", label: "退出", destructive: true) {
                    appState.onQuit?()
                }
            }
        }
    }

    private func utilityIconButton(
        symbol: String,
        label: String,
        active: Bool = false,
        destructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(
                    destructive ? Color.red.opacity(0.9) : (active ? Color.accentColor : Color.secondary)
                )
                .frame(width: 34, height: 28)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(active ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                )
        }
        .buttonStyle(.plain)
        .help(label)
    }
}

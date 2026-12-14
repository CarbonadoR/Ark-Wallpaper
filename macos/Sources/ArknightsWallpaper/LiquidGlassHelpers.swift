import AppKit
import SwiftUI

// MARK: - Liquid Glass View Modifiers

@available(macOS 26.0, *)
private func resolveGlass(clear: Bool, tint: Color?, interactive: Bool) -> Glass {
    var glass: Glass = clear ? .clear : .regular
    if let tint {
        glass = glass.tint(tint)
    }
    if interactive {
        glass = glass.interactive()
    }
    return glass
}

struct ArkGlassSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat
    var clear: Bool
    var tint: Color?
    var interactive: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(resolveGlass(clear: clear, tint: tint, interactive: interactive), in: .rect(cornerRadius: cornerRadius))
        } else {
            content
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill((tint ?? .clear).opacity(0.18))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
                        )
                )
        }
    }
}

struct ArkGlassCapsuleModifier: ViewModifier {
    var clear: Bool
    var tint: Color?
    var interactive: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(resolveGlass(clear: clear, tint: tint, interactive: interactive), in: .capsule)
        } else {
            content
                .background(
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(Capsule().fill((tint ?? .clear).opacity(0.2)))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.75))
                )
        }
    }
}

extension View {
    func arkGlassSurface(cornerRadius: CGFloat = 16, clear: Bool = false, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(ArkGlassSurfaceModifier(cornerRadius: cornerRadius, clear: clear, tint: tint, interactive: interactive))
    }

    func arkGlassCapsule(clear: Bool = false, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(ArkGlassCapsuleModifier(clear: clear, tint: tint, interactive: interactive))
    }

    @ViewBuilder
    func arkGlassContainer<Content: View>(spacing: CGFloat = 12, @ViewBuilder _ content: () -> Content) -> some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }

    @ViewBuilder
    func arkGlassButtonStyle(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }
}

// MARK: - Reusable Native Components

struct GlassSectionCard<Content: View>: View {
    let title: String
    let subtitle: String?
    let symbol: String
    let trailing: AnyView?
    let content: Content

    init(
        title: String,
        subtitle: String? = nil,
        symbol: String,
        @ViewBuilder trailing: () -> some View = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        let trailingView = trailing()
        self.trailing = trailingView is EmptyView ? nil : AnyView(trailingView)
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.tint)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.accentColor.opacity(0.14)))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if let trailing {
                    trailing
                }
            }

            content
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.regularMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }
}

struct GlassControlTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    let isActive: Bool
    var accent: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(isActive ? accent : Color.primary.opacity(0.10))
                        .frame(width: 32, height: 32)
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isActive ? Color.white : Color.primary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(isActive ? accent : .secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .arkGlassSurface(
                cornerRadius: 14,
                clear: false,
                tint: isActive ? accent.opacity(0.18) : nil,
                interactive: true
            )
        }
        .buttonStyle(.plain)
    }
}

struct PrecisionSliderRow: View {
    let title: String
    let symbol: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let formattedValue: String
    var defaultValue: Double? = nil
    var onCommit: ((Double) -> Void)? = nil

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Spacer()
                Text(formattedValue)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))

                if let defaultValue, abs(value - defaultValue) > 0.005 {
                    Button {
                        value = defaultValue
                        onCommit?(defaultValue)
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .help("重置为默认值")
                }
            }

            Slider(
                value: Binding(
                    get: { value },
                    set: { newValue in
                        value = newValue
                        onCommit?(newValue)
                    }
                ),
                in: range
            )
            .controlSize(.small)
        }
    }
}

// MARK: - Cached Local Image Loader

@MainActor
final class LocalImageCache {
    static let shared = LocalImageCache()
    private let cache = NSCache<NSURL, NSImage>()
    private var inFlight: [URL: Task<Data?, Never>] = [:]

    private init() {
        cache.countLimit = 80
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    func image(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func load(url: URL) async -> NSImage? {
        if let cached = cache.object(forKey: url as NSURL) {
            return cached
        }
        let task: Task<Data?, Never>
        if let existing = inFlight[url] {
            task = existing
        } else {
            let created = Task<Data?, Never> {
                var request = URLRequest(url: url)
                request.timeoutInterval = 4
                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                        return nil
                    }
                    return data
                } catch {
                    return nil
                }
            }
            inFlight[url] = created
            task = created
        }
        let data = await task.value
        inFlight.removeValue(forKey: url)
        if let cached = cache.object(forKey: url as NSURL) {
            return cached
        }
        guard let data, let result = NSImage(data: data) else {
            return nil
        }
        let cost = Int(result.size.width * result.size.height * 4)
        cache.setObject(result, forKey: url as NSURL, cost: max(1, cost))
        return result
    }
}

struct AsyncLocalImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill

    @State private var loaded: NSImage?

    var body: some View {
        Group {
            if let loaded {
                Image(nsImage: loaded)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Rectangle()
                    .fill(Color.primary.opacity(0.06))
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 16, weight: .light))
                            .foregroundStyle(.tertiary)
                    )
            }
        }
        .task(id: url) {
            guard let url else {
                loaded = nil
                return
            }
            if let cached = LocalImageCache.shared.image(for: url) {
                loaded = cached
                return
            }
            loaded = await LocalImageCache.shared.load(url: url)
        }
    }
}

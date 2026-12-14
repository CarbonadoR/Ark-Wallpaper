import AppKit
import Combine
import SwiftUI

// MARK: - Native Drag Support for Dedicated Clock Overlay Window

@MainActor
final class ClockWindowDragState: ObservableObject {
    @Published var isDragging = false
}

final class ClockDragHostingView<Content: View>: NSHostingView<Content> {
    private let appState: AppState
    private let dragState: ClockWindowDragState
    private let screenFrameProvider: () -> NSRect
    private var dragOriginMouse: NSPoint?
    private var dragOriginClockX: Double = 86
    private var dragOriginClockY: Double = 84

    init(
        rootView: Content,
        appState: AppState,
        dragState: ClockWindowDragState,
        screenFrameProvider: @escaping () -> NSRect
    ) {
        self.appState = appState
        self.dragState = dragState
        self.screenFrameProvider = screenFrameProvider
        super.init(rootView: rootView)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @available(*, unavailable)
    required init(rootView: Content) {
        fatalError("init(rootView:) has not been implemented")
    }

    override var isOpaque: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        guard appState.interactionEnabled && !appState.clockLocked else {
            super.mouseDown(with: event)
            return
        }
        dragOriginMouse = NSEvent.mouseLocation
        dragOriginClockX = appState.clockX
        dragOriginClockY = appState.clockY
        dragState.isDragging = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin = dragOriginMouse, appState.interactionEnabled && !appState.clockLocked else {
            super.mouseDragged(with: event)
            return
        }
        let screen = screenFrameProvider()
        let current = NSEvent.mouseLocation
        let dxPercent = Double(current.x - origin.x) / max(1.0, Double(screen.width)) * 100.0
        let dyPercent = Double(origin.y - current.y) / max(1.0, Double(screen.height)) * 100.0
        appState.setClockPosition(x: dragOriginClockX + dxPercent, y: dragOriginClockY + dyPercent, persist: false)
    }

    override func mouseUp(with event: NSEvent) {
        guard let origin = dragOriginMouse else {
            super.mouseUp(with: event)
            return
        }
        let screen = screenFrameProvider()
        let current = NSEvent.mouseLocation
        let dxPercent = Double(current.x - origin.x) / max(1.0, Double(screen.width)) * 100.0
        let dyPercent = Double(origin.y - current.y) / max(1.0, Double(screen.height)) * 100.0
        appState.setClockPosition(x: dragOriginClockX + dxPercent, y: dragOriginClockY + dyPercent, persist: true)
        dragOriginMouse = nil
        dragState.isDragging = false
    }
}

// MARK: - Custom Shapes

struct ChamferedRect: InsettableShape {
    var chamfer: CGFloat = 18
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> ChamferedRect {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let c = min(chamfer, min(insetRect.width, insetRect.height) / 3)
        var path = Path()
        path.move(to: CGPoint(x: insetRect.minX, y: insetRect.minY))
        path.addLine(to: CGPoint(x: insetRect.maxX - c, y: insetRect.minY))
        path.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.minY + c))
        path.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.maxY))
        path.addLine(to: CGPoint(x: insetRect.minX + c, y: insetRect.maxY))
        path.addLine(to: CGPoint(x: insetRect.minX, y: insetRect.maxY - c))
        path.closeSubpath()
        return path
    }
}

struct AsymmetricRoundedRect: InsettableShape {
    var topLeading: CGFloat = 8
    var topTrailing: CGFloat = 24
    var bottomLeading: CGFloat = 8
    var bottomTrailing: CGFloat = 8
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> AsymmetricRoundedRect {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: max(0, topLeading - insetAmount),
            bottomLeadingRadius: max(0, bottomLeading - insetAmount),
            bottomTrailingRadius: max(0, bottomTrailing - insetAmount),
            topTrailingRadius: max(0, topTrailing - insetAmount),
            style: .continuous
        )
        return shape.path(in: insetRect)
    }
}

// MARK: - Time Formatting Helper

struct ClockTimeSnapshot {
    let hourMinute: String
    let seconds: String
    let dateText: String
    let compactDateText: String
    let weekdayText: String

    static func current(from date: Date = Date()) -> ClockTimeSnapshot {
        let calendar = Calendar.current
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: date)
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        let second = comps.second ?? 0
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        let weekdays = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let weekday = weekdays[min(max(comps.weekday ?? 1, 1), 7)]

        return ClockTimeSnapshot(
            hourMinute: String(format: "%02d:%02d", hour, minute),
            seconds: String(format: "%02d", second),
            dateText: String(format: "%04d/%02d/%02d %@", year, month, day, weekday),
            compactDateText: String(format: "%d月%d日 · %@", month, day, weekday),
            weekdayText: weekday
        )
    }
}

// MARK: - Core Desktop Clock Card (Shared by Wallpaper Overlay & Studio Preview)

struct DesktopClockCard: View {
    let theme: ClockTheme
    let snapshot: ClockTimeSnapshot
    let showSeconds: Bool
    let perspective: ClockPerspective
    let pointerRotateX: Double
    let pointerRotateY: Double
    let scale: Double
    let clockX: Double
    let clockY: Double
    let isMovable: Bool
    let isDragging: Bool
    let assets: [String: NSImage]

    /// Unit vector radiating from screen center (50%, 50%) toward the clock's position
    /// so single-direction shadows naturally point toward whichever corner/edge the clock sits in.
    private var cornerShadowDirection: CGSize {
        let nx = (clockX - 50.0) / 50.0
        let ny = (clockY - 50.0) / 50.0
        let length = hypot(nx, ny)
        if length < 0.06 {
            return CGSize(width: 0, height: 1.0)
        }
        let ux = nx / length
        let uy = ny / length
        let blend = min(1.0, max(0.0, (length - 0.06) / 0.12))
        let bx = ux * blend
        let by = (1.0 - blend) * 1.0 + uy * blend
        let norm = max(0.001, hypot(bx, by))
        return CGSize(width: bx / norm, height: by / norm)
    }

    private var baseTilt: (x: Double, y: Double, z: Double, anchor: UnitPoint) {
        switch perspective {
        case .none:
            return (0, 0, 0, .center)
        case .left:
            return (2.5, -10.0, -1.0, UnitPoint(x: 0.72, y: 0.52))
        case .right:
            return (2.5, 10.0, 1.0, UnitPoint(x: 0.28, y: 0.52))
        }
    }

    var body: some View {
        let tilt = baseTilt
        let totalX = tilt.x + pointerRotateX
        let totalY = tilt.y + pointerRotateY

        ZStack(alignment: .bottom) {
            clockBody
                .overlay(movableOutline)
                .scaleEffect(scale)
                .rotationEffect(.degrees(tilt.z), anchor: tilt.anchor)
                .rotation3DEffect(.degrees(totalX), axis: (x: 1, y: 0, z: 0), anchor: tilt.anchor, perspective: 0.42)
                .rotation3DEffect(.degrees(totalY), axis: (x: 0, y: 1, z: 0), anchor: tilt.anchor, perspective: 0.42)
                .shadow(
                    color: perspective == .none ? .clear : Color.black.opacity(0.28),
                    radius: perspective == .none ? 0 : 16,
                    x: perspective == .left ? 16 : (perspective == .right ? -16 : 0),
                    y: perspective == .none ? 0 : 14
                )

            if isMovable {
                Text(isDragging ? "松开以固定位置" : "拖动时钟以调整位置")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .arkGlassCapsule(clear: false, tint: Color.accentColor.opacity(0.35), interactive: false)
                    .offset(y: 26 * max(0.75, scale))
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: isMovable)
        .animation(.easeOut(duration: 0.12), value: isDragging)
    }

    @ViewBuilder
    private var movableOutline: some View {
        if isMovable {
            RoundedRectangle(cornerRadius: theme == .liquidGlass ? 22 : (theme == .rhodesGlass ? 18 : 10), style: .continuous)
                .strokeBorder(
                    theme.accentColor.opacity(isDragging ? 0.95 : 0.72),
                    style: StrokeStyle(lineWidth: isDragging ? 2 : 1.5, dash: [6, 5])
                )
        }
    }

    @ViewBuilder
    private var clockBody: some View {
        switch theme {
        case .liquidGlass:
            liquidGlassClock
        case .liquidClear:
            liquidClearClock
        case .rhodesGlass:
            rhodesGlassClock
        case .rhodes:
            rhodesClassicClock
        case .lonetrail:
            lonetrailClassicClock
        case .rainbowsix:
            rainbowsixClassicClock
        case .volcano:
            volcanoClassicClock
        case .monochrome:
            monochromeClassicClock
        }
    }

    // MARK: 1. macOS Liquid Glass Card
    private var liquidGlassClock: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.35, green: 0.85, blue: 1.0), Color(red: 0.32, green: 0.56, blue: 1.0)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 6, height: 6)
                    .shadow(color: Color.cyan.opacity(0.7), radius: 4)

                Text(snapshot.compactDateText)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text("LOCAL")
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.white.opacity(0.12)))
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(snapshot.hourMinute)
                    .font(.system(size: 46, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .tracking(-1.8)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.22), radius: 8, y: 3)

                if showSeconds {
                    Text(snapshot.seconds)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(.white.opacity(0.16))
                                .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.6))
                        )
                        .offset(y: -11)
                }
            }
            .lineLimit(1)
            .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .frame(width: 244, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.white.opacity(0.08), .black.opacity(0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .arkGlassSurface(cornerRadius: 22, clear: false, tint: nil, interactive: false)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.45), .white.opacity(0.10), .white.opacity(0.22)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.85
                )
        )
        .shadow(color: .black.opacity(0.24), radius: 18, y: 10)
    }

    // MARK: 2. macOS Liquid Clear (Lock-Screen Editorial Style)
    private var liquidClearClock: some View {
        VStack(alignment: .center, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(snapshot.hourMinute)
                    .font(.system(size: 52, weight: .thin, design: .rounded))
                    .monospacedDigit()
                    .tracking(-2.0)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, .white.opacity(0.84)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: .black.opacity(0.42), radius: 14, y: 5)
                    .shadow(color: .black.opacity(0.22), radius: 3, y: 1)

                if showSeconds {
                    Text(snapshot.seconds)
                        .font(.system(size: 14.5, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.85))
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                }
            }
            .lineLimit(1)
            .fixedSize()

            Text(snapshot.dateText)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 11)
                .padding(.vertical, 4.5)
                .arkGlassCapsule(clear: true, tint: nil, interactive: false)
                .overlay(
                    Capsule()
                        .strokeBorder(.white.opacity(0.28), lineWidth: 0.65)
                )
                .shadow(color: .black.opacity(0.22), radius: 10, y: 5)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .fixedSize()
    }

    // MARK: 3. Rhodes Island × Liquid Glass Fusion
    private var rhodesGlassClock: some View {
        let cyan = Color(red: 0.094, green: 0.82, blue: 1.0)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("PRTS // LOCAL")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(cyan)

                Text("罗德岛终端")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)

                Spacer(minLength: 6)

                if let mark = assets["rhodes-time"] {
                    Image(nsImage: mark)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 14)
                        .opacity(0.88)
                }
            }

            HStack(alignment: .top, spacing: 8) {
                Text(snapshot.hourMinute)
                    .font(.system(size: 42, weight: .light, design: .monospaced))
                    .monospacedDigit()
                    .tracking(-2.6)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.32), radius: 10, y: 3)

                if showSeconds {
                    Text(snapshot.seconds)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(cyan)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(cyan.opacity(0.16))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(cyan.opacity(0.4), lineWidth: 0.6)
                                )
                        )
                        .padding(.top, 4)
                }
            }
            .lineLimit(1)
            .fixedSize()

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [cyan.opacity(0.55), .white.opacity(0.12)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 1)

            HStack {
                Text(snapshot.dateText)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.78))
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    Circle()
                        .fill(cyan)
                        .frame(width: 4.5, height: 4.5)
                        .shadow(color: cyan, radius: 4)
                    Text("ONLINE")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(cyan)
                }
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 15)
        .padding(.vertical, 12)
        .frame(width: 256, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(red: 0.02, green: 0.05, blue: 0.07).opacity(0.34))
        )
        .arkGlassSurface(cornerRadius: 18, clear: false, tint: cyan.opacity(0.12), interactive: false)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(cyan)
                .frame(width: 2.5)
                .padding(.vertical, 14)
                .padding(.leading, 6)
                .shadow(color: cyan.opacity(0.8), radius: 6)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [cyan.opacity(0.55), .white.opacity(0.18), cyan.opacity(0.25)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.85
                )
        )
        .shadow(color: .black.opacity(0.30), radius: 20, y: 10)
    }

    // MARK: 4. Classic Rhodes Island Terminal
    private var rhodesClassicClock: some View {
        let cyan = Color(red: 0.094, green: 0.82, blue: 1.0)
        return classicTerminalCard(
            accent: cyan,
            textColor: Color(red: 0.969, green: 0.984, blue: 0.988),
            secondaryTextColor: Color(red: 0.92, green: 0.95, blue: 0.96).opacity(0.68),
            background: LinearGradient(
                colors: [Color(red: 0.016, green: 0.035, blue: 0.047).opacity(0.90), Color(red: 0.031, green: 0.055, blue: 0.067).opacity(0.72)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            patternImage: assets["rhodes-pattern"],
            patternOpacity: 0.13,
            markImage: assets["rhodes-time"],
            markHeight: 16,
            timeFont: .system(size: 42, weight: .light, design: .monospaced),
            timeTracking: -2.8
        )
    }

    // MARK: 5. Classic Lone Trail
    private var lonetrailClassicClock: some View {
        let gold = Color(red: 0.945, green: 0.776, blue: 0.349)
        let ink = Color(red: 0.094, green: 0.137, blue: 0.192)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 6) {
                Text("LOCAL TIME")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(Color(red: 0.72, green: 0.52, blue: 0.12))
                Text("孤星轨道")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(ink.opacity(0.62))
                Spacer(minLength: 6)
                if let mark = assets["lonetrail-mark"] {
                    Image(nsImage: mark)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 21)
                        .colorMultiply(ink.opacity(0.78))
                }
            }

            HStack(alignment: .top, spacing: 7) {
                Text(snapshot.hourMinute)
                    .font(.system(size: 42, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .tracking(-2.6)
                    .foregroundStyle(ink)
                if showSeconds {
                    Text(snapshot.seconds)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(ink)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2.5)
                        .background(gold.opacity(0.34))
                        .padding(.top, 4)
                }
            }
            .lineLimit(1)
            .fixedSize()

            Rectangle()
                .fill(gold.opacity(0.55))
                .frame(height: 1)

            HStack {
                Text(snapshot.dateText)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(ink.opacity(0.66))
                Spacer(minLength: 6)
                Text("ORBIT")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.72, green: 0.52, blue: 0.12))
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 15)
        .padding(.vertical, 12)
        .frame(width: 258, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack(alignment: .trailing) {
                LinearGradient(
                    colors: [Color(red: 0.922, green: 0.941, blue: 0.922).opacity(0.93), Color(red: 0.694, green: 0.784, blue: 0.796).opacity(0.82)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                if let orbit = assets["lonetrail-orbit"] {
                    Image(nsImage: orbit)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 132)
                        .opacity(0.18)
                }
            }
            .clipped()
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(gold)
                .frame(width: 3)
                .padding(.vertical, 14)
        }
        .overlay(alignment: .topTrailing) {
            Rectangle()
                .fill(gold)
                .frame(width: 48, height: 3.5)
        }
        .overlay(Rectangle().strokeBorder(gold.opacity(0.65), lineWidth: 1))
        .shadow(color: Color(red: 0.03, green: 0.08, blue: 0.12).opacity(0.26), radius: 18, y: 10)
    }

    // MARK: 6. Classic Rainbow Six Terminal
    private var rainbowsixClassicClock: some View {
        let yellow = Color(red: 0.957, green: 0.765, blue: 0.0)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("LOCAL TIME")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(yellow)
                Text("R6S")
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
                Spacer(minLength: 6)
                if let title = assets["rainbowsix-title"] {
                    Image(nsImage: title)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 13)
                }
            }

            HStack(alignment: .top, spacing: 7) {
                Text(snapshot.hourMinute)
                    .font(.system(size: 42, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .tracking(-2.4)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                if showSeconds {
                    Text(snapshot.seconds)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(yellow)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2.5)
                        .background(yellow.opacity(0.14))
                        .padding(.top, 4)
                }
            }
            .lineLimit(1)
            .fixedSize()

            Rectangle()
                .fill(yellow.opacity(0.36))
                .frame(height: 1)

            HStack {
                Text(snapshot.dateText)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.74))
                Spacer(minLength: 6)
                Text("LOCAL")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(yellow)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .padding(.vertical, 12)
        .frame(width: 260, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.039, green: 0.047, blue: 0.043).opacity(0.94), Color(red: 0.094, green: 0.102, blue: 0.086).opacity(0.80)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                if let grid = assets["rainbowsix-grid"] {
                    Image(nsImage: grid)
                        .resizable(resizingMode: .tile)
                        .opacity(0.22)
                }
            }
            .clipped()
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(yellow)
                .frame(width: 3)
                .padding(.vertical, 14)
                .shadow(color: yellow.opacity(0.65), radius: 6)
        }
        .overlay(alignment: .topTrailing) {
            Rectangle()
                .fill(yellow)
                .frame(width: 46, height: 3.5)
                .padding(.trailing, 14)
        }
        .clipShape(ChamferedRect(chamfer: 14))
        .overlay(ChamferedRect(chamfer: 14).strokeBorder(yellow.opacity(0.55), lineWidth: 1))
        .shadow(color: .black.opacity(0.34), radius: 18, y: 10)
    }

    // MARK: 7. Classic Volcano Holiday
    private var volcanoClassicClock: some View {
        let coral = Color(red: 1.0, green: 0.455, blue: 0.435)
        let navy = Color(red: 0.141, green: 0.212, blue: 0.290)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("LOCAL TIME")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(coral)
                Text("火山假日")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(navy.opacity(0.62))
                Spacer(minLength: 6)
                if let title = assets["volcano-title"] {
                    Image(nsImage: title)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 18)
                }
            }

            HStack(alignment: .top, spacing: 7) {
                Text(snapshot.hourMinute)
                    .font(.custom("AvenirNext-DemiBold", size: 42))
                    .monospacedDigit()
                    .tracking(-2.0)
                    .foregroundStyle(navy)
                if showSeconds {
                    Text(snapshot.seconds)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(coral)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2.5)
                        .background(RoundedRectangle(cornerRadius: 4).fill(coral.opacity(0.14)))
                        .padding(.top, 5)
                }
            }
            .lineLimit(1)
            .fixedSize()

            Rectangle()
                .fill(coral.opacity(0.34))
                .frame(height: 1)

            HStack {
                Text(snapshot.dateText)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(navy.opacity(0.65))
                Spacer(minLength: 6)
                Text("LOCAL")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(coral)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 15)
        .padding(.vertical, 12)
        .frame(width: 258, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 1.0, green: 0.965, blue: 0.882).opacity(0.94), Color(red: 0.737, green: 0.886, blue: 0.922).opacity(0.88)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                if let pattern = assets["volcano-pattern"] {
                    Image(nsImage: pattern)
                        .resizable(resizingMode: .tile)
                        .opacity(0.18)
                }
            }
            .clipped()
        }
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(coral)
                .frame(width: 3)
                .padding(.vertical, 14)
        }
        .overlay(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 2)
                .fill(coral)
                .frame(width: 42, height: 3.5)
                .padding(.trailing, 16)
        }
        .clipShape(AsymmetricRoundedRect(topLeading: 7, topTrailing: 20, bottomLeading: 7, bottomTrailing: 7))
        .overlay(AsymmetricRoundedRect(topLeading: 7, topTrailing: 20, bottomLeading: 7, bottomTrailing: 7).strokeBorder(coral.opacity(0.55), lineWidth: 1))
        .shadow(color: Color(red: 0.067, green: 0.204, blue: 0.263).opacity(0.24), radius: 18, y: 10)
    }

    // MARK: 8. Classic Monochrome Heavy (Original Avenir Next Heavy + Corner-Aware Single-Direction Shadow)
    private var monochromeClassicClock: some View {
        let shadowInk = Color(red: 0.031, green: 0.035, blue: 0.039) // #08090A
        let dir = cornerShadowDirection
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 8) {
                monochromeDirectionalShadowText(
                    snapshot.hourMinute,
                    font: .custom("AvenirNext-Heavy", size: 54),
                    tracking: -3.8,
                    direction: dir,
                    hardDistance: 4.0,
                    softDistance: 9.0,
                    softRadius: 10,
                    shadowInk: shadowInk
                )
                if showSeconds {
                    monochromeDirectionalShadowText(
                        snapshot.seconds,
                        font: .system(size: 15, weight: .black, design: .monospaced),
                        tracking: 0.2,
                        direction: dir,
                        hardDistance: 2.0,
                        softDistance: 4.5,
                        softRadius: 4,
                        shadowInk: shadowInk
                    )
                    .padding(.top, 8)
                }
            }
            .lineLimit(1)
            .fixedSize()

            monochromeDirectionalShadowText(
                snapshot.dateText,
                font: .custom("AvenirNext-Heavy", size: 11),
                tracking: 1.1,
                direction: dir,
                hardDistance: 1.35,
                softDistance: 3.0,
                softRadius: 3.5,
                shadowInk: shadowInk
            )
            .padding(.leading, 3)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .fixedSize()
    }

    private func monochromeDirectionalShadowText(
        _ string: String,
        font: Font,
        tracking: CGFloat,
        direction: CGSize,
        hardDistance: CGFloat,
        softDistance: CGFloat,
        softRadius: CGFloat,
        shadowInk: Color
    ) -> some View {
        ZStack {
            Text(string)
                .font(font)
                .monospacedDigit()
                .tracking(tracking)
                .foregroundStyle(shadowInk.opacity(0.96))
                .offset(x: direction.width * hardDistance, y: direction.height * hardDistance)

            Text(string)
                .font(font)
                .monospacedDigit()
                .tracking(tracking)
                .foregroundStyle(.white)
                .shadow(
                    color: Color.black.opacity(0.38),
                    radius: softRadius,
                    x: direction.width * softDistance,
                    y: direction.height * softDistance
                )
        }
    }

    private func classicTerminalCard(
        accent: Color,
        textColor: Color,
        secondaryTextColor: Color,
        background: LinearGradient,
        patternImage: NSImage?,
        patternOpacity: Double,
        markImage: NSImage?,
        markHeight: CGFloat,
        timeFont: Font,
        timeTracking: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("LOCAL TIME")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(accent)
                Text("罗德岛终端 / PRTS")
                    .font(.system(size: 8))
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let markImage {
                    Image(nsImage: markImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: markHeight)
                }
            }

            HStack(alignment: .top, spacing: 7) {
                Text(snapshot.hourMinute)
                    .font(timeFont)
                    .monospacedDigit()
                    .tracking(timeTracking)
                    .foregroundStyle(textColor)
                    .shadow(color: .black.opacity(0.38), radius: 10, y: 3)

                if showSeconds {
                    Text(snapshot.seconds)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2.5)
                        .background(accent.opacity(0.14))
                        .padding(.top, 4)
                }
            }
            .lineLimit(1)
            .fixedSize()

            Rectangle()
                .fill(accent.opacity(0.34))
                .frame(height: 1)

            HStack {
                Text(snapshot.dateText)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(secondaryTextColor)
                Spacer(minLength: 6)
                Text("LOCAL")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 15)
        .padding(.vertical, 12)
        .frame(width: 258, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack {
                background
                if let patternImage {
                    Image(nsImage: patternImage)
                        .resizable(resizingMode: .tile)
                        .opacity(patternOpacity)
                }
            }
            .clipped()
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(accent)
                .frame(width: 3)
                .padding(.vertical, 14)
                .shadow(color: accent.opacity(0.65), radius: 6)
        }
        .overlay(alignment: .topTrailing) {
            Rectangle()
                .fill(accent)
                .frame(width: 48, height: 3.5)
                .shadow(color: accent.opacity(0.6), radius: 6)
        }
        .overlay(Rectangle().strokeBorder(accent.opacity(0.52), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
    }
}

// MARK: - Dedicated Clock Overlay Window Content

struct DesktopClockWindowView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var pointerState: ClockPointerState
    @ObservedObject var dragState: ClockWindowDragState

    var body: some View {
        ZStack {
            if appState.clockEnabled && !appState.paused {
                TimelineView(.periodic(from: .now, by: 1.0)) { context in
                    DesktopClockCard(
                        theme: appState.clockTheme,
                        snapshot: ClockTimeSnapshot.current(from: context.date),
                        showSeconds: appState.clockShowSeconds,
                        perspective: appState.clockPerspective,
                        pointerRotateX: appState.clockPointerPerspective ? pointerState.rotateX : 0,
                        pointerRotateY: appState.clockPointerPerspective ? pointerState.rotateY : 0,
                        scale: appState.clockScale,
                        clockX: appState.clockX,
                        clockY: appState.clockY,
                        isMovable: appState.interactionEnabled && !appState.clockLocked,
                        isDragging: dragState.isDragging,
                        assets: appState.clockAssetImages
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Floating Interaction Mode HUD Window Content

struct InteractionHUDView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        arkGlassContainer(spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(Color.cyan)
                        .frame(width: 8, height: 8)
                        .shadow(color: .cyan.opacity(0.8), radius: 5)
                    Text("壁纸交互模式")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Divider()
                    .frame(height: 16)
                    .overlay(.white.opacity(0.22))

                Toggle(isOn: Binding(
                    get: { !appState.layoutLocked },
                    set: { appState.setLayoutLocked(!$0) }
                )) {
                    Label("移动角色", systemImage: "hand.draw")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .toggleStyle(.checkbox)
                .controlSize(.small)

                if appState.clockEnabled {
                    Toggle(isOn: Binding(
                        get: { !appState.clockLocked },
                        set: { appState.setClockLocked(!$0) }
                    )) {
                        Label("移动时钟", systemImage: "clock.arrow.2.circlepath")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                }

                Button {
                    appState.onOpenStudio?(nil)
                } label: {
                    Label("控制中心", systemImage: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .arkGlassButtonStyle(prominent: false)
                .controlSize(.small)

                Button {
                    appState.onToggleInteraction?()
                } label: {
                    Label("完成交互", systemImage: "checkmark")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .arkGlassButtonStyle(prominent: true)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(Color.black.opacity(0.32)))
            .arkGlassCapsule(clear: false, tint: Color.cyan.opacity(0.14), interactive: false)
            .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.32), radius: 18, y: 8)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .fixedSize()
    }
}

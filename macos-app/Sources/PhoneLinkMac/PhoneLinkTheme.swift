import SwiftUI
import AppKit

// MARK: - Adaptive Color Helper

extension Color {
    static func phoneLinkDynamic(light: UInt32, dark: UInt32, alpha: CGFloat = 1.0) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: alpha
            )
        })
    }
}

// MARK: - Jewel Palette (Cobalt + Cyan + Violet + Emerald/Sage + Amber + Rose)

enum PhoneLinkPalette {
    static let cobaltTop     = Color.phoneLinkDynamic(light: 0x3B82F6, dark: 0x4F94FF)
    static let cobaltBottom  = Color.phoneLinkDynamic(light: 0x1D4ED8, dark: 0x2563EB)
    static let cobalt        = Color.phoneLinkDynamic(light: 0x2563EB, dark: 0x3B82F6)

    static let cyanTop       = Color.phoneLinkDynamic(light: 0x38BDF8, dark: 0x56CCF2)
    static let cyanBottom    = Color.phoneLinkDynamic(light: 0x0284C7, dark: 0x0EA5E9)
    static let cyan          = Color.phoneLinkDynamic(light: 0x0284C7, dark: 0x38BDF8)

    static let violetTop     = Color.phoneLinkDynamic(light: 0xA78BFA, dark: 0xB48EFF)
    static let violetBottom  = Color.phoneLinkDynamic(light: 0x7C3AED, dark: 0x7E57F5)
    static let violet        = Color.phoneLinkDynamic(light: 0x7C3AED, dark: 0xA78BFA)

    static let emeraldTop    = Color.phoneLinkDynamic(light: 0x34D399, dark: 0x3EE084)
    static let emeraldBottom = Color.phoneLinkDynamic(light: 0x059669, dark: 0x1FA855)
    static let sage          = Color.phoneLinkDynamic(light: 0x15803D, dark: 0x34D399)

    static let amberTop      = Color.phoneLinkDynamic(light: 0xFBBF24, dark: 0xFFC233)
    static let amberBottom   = Color.phoneLinkDynamic(light: 0xD97706, dark: 0xE68A00)
    static let amber         = Color.phoneLinkDynamic(light: 0xD97706, dark: 0xFBBF24)

    static let roseTop       = Color.phoneLinkDynamic(light: 0xFB7185, dark: 0xFF6B81)
    static let roseBottom    = Color.phoneLinkDynamic(light: 0xE11D48, dark: 0xE12D4B)
    static let rose          = Color.phoneLinkDynamic(light: 0xE11D48, dark: 0xFB7185)

    static let slateTop      = Color.phoneLinkDynamic(light: 0x94A3B8, dark: 0x8E929B)
    static let slateBottom   = Color.phoneLinkDynamic(light: 0x64748B, dark: 0x636770)

    static let textPrimary   = Color.phoneLinkDynamic(light: 0x111214, dark: 0xF5F6F8)
    static let textSecondary = Color.phoneLinkDynamic(light: 0x4E525B, dark: 0xB5BAC5)
    static let textTertiary  = Color.phoneLinkDynamic(light: 0x7C818C, dark: 0x808694)
}

// MARK: - Real NSVisualEffectView (.sidebar / .underWindowBackground / .popover)

struct PhoneLinkVisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active
    var isEmphasized: Bool = true

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.isEmphasized = isEmphasized
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
        nsView.isEmphasized = isEmphasized
    }
}

struct PhoneLinkWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.hasShadow = true
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - Jewel SF Symbol Squircle Badge

struct PhoneLinkJewelIcon: View {
    let symbol: String
    let topColor: Color
    let bottomColor: Color
    var size: CGFloat = 24

    var body: some View {
        let radius = size * 0.27
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [topColor, bottomColor],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.45), location: 0.0),
                            .init(color: Color.white.opacity(0.08), location: 0.5),
                            .init(color: Color.black.opacity(0.16), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.5
                )
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundColor(.white)
                .shadow(color: Color.black.opacity(0.20), radius: 1, x: 0, y: 0.5)
        }
        .frame(width: size, height: size)
        .shadow(color: bottomColor.opacity(0.30), radius: 3, x: 0, y: 1.5)
    }
}

// MARK: - Refractive Liquid Glass Card (Stateless)

struct PhoneLinkGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 14
    var tint: Color? = nil
    var elevated: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fillOpacity: Double = colorScheme == .dark
            ? (elevated ? 0.12 : 0.07)
            : (elevated ? 0.78 : 0.60)
        let rimLead: Double = colorScheme == .dark ? 0.24 : 0.85
        let rimMid: Double = colorScheme == .dark ? 0.05 : 0.20
        let rimBounce: Double = colorScheme == .dark ? 0.12 : 0.35

        content
            .background(
                ZStack {
                    if elevated {
                        PhoneLinkVisualEffectView(
                            material: .hudWindow,
                            blendingMode: .withinWindow,
                            state: .active
                        )
                    }
                    shape.fill(Color.white.opacity(fillOpacity))
                    if let accent = tint {
                        shape.fill(
                            RadialGradient(
                                colors: [
                                    accent.opacity(colorScheme == .dark ? 0.22 : 0.12),
                                    Color.clear
                                ],
                                center: .topLeading,
                                startRadius: 6,
                                endRadius: 190
                            )
                        )
                    }
                }
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(rimLead), location: 0.0),
                            .init(color: Color.white.opacity(rimMid), location: 0.50),
                            .init(color: Color.white.opacity(rimBounce), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.5
                )
            )
            .clipShape(shape)
            .shadow(
                color: Color.black.opacity(elevated ? 0.24 : 0.08),
                radius: elevated ? 18 : 6,
                x: 0,
                y: elevated ? 8 : 2
            )
    }
}

struct PhoneLinkButtonStyle: ButtonStyle {
    var topColor: Color = PhoneLinkPalette.cobaltTop
    var bottomColor: Color = PhoneLinkPalette.cobaltBottom
    var prominent: Bool = true
    var cornerRadius: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        configuration.label
            .background(
                Group {
                    if prominent {
                        shape.fill(
                            LinearGradient(
                                colors: [topColor, bottomColor],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.36), Color.white.opacity(0.06)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.5
                            )
                        )
                        .shadow(color: bottomColor.opacity(0.32), radius: 6, x: 0, y: 3)
                    }
                }
            )
            .brightness(configuration.isPressed ? -0.06 : 0.0)
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

extension View {
    func phoneLinkGlassCard(cornerRadius: CGFloat = 14, tint: Color? = nil, elevated: Bool = false) -> some View {
        modifier(PhoneLinkGlassCardModifier(cornerRadius: cornerRadius, tint: tint, elevated: elevated))
    }

    func phoneLinkSidebarGlass() -> some View {
        background(
            PhoneLinkVisualEffectView(
                material: .sidebar,
                blendingMode: .behindWindow,
                state: .active
            )
            .ignoresSafeArea()
        )
    }

    func phoneLinkWindowGlass() -> some View {
        background(
            PhoneLinkVisualEffectView(
                material: .underWindowBackground,
                blendingMode: .behindWindow,
                state: .active
            )
            .ignoresSafeArea()
        )
    }

    func clearWindowContainer() -> some View {
        Group {
            if #available(macOS 15.0, *) {
                self.containerBackground(.clear, for: .window)
            } else {
                self
            }
        }
    }
}

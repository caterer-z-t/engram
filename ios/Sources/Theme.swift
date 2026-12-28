import SwiftUI

/// How the app looks. Kept on each device separately, like the system's own setting.
@MainActor
final class Theme: ObservableObject {
    static let shared = Theme()

    enum Mode: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: Self { self }
        var name: String {
            switch self {
            case .system: "Match device"
            case .light: "Light"
            case .dark: "Dark"
            }
        }
    }

    struct Swatch: Identifiable {
        let id: String
        let name: String
        let color: Color
    }

    static let accents = [
        Swatch(id: "blue", name: "Blue", color: .blue), Swatch(id: "indigo", name: "Indigo", color: .indigo),
        Swatch(id: "purple", name: "Purple", color: .purple), Swatch(id: "pink", name: "Pink", color: .pink),
        Swatch(id: "red", name: "Red", color: .red), Swatch(id: "orange", name: "Orange", color: .orange),
        Swatch(id: "green", name: "Green", color: .green), Swatch(id: "teal", name: "Teal", color: .teal),
    ]
    static let backgrounds = [
        Swatch(id: "paper", name: "Paper", color: Color(hex: "#d09a3a")!),
        Swatch(id: "rose", name: "Rose", color: Color(hex: "#e0607e")!),
        Swatch(id: "lavender", name: "Lavender", color: Color(hex: "#8a6fe0")!),
        Swatch(id: "sky", name: "Sky", color: Color(hex: "#3a8fe0")!),
        Swatch(id: "mint", name: "Mint", color: Color(hex: "#2fae7a")!),
        Swatch(id: "slate", name: "Slate", color: Color(hex: "#6b7a90")!),
    ]

    static let deckColors = accents + [
        Swatch(id: "yellow", name: "Yellow", color: .yellow), Swatch(id: "brown", name: "Brown", color: .brown),
    ]

    @Published var mode: Mode { didSet { save("lookMode", mode.rawValue); applyMode() } }
    /// A swatch's id, "#rrggbb", or "" for the standard look.
    @Published var accent: String { didSet { save("lookAccent", accent) } }
    @Published var background: String { didSet { save("lookBackground", background) } }
    /// How large cards are drawn, where 1 is the normal size.
    @Published var cardSize: Double { didSet { save("lookCardSize", cardSize) } }

    private init() {
        let saved = Profile.defaults
        mode = Mode(rawValue: saved.string(forKey: "lookMode") ?? "") ?? .system
        accent = saved.string(forKey: "lookAccent") ?? ""
        background = saved.string(forKey: "lookBackground") ?? ""
        cardSize = saved.object(forKey: "lookCardSize") as? Double ?? 1
    }

    private func save(_ key: String, _ value: Any) { Profile.defaults.set(value, forKey: key) }

    var isStandard: Bool { mode == .system && accent.isEmpty && background.isEmpty && cardSize == 1 }

    func reset() {
        mode = .system
        accent = ""
        background = ""
        cardSize = 1
    }

    /// Set on the windows rather than in SwiftUI, so that open sheets and web
    /// pages follow along.
    func applyMode() {
        #if os(macOS)
        NSApp.appearance = switch mode {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        #else
        let style: UIUserInterfaceStyle = switch mode {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
        #endif
    }

    var accentColor: Color? { Self.color(accent, in: Self.accents) }
    var backgroundTint: Color? { Self.color(background, in: Self.backgrounds) }

    static func color(_ id: String, in swatches: [Swatch]) -> Color? {
        swatches.first { $0.id == id }?.color ?? Color(hex: id)
    }

    /// A light or dark shade of the chosen background. Only a hint of the color
    /// is used, so text stays readable whichever color it is.
    func canvas(_ scheme: ColorScheme) -> Color? {
        guard let tint = backgroundTint?.resolved(scheme) else { return nil }
        let (base, amount): (Float, Float) = scheme == .dark ? (0.06, 0.16) : (1, 0.14)
        func mix(_ c: Float) -> Double { Double(base * (1 - amount) + min(max(c, 0), 1) * amount) }
        return Color(.sRGB, red: mix(tint.red), green: mix(tint.green), blue: mix(tint.blue))
    }

    /// Whether the accent is so light that white text on it is hard to read.
    func accentIsPale(_ scheme: ColorScheme) -> Bool {
        guard let c = accentColor?.resolved(scheme) else { return false }
        return 0.299 * c.red + 0.587 * c.green + 0.114 * c.blue > 0.72
    }

    /// The same colors for web pages.
    struct Look: Equatable {
        var canvas: String?
        var accent: String?
        var script: [String: Any] { ["canvas": canvas ?? "", "accent": accent ?? ""] }
    }

    func look(_ scheme: ColorScheme) -> Look {
        Look(canvas: canvas(scheme)?.hex(scheme), accent: accentColor?.hex(scheme))
    }
}

extension Color {
    init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"), let n = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(.sRGB, red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }

    func resolved(_ scheme: ColorScheme) -> Color.Resolved {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        return resolve(in: environment)
    }

    func hex(_ scheme: ColorScheme) -> String {
        let c = resolved(scheme)
        let n = [c.red, c.green, c.blue].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", n[0], n[1], n[2])
    }
}

/// Puts the chosen background behind a view, or behind a list's rows.
private struct ThemedBackground: ViewModifier {
    @ObservedObject private var theme = Theme.shared
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let canvas = theme.canvas(scheme)
        content
            .scrollContentBackground(canvas == nil ? .automatic : .hidden)
            .background(canvas ?? .clear)
    }
}

/// The filled button for the main thing to do on a screen.
private struct MainButton: ViewModifier {
    @ObservedObject private var theme = Theme.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    #if os(macOS)
    /// Buttons lose their color while another window is in front.
    @Environment(\.controlActiveState) private var active
    private var filled: Bool { enabled && active != .inactive }
    #else
    private var filled: Bool { enabled }
    #endif

    func body(content: Content) -> some View {
        Group {
            if filled, theme.accentIsPale(scheme) { content.foregroundStyle(.black) } else { content }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

/// Goes around the whole app.
private struct ThemedApp: ViewModifier {
    @ObservedObject private var theme = Theme.shared

    func body(content: Content) -> some View {
        content.tint(theme.accentColor).onAppear { theme.applyMode() }
    }
}

extension View {
    func themedBackground() -> some View { modifier(ThemedBackground()) }
    func mainButton() -> some View { modifier(MainButton()) }
    func themedApp() -> some View { modifier(ThemedApp()) }
}

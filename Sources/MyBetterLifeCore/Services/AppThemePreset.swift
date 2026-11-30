import Foundation
import Observation

#if os(macOS)
import AppKit
#endif

/// Color scheme preference carried by each curated theme preset.
public enum ThemeAppearanceMode: String, Codable, Sendable, Equatable {
    case system
    case light
    case dark
}

/// Curated visual themes for My Better Life (Apple-native + Bear / Craft / Linear inspired).
public enum AppThemePreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case paper
    case matcha
    case dark
    case nord
    case midnight
    case oled

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "Sistema"
        case .light: return "Claro Puro"
        case .paper: return "Papel Quente"
        case .matcha: return "Floresta"
        case .dark: return "Escuro"
        case .nord: return "Nord"
        case .midnight: return "Meia-Noite"
        case .oled: return "OLED Preto"
        }
    }

    public var subtitle: String {
        switch self {
        case .system: return "Segue o macOS / iOS"
        case .light: return "Branco Apple minimalista"
        case .paper: return "Creme editorial aconchegante"
        case .matcha: return "Sálvia calma com esmeralda"
        case .dark: return "Cinza escuro nativo Apple"
        case .nord: return "Ártico nórdico suave"
        case .midnight: return "Índigo profundo com safira"
        case .oled: return "Preto absoluto alto contraste"
        }
    }

    public var appearanceMode: ThemeAppearanceMode {
        switch self {
        case .system: return .system
        case .light, .paper, .matcha: return .light
        case .dark, .nord, .midnight, .oled: return .dark
        }
    }

    /// `true` when the preset uses macOS/iOS native dynamic system surfaces untouched.
    public var usesNativeSystemSurfaces: Bool {
        self == .system
    }

    /// Hex strings used for custom surfaces (and swatch previews even for `.system`).
    public var canvasHex: String {
        switch self {
        case .system, .light: return "#FFFFFF"
        case .paper: return "#FAF6EE"
        case .matcha: return "#F5F9F6"
        case .dark: return "#1C1C1E"
        case .nord: return "#2E3440"
        case .midnight: return "#0F1422"
        case .oled: return "#000000"
        }
    }

    public var sidebarHex: String {
        switch self {
        case .system, .light: return "#F5F5F7"
        case .paper: return "#F3EDE1"
        case .matcha: return "#EBF2ED"
        case .dark: return "#242427"
        case .nord: return "#272C36"
        case .midnight: return "#0B101B"
        case .oled: return "#0A0A0C"
        }
    }

    public var secondarySurfaceHex: String {
        switch self {
        case .system, .light: return "#F2F2F7"
        case .paper: return "#EFE8D9"
        case .matcha: return "#E5EFE8"
        case .dark: return "#2C2C2E"
        case .nord: return "#3B4252"
        case .midnight: return "#182034"
        case .oled: return "#141417"
        }
    }

    public var tertiarySurfaceHex: String {
        switch self {
        case .system, .light: return "#EBEBF0"
        case .paper: return "#E8DFCE"
        case .matcha: return "#DCE9DF"
        case .dark: return "#232326"
        case .nord: return "#323846"
        case .midnight: return "#131A2C"
        case .oled: return "#0D0D10"
        }
    }

    public var hairlineHex: String {
        switch self {
        case .system, .light: return "#D8D8DF"
        case .paper: return "#DFD5C2"
        case .matcha: return "#CFE0D3"
        case .dark: return "#3A3A3D"
        case .nord: return "#4C566A"
        case .midnight: return "#263250"
        case .oled: return "#27272B"
        }
    }

    public var accentHex: String {
        switch self {
        case .system, .light: return "#007AFF"
        case .paper: return "#C26D2D"
        case .matcha: return "#15803D"
        case .dark: return "#0A84FF"
        case .nord: return "#88C0D0"
        case .midnight: return "#818CF8"
        case .oled: return "#3B82F6"
        }
    }

    public var searchKeywords: [String] {
        switch self {
        case .system: return ["tema", "theme", "sistema", "system", "padrao", "default", "apple", "automatico"]
        case .light: return ["tema", "theme", "claro", "light", "branco", "white"]
        case .paper: return ["tema", "theme", "papel", "paper", "sepia", "quente", "creme", "warm", "bear"]
        case .matcha: return ["tema", "theme", "floresta", "matcha", "verde", "green", "forest", "calmo"]
        case .dark: return ["tema", "theme", "escuro", "dark", "noturno"]
        case .nord: return ["tema", "theme", "nord", "artico", "azul", "escuro", "dark"]
        case .midnight: return ["tema", "theme", "meia-noite", "midnight", "indigo", "roxo", "escuro", "dark"]
        case .oled: return ["tema", "theme", "oled", "preto", "black", "amoled", "escuro", "dark"]
        }
    }
}

/// Shared observable theme store backed by `UserDefaults`.
@Observable
@MainActor
public final class AppThemeManager {
    public static let storageKey = "mbl.appearance.themePreset"
    public static let shared = AppThemeManager()

    public var selectedTheme: AppThemePreset {
        didSet {
            guard selectedTheme != oldValue else { return }
            defaults.set(selectedTheme.rawValue, forKey: Self.storageKey)
            applyNativeAppAppearance()
        }
    }

    @ObservationIgnored
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: Self.storageKey),
           let parsed = AppThemePreset(rawValue: raw) {
            self.selectedTheme = parsed
        } else {
            self.selectedTheme = .system
        }
        applyNativeAppAppearance()
    }

    public func select(_ theme: AppThemePreset) {
        selectedTheme = theme
    }

    public func applyNativeAppAppearance() {
        #if os(macOS)
        guard let app = NSApp else { return }
        switch selectedTheme.appearanceMode {
        case .system:
            app.appearance = nil
        case .light:
            app.appearance = NSAppearance(named: .aqua)
        case .dark:
            app.appearance = NSAppearance(named: .darkAqua)
        }
        #endif
    }
}

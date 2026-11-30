import SwiftUI
import MyBetterLifeCore
#if os(macOS)
import AppKit
#endif

/// Refined Apple-native visual system inspired by Things 3, Apple Calendar & Bear.
/// Dynamically reflects `AppThemeManager.shared.selectedTheme` across all windows & surfaces.
public enum AppTheme {
    public static let ptBRLocale = Locale(identifier: "pt_BR")

    /// Neutral slate gray used for uncategorized blocks & notes (distinct from Trabalho blue `#3B82F6`).
    public static let defaultAccentHex = "#64748B"
    public static let hourHeight: CGFloat = 64
    public static let weekHourHeight: CGFloat = 52
    public static let timeGutterWidth: CGFloat = 80
    public static let blockCornerRadius: CGFloat = 8
    public static let accentBarWidth: CGFloat = 3.5

    // MARK: - Dynamic Theme Surfaces

    @MainActor
    public static var activePreset: AppThemePreset {
        AppThemeManager.shared.selectedTheme
    }

    @MainActor
    public static var canvasBackground: Color {
        let preset = AppThemeManager.shared.selectedTheme
        guard preset.usesNativeSystemSurfaces else {
            return Color(hex: preset.canvasHex)
        }
        #if os(macOS)
        return Color(nsColor: .windowBackgroundColor)
        #else
        return Color(uiColor: .systemBackground)
        #endif
    }

    /// Background used for the navigation sidebar: `.clear` for `.system` (preserving macOS vibrancy),
    /// and a curated tinted sidebar surface for custom themes.
    @MainActor
    public static var sidebarBackground: Color {
        let preset = AppThemeManager.shared.selectedTheme
        guard !preset.usesNativeSystemSurfaces else {
            #if os(macOS)
            return .clear
            #else
            return Color(uiColor: .tertiarySystemBackground).opacity(0.6)
            #endif
        }
        return Color(hex: preset.sidebarHex)
    }

    @MainActor
    public static var secondarySurface: Color {
        let preset = AppThemeManager.shared.selectedTheme
        guard preset.usesNativeSystemSurfaces else {
            return Color(hex: preset.secondarySurfaceHex)
        }
        #if os(macOS)
        return Color(nsColor: .controlBackgroundColor)
        #else
        return Color(uiColor: .secondarySystemBackground)
        #endif
    }

    @MainActor
    public static var tertiarySurface: Color {
        let preset = AppThemeManager.shared.selectedTheme
        guard preset.usesNativeSystemSurfaces else {
            return Color(hex: preset.tertiarySurfaceHex)
        }
        #if os(macOS)
        return Color(nsColor: .underPageBackgroundColor)
        #else
        return Color(uiColor: .tertiarySystemBackground)
        #endif
    }

    @MainActor
    public static var hairline: Color {
        let preset = AppThemeManager.shared.selectedTheme
        guard preset.usesNativeSystemSurfaces else {
            return Color(hex: preset.hairlineHex).opacity(0.8)
        }
        #if os(macOS)
        return Color(nsColor: .separatorColor).opacity(0.65)
        #else
        return Color(uiColor: .separator).opacity(0.55)
        #endif
    }

    @MainActor
    public static var halfHourHairline: Color {
        hairline.opacity(0.32)
    }

    public static var subtleLabel: Color {
        Color.secondary
    }

    /// Subtle theme-aware hover highlight overlay for interactive buttons, rows, and chips.
    @MainActor
    public static var hoverSurface: Color {
        Color.primary.opacity(0.08)
    }

    /// Slightly stronger theme-aware highlight when an interactive control is pressed.
    @MainActor
    public static var pressedSurface: Color {
        Color.primary.opacity(0.14)
    }

    /// Subtle light highlight overlay for prominent filled buttons (e.g. accent-colored CTAs).
    public static var prominentHoverOverlay: Color {
        Color.white.opacity(0.14)
    }

    public static let nowIndicatorColor = Color(hex: "#EF4444")

    // MARK: - Date Formatters (PT-BR)
    public static func dayHeaderWeekday(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = ptBRLocale
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date).localizedCapitalized
    }

    public static func shortWeekday(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = ptBRLocale
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
            .replacingOccurrences(of: ".", with: "")
            .uppercased()
    }

    public static func dayNumber(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = ptBRLocale
        formatter.dateFormat = "d"
        return formatter.string(from: date)
    }

    public static func monthYearTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = ptBRLocale
        formatter.dateFormat = "MMMM 'de' yyyy"
        return capitalizeFirstLetter(formatter.string(from: date))
    }

    public static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = ptBRLocale
        formatter.dateFormat = "d 'de' MMM"
        return formatter.string(from: date)
    }

    public static func fullDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = ptBRLocale
        formatter.dateFormat = "EEE, d 'de' MMM 'de' yyyy"
        return capitalizeFirstLetter(formatter.string(from: date))
    }

    private static func capitalizeFirstLetter(_ string: String) -> String {
        guard let first = string.first else { return string }
        return first.uppercased() + string.dropFirst()
    }
}

public extension AppThemePreset {
    var preferredColorScheme: ColorScheme? {
        switch appearanceMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var accentColor: Color {
        usesNativeSystemSurfaces ? .accentColor : Color(hex: accentHex)
    }
}

// MARK: - Root Theme ViewModifier

private struct AppThemeModifier: ViewModifier {
    var themeManager: AppThemeManager

    func body(content: Content) -> some View {
        let preset = themeManager.selectedTheme
        content
            .preferredColorScheme(preset.preferredColorScheme)
            .tint(preset.usesNativeSystemSurfaces ? nil : Color(hex: preset.accentHex))
            #if os(macOS)
            .background(MacWindowThemeSyncView(preset: preset))
            #endif
    }
}

public extension View {
    /// Applies the active curated theme's color scheme, accent tint, and macOS window backdrop.
    @MainActor
    func applyAppTheme(_ manager: AppThemeManager = .shared) -> some View {
        modifier(AppThemeModifier(themeManager: manager))
    }
}

#if os(macOS)
/// Keeps each hosting `NSWindow`'s appearance and background color aligned with the selected theme.
private struct MacWindowThemeSyncView: NSViewRepresentable {
    let preset: AppThemePreset

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            apply(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            apply(to: nsView.window)
        }
    }

    private func apply(to window: NSWindow?) {
        guard let window else { return }
        switch preset.appearanceMode {
        case .system:
            window.appearance = nil
        case .light:
            window.appearance = NSAppearance(named: .aqua)
        case .dark:
            window.appearance = NSAppearance(named: .darkAqua)
        }
        if preset.usesNativeSystemSurfaces {
            window.backgroundColor = .windowBackgroundColor
        } else {
            window.backgroundColor = NSColor(Color(hex: preset.canvasHex))
        }
    }
}
#endif

public extension Color {
    init(hex: String) {
        let cleaned = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")

        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)

        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((rgb >> 16) & 0xFF) / 255.0
            g = Double((rgb >> 8) & 0xFF) / 255.0
            b = Double(rgb & 0xFF) / 255.0
        } else {
            r = 0.23
            g = 0.51
            b = 0.96
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}

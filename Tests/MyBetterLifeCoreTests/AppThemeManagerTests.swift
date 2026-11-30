import Foundation
import Testing
@testable import MyBetterLifeCore

@Suite("AppThemePreset & AppThemeManager")
struct AppThemeManagerTests {

    @Test("Persists selected theme in UserDefaults and restores it across launches")
    @MainActor
    func persistsSelectedTheme() {
        let suiteName = "mbl.theme.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = AppThemeManager(defaults: defaults)
        #expect(first.selectedTheme == .system)

        first.select(.nord)
        #expect(first.selectedTheme == .nord)
        #expect(defaults.string(forKey: AppThemeManager.storageKey) == "nord")

        let relaunched = AppThemeManager(defaults: defaults)
        #expect(relaunched.selectedTheme == .nord)
    }

    @Test("Falls back to .system when stored raw value is invalid")
    @MainActor
    func fallsBackOnInvalidValue() {
        let suiteName = "mbl.theme.invalid.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("nonexistent-theme", forKey: AppThemeManager.storageKey)
        let manager = AppThemeManager(defaults: defaults)
        #expect(manager.selectedTheme == .system)
    }

    @Test("Every curated theme defines valid 6-digit hex palette colors and non-empty metadata")
    func allPresetsHaveValidPalettes() {
        for preset in AppThemePreset.allCases {
            #expect(!preset.displayName.isEmpty)
            #expect(!preset.subtitle.isEmpty)
            #expect(!preset.searchKeywords.isEmpty)

            for hex in [preset.canvasHex, preset.sidebarHex, preset.secondarySurfaceHex, preset.tertiarySurfaceHex, preset.hairlineHex, preset.accentHex] {
                #expect(hex.hasPrefix("#"))
                #expect(hex.count == 7)
            }
        }
    }

    @Test("CommandPaletteEngine surfaces curated themes for 'tema' and specific theme queries")
    func commandPaletteMatchesThemes() {
        let allThemeHits = CommandPaletteEngine.results(
            query: "tema",
            blocks: [],
            seriesList: [],
            notes: [],
            inboxItems: [],
            categories: []
        )
        let themePayloads = allThemeHits.compactMap { item -> AppThemePreset? in
            if case .selectTheme(let preset) = item.payload { return preset }
            return nil
        }
        #expect(themePayloads.count == AppThemePreset.allCases.count)

        let nordHits = CommandPaletteEngine.results(
            query: "nord",
            blocks: [],
            seriesList: [],
            notes: [],
            inboxItems: [],
            categories: []
        )
        #expect(nordHits.contains(where: { item in
            if case .selectTheme(.nord) = item.payload { return true }
            return false
        }))
    }
}

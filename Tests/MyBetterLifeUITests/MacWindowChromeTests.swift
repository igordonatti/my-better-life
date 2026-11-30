import Foundation
import Testing
@testable import MyBetterLifeUI

@Suite("Mac window chrome (traffic lights on the top row)")
struct MacWindowChromeTests {
    @Test("Header clears the traffic lights only when the sidebar is collapsed in a regular window")
    func headerLeadingInset() {
        let reserved = MacWindowChromeMetrics.trafficLightsReservedWidth
        let standard = MacWindowChromeMetrics.defaultHeaderLeadingInset

        #expect(MacWindowChromeMetrics.headerLeadingInset(isSidebarCollapsed: true, isFullScreen: false) == reserved)
        #expect(MacWindowChromeMetrics.headerLeadingInset(isSidebarCollapsed: false, isFullScreen: false) == standard)
        // Full screen hides the titlebar buttons, so the inset collapses.
        #expect(MacWindowChromeMetrics.headerLeadingInset(isSidebarCollapsed: true, isFullScreen: true) == standard)
        #expect(MacWindowChromeMetrics.headerLeadingInset(isSidebarCollapsed: false, isFullScreen: true) == standard)
    }

    @Test("Reserved width clears the compact titlebar buttons (zoom button ends at ~66pt)")
    func reservedWidthClearsButtons() {
        #expect(MacWindowChromeMetrics.trafficLightsReservedWidth >= 72)
        #expect(MacWindowChromeMetrics.topRowHeight >= 38)
    }

    @Test("Double-click action follows System Settings")
    func doubleClickActionResolution() {
        typealias Action = MacTitlebarDoubleClickAction
        #expect(Action.resolve(actionOnDoubleClick: "Maximize", legacyMiniaturizeOnDoubleClick: nil) == .zoom)
        #expect(Action.resolve(actionOnDoubleClick: "Fill", legacyMiniaturizeOnDoubleClick: nil) == .zoom)
        #expect(Action.resolve(actionOnDoubleClick: "Minimize", legacyMiniaturizeOnDoubleClick: nil) == .minimize)
        #expect(Action.resolve(actionOnDoubleClick: "None", legacyMiniaturizeOnDoubleClick: true) == .none)
        // Explicit setting wins over the legacy flag.
        #expect(Action.resolve(actionOnDoubleClick: "Maximize", legacyMiniaturizeOnDoubleClick: true) == .zoom)
        // Fallbacks.
        #expect(Action.resolve(actionOnDoubleClick: nil, legacyMiniaturizeOnDoubleClick: true) == .minimize)
        #expect(Action.resolve(actionOnDoubleClick: nil, legacyMiniaturizeOnDoubleClick: false) == .zoom)
        #expect(Action.resolve(actionOnDoubleClick: nil, legacyMiniaturizeOnDoubleClick: nil) == .zoom)
    }

    @Test("Double-click action reads the given defaults domain")
    func doubleClickActionReadsDefaults() throws {
        let suite = "MacWindowChromeTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set("Minimize", forKey: "AppleActionOnDoubleClick")
        #expect(MacTitlebarDoubleClickAction.current(defaults) == .minimize)
        defaults.set("None", forKey: "AppleActionOnDoubleClick")
        #expect(MacTitlebarDoubleClickAction.current(defaults) == .none)
    }
}

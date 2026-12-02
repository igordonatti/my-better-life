import SwiftUI
#if os(macOS)
import AppKit
#endif

public extension Notification.Name {
    /// Posted by the macOS View menu command (`⌘\`) to toggle the left sidebar.
    static let mblToggleSidebar = Notification.Name("com.igordonatti.mybetterlife.toggleSidebar")
    /// Posted by the macOS View menu command (`⌘⇧\`) to toggle the right inspector panel.
    static let mblToggleInspector = Notification.Name("com.igordonatti.mybetterlife.toggleInspector")
}

/// Pure, testable helpers for macOS left-sidebar (`⌘\`) and right-inspector (`⌘⇧\`) panel toggles.
public enum MacPanelToggle {
    /// Toggles `NavigationSplitViewVisibility` between `.all` and `.detailOnly`.
    public static func toggledSidebarVisibility(
        from current: NavigationSplitViewVisibility
    ) -> NavigationSplitViewVisibility {
        current == .detailOnly ? .all : .detailOnly
    }

    /// Toggles the right inspector presentation flag.
    public static func toggledInspectorPresented(from isPresented: Bool) -> Bool {
        !isPresented
    }

    /// Tooltip for the left sidebar toggle button including its `⌘\` shortcut hint.
    public static func sidebarTooltip(for visibility: NavigationSplitViewVisibility) -> String {
        visibility == .detailOnly
            ? "Mostrar barra lateral (⌘\\)"
            : "Ocultar barra lateral (⌘\\)"
    }

    /// Tooltip for the right inspector toggle button including its `⌘⇧\` shortcut hint.
    public static func inspectorTooltip(isPresented: Bool) -> String {
        isPresented
            ? "Ocultar painel direito (⌘⇧\\)"
            : "Mostrar painel direito (⌘⇧\\)"
    }

    #if os(macOS)
    /// ANSI virtual key code for the backslash (`\`) key (`kVK_ANSI_Backslash`).
    public static let backslashKeyCode: UInt16 = 42

    /// Returns `true` when `event` represents `⌘\` or `⌘⇧\` so text views can explicitly
    /// decline handling it and let the macOS View menu command fire once without swallowing it.
    public static func isPanelToggleKeyEquivalent(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .control, .shift, .option])
        guard mods == .command || mods == [.command, .shift] else {
            return false
        }
        let chars = event.charactersIgnoringModifiers ?? ""
        return event.keyCode == backslashKeyCode || chars == "\\" || chars == "|"
    }
    #endif
}

#if os(macOS)
/// Native macOS View menu commands for toggling the left sidebar (`⌘\`) and right inspector (`⌘⇧\`).
///
/// Shortcuts are registered exclusively here (not duplicated on the inline header buttons) so each
/// keypress dispatches exactly once via `NotificationCenter`, even while `NSTextView` or `TextField`
/// holds first-responder focus.
public struct MacPanelCommands: Commands {
    public init() {}

    public var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button("Alternar barra lateral") {
                NotificationCenter.default.post(name: .mblToggleSidebar, object: nil)
            }
            .keyboardShortcut("\\", modifiers: .command)

            Button("Alternar painel direito") {
                NotificationCenter.default.post(name: .mblToggleInspector, object: nil)
            }
            .keyboardShortcut("\\", modifiers: [.command, .shift])
        }
    }
}
#endif

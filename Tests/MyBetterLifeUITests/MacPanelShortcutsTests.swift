import Foundation
import SwiftUI
import Testing
@testable import MyBetterLifeUI
#if os(macOS)
import AppKit
#endif

@Suite("Mac panel shortcuts (sidebar ⌘\\ and inspector ⌘⇧\\)")
struct MacPanelShortcutsTests {
    @Test("Sidebar visibility toggles between .all and .detailOnly")
    func sidebarVisibilityToggle() {
        #expect(MacPanelToggle.toggledSidebarVisibility(from: .all) == .detailOnly)
        #expect(MacPanelToggle.toggledSidebarVisibility(from: .detailOnly) == .all)
        #expect(MacPanelToggle.toggledSidebarVisibility(from: .automatic) == .detailOnly)
        #expect(MacPanelToggle.toggledSidebarVisibility(from: .doubleColumn) == .detailOnly)

        // Round-trip toggles back to .all
        let collapsed = MacPanelToggle.toggledSidebarVisibility(from: .all)
        let restored = MacPanelToggle.toggledSidebarVisibility(from: collapsed)
        #expect(restored == .all)
    }

    @Test("Inspector panel presentation toggles cleanly")
    func inspectorPresentationToggle() {
        #expect(MacPanelToggle.toggledInspectorPresented(from: true) == false)
        #expect(MacPanelToggle.toggledInspectorPresented(from: false) == true)

        let hidden = MacPanelToggle.toggledInspectorPresented(from: true)
        let shown = MacPanelToggle.toggledInspectorPresented(from: hidden)
        #expect(shown == true)
    }

    @Test("Sidebar and inspector tooltips reflect state and shortcuts")
    func tooltipsReflectStateAndShortcuts() {
        #expect(MacPanelToggle.sidebarTooltip(for: .detailOnly) == "Mostrar barra lateral (⌘\\)")
        #expect(MacPanelToggle.sidebarTooltip(for: .all) == "Ocultar barra lateral (⌘\\)")

        #expect(MacPanelToggle.inspectorTooltip(isPresented: false) == "Mostrar painel direito (⌘⇧\\)")
        #expect(MacPanelToggle.inspectorTooltip(isPresented: true) == "Ocultar painel direito (⌘⇧\\)")
    }

    @Test("Notification names for sidebar and inspector toggles are distinct")
    func notificationNamesAreDistinct() {
        #expect(Notification.Name.mblToggleSidebar != Notification.Name.mblToggleInspector)
        #expect(!Notification.Name.mblToggleSidebar.rawValue.isEmpty)
        #expect(!Notification.Name.mblToggleInspector.rawValue.isEmpty)
    }

    #if os(macOS)
    @Test("Detects ⌘\\ and ⌘⇧\\ key equivalents without false positives")
    @MainActor
    func detectsPanelToggleKeyEquivalents() throws {
        func makeEvent(
            _ flags: NSEvent.ModifierFlags,
            chars: String,
            ignoringMods: String,
            keyCode: UInt16
        ) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: chars,
                charactersIgnoringModifiers: ignoringMods,
                isARepeat: false,
                keyCode: keyCode
            ))
        }

        // Positive cases: ⌘\, ⌘⇧\, and ⌘⇧| (shifted backslash)
        #expect(MacPanelToggle.isPanelToggleKeyEquivalent(
            try makeEvent(.command, chars: "\\", ignoringMods: "\\", keyCode: MacPanelToggle.backslashKeyCode)
        ))
        #expect(MacPanelToggle.isPanelToggleKeyEquivalent(
            try makeEvent([.command, .shift], chars: "|", ignoringMods: "\\", keyCode: MacPanelToggle.backslashKeyCode)
        ))
        #expect(MacPanelToggle.isPanelToggleKeyEquivalent(
            try makeEvent([.command, .shift], chars: "|", ignoringMods: "|", keyCode: MacPanelToggle.backslashKeyCode)
        ))

        // Negative cases: unmodified, other modifiers, or other keys
        #expect(!MacPanelToggle.isPanelToggleKeyEquivalent(
            try makeEvent([], chars: "\\", ignoringMods: "\\", keyCode: MacPanelToggle.backslashKeyCode)
        ))
        #expect(!MacPanelToggle.isPanelToggleKeyEquivalent(
            try makeEvent([.command, .option], chars: "\\", ignoringMods: "\\", keyCode: MacPanelToggle.backslashKeyCode)
        ))
        #expect(!MacPanelToggle.isPanelToggleKeyEquivalent(
            try makeEvent(.control, chars: "\\", ignoringMods: "\\", keyCode: MacPanelToggle.backslashKeyCode)
        ))
        #expect(!MacPanelToggle.isPanelToggleKeyEquivalent(
            try makeEvent(.command, chars: "b", ignoringMods: "b", keyCode: 11)
        ))
        #expect(!MacPanelToggle.isPanelToggleKeyEquivalent(
            try makeEvent([.command, .shift], chars: "V", ignoringMods: "v", keyCode: 9)
        ))
    }

    @Test("Focused text view does not swallow ⌘\\ or ⌘⇧\\ key equivalents")
    @MainActor
    func textViewDoesNotSwallowPanelToggleShortcuts() throws {
        let editor = ImagePasteTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        editor.isEditable = true
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = editor
        #expect(window.makeFirstResponder(editor))

        let cmdBackslash = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "\\",
            charactersIgnoringModifiers: "\\",
            isARepeat: false,
            keyCode: MacPanelToggle.backslashKeyCode
        ))
        let cmdShiftBackslash = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command, .shift],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "|",
            charactersIgnoringModifiers: "\\",
            isARepeat: false,
            keyCode: MacPanelToggle.backslashKeyCode
        ))

        #expect(!editor.performKeyEquivalent(with: cmdBackslash))
        #expect(!editor.performKeyEquivalent(with: cmdShiftBackslash))
    }
    #endif
}

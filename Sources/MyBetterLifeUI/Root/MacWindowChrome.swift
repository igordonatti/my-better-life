import SwiftUI

/// Layout metrics for the main window's top row, where the native traffic lights
/// (close / minimize / zoom) share the row with the in-content headers (Safari/Arc style).
public enum MacWindowChromeMetrics {
    /// Leading inset for the inline header when it is the left-most content under the
    /// traffic lights (sidebar collapsed). Compact titlebar buttons end at x ≈ 66pt.
    public static let trafficLightsReservedWidth: CGFloat = 78
    /// Default leading inset for the inline header when nothing overlaps it.
    public static let defaultHeaderLeadingInset: CGFloat = 12

    /// The header only needs to clear the traffic lights when the sidebar is collapsed
    /// (otherwise the lights sit above the sidebar column) and the window is not in
    /// full screen (where AppKit hides the titlebar buttons until the pointer hits the top edge).
    public static func headerLeadingInset(isSidebarCollapsed: Bool, isFullScreen: Bool) -> CGFloat {
        guard isSidebarCollapsed, !isFullScreen else { return defaultHeaderLeadingInset }
        return trafficLightsReservedWidth
    }

    /// Height of the shared top row (inline headers / editor tab bar). The compact titlebar
    /// (~38pt) centers the traffic lights within it.
    public static let topRowHeight: CGFloat = 40
}

/// What a double-click on the window's top bar does, mirroring System Settings ›
/// Desktop & Dock › "Double-click a window's title bar to".
public enum MacTitlebarDoubleClickAction: Equatable, Sendable {
    case zoom
    case minimize
    case none

    /// Resolves the action from the global `AppleActionOnDoubleClick` value
    /// ("Maximize"/"Fill"/"Zoom", "Minimize", "None"), falling back to the legacy
    /// `AppleMiniaturizeOnDoubleClick` flag and then to zoom (the macOS default).
    public static func resolve(actionOnDoubleClick: String?, legacyMiniaturizeOnDoubleClick: Bool?) -> MacTitlebarDoubleClickAction {
        switch actionOnDoubleClick?.lowercased() {
        case "minimize":
            return .minimize
        case "none", "do nothing":
            return .none
        case .some:
            return .zoom
        case nil:
            return legacyMiniaturizeOnDoubleClick == true ? .minimize : .zoom
        }
    }

    public static func current(_ defaults: UserDefaults = .standard) -> MacTitlebarDoubleClickAction {
        resolve(
            actionOnDoubleClick: defaults.string(forKey: "AppleActionOnDoubleClick"),
            legacyMiniaturizeOnDoubleClick: defaults.object(forKey: "AppleMiniaturizeOnDoubleClick") as? Bool
        )
    }
}

#if os(macOS)
import AppKit

public extension View {
    /// Keeps the native traffic lights visible on a transparent, title-less, compact titlebar
    /// so they share the top row with the in-content headers, and reports full-screen changes.
    func macUnifiedTitlebar(isFullScreen: Binding<Bool>) -> some View {
        background(MacUnifiedTitlebarConfigurator(isFullScreen: isFullScreen))
    }

    /// Makes the empty parts of this top-row view respond to a double-click like the native
    /// title bar (zoom / minimize per System Settings). Controls in front keep their clicks.
    /// Needed because content drawn under the transparent titlebar receives mouse events
    /// before AppKit's titlebar view does (dragging the window still works natively).
    func macTitlebarDoubleClickRegion() -> some View {
        background(MacTitlebarDoubleClickArea())
    }
}

/// Transparent, hit-testable area that performs the system title-bar double-click action.
struct MacTitlebarDoubleClickArea: View {
    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                MacTitlebarDoubleClickAction.current().perform(on: NSApp.currentEvent?.window ?? NSApp.keyWindow)
            }
    }
}

extension MacTitlebarDoubleClickAction {
    @MainActor
    func perform(on window: NSWindow?) {
        guard let window else { return }
        switch self {
        case .zoom: window.performZoom(nil)
        case .minimize: window.performMiniaturize(nil)
        case .none: break
        }
    }
}

/// Configures the hosting `NSWindow`:
/// - `.fullSizeContentView` + transparent titlebar + hidden title: content draws under the titlebar,
///   no empty title strip and no title text.
/// - An empty `.unifiedCompact` toolbar: SwiftUI creates no `NSToolbar` when there are no toolbar
///   items, which leaves the legacy 28pt titlebar with the lights near the top edge. The compact
///   toolbar grows the titlebar to ~38pt so AppKit itself vertically centers the lights on the
///   40pt header row — including after resizes, theme changes and leaving full screen.
/// - Dragging the top row still moves the window natively; double-click (zoom/minimize per
///   System Settings) is restored by `macTitlebarDoubleClickRegion()` on the top-row views.
private struct MacUnifiedTitlebarConfigurator: NSViewRepresentable {
    @Binding var isFullScreen: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(isFullScreen: $isFullScreen)
    }

    func makeNSView(context: Context) -> NSView {
        let view = WindowObservingView()
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isFullScreen = $isFullScreen
        if let window = nsView.window {
            Self.configure(window, isFullScreen: context.coordinator.isInFullScreenMode)
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    static let toolbarIdentifier = "MyBetterLife.MainWindow.TitlebarRow"

    /// - Parameter isFullScreen: in full screen AppKit renders the toolbar in an always-visible
    ///   overlay strip that would cover the header row, so our empty toolbar is hidden there and
    ///   the titlebar (with the traffic lights) auto-reveals from the top edge as usual.
    static func configure(_ window: NSWindow, isFullScreen: Bool) {
        if !window.styleMask.contains(.fullSizeContentView) {
            window.styleMask.insert(.fullSizeContentView)
        }
        if !window.titlebarAppearsTransparent {
            window.titlebarAppearsTransparent = true
        }
        if window.titleVisibility != .hidden {
            window.titleVisibility = .hidden
        }
        if window.titlebarSeparatorStyle != .none {
            window.titlebarSeparatorStyle = .none
        }
        if window.toolbar == nil {
            let toolbar = NSToolbar(identifier: toolbarIdentifier)
            toolbar.showsBaselineSeparator = false
            toolbar.allowsUserCustomization = false
            toolbar.displayMode = .iconOnly
            window.toolbar = toolbar
        }
        if window.toolbarStyle != .unifiedCompact {
            window.toolbarStyle = .unifiedCompact
        }
        if let toolbar = window.toolbar, toolbar.identifier == toolbarIdentifier, toolbar.isVisible == isFullScreen {
            toolbar.isVisible = !isFullScreen
        }
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = window.standardWindowButton(kind), button.isHidden {
                button.isHidden = false
            }
        }
    }

    @MainActor
    final class Coordinator {
        var isFullScreen: Binding<Bool>
        private weak var window: NSWindow?
        private var observers: [NSObjectProtocol] = []

        init(isFullScreen: Binding<Bool>) {
            self.isFullScreen = isFullScreen
        }

        /// True from `willEnterFullScreen` until `willExitFullScreen`.
        private(set) var isInFullScreenMode = false

        func attach(to window: NSWindow?) {
            guard window !== self.window else { return }
            detach()
            guard let window else { return }
            self.window = window
            isInFullScreenMode = window.styleMask.contains(.fullScreen)
            MacUnifiedTitlebarConfigurator.configure(window, isFullScreen: isInFullScreenMode)
            publish(isInFullScreenMode)

            let center = NotificationCenter.default
            let handlers: [(Notification.Name, @MainActor @Sendable (Coordinator) -> Void)] = [
                (NSWindow.willEnterFullScreenNotification, { $0.setFullScreenMode(true) }),
                // `didEnter` (not `willEnter`) so a cancelled transition never leaves the inset collapsed.
                (NSWindow.didEnterFullScreenNotification, { $0.publish(true) }),
                (NSWindow.willExitFullScreenNotification, { $0.setFullScreenMode(false) }),
                (NSWindow.didExitFullScreenNotification, { $0.setFullScreenMode(false); $0.publish(false) })
            ]
            observers = handlers.map { name, handler in
                center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        handler(self)
                    }
                }
            }
        }

        private func setFullScreenMode(_ value: Bool) {
            isInFullScreenMode = value
            if let window {
                MacUnifiedTitlebarConfigurator.configure(window, isFullScreen: value)
            }
        }

        func detach() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            window = nil
        }

        private func publish(_ value: Bool) {
            if isFullScreen.wrappedValue != value {
                isFullScreen.wrappedValue = value
            }
        }
    }

    private final class WindowObservingView: NSView {
        var onWindowChange: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindowChange?(window)
        }
    }
}
#endif

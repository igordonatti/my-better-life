import Foundation
import SwiftUI

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Cross-platform utilities for images and clipboard across macOS and iOS.
public enum PlatformHelpers {
    public static func swiftUIImage(from data: Data) -> Image? {
        #if os(macOS)
        guard let nsImage = NSImage(data: data) else { return nil }
        return Image(nsImage: nsImage)
        #elseif os(iOS)
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #else
        return nil
        #endif
    }

    /// Copies plain text to the system clipboard on macOS and iOS.
    public static func copyToClipboard(_ text: String) {
        #if os(macOS)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = text
        #endif
    }

    /// Reads an image from the system clipboard as PNG data if present.
    public static func pngDataFromClipboard() -> Data? {
        #if os(macOS)
        let pb = NSPasteboard.general
        if let image = NSImage(pasteboard: pb),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return png
        }
        return nil
        #elseif os(iOS)
        if let image = UIPasteboard.general.image {
            return image.pngData()
        }
        return nil
        #else
        return nil
        #endif
    }

    /// Compresses/normalizes raw image data to JPEG/PNG for efficient CloudKit external storage.
    public static func normalizedImageData(from rawData: Data, maxDimension: CGFloat = 1800) -> (data: Data, mimeType: String)? {
        #if os(macOS)
        guard let image = NSImage(data: rawData) else { return nil }
        let targetSize = scaledSize(image.size, maxDimension: maxDimension)
        let resized = NSImage(size: targetSize)
        resized.lockFocus()
        image.draw(
            in: NSRect(origin: .zero, size: targetSize),
            from: NSRect(origin: .zero, size: image.size),
            operation: .copy,
            fraction: 1.0
        )
        resized.unlockFocus()
        if let tiff = resized.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) {
            return (jpeg, "image/jpeg")
        }
        return (rawData, "image/png")
        #elseif os(iOS)
        guard let image = UIImage(data: rawData) else { return nil }
        let targetSize = scaledSize(image.size, maxDimension: maxDimension)
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        if let jpeg = resized.jpegData(compressionQuality: 0.85) {
            return (jpeg, "image/jpeg")
        }
        return (rawData, "image/png")
        #else
        return (rawData, "image/png")
        #endif
    }

    private static func scaledSize(_ size: CGSize, maxDimension: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: 800, height: 600) }
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return size }
        let ratio = maxDimension / longest
        return CGSize(width: (size.width * ratio).rounded(), height: (size.height * ratio).rounded())
    }
}

// MARK: - Interactive Hover & macOS Pointing-Hand Cursor

/// Shape used for hover/press highlight overlays and hit-testing on interactive controls.
public enum InteractiveHoverShape: Sendable {
    case roundedRect(CGFloat)
    case capsule
    case circle
    case none
}

#if os(macOS)
/// Reference-counted manager for `NSCursor.pointingHand` on macOS.
/// Ensures nested or adjacent hovered controls never over-push onto AppKit's cursor stack
/// and guarantees the cursor pops cleanly when hovered views disappear or become disabled.
@MainActor
final class PointingHandCursorStack {
    static let shared = PointingHandCursorStack()

    private(set) var activeCount: Int = 0
    private let pushCursor: () -> Void
    private let setCursor: () -> Void
    private let popCursor: () -> Void

    init(
        pushCursor: @escaping () -> Void = { NSCursor.pointingHand.push() },
        setCursor: @escaping () -> Void = { NSCursor.pointingHand.set() },
        popCursor: @escaping () -> Void = { NSCursor.pop() }
    ) {
        self.pushCursor = pushCursor
        self.setCursor = setCursor
        self.popCursor = popCursor
    }

    func push() {
        activeCount += 1
        if activeCount == 1 {
            pushCursor()
        } else {
            setCursor()
        }
    }

    func pop() {
        guard activeCount > 0 else { return }
        activeCount -= 1
        if activeCount == 0 {
            popCursor()
        }
    }

    func reset() {
        while activeCount > 0 {
            pop()
        }
    }
}
#endif

/// Reusable `ButtonStyle` that provides consistent theme-aware hover/press feedback
/// and a macOS pointing-hand cursor with automatic stuck-cursor cleanup on disappear/disable.
public struct InteractiveButtonStyle: ButtonStyle {
    public let shape: InteractiveHoverShape
    public let hoverFill: Color?
    public let pressedOpacity: Double
    public let scaleOnHover: CGFloat

    public init(
        shape: InteractiveHoverShape = .roundedRect(6),
        hoverFill: Color? = nil,
        pressedOpacity: Double = 0.80,
        scaleOnHover: CGFloat = 1.0
    ) {
        self.shape = shape
        self.hoverFill = hoverFill
        self.pressedOpacity = pressedOpacity
        self.scaleOnHover = scaleOnHover
    }

    public func makeBody(configuration: Configuration) -> some View {
        InteractiveButtonBody(
            configuration: configuration,
            shape: shape,
            hoverFill: hoverFill,
            pressedOpacity: pressedOpacity,
            scaleOnHover: scaleOnHover
        )
    }
}

private struct InteractiveButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let shape: InteractiveHoverShape
    let hoverFill: Color?
    let pressedOpacity: Double
    let scaleOnHover: CGFloat

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering: Bool = false

    var body: some View {
        let activeHighlight = isEnabled && (isHovering || configuration.isPressed)
        applyContentShape(
            configuration.label
                .scaleEffect(isEnabled && isHovering ? scaleOnHover : 1.0)
                .opacity(isEnabled && configuration.isPressed ? pressedOpacity : 1.0)
                .overlay {
                    if activeHighlight {
                        hoverOverlay(isPressed: configuration.isPressed)
                            .allowsHitTesting(false)
                    }
                }
        )
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
        .onHover { hovering in
            setHovering(hovering && isEnabled)
        }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled {
                setHovering(false)
            }
        }
        .onDisappear {
            setHovering(false)
        }
    }

    private func setHovering(_ next: Bool) {
        guard next != isHovering else { return }
        isHovering = next
        #if os(macOS)
        if next {
            PointingHandCursorStack.shared.push()
        } else {
            PointingHandCursorStack.shared.pop()
        }
        #endif
    }

    @ViewBuilder
    private func hoverOverlay(isPressed: Bool) -> some View {
        let fill: Color = {
            if let hoverFill {
                return isPressed ? hoverFill.opacity(1.35) : hoverFill
            }
            return isPressed ? AppTheme.pressedSurface : AppTheme.hoverSurface
        }()

        switch shape {
        case .roundedRect(let radius):
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
        case .capsule:
            Capsule()
                .fill(fill)
        case .circle:
            Circle()
                .fill(fill)
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder
    private func applyContentShape<V: View>(_ view: V) -> some View {
        switch shape {
        case .roundedRect(let radius):
            view.contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        case .capsule:
            view.contentShape(Capsule())
        case .circle:
            view.contentShape(Circle())
        case .none:
            view
        }
    }
}

private struct InteractiveHoverModifier: ViewModifier {
    let shape: InteractiveHoverShape
    let hoverFill: Color?
    let isExplicitlyEnabled: Bool

    @Environment(\.isEnabled) private var envIsEnabled
    @State private var isHovering: Bool = false

    private var effectiveEnabled: Bool {
        isExplicitlyEnabled && envIsEnabled
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if effectiveEnabled && isHovering {
                    hoverOverlay
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeOut(duration: 0.12), value: isHovering)
            .onHover { hovering in
                setHovering(hovering && effectiveEnabled)
            }
            .onChange(of: effectiveEnabled) { _, enabled in
                if !enabled {
                    setHovering(false)
                }
            }
            .onDisappear {
                setHovering(false)
            }
    }

    private func setHovering(_ next: Bool) {
        guard next != isHovering else { return }
        isHovering = next
        #if os(macOS)
        if next {
            PointingHandCursorStack.shared.push()
        } else {
            PointingHandCursorStack.shared.pop()
        }
        #endif
    }

    @ViewBuilder
    private var hoverOverlay: some View {
        let fill = hoverFill ?? AppTheme.hoverSurface
        switch shape {
        case .roundedRect(let radius):
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
        case .capsule:
            Capsule()
                .fill(fill)
        case .circle:
            Circle()
                .fill(fill)
        case .none:
            EmptyView()
        }
    }
}

public extension ButtonStyle where Self == InteractiveButtonStyle {
    /// Standard rounded interactive button with subtle hover/press highlight and macOS pointing-hand cursor.
    static var interactive: InteractiveButtonStyle {
        InteractiveButtonStyle()
    }

    /// Rounded interactive button with custom corner radius and optional hover fill.
    static func interactive(
        cornerRadius: CGFloat = 6,
        hoverFill: Color? = nil,
        pressedOpacity: Double = 0.80
    ) -> InteractiveButtonStyle {
        InteractiveButtonStyle(
            shape: .roundedRect(cornerRadius),
            hoverFill: hoverFill,
            pressedOpacity: pressedOpacity
        )
    }

    /// Interactive button for prominent filled controls (e.g. accent-colored CTAs).
    static func interactiveProminent(cornerRadius: CGFloat = 6) -> InteractiveButtonStyle {
        InteractiveButtonStyle(
            shape: .roundedRect(cornerRadius),
            hoverFill: AppTheme.prominentHoverOverlay,
            pressedOpacity: 0.86
        )
    }

    /// Capsule-shaped interactive button (pills, tags, filter chips).
    static var interactiveCapsule: InteractiveButtonStyle {
        InteractiveButtonStyle(shape: .capsule)
    }

    /// Capsule-shaped interactive button with a custom hover overlay (e.g. prominent accent pills).
    static func interactiveCapsule(hoverFill: Color?) -> InteractiveButtonStyle {
        InteractiveButtonStyle(shape: .capsule, hoverFill: hoverFill)
    }

    /// Circular interactive button (e.g. circular icon buttons, pin/globe toggles).
    static var interactiveCircle: InteractiveButtonStyle {
        InteractiveButtonStyle(shape: .circle)
    }

    /// Compact icon/checkbox button with subtle hover scale and macOS pointing-hand cursor.
    static var interactiveIcon: InteractiveButtonStyle {
        InteractiveButtonStyle(shape: .circle, scaleOnHover: 1.08)
    }

    /// Plain interactive button that applies only the macOS pointing-hand cursor and press feedback
    /// (for controls that render their own custom hover visual).
    static var interactivePlain: InteractiveButtonStyle {
        InteractiveButtonStyle(shape: .none)
    }
}

public extension View {
    /// Applies a subtle theme-aware hover highlight and macOS pointing-hand cursor (with stuck-cursor prevention).
    func interactiveHover(
        shape: InteractiveHoverShape = .roundedRect(8),
        hoverFill: Color? = nil,
        isEnabled: Bool = true
    ) -> some View {
        modifier(InteractiveHoverModifier(shape: shape, hoverFill: hoverFill, isExplicitlyEnabled: isEnabled))
    }

    /// Convenience for rounded-rectangle interactive hover highlight and macOS pointing-hand cursor.
    func interactiveHover(
        cornerRadius: CGFloat,
        hoverFill: Color? = nil,
        isEnabled: Bool = true
    ) -> some View {
        interactiveHover(shape: .roundedRect(cornerRadius), hoverFill: hoverFill, isEnabled: isEnabled)
    }

    /// Applies only the macOS pointing-hand cursor (with `.onDisappear` and disabled cleanup), without visual overlay.
    func pointingHandCursor(isEnabled: Bool = true) -> some View {
        interactiveHover(shape: .none, hoverFill: nil, isEnabled: isEnabled)
    }
}

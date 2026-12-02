import SwiftUI
import MyBetterLifeCore

/// Pure scroll geometry metrics for horizontal chip/tab strips.
/// Drives overflow detection, edge fade visibility, and mouse-friendly chevron step scrolling.
public struct HorizontalScrollMetrics: Equatable, Sendable {
    public let contentOffsetX: CGFloat
    public let contentWidth: CGFloat
    public let containerWidth: CGFloat

    public init(
        contentOffsetX: CGFloat = 0,
        contentWidth: CGFloat = 0,
        containerWidth: CGFloat = 0
    ) {
        self.contentOffsetX = contentOffsetX
        self.contentWidth = contentWidth
        self.containerWidth = containerWidth
    }

    public static let tolerance: CGFloat = 2
    public static let minimumUpdateDelta: CGFloat = 1

    public var isValid: Bool {
        contentOffsetX.isFinite
            && contentWidth.isFinite
            && containerWidth.isFinite
            && contentWidth > 0
            && containerWidth > 0
    }

    public var maxOffsetX: CGFloat {
        guard isValid else { return 0 }
        return max(0, contentWidth - containerWidth)
    }

    public var hasOverflow: Bool {
        maxOffsetX > Self.tolerance
    }

    public var canScrollLeft: Bool {
        hasOverflow && contentOffsetX > Self.tolerance
    }

    public var canScrollRight: Bool {
        hasOverflow && (maxOffsetX - contentOffsetX) > Self.tolerance
    }

    public func stepTargetOffset(
        direction: CGFloat,
        minimumStep: CGFloat = 140,
        viewportFraction: CGFloat = 0.65
    ) -> CGFloat {
        guard isValid else { return 0 }
        let step = max(minimumStep, containerWidth * viewportFraction)
        let raw = contentOffsetX + direction * step
        return min(max(0, raw), maxOffsetX)
    }

    /// Returns a normalized copy with whole-point dimensions and `contentOffsetX` clamped to `0...maxOffsetX`.
    public func normalized() -> HorizontalScrollMetrics {
        guard isValid else {
            return HorizontalScrollMetrics()
        }
        let roundedContentWidth = contentWidth.rounded()
        let roundedContainerWidth = containerWidth.rounded()
        let maxOffset = max(0, roundedContentWidth - roundedContainerWidth)
        let clampedOffset = min(max(0, contentOffsetX.rounded()), maxOffset)
        return HorizontalScrollMetrics(
            contentOffsetX: clampedOffset,
            contentWidth: roundedContentWidth,
            containerWidth: roundedContainerWidth
        )
    }

    /// Reconciles an incoming scroll geometry sample against the current stable metrics.
    /// Ignores transient zero/negative/non-finite layout passes and subpixel jitter below `minimumDelta`.
    public func reconciling(
        with incoming: HorizontalScrollMetrics,
        minimumDelta: CGFloat = Self.minimumUpdateDelta
    ) -> HorizontalScrollMetrics {
        guard incoming.isValid else {
            return self
        }

        let candidate = incoming.normalized()

        guard isValid else {
            return candidate
        }

        if candidate.canScrollLeft != canScrollLeft || candidate.canScrollRight != canScrollRight {
            return candidate
        }

        let offsetDelta = abs(incoming.contentOffsetX - contentOffsetX)
        let contentDelta = abs(incoming.contentWidth - contentWidth)
        let containerDelta = abs(incoming.containerWidth - containerWidth)

        if offsetDelta < minimumDelta && contentDelta < minimumDelta && containerDelta < minimumDelta {
            return self
        }

        return candidate
    }
}

/// Horizontal scrolling container for chips, filters, and tabs with macOS mouse-friendly
/// overflow fade gradients and clickable left/right scroll chevrons.
public struct HorizontalScrollStrip<Content: View>: View {
    public let fadeColor: Color?
    public let content: () -> Content

    @State private var scrollPosition = ScrollPosition()
    @State private var metrics = HorizontalScrollMetrics()

    public init(
        fadeColor: Color? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.fadeColor = fadeColor
        self.content = content
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content()
        }
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: HorizontalScrollMetrics.self) { geometry in
            HorizontalScrollMetrics(
                contentOffsetX: geometry.contentOffset.x,
                contentWidth: geometry.contentSize.width,
                containerWidth: geometry.containerSize.width
            )
        } action: { _, newValue in
            let reconciled = metrics.reconciling(with: newValue)
            if reconciled != metrics {
                metrics = reconciled
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            edgeControl(direction: -1)
                .opacity(metrics.canScrollLeft ? 1 : 0)
                .allowsHitTesting(metrics.canScrollLeft)
                .accessibilityHidden(!metrics.canScrollLeft)
                .animation(.easeInOut(duration: 0.16), value: metrics.canScrollLeft)
        }
        .overlay(alignment: .trailing) {
            edgeControl(direction: 1)
                .opacity(metrics.canScrollRight ? 1 : 0)
                .allowsHitTesting(metrics.canScrollRight)
                .accessibilityHidden(!metrics.canScrollRight)
                .animation(.easeInOut(duration: 0.16), value: metrics.canScrollRight)
        }
    }

    private func edgeControl(direction: CGFloat) -> some View {
        let isLeading = direction < 0
        let resolvedFadeColor = fadeColor ?? AppTheme.canvasBackground
        return ZStack(alignment: isLeading ? .leading : .trailing) {
            LinearGradient(
                colors: isLeading
                    ? [resolvedFadeColor, resolvedFadeColor.opacity(0.85), resolvedFadeColor.opacity(0)]
                    : [resolvedFadeColor.opacity(0), resolvedFadeColor.opacity(0.85), resolvedFadeColor],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 38)
            .allowsHitTesting(false)

            Button {
                let target = metrics.stepTargetOffset(direction: direction)
                withAnimation(.easeInOut(duration: 0.22)) {
                    scrollPosition.scrollTo(x: target)
                }
            } label: {
                Image(systemName: isLeading ? "chevron.left" : "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(AppTheme.secondarySurface, in: Circle())
                    .overlay {
                        Circle()
                            .strokeBorder(AppTheme.hairline.opacity(0.85), lineWidth: 0.75)
                    }
                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                    .contentShape(Circle())
            }
            .buttonStyle(.interactiveCircle)
            .help(isLeading ? "Rolar para a esquerda" : "Rolar para a direita")
            .accessibilityLabel(isLeading ? "Rolar para a esquerda" : "Rolar para a direita")
        }
    }
}

/// Reusable horizontal scrollable category chip strip used in Block Inspector and Notes Editor.
public struct CategoryChipStrip: View, Equatable {
    public let categories: [BlockCategory]
    public let selectedCategoryID: UUID?
    public let targetID: String?
    public let onSelect: (UUID?) -> Void

    public init(
        categories: [BlockCategory],
        selectedCategoryID: UUID?,
        targetID: String? = nil,
        onSelect: @escaping (UUID?) -> Void
    ) {
        self.categories = categories
        self.selectedCategoryID = selectedCategoryID
        self.targetID = targetID
        self.onSelect = onSelect
    }

    nonisolated public static func == (lhs: CategoryChipStrip, rhs: CategoryChipStrip) -> Bool {
        lhs.categories == rhs.categories
            && lhs.selectedCategoryID == rhs.selectedCategoryID
            && lhs.targetID == rhs.targetID
    }

    public var body: some View {
        HorizontalScrollStrip {
            HStack(spacing: 6) {
                chip(
                    title: L10n.noCategory,
                    symbol: "circle.dashed",
                    color: .secondary,
                    isSelected: selectedCategoryID == nil
                ) {
                    onSelect(nil)
                }

                ForEach(categories) { category in
                    chip(
                        title: category.name,
                        symbol: category.symbolName,
                        color: Color(hex: category.colorHex),
                        isSelected: selectedCategoryID == category.id
                    ) {
                        onSelect(category.id)
                    }
                }
            }
            .padding(.vertical, 1)
        }
    }

    private func chip(
        title: String,
        symbol: String,
        color: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(isSelected ? .white : color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule().fill(isSelected ? color : color.opacity(0.11))
            )
        }
        .buttonStyle(.interactiveCapsule(hoverFill: isSelected ? AppTheme.prominentHoverOverlay : nil))
    }
}

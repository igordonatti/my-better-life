import Foundation
import Testing
@testable import MyBetterLifeCore
@testable import MyBetterLifeUI

@Suite("Horizontal scroll strip overflow and step math")
struct HorizontalScrollMetricsTests {
    @Test("No overflow hides both left and right scroll controls")
    func noOverflow() {
        let metrics = HorizontalScrollMetrics(
            contentOffsetX: 0,
            contentWidth: 240,
            containerWidth: 320
        )

        #expect(metrics.maxOffsetX == 0)
        #expect(!metrics.hasOverflow)
        #expect(!metrics.canScrollLeft)
        #expect(!metrics.canScrollRight)
        #expect(metrics.stepTargetOffset(direction: 1) == 0)
        #expect(metrics.stepTargetOffset(direction: -1) == 0)
    }

    @Test("Overflow at leading edge enables only right scrolling")
    func overflowAtLeadingEdge() {
        let metrics = HorizontalScrollMetrics(
            contentOffsetX: 0,
            contentWidth: 680,
            containerWidth: 300
        )

        #expect(metrics.maxOffsetX == 380)
        #expect(metrics.hasOverflow)
        #expect(!metrics.canScrollLeft)
        #expect(metrics.canScrollRight)
        #expect(metrics.stepTargetOffset(direction: 1) == 195)
        #expect(metrics.stepTargetOffset(direction: -1) == 0)
    }

    @Test("Overflow in the middle enables both left and right scrolling")
    func overflowInMiddle() {
        let metrics = HorizontalScrollMetrics(
            contentOffsetX: 180,
            contentWidth: 680,
            containerWidth: 300
        )

        #expect(metrics.hasOverflow)
        #expect(metrics.canScrollLeft)
        #expect(metrics.canScrollRight)
        #expect(metrics.stepTargetOffset(direction: 1) == 375)
        #expect(metrics.stepTargetOffset(direction: -1) == 0)
    }

    @Test("Overflow at trailing edge enables only left scrolling and clamps right step")
    func overflowAtTrailingEdge() {
        let metrics = HorizontalScrollMetrics(
            contentOffsetX: 380,
            contentWidth: 680,
            containerWidth: 300
        )

        #expect(metrics.hasOverflow)
        #expect(metrics.canScrollLeft)
        #expect(!metrics.canScrollRight)
        #expect(metrics.stepTargetOffset(direction: 1) == 380)
        #expect(metrics.stepTargetOffset(direction: -1) == 185)
    }

    @Test("Minimum step is enforced for narrow containers")
    func minimumStepForNarrowContainer() {
        let metrics = HorizontalScrollMetrics(
            contentOffsetX: 0,
            contentWidth: 400,
            containerWidth: 160
        )

        // 160 * 0.65 = 104 < 140 minimumStep -> uses 140
        #expect(metrics.stepTargetOffset(direction: 1) == 140)
    }

    @Test("Zero container or content width is invalid and reports no overflow")
    func zeroDimensionsReportNoOverflow() {
        let zeroContainer = HorizontalScrollMetrics(
            contentOffsetX: 0,
            contentWidth: 500,
            containerWidth: 0
        )
        #expect(!zeroContainer.isValid)
        #expect(zeroContainer.maxOffsetX == 0)
        #expect(!zeroContainer.hasOverflow)
        #expect(!zeroContainer.canScrollLeft)
        #expect(!zeroContainer.canScrollRight)

        let zeroContent = HorizontalScrollMetrics(
            contentOffsetX: 120,
            contentWidth: 0,
            containerWidth: 300
        )
        #expect(!zeroContent.isValid)
        #expect(zeroContent.maxOffsetX == 0)
        #expect(!zeroContent.hasOverflow)
        #expect(!zeroContent.canScrollLeft)
        #expect(!zeroContent.canScrollRight)
    }

    @Test("Reconciling ignores transient zero-width and non-finite layout passes")
    func reconcilingIgnoresTransientInvalidSamples() {
        let stable = HorizontalScrollMetrics(
            contentOffsetX: 180,
            contentWidth: 680,
            containerWidth: 300
        )

        let zeroContainer = HorizontalScrollMetrics(
            contentOffsetX: 0,
            contentWidth: 680,
            containerWidth: 0
        )
        let zeroContent = HorizontalScrollMetrics(
            contentOffsetX: 0,
            contentWidth: 0,
            containerWidth: 300
        )
        let nanSample = HorizontalScrollMetrics(
            contentOffsetX: .nan,
            contentWidth: 680,
            containerWidth: 300
        )
        let infiniteSample = HorizontalScrollMetrics(
            contentOffsetX: 180,
            contentWidth: .infinity,
            containerWidth: 300
        )

        #expect(stable.reconciling(with: zeroContainer) == stable)
        #expect(stable.reconciling(with: zeroContent) == stable)
        #expect(stable.reconciling(with: nanSample) == stable)
        #expect(stable.reconciling(with: infiniteSample) == stable)
    }

    @Test("Reconciling ignores subpixel jitter and half-point boundary oscillation")
    func reconcilingIgnoresSubpixelJitter() {
        let stable = HorizontalScrollMetrics(
            contentOffsetX: 180,
            contentWidth: 680,
            containerWidth: 300
        )

        let jitterUp = HorizontalScrollMetrics(
            contentOffsetX: 180.6,
            contentWidth: 680.4,
            containerWidth: 299.5
        )
        let jitterDown = HorizontalScrollMetrics(
            contentOffsetX: 179.4,
            contentWidth: 679.6,
            containerWidth: 300.4
        )

        #expect(stable.reconciling(with: jitterUp) == stable)
        #expect(stable.reconciling(with: jitterDown) == stable)

        let realScroll = HorizontalScrollMetrics(
            contentOffsetX: 181.2,
            contentWidth: 680,
            containerWidth: 300
        )
        #expect(stable.reconciling(with: realScroll) == HorizontalScrollMetrics(
            contentOffsetX: 181,
            contentWidth: 680,
            containerWidth: 300
        ))
    }

    @Test("Reconciling clamps overscroll bounce without mutating edge metrics")
    func reconcilingClampsOverscrollBounce() {
        let leading = HorizontalScrollMetrics(
            contentOffsetX: 0,
            contentWidth: 680,
            containerWidth: 300
        )
        let leadingBounce = HorizontalScrollMetrics(
            contentOffsetX: -18.5,
            contentWidth: 680,
            containerWidth: 300
        )
        #expect(leading.reconciling(with: leadingBounce) == leading)

        let trailing = HorizontalScrollMetrics(
            contentOffsetX: 380,
            contentWidth: 680,
            containerWidth: 300
        )
        let trailingBounce = HorizontalScrollMetrics(
            contentOffsetX: 405.3,
            contentWidth: 680,
            containerWidth: 300
        )
        #expect(trailing.reconciling(with: trailingBounce) == trailing)
    }

    @Test("Reconciling accepts first valid measurement from empty initial state")
    func reconcilingAcceptsFirstValidMeasurement() {
        let initial = HorizontalScrollMetrics()
        let firstLayout = HorizontalScrollMetrics(
            contentOffsetX: -0.2,
            contentWidth: 679.8,
            containerWidth: 300.2
        )

        #expect(initial.reconciling(with: firstLayout) == HorizontalScrollMetrics(
            contentOffsetX: 0,
            contentWidth: 680,
            containerWidth: 300
        ))
    }

    @Test("CategoryChipStrip Equatable ignores closure identity and tracks categories, selection, and targetID")
    @MainActor
    func categoryChipStripEquatableStability() {
        let catA = BlockCategory(name: "Work", colorHex: "#2563EB", symbolName: "briefcase")
        let catB = BlockCategory(name: "Health", colorHex: "#16A34A", symbolName: "heart")
        let categories = [catA, catB]

        let strip1 = CategoryChipStrip(
            categories: categories,
            selectedCategoryID: catA.id,
            targetID: "note-1",
            onSelect: { _ in }
        )
        let strip2 = CategoryChipStrip(
            categories: categories,
            selectedCategoryID: catA.id,
            targetID: "note-1",
            onSelect: { _ in }
        )
        let differentSelection = CategoryChipStrip(
            categories: categories,
            selectedCategoryID: catB.id,
            targetID: "note-1",
            onSelect: { _ in }
        )
        let differentTarget = CategoryChipStrip(
            categories: categories,
            selectedCategoryID: catA.id,
            targetID: "note-2",
            onSelect: { _ in }
        )
        let differentCategories = CategoryChipStrip(
            categories: [catA],
            selectedCategoryID: catA.id,
            targetID: "note-1",
            onSelect: { _ in }
        )

        #expect(strip1 == strip2)
        #expect(strip1 != differentSelection)
        #expect(strip1 != differentTarget)
        #expect(strip1 != differentCategories)
    }
}

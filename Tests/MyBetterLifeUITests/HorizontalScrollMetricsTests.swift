import Foundation
import Testing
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
}

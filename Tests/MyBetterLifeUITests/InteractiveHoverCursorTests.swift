#if os(macOS)
import XCTest
@testable import MyBetterLifeUI

@MainActor
final class InteractiveHoverCursorTests: XCTestCase {
    func testCursorStackReferenceCountingPreventsOverPushAndStuckCursor() {
        var pushCount = 0
        var setCount = 0
        var popCount = 0

        let stack = PointingHandCursorStack(
            pushCursor: { pushCount += 1 },
            setCursor: { setCount += 1 },
            popCursor: { popCount += 1 }
        )

        // First hover pushes once
        stack.push()
        XCTAssertEqual(stack.activeCount, 1)
        XCTAssertEqual(pushCount, 1)
        XCTAssertEqual(setCount, 0)
        XCTAssertEqual(popCount, 0)

        // Nested/adjacent hover increments refcount without pushing a second cursor onto AppKit's stack
        stack.push()
        XCTAssertEqual(stack.activeCount, 2)
        XCTAssertEqual(pushCount, 1)
        XCTAssertEqual(setCount, 1)
        XCTAssertEqual(popCount, 0)

        // Leaving inner control keeps pointing hand active while outer is still hovered
        stack.pop()
        XCTAssertEqual(stack.activeCount, 1)
        XCTAssertEqual(popCount, 0)

        // Leaving outer control (or .onDisappear cleanup) pops exactly once
        stack.pop()
        XCTAssertEqual(stack.activeCount, 0)
        XCTAssertEqual(popCount, 1)

        // Extra pop is a safe no-op (never underflows AppKit's cursor stack)
        stack.pop()
        XCTAssertEqual(stack.activeCount, 0)
        XCTAssertEqual(popCount, 1)
    }

    func testCursorStackResetDrainsActiveCount() {
        var popCount = 0
        let stack = PointingHandCursorStack(
            pushCursor: {},
            setCursor: {},
            popCursor: { popCount += 1 }
        )

        stack.push()
        stack.push()
        stack.reset()

        XCTAssertEqual(stack.activeCount, 0)
        XCTAssertEqual(popCount, 1)
    }
}
#endif

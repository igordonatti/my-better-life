import Foundation
import Testing
@testable import MyBetterLifeCore

@Suite("AllDayDragMath")
struct AllDayDragMathTests {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return cal
    }

    private var day: Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 14, minute: 7))!
    }

    @Test("Slot start floors to the 15-minute slot under the cursor")
    func slotFloors() {
        // hourHeight 60 => 1pt per minute
        #expect(AllDayDragMath.slotStartMinute(forGridY: 0, hourHeight: 60) == 0)
        #expect(AllDayDragMath.slotStartMinute(forGridY: 14.9, hourHeight: 60) == 0)
        #expect(AllDayDragMath.slotStartMinute(forGridY: 15, hourHeight: 60) == 15)
        #expect(AllDayDragMath.slotStartMinute(forGridY: 9 * 60 + 44, hourHeight: 60) == 9 * 60 + 30)
        // hourHeight 120 => 2pt per minute
        #expect(AllDayDragMath.slotStartMinute(forGridY: 2 * (10 * 60 + 20), hourHeight: 120) == 10 * 60 + 15)
    }

    @Test("Slot start is clamped so a 1h item fits inside the day")
    func slotClamps() {
        #expect(AllDayDragMath.slotStartMinute(forGridY: -40, hourHeight: 60) == 0)
        #expect(AllDayDragMath.slotStartMinute(forGridY: 23 * 60 + 50, hourHeight: 60) == 23 * 60)
        #expect(AllDayDragMath.slotStartMinute(forGridY: 5000, hourHeight: 60) == 23 * 60)
        #expect(AllDayDragMath.slotStartMinute(forGridY: 23 * 60 + 50, hourHeight: 60, durationMinutes: 15) == 23 * 60 + 45)
        #expect(AllDayDragMath.slotStartMinute(forGridY: 100, hourHeight: 0) == 0)
    }

    @Test("Classifies cursor as strip, timed slot or nothing")
    func classifiesTarget() {
        // Strip ends at y=100, viewport spans 100...700, grid scrolled so 00:00 is at y = -380 (08:00 at top).
        let args = (stripMaxY: 100.0, viewportMinY: 100.0, viewportMaxY: 700.0, gridOriginY: -380.0, hourHeight: 60.0)
        func t(_ y: Double) -> AllDayDragTarget {
            AllDayDragMath.target(
                cursorY: y,
                stripMaxY: args.stripMaxY,
                viewportMinY: args.viewportMinY,
                viewportMaxY: args.viewportMaxY,
                gridOriginY: args.gridOriginY,
                hourHeight: args.hourHeight
            )
        }
        #expect(t(60) == .allDayStrip)
        #expect(t(100) == .allDayStrip)
        #expect(t(-20) == .allDayStrip) // above the strip (day header) still counts
        #expect(t(101) == .timedSlot(startMinute: 8 * 60))
        #expect(t(100 + 95) == .timedSlot(startMinute: 9 * 60 + 30))
        #expect(t(700) == .timedSlot(startMinute: 18 * 60))
        #expect(t(701) == .none)
    }

    @Test("Timed interval lasts 1h from the slot, on the same day")
    func timedInterval() {
        let interval = AllDayDragMath.timedInterval(on: day, startMinute: 9 * 60 + 30, calendar: calendar)
        let start = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: interval.start)
        let end = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: interval.end)
        #expect(start == DateComponents(year: 2026, month: 3, day: 10, hour: 9, minute: 30))
        #expect(end == DateComponents(year: 2026, month: 3, day: 10, hour: 10, minute: 30))
        #expect(interval.duration == 3600)
    }

    @Test("Timed interval near midnight stays inside the day")
    func timedIntervalClamped() {
        let interval = AllDayDragMath.timedInterval(on: day, startMinute: 23 * 60 + 45, calendar: calendar)
        #expect(calendar.component(.hour, from: interval.start) == 23)
        #expect(calendar.component(.minute, from: interval.start) == 0)
        #expect(interval.end == calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)))
        #expect(interval.duration >= 15 * 60)
    }

    @Test("All-day interval spans local midnight to next midnight")
    func allDayInterval() {
        let interval = AllDayDragMath.allDayInterval(on: day, calendar: calendar)
        #expect(interval.start == calendar.startOfDay(for: day))
        #expect(interval.end == calendar.date(byAdding: .day, value: 1, to: interval.start))
        // TimeBlock invariant: end >= start + 15 min
        #expect(interval.end >= interval.start.addingTimeInterval(15 * 60))
    }
}

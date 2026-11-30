import Foundation

/// Where a drag inside the Day view would land when released.
public enum AllDayDragTarget: Equatable, Sendable {
    /// Cursor is over the "Dia inteiro" strip (or above it).
    case allDayStrip
    /// Cursor is over the visible timed grid; payload is the snapped slot start (minute of day).
    case timedSlot(startMinute: Int)
    /// Cursor is outside any valid target (e.g. below the visible grid).
    case none
}

/// Pure geometry + date math for dragging items between the all-day strip and the timed grid.
/// All Y values are expected in one shared coordinate space (the whole Day view).
public enum AllDayDragMath {
    /// Duration given to an all-day item when it is dropped into the timed grid.
    public static let defaultTimedDurationMinutes: Int = 60

    /// Start minute of the 15-minute slot containing `gridY` (a Y offset inside the 24h grid),
    /// clamped so that an item of `durationMinutes` still fits within the day.
    public static func slotStartMinute(
        forGridY gridY: Double,
        hourHeight: Double,
        durationMinutes: Int = defaultTimedDurationMinutes
    ) -> Int {
        guard hourHeight > 0 else { return 0 }
        let rawMinutes = (gridY / hourHeight) * 60.0
        let interval = Double(TimelineMath.snapMinutes)
        let slot = Int((rawMinutes / interval).rounded(.down)) * TimelineMath.snapMinutes
        let latestStart = max(0, TimelineMath.minutesPerDay - max(TimelineMath.minBlockDurationMinutes, durationMinutes))
        return max(0, min(latestStart, slot))
    }

    /// Classifies a cursor position (in the shared Day-view coordinate space).
    /// - Parameters:
    ///   - cursorY: Cursor Y in the shared space.
    ///   - stripMaxY: Bottom edge of the all-day strip. Anything at or above it counts as the strip.
    ///   - viewportMinY/viewportMaxY: Visible (scroll viewport) range of the timed grid.
    ///   - gridOriginY: Y of the grid's 00:00 line in the shared space (moves while scrolling).
    public static func target(
        cursorY: Double,
        stripMaxY: Double,
        viewportMinY: Double,
        viewportMaxY: Double,
        gridOriginY: Double,
        hourHeight: Double,
        durationMinutes: Int = defaultTimedDurationMinutes
    ) -> AllDayDragTarget {
        if cursorY <= stripMaxY {
            return .allDayStrip
        }
        guard cursorY >= viewportMinY, cursorY <= viewportMaxY else {
            return .none
        }
        let minute = slotStartMinute(
            forGridY: cursorY - gridOriginY,
            hourHeight: hourHeight,
            durationMinutes: durationMinutes
        )
        return .timedSlot(startMinute: minute)
    }

    /// Timed range on `day` starting at `startMinute`, lasting `durationMinutes` (kept inside the day).
    public static func timedInterval(
        on day: Date,
        startMinute: Int,
        durationMinutes: Int = defaultTimedDurationMinutes,
        calendar: Calendar = .current
    ) -> DateInterval {
        let duration = max(TimelineMath.minBlockDurationMinutes, durationMinutes)
        let start = max(0, min(TimelineMath.minutesPerDay - duration, startMinute))
        let startDate = TimelineMath.date(on: day, minuteOfDay: start, calendar: calendar)
        let endDate = TimelineMath.date(on: day, minuteOfDay: start + duration, calendar: calendar)
        return DateInterval(start: startDate, end: endDate)
    }

    /// All-day range for `day`: local midnight to the next local midnight
    /// (same convention as newly created all-day blocks).
    public static func allDayInterval(on day: Date, calendar: Calendar = .current) -> DateInterval {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        return DateInterval(start: dayStart, end: dayEnd)
    }
}

import Foundation

/// Lists and edits the inherited note templates of recurring series ("Templates" in the Agenda sidebar).
///
/// Editing a template only rewrites the `RecurrenceSeries` itself (title, rule, `templateMarkdown`
/// and its `seriesID` attachments). Days that were already edited are materialized `TimeBlock`
/// overrides with their own copy of the content, so they are intentionally left untouched;
/// unedited (virtual) days render the series template live and pick up the change immediately.
public enum RecurringTemplateEngine {
    /// Live recurring series, ordered all-day first, then by start time, then by title.
    public static func templates(from seriesList: [RecurrenceSeries]) -> [RecurrenceSeries] {
        seriesList
            .filter { $0.deletedAt == nil }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
                if !lhs.isAllDay, lhs.startMinuteOfDay != rhs.startMinuteOfDay {
                    return lhs.startMinuteOfDay < rhs.startMinuteOfDay
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
    }

    /// Short pt-BR description of how often the series repeats (e.g. "Todos os dias", "Dias úteis", "Seg, Qua, Sex").
    public static func recurrenceSummary(for series: RecurrenceSeries, calendar: Calendar = .current) -> String {
        switch series.ruleType {
        case .daily:
            return "Todos os dias"
        case .weekdays:
            return "Dias úteis"
        case .weekly:
            var mask = series.weekdaysMask
            if mask.isEmpty {
                mask = WeekdayMask.from(calendarWeekday: calendar.component(.weekday, from: series.seriesStartDate))
            }
            if mask == .all { return "Todos os dias" }
            if mask == .weekdays { return "Dias úteis" }
            if mask == .weekend { return "Fins de semana" }
            let labels = WeekdayMask.orderedForUI
                .filter { mask.contains($0.mask) }
                .map(\.shortLabel)
            return labels.joined(separator: ", ")
        case .monthly:
            let day = calendar.component(.day, from: series.seriesStartDate)
            return "Mensal · dia \(day)"
        }
    }

    /// "Dia inteiro" or the clock range of each occurrence (e.g. "07:00–07:30").
    public static func timeSummary(for series: RecurrenceSeries) -> String {
        if series.isAllDay { return L10n.allDay }
        let start = series.startMinuteOfDay
        let end = min(TimelineMath.minutesPerDay, start + max(15, series.durationMinutes))
        return "\(TimelineMath.formatMinute(start))–\(TimelineMath.formatMinute(end))"
    }

    /// Full one-line summary used in the sidebar (e.g. "Todos os dias · 07:00–07:30").
    public static func scheduleSummary(for series: RecurrenceSeries, calendar: Calendar = .current) -> String {
        "\(recurrenceSummary(for: series, calendar: calendar)) · \(timeSummary(for: series))"
    }

    /// Number of days of this series that were already edited (materialized overrides that keep their own content).
    public static func editedDayCount(for seriesID: UUID, blocks: [TimeBlock]) -> Int {
        blocks.filter { $0.seriesID == seriesID && !$0.isDeletedOverride }.count
    }

    // MARK: - Mutations (series only; materialized days are never touched)

    /// Replaces the template note of a series. Only unedited (virtual) days reflect the new content.
    @MainActor
    @discardableResult
    public static func updateTemplateMarkdown(
        _ markdown: String,
        seriesID: UUID,
        in store: PlannerStore
    ) -> RecurrenceSeries? {
        guard var series = store.series(for: seriesID) else { return nil }
        guard series.templateMarkdown != markdown else { return series }
        series.updateTemplateMarkdown(markdown, attachmentCount: store.attachments(forSeriesID: seriesID).count)
        store.upsertSeries(series)
        return series
    }

    /// Renames the series. Already-edited days keep their own title.
    @MainActor
    @discardableResult
    public static func updateTitle(
        _ title: String,
        seriesID: UUID,
        in store: PlannerStore
    ) -> RecurrenceSeries? {
        guard var series = store.series(for: seriesID) else { return nil }
        guard series.title != title else { return series }
        series.title = title
        series.updatedAt = Date()
        store.upsertSeries(series)
        return series
    }

    /// Changes how often the series repeats.
    @MainActor
    @discardableResult
    public static func updateRule(
        ruleType: RecurrenceRuleType,
        weekdaysMask: WeekdayMask,
        seriesID: UUID,
        in store: PlannerStore
    ) -> RecurrenceSeries? {
        guard var series = store.series(for: seriesID) else { return nil }
        series.ruleType = ruleType
        series.weekdaysMask = weekdaysMask
        series.updatedAt = Date()
        store.upsertSeries(series)
        return series
    }

    /// Adds an (already normalized) image to the template and appends its reference to the template note.
    @MainActor
    @discardableResult
    public static func attachImage(
        imageData: Data,
        mimeType: String,
        fileName: String,
        seriesID: UUID,
        in store: PlannerStore
    ) -> BlockAttachment? {
        guard var series = store.series(for: seriesID) else { return nil }
        let attachment = BlockAttachment(
            fileName: fileName,
            mimeType: mimeType,
            imageData: imageData,
            seriesID: seriesID
        )
        store.upsertAttachment(attachment)
        let updated = RichNoteDocument.appendImageReference(
            attachmentID: attachment.id,
            caption: "",
            to: series.templateMarkdown
        )
        series.updateTemplateMarkdown(updated, attachmentCount: store.attachments(forSeriesID: seriesID).count)
        store.upsertSeries(series)
        return attachment
    }

    /// Removes a template image (and its reference in the template note).
    @MainActor
    public static func removeAttachment(
        _ attachment: BlockAttachment,
        seriesID: UUID,
        in store: PlannerStore
    ) {
        guard var series = store.series(for: seriesID), attachment.seriesID == seriesID else { return }
        let cleaned = RichNoteDocument.removeImageReference(attachmentID: attachment.id, from: series.templateMarkdown)
        store.deleteAttachment(id: attachment.id)
        series.updateTemplateMarkdown(cleaned, attachmentCount: store.attachments(forSeriesID: seriesID).count)
        store.upsertSeries(series)
    }
}

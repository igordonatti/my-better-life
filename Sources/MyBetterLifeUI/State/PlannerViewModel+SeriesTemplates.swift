import Foundation
import MyBetterLifeCore

/// Identifies the recurring series whose template is being edited (drives `.sheet(item:)`).
public struct SeriesTemplateEditorTarget: Identifiable, Hashable, Sendable {
    public let seriesID: UUID
    public var id: UUID { seriesID }

    public init(seriesID: UUID) {
        self.seriesID = seriesID
    }
}

/// Recurring note templates ("Templates" in the Agenda sidebar): open, edit, re-schedule and delete.
/// Template edits only change the series, so already-edited (materialized) days keep their own content.
extension PlannerViewModel {
    public func openSeriesTemplateEditor(seriesID: UUID) {
        seriesTemplateEditorTarget = SeriesTemplateEditorTarget(seriesID: seriesID)
    }

    public func closeSeriesTemplateEditor() {
        seriesTemplateEditorTarget = nil
    }

    public func updateSeriesTemplateMarkdown(_ markdown: String, seriesID: UUID, in store: PlannerStore) {
        RecurringTemplateEngine.updateTemplateMarkdown(markdown, seriesID: seriesID, in: store)
    }

    public func toggleSeriesTemplateChecklistLine(at lineIndex: Int, seriesID: UUID, in store: PlannerStore) {
        guard let series = store.series(for: seriesID) else { return }
        let updated = RichNoteDocument.toggleChecklist(at: lineIndex, in: series.templateMarkdown)
        RecurringTemplateEngine.updateTemplateMarkdown(updated, seriesID: seriesID, in: store)
    }

    public func updateSeriesTemplateTitle(_ title: String, seriesID: UUID, in store: PlannerStore) {
        RecurringTemplateEngine.updateTitle(title, seriesID: seriesID, in: store)
    }

    public func updateSeriesTemplateRecurrence(
        ruleType: RecurrenceRuleType,
        weekdaysMask: WeekdayMask,
        seriesID: UUID,
        in store: PlannerStore
    ) {
        RecurringTemplateEngine.updateRule(ruleType: ruleType, weekdaysMask: weekdaysMask, seriesID: seriesID, in: store)
    }

    public func attachImageToSeriesTemplate(rawData: Data, fileName: String, seriesID: UUID, in store: PlannerStore) {
        guard let normalized = PlatformHelpers.normalizedImageData(from: rawData) else { return }
        RecurringTemplateEngine.attachImage(
            imageData: normalized.data,
            mimeType: normalized.mimeType,
            fileName: fileName,
            seriesID: seriesID,
            in: store
        )
    }

    public func removeSeriesTemplateAttachment(_ attachment: BlockAttachment, seriesID: UUID, in store: PlannerStore) {
        RecurringTemplateEngine.removeAttachment(attachment, seriesID: seriesID, in: store)
    }

    /// Deletes the whole series (template and every day, edited or not) through the existing undo path (⌘Z).
    public func deleteSeriesTemplate(seriesID: UUID, in store: PlannerStore) {
        guard let series = store.series(for: seriesID) else { return }
        if seriesTemplateEditorTarget?.seriesID == seriesID {
            seriesTemplateEditorTarget = nil
        }
        deleteEntireSeriesWithUndo(series, in: store)
    }
}

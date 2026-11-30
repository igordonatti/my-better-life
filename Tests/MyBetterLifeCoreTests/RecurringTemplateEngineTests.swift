import Foundation
import Testing
@testable import MyBetterLifeCore

@Suite("RecurringTemplateEngine")
@MainActor
struct RecurringTemplateEngineTests {
    private func gmtCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    @Test("Updating a template changes only unedited (virtual) days; materialized days keep their content")
    func updatingTemplateLeavesMaterializedDaysUntouched() {
        let store = PlannerStore(inMemory: true)
        let cal = gmtCalendar()
        let monday = cal.date(from: DateComponents(year: 2026, month: 11, day: 23))!
        let tuesday = cal.date(byAdding: .day, value: 1, to: monday)!
        let wednesday = cal.date(byAdding: .day, value: 2, to: monday)!

        let series = RecurrenceSeries(
            title: "Bom Dia",
            ruleType: .daily,
            startMinuteOfDay: 7 * 60,
            durationMinutes: 30,
            templateMarkdown: "- [ ] Água\n- [ ] Alongar",
            seriesStartDate: monday
        )
        store.upsertSeries(series)

        // Monday was edited by the user; Tuesday was materialized but left as-is (e.g. completed only).
        var mondayOverride = RecurrenceEngine.materializeOverride(for: series, on: monday, in: store, calendar: cal)
        mondayOverride.updateNoteMarkdown("- [x] Água\n- [x] Alongar\nDormi bem")
        store.upsertBlock(mondayOverride)
        var tuesdayOverride = RecurrenceEngine.materializeOverride(for: series, on: tuesday, in: store, calendar: cal)
        tuesdayOverride.isCompleted = true
        store.upsertBlock(tuesdayOverride)
        let blocksBefore = store.blocks

        let updated = RecurringTemplateEngine.updateTemplateMarkdown(
            "- [ ] Água\n- [ ] Meditar 10 min",
            seriesID: series.id,
            in: store
        )

        #expect(updated?.templateMarkdown == "- [ ] Água\n- [ ] Meditar 10 min")
        #expect(store.series(for: series.id)?.templatePlainText.contains("Meditar") == true)
        // Materialized override rows are byte-for-byte unchanged.
        #expect(store.blocks == blocksBefore)

        func occurrence(on day: Date) -> DayOccurrence? {
            RecurrenceEngine.occurrences(
                on: day,
                blocks: store.blocks,
                seriesList: store.seriesList,
                attachments: store.attachments,
                calendar: cal
            ).first
        }

        let mondayOcc = occurrence(on: monday)
        #expect(mondayOcc?.isVirtualOccurrence == false)
        #expect(mondayOcc?.noteMarkdown.contains("Dormi bem") == true)
        #expect(mondayOcc?.noteMarkdown.contains("Meditar") == false)

        let tuesdayOcc = occurrence(on: tuesday)
        #expect(tuesdayOcc?.isVirtualOccurrence == false)
        #expect(tuesdayOcc?.noteMarkdown == "- [ ] Água\n- [ ] Alongar")

        let wednesdayOcc = occurrence(on: wednesday)
        #expect(wednesdayOcc?.isVirtualOccurrence == true)
        #expect(wednesdayOcc?.noteMarkdown == "- [ ] Água\n- [ ] Meditar 10 min")

        // A day materialized after the edit inherits the new template.
        let wednesdayOverride = RecurrenceEngine.materializeOverride(for: store.series(for: series.id)!, on: wednesday, in: store, calendar: cal)
        #expect(wednesdayOverride.noteMarkdown == "- [ ] Água\n- [ ] Meditar 10 min")
    }

    @Test("Renaming and re-scheduling a template only touches the series")
    func titleAndRuleUpdatesOnlyTouchSeries() {
        let store = PlannerStore(inMemory: true)
        let cal = gmtCalendar()
        let monday = cal.date(from: DateComponents(year: 2026, month: 11, day: 23))!
        let series = RecurrenceSeries(title: "Bom Dia", ruleType: .daily, seriesStartDate: monday)
        store.upsertSeries(series)
        let mondayOverride = RecurrenceEngine.materializeOverride(for: series, on: monday, in: store, calendar: cal)

        RecurringTemplateEngine.updateTitle("Rotina matinal", seriesID: series.id, in: store)
        RecurringTemplateEngine.updateRule(ruleType: .weekly, weekdaysMask: [.monday, .wednesday], seriesID: series.id, in: store)

        let latest = store.series(for: series.id)
        #expect(latest?.title == "Rotina matinal")
        #expect(latest?.ruleType == .weekly)
        #expect(latest?.weekdaysMask == [.monday, .wednesday])
        #expect(store.block(for: mondayOverride.id)?.title == "Bom Dia")
    }

    @Test("Template images are stored on the series and cloned into newly materialized days")
    func templateImagesAttachAndRemove() {
        let store = PlannerStore(inMemory: true)
        let cal = gmtCalendar()
        let monday = cal.date(from: DateComponents(year: 2026, month: 11, day: 23))!
        let series = RecurrenceSeries(title: "Bom Dia", ruleType: .daily, templateMarkdown: "# Manhã", seriesStartDate: monday)
        store.upsertSeries(series)

        let att = RecurringTemplateEngine.attachImage(
            imageData: Data([0x89, 0x50, 0x4E, 0x47]),
            mimeType: "image/png",
            fileName: "sol.png",
            seriesID: series.id,
            in: store
        )
        #expect(att != nil)
        #expect(store.attachments(forSeriesID: series.id).count == 1)
        #expect(store.series(for: series.id)?.templateMarkdown.contains(att!.id.uuidString) == true)

        let override = RecurrenceEngine.materializeOverride(for: store.series(for: series.id)!, on: monday, in: store, calendar: cal)
        #expect(store.attachments(forBlockID: override.id).count == 1)

        RecurringTemplateEngine.removeAttachment(att!, seriesID: series.id, in: store)
        #expect(store.attachments(forSeriesID: series.id).isEmpty)
        #expect(store.series(for: series.id)?.templateMarkdown.contains(att!.id.uuidString) == false)
        // The already-materialized day keeps its own cloned image.
        #expect(store.attachments(forBlockID: override.id).count == 1)
    }

    @Test("Template list and schedule summaries")
    func listingAndSummaries() {
        let daily = RecurrenceSeries(title: "Bom Dia", ruleType: .daily, startMinuteOfDay: 7 * 60, durationMinutes: 30)
        let weekdays = RecurrenceSeries(title: "Standup", ruleType: .weekdays, startMinuteOfDay: 10 * 60, durationMinutes: 15)
        let custom = RecurrenceSeries(title: "Treino", ruleType: .weekly, weekdaysMask: [.monday, .wednesday, .friday], startMinuteOfDay: 6 * 60)
        let allDay = RecurrenceSeries(title: "Diário", ruleType: .weekly, weekdaysMask: .all, isAllDay: true)
        let deleted = RecurrenceSeries(title: "Antigo", deletedAt: Date())

        #expect(RecurringTemplateEngine.scheduleSummary(for: daily) == "Todos os dias · 07:00–07:30")
        #expect(RecurringTemplateEngine.scheduleSummary(for: weekdays) == "Dias úteis · 10:00–10:15")
        #expect(RecurringTemplateEngine.recurrenceSummary(for: custom) == "Seg, Qua, Sex")
        #expect(RecurringTemplateEngine.scheduleSummary(for: allDay) == "Todos os dias · \(L10n.allDay)")

        let listed = RecurringTemplateEngine.templates(from: [weekdays, deleted, custom, daily, allDay])
        #expect(listed.map(\.title) == ["Diário", "Treino", "Bom Dia", "Standup"])
    }
}

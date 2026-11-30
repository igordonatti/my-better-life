import Foundation
import Testing
@testable import MyBetterLifeCore
@testable import MyBetterLifeUI

@Suite("PlannerViewModel Recurring Templates")
@MainActor
struct SeriesTemplateViewModelTests {
    @Test("Editing a template through the view model keeps edited days and updates unedited ones")
    func editTemplateThroughViewModel() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()
        let today = Calendar.current.startOfDay(for: Date())
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)!

        let series = RecurrenceSeries(title: "Bom Dia", ruleType: .daily, templateMarkdown: "Antigo", seriesStartDate: today)
        store.upsertSeries(series)

        // Edit today's occurrence (materializes it).
        let todayOcc = vm.resolveOccurrence(for: .virtualOccurrence(seriesID: series.id, dayStart: today), in: store)!
        vm.updateNoteMarkdown("Antigo + nota de hoje", for: todayOcc, in: store)

        vm.openSeriesTemplateEditor(seriesID: series.id)
        #expect(vm.seriesTemplateEditorTarget?.seriesID == series.id)

        vm.updateSeriesTemplateMarkdown("Novo modelo", seriesID: series.id, in: store)
        vm.updateSeriesTemplateTitle("Bom Dia ☀️", seriesID: series.id, in: store)

        let todayAfter = RecurrenceEngine.occurrences(on: today, blocks: store.blocks, seriesList: store.seriesList).first
        let tomorrowAfter = RecurrenceEngine.occurrences(on: tomorrow, blocks: store.blocks, seriesList: store.seriesList).first
        #expect(todayAfter?.noteMarkdown == "Antigo + nota de hoje")
        #expect(todayAfter?.title == "Bom Dia")
        #expect(tomorrowAfter?.noteMarkdown == "Novo modelo")
        #expect(tomorrowAfter?.title == "Bom Dia ☀️")

        vm.closeSeriesTemplateEditor()
        #expect(vm.seriesTemplateEditorTarget == nil)
    }

    @Test("Deleting a template closes its editor and can be undone")
    func deleteTemplateWithUndo() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()
        let today = Calendar.current.startOfDay(for: Date())

        let series = RecurrenceSeries(title: "Bom Dia", ruleType: .daily, templateMarkdown: "Modelo", seriesStartDate: today)
        store.upsertSeries(series)
        _ = RecurrenceEngine.materializeOverride(for: series, on: today, in: store)

        vm.openSeriesTemplateEditor(seriesID: series.id)
        vm.deleteSeriesTemplate(seriesID: series.id, in: store)

        #expect(vm.seriesTemplateEditorTarget == nil)
        #expect(store.series(for: series.id) == nil)
        #expect(store.blocks.filter { $0.seriesID == series.id }.isEmpty)
        #expect(vm.undoToastMessage != nil)

        #expect(vm.undoLastDeletion(in: store))
        #expect(store.series(for: series.id)?.templateMarkdown == "Modelo")
        #expect(store.blocks.contains { $0.seriesID == series.id })
    }
}

import Foundation
import Testing
@testable import MyBetterLifeCore

@Suite("CommandPaletteEngine")
struct CommandPaletteEngineTests {
    private var fixedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int) -> Date {
        fixedCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: 10))!
    }

    @Test("Parses Portuguese relative dates, weekdays, offsets, and dd/MM strings")
    func parsesPortugueseDates() {
        // 2026-11-23 is a Monday (weekday == 2)
        let ref = makeDate(year: 2026, month: 11, day: 23)

        let hoje = CommandPaletteEngine.parseDateIntent("hoje", referenceDate: ref, calendar: fixedCalendar)
        #expect(hoje == fixedCalendar.startOfDay(for: ref))

        let amanha = CommandPaletteEngine.parseDateIntent("amanhã", referenceDate: ref, calendar: fixedCalendar)
        #expect(amanha == fixedCalendar.startOfDay(for: makeDate(year: 2026, month: 11, day: 24)))

        let ontem = CommandPaletteEngine.parseDateIntent("ontem", referenceDate: ref, calendar: fixedCalendar)
        #expect(ontem == fixedCalendar.startOfDay(for: makeDate(year: 2026, month: 11, day: 22)))

        let sexta = CommandPaletteEngine.parseDateIntent("sexta", referenceDate: ref, calendar: fixedCalendar)
        #expect(sexta == fixedCalendar.startOfDay(for: makeDate(year: 2026, month: 11, day: 27)))

        let offset = CommandPaletteEngine.parseDateIntent("+3", referenceDate: ref, calendar: fixedCalendar)
        #expect(offset == fixedCalendar.startOfDay(for: makeDate(year: 2026, month: 11, day: 26)))

        let explicit = CommandPaletteEngine.parseDateIntent("05/12", referenceDate: ref, calendar: fixedCalendar)
        #expect(explicit == fixedCalendar.startOfDay(for: makeDate(year: 2026, month: 12, day: 5)))
    }

    @Test("Prioritizes Global Blocks, matches diacritic-insensitive actions, and offers Inbox capture")
    func ranksPaletteResults() {
        let global = StandaloneNote(title: "Arquitetura Go", noteMarkdown: "Backend e sync", isGlobal: true)
        let inbox = InboxItem(title: "Revisar arquitetura da API", estimatedMinutes: 45)
        let ref = makeDate(year: 2026, month: 11, day: 23)

        let results = CommandPaletteEngine.results(
            query: "arquitetura",
            blocks: [],
            seriesList: [],
            notes: [global],
            inboxItems: [inbox],
            categories: [],
            referenceDate: ref,
            calendar: fixedCalendar
        )

        #expect(results.contains(where: { item in
            if case .globalBlock(let n) = item.payload { return n.id == global.id }
            return false
        }))
        #expect(results.contains(where: { item in
            if case .inboxItem(let t) = item.payload { return t.id == inbox.id }
            return false
        }))
        #expect(results.contains(where: { item in
            if case .quickCaptureInbox(let text) = item.payload { return text == "arquitetura" }
            return false
        }))

        // Diacritic-insensitive quick action search
        let focusHits = CommandPaletteEngine.results(
            query: "pomodoro",
            blocks: [],
            seriesList: [],
            notes: [],
            inboxItems: [],
            categories: [],
            referenceDate: ref,
            calendar: fixedCalendar
        )
        #expect(focusHits.contains(where: { item in
            if case .action(.focusCurrentOrSelectedBlock) = item.payload { return true }
            return false
        }))
    }

    @Test("Featured empty-query palette includes Mudar tema quick action")
    func emptyQueryIncludesChangeThemeAction() {
        let ref = makeDate(year: 2026, month: 11, day: 23)
        let results = CommandPaletteEngine.results(
            query: "",
            blocks: [],
            seriesList: [],
            notes: [],
            inboxItems: [],
            categories: [],
            referenceDate: ref,
            calendar: fixedCalendar
        )

        #expect(results.contains(where: { item in
            if case .action(.changeTheme) = item.payload {
                return item.title == "Mudar tema" && item.systemImage == "paintbrush.fill"
            }
            return false
        }))
    }

    @Test("Searching 'mudar tema' or 'trocar tema' returns .changeTheme and all theme presets")
    func mudarAndTrocarTemaQueriesReturnActionAndPresets() {
        let ref = makeDate(year: 2026, month: 11, day: 23)

        for query in ["mudar tema", "trocar tema"] {
            let results = CommandPaletteEngine.results(
                query: query,
                blocks: [],
                seriesList: [],
                notes: [],
                inboxItems: [],
                categories: [],
                referenceDate: ref,
                calendar: fixedCalendar
            )

            #expect(results.contains(where: { item in
                if case .action(.changeTheme) = item.payload { return true }
                return false
            }))

            let matchedThemes = results.compactMap { item -> AppThemePreset? in
                if case .selectTheme(let preset) = item.payload { return preset }
                return nil
            }
            #expect(matchedThemes.count == AppThemePreset.allCases.count)
        }
    }

    @Test("themeItems returns all presets for empty query and filters by keyword")
    func themePickerItemsFilterCorrectly() {
        let allItems = CommandPaletteEngine.themeItems()
        #expect(allItems.count == AppThemePreset.allCases.count)

        let nordItems = CommandPaletteEngine.themeItems(query: "nord")
        #expect(nordItems.count == 1)
        if case .selectTheme(.nord) = nordItems.first?.payload {
            // Expected
        } else {
            Issue.record("Expected .nord theme preset for query 'nord'")
        }
    }

    @Test("clampedIndex keeps selection safely within bounds")
    func clampedIndexBounds() {
        #expect(CommandPaletteEngine.clampedIndex(0, count: 0) == 0)
        #expect(CommandPaletteEngine.clampedIndex(5, count: 0) == 0)
        #expect(CommandPaletteEngine.clampedIndex(-3, count: 0) == 0)
        #expect(CommandPaletteEngine.clampedIndex(-1, count: 5) == 0)
        #expect(CommandPaletteEngine.clampedIndex(0, count: 5) == 0)
        #expect(CommandPaletteEngine.clampedIndex(3, count: 5) == 3)
        #expect(CommandPaletteEngine.clampedIndex(5, count: 5) == 4)
        #expect(CommandPaletteEngine.clampedIndex(99, count: 5) == 4)
    }

    @Test("steppedIndex wraps cleanly forward and backward")
    func steppedIndexWraps() {
        #expect(CommandPaletteEngine.steppedIndex(from: 0, delta: 1, count: 0) == 0)
        #expect(CommandPaletteEngine.steppedIndex(from: 0, delta: -1, count: 0) == 0)
        #expect(CommandPaletteEngine.steppedIndex(from: 0, delta: 1, count: 4) == 1)
        #expect(CommandPaletteEngine.steppedIndex(from: 3, delta: 1, count: 4) == 0)
        #expect(CommandPaletteEngine.steppedIndex(from: 0, delta: -1, count: 4) == 3)
        #expect(CommandPaletteEngine.steppedIndex(from: 2, delta: -1, count: 4) == 1)
        // Out-of-bounds starting index is clamped before stepping
        #expect(CommandPaletteEngine.steppedIndex(from: 99, delta: 1, count: 4) == 0)
        #expect(CommandPaletteEngine.steppedIndex(from: -5, delta: -1, count: 4) == 3)
    }

    @Test("displaySections assigns contiguous visual indices matching orderedItems")
    func displaySectionsContiguousIndices() {
        let note = StandaloneNote(title: "Planejamento semanal", noteMarkdown: "Conteúdo")
        let inbox = InboxItem(title: "Planejamento de compras", estimatedMinutes: 30)
        let ref = makeDate(year: 2026, month: 11, day: 23)

        // Query matches both an inbox item AND a standalone note, plus appends quickCaptureInbox (.inbox) at the end
        let raw = CommandPaletteEngine.results(
            query: "planejamento",
            blocks: [],
            seriesList: [],
            notes: [note],
            inboxItems: [inbox],
            categories: [],
            referenceDate: ref,
            calendar: fixedCalendar
        )

        let display = CommandPaletteEngine.displaySections(from: raw)
        let flatEntries = display.sections.flatMap(\.entries)

        #expect(display.orderedItems.count == raw.count)
        #expect(flatEntries.count == display.orderedItems.count)

        for (expectedIdx, entry) in flatEntries.enumerated() {
            #expect(entry.index == expectedIdx)
            #expect(display.orderedItems[expectedIdx].id == entry.item.id)
        }
    }
}

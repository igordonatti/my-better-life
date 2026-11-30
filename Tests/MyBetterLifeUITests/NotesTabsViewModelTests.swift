import Foundation
import Testing
@testable import MyBetterLifeCore
@testable import MyBetterLifeUI

@Suite("PlannerViewModel Multi-Tab Notes")
@MainActor
struct NotesTabsViewModelTests {
    @Test("Opening and creating notes accumulates tabs without duplicates and preserves order")
    func openingAndCreatingNotesAccumulatesTabs() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()

        let noteA = vm.createStandaloneNote(in: store)
        let idA = "note-\(noteA.id.uuidString)"
        #expect(vm.openNoteTabs == [idA])
        #expect(vm.selectedNoteItemID == idA)
        #expect(vm.shouldFocusNoteTitleField == true)

        let imported = vm.importMarkdownNote(title: "Imported", markdown: "# Hello", in: store)
        let idImported = "note-\(imported.id.uuidString)"
        #expect(vm.openNoteTabs == [idA, idImported])
        #expect(vm.selectedNoteItemID == idImported)
        #expect(vm.shouldFocusNoteTitleField == false)

        let subnote = vm.createSubnote(title: "Child", parentNote: noteA, openCreated: true, in: store)
        #expect(subnote != nil)
        let idSub = "note-\(subnote!.id.uuidString)"
        #expect(vm.openNoteTabs == [idA, idImported, idSub])
        #expect(vm.selectedNoteItemID == idSub)

        let globalNote = vm.createGlobalBlock(title: "Hub", in: store)
        let idGlobal = "note-\(globalNote.id.uuidString)"
        #expect(vm.openNoteTabs == [idA, idImported, idSub, idGlobal])
        #expect(vm.selectedNoteItemID == idGlobal)

        // Switching back to an already-open tab should not duplicate it
        vm.openGlobalNoteInNotes(noteA)
        #expect(vm.openNoteTabs == [idA, idImported, idSub, idGlobal])
        #expect(vm.selectedNoteItemID == idA)

        // Resolved tabs preserve openNoteTabs order
        let resolved = vm.resolvedOpenNoteTabs(in: store)
        #expect(resolved.map(\.id) == [idA, idImported, idSub, idGlobal])
    }

    @Test("Closing note tabs selects adjacent tab and handles Cmd+W per active section")
    func closingNoteTabsAndCloseActiveTab() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()

        let note1 = vm.createStandaloneNote(in: store)
        let note2 = vm.createStandaloneNote(in: store)
        let note3 = vm.createStandaloneNote(in: store)
        let id1 = "note-\(note1.id.uuidString)"
        let id2 = "note-\(note2.id.uuidString)"
        let id3 = "note-\(note3.id.uuidString)"

        #expect(vm.selectedSection == .notes)
        #expect(vm.selectedNoteItemID == id3)

        // Closing the last active tab via ⌘W selects the previous tab (note2)
        #expect(vm.closeActiveTab() == true)
        #expect(vm.openNoteTabs == [id1, id2])
        #expect(vm.selectedNoteItemID == id2)

        // Switch to first tab and close it -> selects right neighbor (note2)
        vm.openNoteTab(id1)
        #expect(vm.closeActiveTab() == true)
        #expect(vm.openNoteTabs == [id2])
        #expect(vm.selectedNoteItemID == id2)

        // Close last remaining tab -> selection becomes nil, next ⌘W returns false
        #expect(vm.closeActiveTab() == true)
        #expect(vm.openNoteTabs.isEmpty)
        #expect(vm.selectedNoteItemID == nil)
        #expect(vm.closeActiveTab() == false)

        // Verify Agenda section ⌘W still closes block tabs independently
        let day = Calendar.current.startOfDay(for: Date())
        let block = vm.createTimedBlock(on: day, startMinute: 540, endMinute: 600, in: store)
        vm.selectedSection = .agenda
        #expect(vm.openBlockTabs == [.block(block.id)])
        #expect(vm.closeActiveTab() == true)
        #expect(vm.openBlockTabs.isEmpty)
        #expect(vm.selectedItem == nil)
    }

    @Test("Deleting an open note or agenda note removes its tab and switches to an adjacent tab")
    func deletingNoteRemovesTabAndSwitchesToAdjacent() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()

        let noteA = vm.createStandaloneNote(in: store)
        let noteB = vm.createStandaloneNote(in: store)
        let idA = "note-\(noteA.id.uuidString)"
        let idB = "note-\(noteB.id.uuidString)"

        let day = Calendar.current.startOfDay(for: Date())
        let block = TimeBlock(
            title: "Meeting Notes",
            startDate: day.addingTimeInterval(3600 * 10),
            endDate: day.addingTimeInterval(3600 * 11),
            noteMarkdown: "Action items"
        )
        store.upsertBlock(block)
        let agendaItems = NotesLibraryEngine.items(
            notes: store.notes,
            blocks: store.blocks,
            categories: store.categories,
            attachments: store.attachments,
            originFilter: .agendaOnly
        )
        let agendaItem = agendaItems.first!
        vm.selectNoteItem(agendaItem)

        #expect(vm.openNoteTabs == [idA, idB, agendaItem.id])
        #expect(vm.selectedNoteItemID == agendaItem.id)

        // Delete active agenda note item -> removes tab and switches to noteB
        vm.deleteNoteItem(agendaItem, in: store)
        #expect(vm.openNoteTabs == [idA, idB])
        #expect(vm.selectedNoteItemID == idB)

        // Delete active standalone noteB -> removes tab and switches to noteA
        let resolvedB = vm.resolvedOpenNoteTabs(in: store).first(where: { $0.id == idB })!
        vm.deleteNoteItem(resolvedB, in: store)
        #expect(vm.openNoteTabs == [idA])
        #expect(vm.selectedNoteItemID == idA)
        #expect(vm.resolvedOpenNoteTabs(in: store).map(\.id) == [idA])
    }
}

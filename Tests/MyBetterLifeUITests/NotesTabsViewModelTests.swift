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

        #if os(iOS)
        #expect(vm.selectedSection == .notes)
        #else
        #expect(vm.selectedSection == .agenda)
        #endif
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

    @Test("Agenda and Notes tabs coexist in unified tab bar and persist across section switches")
    func agendaAndNotesTabsCoexistAndPersistAcrossSections() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()
        let day = Calendar.current.startOfDay(for: Date())

        // Open an Agenda block tab
        let block = vm.createTimedBlock(on: day, startMinute: 540, endMinute: 600, in: store)
        let blockTab = UnifiedEditorTabRef.agendaItem(.block(block.id))
        #expect(vm.openEditorTabs == [blockTab])
        #expect(vm.activeEditorTab == blockTab)

        // Create a Note -> opens in the SAME tab bar without closing the Agenda block tab
        let note = vm.createStandaloneNote(in: store)
        let noteID = "note-\(note.id.uuidString)"
        let noteTab = UnifiedEditorTabRef.note(noteID)
        #if os(iOS)
        #expect(vm.selectedSection == .notes)
        #else
        #expect(vm.selectedSection == .agenda)
        #endif
        #expect(vm.openEditorTabs == [blockTab, noteTab])
        #expect(vm.activeEditorTab == noteTab)
        #expect(vm.selectedNoteItemID == noteID)
        #expect(vm.selectedItem == nil)

        // Switch back to Agenda -> openEditorTabs and activeEditorTab remain completely intact!
        vm.selectedSection = .agenda
        #expect(vm.openEditorTabs == [blockTab, noteTab])
        #expect(vm.activeEditorTab == noteTab)

        // Open a second Agenda block -> appended after the note tab
        let block2 = vm.createTimedBlock(on: day, startMinute: 660, endMinute: 720, in: store)
        let blockTab2 = UnifiedEditorTabRef.agendaItem(.block(block2.id))
        #expect(vm.openEditorTabs == [blockTab, noteTab, blockTab2])
        #expect(vm.activeEditorTab == blockTab2)

        // Switch to Notes -> all 3 mixed tabs persist and resolve in exact order
        vm.selectedSection = .notes
        let resolved = vm.resolvedUnifiedEditorTabs(in: store)
        #expect(resolved.map(\.tabRef) == [blockTab, noteTab, blockTab2])
        #expect(resolved.allSatisfy { $0.detachedTarget != nil })
        #expect(vm.resolveActiveUnifiedEditorTab(in: store)?.tabRef == blockTab2)
    }

    @Test("Cmd+W closes active unified tab across sections and selects adjacent tab of any type")
    func closeActiveTabWorksAcrossMixedTypesAndSections() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()
        let day = Calendar.current.startOfDay(for: Date())

        let block = vm.createTimedBlock(on: day, startMinute: 540, endMinute: 600, in: store)
        let blockTab = UnifiedEditorTabRef.agendaItem(.block(block.id))

        let note = vm.createStandaloneNote(in: store)
        let noteTab = UnifiedEditorTabRef.note("note-\(note.id.uuidString)")

        // User switches to Agenda while Note tab is active and presses Cmd+W
        vm.selectedSection = .agenda
        #expect(vm.activeEditorTab == noteTab)
        #expect(vm.closeActiveTab() == true)
        #expect(vm.openEditorTabs == [blockTab])
        #expect(vm.activeEditorTab == blockTab)
        #expect(vm.selectedItem == .block(block.id))
        #expect(vm.selectedNoteItemID == nil)

        // User switches to Notes while Block tab is active and presses Cmd+W
        vm.selectedSection = .notes
        #expect(vm.closeActiveTab() == true)
        #expect(vm.openEditorTabs.isEmpty)
        #expect(vm.activeEditorTab == nil)
        #expect(vm.selectedItem == nil)
        #expect(vm.closeActiveTab() == false)
    }

    @Test("Deleting an Agenda block removes it from unified tabs and falls back to open Note tab")
    func deletingBlockRemovesUnifiedTabAndActivatesOpenNote() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()
        let day = Calendar.current.startOfDay(for: Date())

        let note = vm.createStandaloneNote(in: store)
        let noteID = "note-\(note.id.uuidString)"
        let noteTab = UnifiedEditorTabRef.note(noteID)

        let block = vm.createTimedBlock(on: day, startMinute: 600, endMinute: 660, in: store)
        let blockTab = UnifiedEditorTabRef.agendaItem(.block(block.id))
        #expect(vm.openEditorTabs == [noteTab, blockTab])
        #expect(vm.activeEditorTab == blockTab)

        let occ = vm.resolveOccurrence(for: .block(block.id), in: store)!
        vm.requestDelete(occurrence: occ, in: store)

        #expect(vm.openEditorTabs == [noteTab])
        #expect(vm.activeEditorTab == noteTab)
        #expect(vm.selectedNoteItemID == noteID)
        #expect(vm.selectedItem == nil)
    }

    @Test("Moving a nested subnote back to root persists parentNoteID == nil and preserves its own subnotes")
    func movingNestedSubnoteBackToRootPersistsNilParent() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()

        let parent = vm.createStandaloneNote(in: store)
        var updatedParent = store.note(for: parent.id)!
        updatedParent.title = "Orquestração"
        store.upsertNote(updatedParent)

        let child = vm.createSubnote(
            title: "AWS Certifications",
            parentNote: updatedParent,
            appendWikiLinkToParent: false,
            openCreated: false,
            in: store
        )!
        let grandchild = vm.createSubnote(
            title: "SAA-C03",
            parentNote: child,
            appendWikiLinkToParent: false,
            openCreated: false,
            in: store
        )!

        #expect(store.note(for: child.id)?.parentNoteID == parent.id)
        #expect(store.note(for: grandchild.id)?.parentNoteID == child.id)

        // Un-nest child to root level
        vm.moveNote(child, toParentID: nil, in: store)

        let reloadedChild = store.note(for: child.id)
        #expect(reloadedChild != nil)
        #expect(reloadedChild?.parentNoteID == nil)
        #expect(SecondBrainEngine.childNotes(of: parent.id, in: store.notes).isEmpty)
        #expect(SecondBrainEngine.ancestorPath(for: reloadedChild!, in: store.notes).isEmpty)
        // Grandchild stays under the moved note
        #expect(store.note(for: grandchild.id)?.parentNoteID == child.id)
        #expect(SecondBrainEngine.ancestorPath(for: store.note(for: grandchild.id)!, in: store.notes).map(\.id) == [child.id])

        // Moving an already-root note to nil is a safe no-op
        let updatedAtBeforeNoOp = reloadedChild!.updatedAt
        vm.moveNote(reloadedChild!, toParentID: nil, in: store)
        #expect(store.note(for: child.id)?.parentNoteID == nil)
        #expect(store.note(for: child.id)?.updatedAt == updatedAtBeforeNoOp)
    }

    @Test("Opening notes from Agenda keeps selectedSection == .agenda on macOS across all entry points")
    func openingNotesFromAgendaKeepsAgendaSectionOnMacOS() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()
        #expect(vm.selectedSection == .agenda)

        // 1. Creating a Global Block from sidebar while on Agenda
        let globalNote = vm.createGlobalBlock(title: "Projeto Alpha", in: store)
        let globalTab = UnifiedEditorTabRef.note("note-\(globalNote.id.uuidString)")
        #if os(macOS)
        #expect(vm.selectedSection == .agenda)
        #endif
        #expect(vm.activeEditorTab == globalTab)
        #expect(vm.openEditorTabs.contains(globalTab))

        // 2. Opening an existing note via openGlobalNoteInNotes (sidebar click, breadcrumb, backlink, Command Palette, linked block)
        let standalone = StandaloneNote(title: "Guia", noteMarkdown: "Conteúdo")
        store.upsertNote(standalone)
        let standaloneTab = UnifiedEditorTabRef.note("note-\(standalone.id.uuidString)")
        vm.openGlobalNoteInNotes(standalone)
        #if os(macOS)
        #expect(vm.selectedSection == .agenda)
        #endif
        #expect(vm.activeEditorTab == standaloneTab)

        // 3. Opening an existing [[wikilink]] and creating a new [[wikilink]] target
        vm.openOrCreateWikiLink(title: "Projeto Alpha", fromParentTitle: "Guia", in: store)
        #if os(macOS)
        #expect(vm.selectedSection == .agenda)
        #endif
        #expect(vm.activeEditorTab == globalTab)

        vm.openOrCreateWikiLink(title: "Nova Ideia", fromParentTitle: "Guia", fromParentNoteID: standalone.id, in: store)
        let createdWikiNote = store.notes.first(where: { $0.title == "Nova Ideia" })
        #expect(createdWikiNote != nil)
        #if os(macOS)
        #expect(vm.selectedSection == .agenda)
        #endif
        #expect(vm.activeEditorTab == .note("note-\(createdWikiNote!.id.uuidString)"))

        // 4. Creating a subnote with openCreated: true
        let subnote = vm.createSubnote(title: "Subnota", parentNote: globalNote, openCreated: true, in: store)
        #expect(subnote != nil)
        let subnoteTab = UnifiedEditorTabRef.note("note-\(subnote!.id.uuidString)")
        #if os(macOS)
        #expect(vm.selectedSection == .agenda)
        #endif
        #expect(vm.activeEditorTab == subnoteTab)

        // 5. Deleting a note and undoing deletion (undoLastDeletion)
        let subnoteItem = vm.resolvedOpenNoteTabs(in: store).first(where: { $0.id == "note-\(subnote!.id.uuidString)" })!
        vm.deleteNoteItem(subnoteItem, in: store)
        #expect(vm.undoLastDeletion(in: store) == true)
        #if os(macOS)
        #expect(vm.selectedSection == .agenda)
        #endif
        #expect(vm.activeEditorTab == subnoteTab)

        // 6. Explicit section switch to .notes still works as before
        vm.selectedSection = .notes
        #expect(vm.selectedSection == .notes)
    }

    @Test("Re-clicking an already-active note tab signals inspector re-open without duplicating tabs")
    func reOpeningAlreadyActiveNoteTabIncrementsOpenCounter() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()

        let note = StandaloneNote(title: "Hub", noteMarkdown: "Body", isGlobal: true)
        store.upsertNote(note)
        let noteTab = UnifiedEditorTabRef.note("note-\(note.id.uuidString)")

        vm.openGlobalNoteInNotes(note)
        let countAfterFirstOpen = vm.editorTabOpenCounter
        #expect(vm.openEditorTabs == [noteTab])
        #expect(vm.activeEditorTab == noteTab)
        #if os(macOS)
        #expect(vm.selectedSection == .agenda)
        #endif

        // Re-open the exact same already-active note (e.g. after user closed the right-hand inspector)
        vm.openGlobalNoteInNotes(note)
        #expect(vm.editorTabOpenCounter == countAfterFirstOpen + 1)
        #expect(vm.openEditorTabs == [noteTab])
        #expect(vm.activeEditorTab == noteTab)
        #if os(macOS)
        #expect(vm.selectedSection == .agenda)
        #endif
    }

    @Test("Creating a standalone note from the tab bar keeps the active section unchanged and focuses the title")
    func createStandaloneNoteWithoutSwitchingSectionPreservesActiveSection() {
        let store = PlannerStore(inMemory: true)
        let vm = PlannerViewModel()
        let day = Calendar.current.startOfDay(for: Date())

        // Start in Agenda with an open block tab
        vm.selectedSection = .agenda
        let block = vm.createTimedBlock(on: day, startMinute: 540, endMinute: 600, in: store)
        let blockTab = UnifiedEditorTabRef.agendaItem(.block(block.id))

        let noteFromAgenda = vm.createStandaloneNote(in: store, switchToNotesSection: false)
        let noteFromAgendaID = "note-\(noteFromAgenda.id.uuidString)"
        let noteFromAgendaTab = UnifiedEditorTabRef.note(noteFromAgendaID)

        #expect(vm.selectedSection == .agenda)
        #expect(vm.openEditorTabs == [blockTab, noteFromAgendaTab])
        #expect(vm.activeEditorTab == noteFromAgendaTab)
        #expect(vm.selectedNoteItemID == noteFromAgendaID)
        #expect(vm.shouldFocusNoteTitleField == true)

        // When on Notes, stays on Notes and appends another tab
        vm.selectedSection = .notes
        vm.shouldFocusNoteTitleField = false
        let noteFromNotes = vm.createStandaloneNote(in: store, switchToNotesSection: false)
        let noteFromNotesID = "note-\(noteFromNotes.id.uuidString)"
        let noteFromNotesTab = UnifiedEditorTabRef.note(noteFromNotesID)

        #expect(vm.selectedSection == .notes)
        #expect(vm.openEditorTabs == [blockTab, noteFromAgendaTab, noteFromNotesTab])
        #expect(vm.activeEditorTab == noteFromNotesTab)
        #expect(vm.shouldFocusNoteTitleField == true)
    }
}

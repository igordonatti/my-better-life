import Foundation
import Testing
@testable import MyBetterLifeCore

@Suite("Toggle Lists & Clipboard Image Paste")
struct ToggleListAndPasteTests {

    private func applyAndRender(
        _ action: MarkdownFormatAction,
        text: String,
        selection: NSRange
    ) -> (text: String, selection: NSRange) {
        let result = MarkdownFormattingEngine.apply(action, to: text, selection: selection)
        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: result.replaceRange, with: result.replacement)
        return (mutable as String, result.newSelection)
    }

    // MARK: - RichNoteDocument Toggle List Parsing

    @Test("Parses standard <details><summary> toggle list with nested bullets, checklists, and images")
    func parsesToggleListBlock() {
        let imgID = UUID()
        let md = """
        # Reunião de Arquitetura
        <details>
        <summary>Checklist de Deploy</summary>

        - [x] Rodar testes
        - [ ] Publicar DMG
        - Verificar notas de release
        ![Diagrama](attachment://\(imgID.uuidString))
        </details>
        Próximo passo
        """

        let lines = RichNoteDocument.parseLines(from: md)
        #expect(lines.count == 3)
        #expect(lines[0] == .heading(id: 0, level: 1, text: "Reunião de Arquitetura"))

        guard case .toggleList(let toggleID, let summary, let bodyLines) = lines[1] else {
            Issue.record("Expected .toggleList at index 1, got \(lines[1])")
            return
        }
        #expect(toggleID == 1)
        #expect(summary == "Checklist de Deploy")
        #expect(bodyLines.count == 4)
        // Line indices inside bodyLines must match original 0-based line numbers for checklist toggling
        #expect(bodyLines[0] == .checklist(id: 4, isChecked: true, text: "Rodar testes"))
        #expect(bodyLines[1] == .checklist(id: 5, isChecked: false, text: "Publicar DMG"))
        #expect(bodyLines[2] == .bullet(id: 6, text: "Verificar notas de release"))
        #expect(bodyLines[3] == .image(id: 7, attachmentID: imgID, caption: "Diagrama"))
        #expect(lines[2] == .paragraph(id: 9, text: "Próximo passo"))
    }

    @Test("Summarize counts checklists, images, and indexes text inside toggle lists")
    func summarizesContentInsideToggleLists() {
        let imgID = UUID()
        let md = """
        <details>
        <summary>Plano da Semana</summary>

        - [x] Estudar SwiftUI
        - [ ] Revisar PRs
        - [ ] Escrever testes
        ![Print](attachment://\(imgID.uuidString))
        </details>
        """

        let summary = RichNoteDocument.summarize(markdown: md)
        #expect(summary.checklist == ChecklistStats(completed: 1, total: 3))
        #expect(summary.imageCount == 1)
        #expect(summary.previewText == "Plano da Semana")
        #expect(summary.plainTextIndex.contains("Plano da Semana"))
        #expect(summary.plainTextIndex.contains("Estudar SwiftUI"))
        #expect(summary.plainTextIndex.contains("Revisar PRs"))
        #expect(summary.plainTextIndex.contains("Print"))
    }

    @Test("Toggling a checklist item inside a toggle list preserves the full toggle block losslessly")
    func togglesChecklistInsideToggleList() {
        let md = """
        <details>
        <summary>Tarefas</summary>

        - [ ] Item A
        - [x] Item B
        </details>
        """

        let lines = RichNoteDocument.parseLines(from: md)
        guard case .toggleList(_, _, let bodyLines) = lines.first,
              case .checklist(let lineIdx, let isChecked, _) = bodyLines.first else {
            Issue.record("Expected checklist inside toggleList")
            return
        }
        #expect(isChecked == false)

        let updated = RichNoteDocument.toggleChecklist(at: lineIdx, in: md)
        #expect(updated.contains("<details>"))
        #expect(updated.contains("<summary>Tarefas</summary>"))
        #expect(updated.contains("- [x] Item A"))
        #expect(updated.contains("</details>"))

        let reparsed = RichNoteDocument.summarize(markdown: updated)
        #expect(reparsed.checklist == ChecklistStats(completed: 2, total: 2))
    }

    @Test("Unclosed <details> tag degrades gracefully without losing text")
    func unclosedDetailsDoesNotLoseText() {
        let md = """
        <details>
        <summary>Em edição</summary>
        - Item 1
        """
        let lines = RichNoteDocument.parseLines(from: md)
        #expect(lines.count == 3)
        #expect(lines[2] == .bullet(id: 2, text: "Item 1"))
    }

    @Test("Nested toggle lists parse accurately with depth tracking")
    func nestedToggleLists() {
        let md = """
        <details>
        <summary>Externo</summary>

        - Item externo
        <details>
        <summary>Interno</summary>

        - [ ] Subtarefa interna
        </details>
        </details>
        """
        let lines = RichNoteDocument.parseLines(from: md)
        #expect(lines.count == 1)
        guard case .toggleList(_, let outerSummary, let outerBody) = lines[0] else {
            Issue.record("Expected outer toggleList")
            return
        }
        #expect(outerSummary == "Externo")
        #expect(outerBody.count == 2)
        guard case .toggleList(_, let innerSummary, let innerBody) = outerBody[1] else {
            Issue.record("Expected nested toggleList")
            return
        }
        #expect(innerSummary == "Interno")
        #expect(innerBody.count == 1)
        #expect(RichNoteDocument.summarize(markdown: md).checklist == ChecklistStats(completed: 0, total: 1))
    }

    @Test("findToggleBlockRanges returns exact UTF-16 ranges for lossless collapse/expand round-trip")
    func findToggleBlockRangesRoundTrip() {
        let md = """
        Intro
        <details>
        <summary>Seção A</summary>

        - Item 1
        - Item 2
        </details>
        Outro
        """
        let blocks = RichNoteDocument.findToggleBlockRanges(in: md)
        #expect(blocks.count == 1)

        let block = blocks[0]
        let ns = md as NSString
        let extractedFull = ns.substring(with: block.fullRange)
        #expect(extractedFull.hasPrefix("<details>"))
        #expect(extractedFull.hasSuffix("</details>"))
        #expect(block.summaryText == "Seção A")
        #expect(block.bodyItemCount == 2)

        if let openTag = block.summaryOpenTagRange,
           let titleRange = block.summaryTextRange,
           let closeTag = block.summaryCloseTagRange {
            #expect(ns.substring(with: openTag) == "<summary>")
            #expect(ns.substring(with: titleRange) == "Seção A")
            #expect(ns.substring(with: closeTag) == "</summary>")
        } else {
            Issue.record("Expected summary tag ranges to be populated")
        }

        // Simulate collapsing to a 1-char placeholder and expanding back -> 100% lossless
        let mutable = NSMutableString(string: md)
        mutable.replaceCharacters(in: block.fullRange, with: "\u{FFFC}")
        let collapsedLocation = block.fullRange.location
        mutable.replaceCharacters(in: NSRange(location: collapsedLocation, length: 1), with: extractedFull)
        #expect((mutable as String) == md)
    }

    // MARK: - MarkdownFormattingEngine (.toggleList)

    @Test("Toggle list with empty selection inserts template and selects placeholder title")
    func toggleListEmptySelection() {
        let res = applyAndRender(.toggleList, text: "", selection: NSRange(location: 0, length: 0))
        let expected = """
        <details>
        <summary>Título</summary>

        - 
        </details>
        """
        #expect(res.text == expected)
        let selectedTitle = (res.text as NSString).substring(with: res.selection)
        #expect(selectedTitle == "Título")
    }

    @Test("Toggle list wraps single-line selection under default Seção summary")
    func toggleListSingleLineSelection() {
        let res = applyAndRender(.toggleList, text: "- Item importante", selection: NSRange(location: 0, length: 17))
        let expected = """
        <details>
        <summary>Seção</summary>

        - Item importante
        </details>
        """
        #expect(res.text == expected)
        let selectedTitle = (res.text as NSString).substring(with: res.selection)
        #expect(selectedTitle == "Seção")
    }

    @Test("Toggle list uses first line as summary when wrapping multi-line selection")
    func toggleListMultiLineSelection() {
        let source = "Compras\n- Café\n- Leite"
        let res = applyAndRender(.toggleList, text: source, selection: NSRange(location: 0, length: (source as NSString).length))
        let expected = """
        <details>
        <summary>Compras</summary>

        - Café
        - Leite
        </details>
        """
        #expect(res.text == expected)
        let selectedTitle = (res.text as NSString).substring(with: res.selection)
        #expect(selectedTitle == "Compras")
    }

    // MARK: - Supported Image File URL Detection (Cmd+V Finder Paste)

    @Test("Detects supported local image file URLs and rejects remote URLs or non-images")
    func detectsSupportedImageFileURLs() {
        #expect(RichNoteDocument.isSupportedImageFileURL(URL(fileURLWithPath: "/tmp/screenshot.png")))
        #expect(RichNoteDocument.isSupportedImageFileURL(URL(fileURLWithPath: "/tmp/photo.JPG")))
        #expect(RichNoteDocument.isSupportedImageFileURL(URL(fileURLWithPath: "/tmp/iphone.heic")))
        #expect(RichNoteDocument.isSupportedImageFileURL(URL(fileURLWithPath: "/tmp/web.webp")))
        #expect(RichNoteDocument.isSupportedImageFileURL(URL(fileURLWithPath: "/tmp/anim.gif")))
        #expect(RichNoteDocument.isSupportedImageFileURL(URL(fileURLWithPath: "/tmp/scan.tiff")))

        #expect(!RichNoteDocument.isSupportedImageFileURL(URL(fileURLWithPath: "/tmp/notes.md")))
        #expect(!RichNoteDocument.isSupportedImageFileURL(URL(fileURLWithPath: "/tmp/report.pdf")))
        #expect(!RichNoteDocument.isSupportedImageFileURL(URL(string: "https://example.com/image.png")!))
    }
}

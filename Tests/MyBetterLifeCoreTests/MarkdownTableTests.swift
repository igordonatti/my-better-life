import Foundation
import Testing
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import MyBetterLifeCore

@Suite("MarkdownTable")
struct MarkdownTableTests {

    // MARK: - Core Table Parsing

    @Test("Parses standard GFM pipe table with leading, center, and trailing alignments")
    func parsesStandardTableWithAlignments() {
        let md = """
        | Recurso | Status | Prioridade | Notas |
        | --- | :--- | :---: | ---: |
        | Editor | **Pronto** | Alta | 100% |
        | Export | *Em curso* | Média | 80% |
        """

        let lines = RichNoteDocument.parseLines(from: md)
        #expect(lines.count == 1)

        guard case .table(let id, let table) = lines[0] else {
            Issue.record("Expected .table line, got \(lines[0])")
            return
        }
        #expect(id == 0)
        #expect(table.headers == ["Recurso", "Status", "Prioridade", "Notas"])
        #expect(table.alignments == [.leading, .leading, .center, .trailing])
        #expect(table.rows.count == 2)
        #expect(table.rows[0] == ["Editor", "**Pronto**", "Alta", "100%"])
        #expect(table.rows[1] == ["Export", "*Em curso*", "Média", "80%"])
    }

    @Test("Parses pipe tables without outer pipes, with 0 body rows, and with ragged rows")
    func parsesEdgeCaseTables() {
        let headerOnly = """
        Col A | Col B
        :--- | ---:
        """
        let headerOnlyLines = RichNoteDocument.parseLines(from: headerOnly)
        #expect(headerOnlyLines.count == 1)
        if case .table(_, let table) = headerOnlyLines[0] {
            #expect(table.headers == ["Col A", "Col B"])
            #expect(table.alignments == [.leading, .trailing])
            #expect(table.rows.isEmpty)
        } else {
            Issue.record("Expected header-only table")
        }

        let ragged = """
        | A | B | C |
        | --- | --- | --- |
        | only1 |
        | one | two | three | four-truncated |
        """
        let raggedLines = RichNoteDocument.parseLines(from: ragged)
        #expect(raggedLines.count == 1)
        if case .table(_, let table) = raggedLines[0] {
            #expect(table.rows.count == 2)
            #expect(table.rows[0] == ["only1", "", ""])
            #expect(table.rows[1] == ["one", "two", "three"])
        } else {
            Issue.record("Expected ragged table")
        }
    }

    @Test("Preserves escaped pipes and trims cell whitespace")
    func parsesEscapedPipesAndTrimmedCells() {
        let md = """
        |   Expressão   |   Resultado   |
        | --- | :---: |
        |   a \\| b   |   true   |
        """
        let lines = RichNoteDocument.parseLines(from: md)
        #expect(lines.count == 1)
        if case .table(_, let table) = lines[0] {
            #expect(table.headers == ["Expressão", "Resultado"])
            #expect(table.rows == [["a | b", "true"]])
        } else {
            Issue.record("Expected table with escaped pipe")
        }
    }

    @Test("Rejects non-table edge cases without false positives")
    func rejectsNonTableEdgeCases() {
        // Mismatched column count between header and delimiter
        let mismatched = """
        | A | B |
        | --- | --- | --- |
        | 1 | 2 |
        """
        let mismatchedLines = RichNoteDocument.parseLines(from: mismatched)
        #expect(!mismatchedLines.contains(where: { if case .table = $0 { return true }; return false }))

        // Invalid delimiter row
        let invalidDelimiter = """
        | A | B |
        | foo | bar |
        """
        let invalidLines = RichNoteDocument.parseLines(from: invalidDelimiter)
        #expect(!invalidLines.contains(where: { if case .table = $0 { return true }; return false }))

        // Single pipe line without delimiter
        let singleLine = "| Apenas texto | com pipe |"
        let singleParsed = RichNoteDocument.parseLines(from: singleLine)
        #expect(singleParsed == [.paragraph(id: 0, text: singleLine)])

        // Horizontal rule is not a table
        let hr = "---\nTexto abaixo"
        let hrBlocks = RichNoteDocument.findTableBlockRanges(in: hr)
        #expect(hrBlocks.isEmpty)
    }

    // MARK: - UTF-16 Range Detection for Live Editor

    @Test("Finds exact UTF-16 ranges and unescaped pipe positions while ignoring fenced code blocks")
    func findsTableBlockRanges() {
        let md = """
        # Relatório

        ```markdown
        | Ignorado | Código |
        | --- | --- |
        | x | y |
        ```

        | Col 1 | Col 2 |
        | :--- | ---: |
        | a \\| b | 42 |

        Texto final
        """

        let blocks = RichNoteDocument.findTableBlockRanges(in: md)
        #expect(blocks.count == 1)

        let block = blocks[0]
        let ns = md as NSString
        #expect(ns.substring(with: block.headerRow.contentRange) == "| Col 1 | Col 2 |")
        #expect(ns.substring(with: block.delimiterRow.contentRange) == "| :--- | ---: |")
        #expect(block.bodyRows.count == 1)
        #expect(ns.substring(with: block.bodyRows[0].contentRange) == "| a \\| b | 42 |")

        // Header has 3 pipes; body row has 3 unescaped pipes (the escaped `\|` must NOT be counted)
        #expect(block.headerRow.pipeRanges.count == 3)
        #expect(block.bodyRows[0].pipeRanges.count == 3)
        for pipeRange in block.bodyRows[0].pipeRanges {
            #expect(ns.substring(with: pipeRange) == "|")
        }
    }

    @Test("RichNoteDocument.summarize indexes table headers and cells")
    func summarizesTableContent() {
        let md = """
        | Projeto | Responsável |
        | --- | --- |
        | **Alpha** | Igor |
        """
        let summary = RichNoteDocument.summarize(markdown: md)
        #expect(summary.previewText == "Projeto Responsável")
        #expect(summary.plainTextIndex.contains("Alpha"))
        #expect(summary.plainTextIndex.contains("Igor"))
    }

    // MARK: - Formatter & Toolbar Insertion

    @Test("MarkdownTableFormatter pads columns cleanly and leaves non-table blocks unchanged")
    func formatsTableBlock() {
        let messy = """
        | A | Coluna Longa |
        | :--- | ---: |
        | 1 | x |
        | 1234 | y |
        """
        let formatted = MarkdownTableFormatter.formatTableBlock(messy)
        let expected = """
        | A    | Coluna Longa |
        | ---- | -----------: |
        | 1    | x            |
        | 1234 | y            |
        """
        #expect(formatted == expected)

        let nonTable = "Just a normal paragraph."
        #expect(MarkdownTableFormatter.formatTableBlock(nonTable) == nonTable)
    }

    @Test("MarkdownFormattingEngine inserts starter table at cursor and selects first header")
    func insertsStarterTableTemplate() {
        let initial = "Resumo:"
        let result = MarkdownFormattingEngine.apply(
            .table,
            to: initial,
            selection: NSRange(location: (initial as NSString).length, length: 0)
        )
        let mutable = NSMutableString(string: initial)
        mutable.replaceCharacters(in: result.replaceRange, with: result.replacement)
        let updated = mutable as String

        #expect(updated.contains("| Coluna 1 | Coluna 2 |"))
        #expect(updated.contains("| --- | --- |"))
        #expect(updated.contains("| Item 1 | Item 2 |"))
        #expect((updated as NSString).substring(with: result.newSelection) == "Coluna 1")
    }

    // MARK: - HTML, PDF, and Plain Text Export

    @Test("HTML export renders Markdown table with thead, tbody, alignments, inline formatting, and escaping")
    func exportsTableToHTML() {
        let md = """
        ## Comparativo

        | Item | Valor | Status |
        | :--- | ---: | :---: |
        | **Plano Pro** | R$ 29 | `ativo` |
        | Plano <Free> | R$ 0 | *ok* |
        """

        let html = NoteExportEngine.exportHTML(title: "Preços", markdown: md)

        #expect(html.contains("<table>"))
        #expect(html.contains("<thead>"))
        #expect(html.contains("<tbody>"))
        #expect(html.contains("<th style=\"text-align: left;\">Item</th>"))
        #expect(html.contains("<th style=\"text-align: right;\">Valor</th>"))
        #expect(html.contains("<th style=\"text-align: center;\">Status</th>"))
        #expect(html.contains("<td style=\"text-align: left;\"><strong>Plano Pro</strong></td>"))
        #expect(html.contains("<td style=\"text-align: center;\"><code>ativo</code></td>"))
        #expect(html.contains("<td style=\"text-align: left;\">Plano &lt;Free&gt;</td>"))
        #expect(html.contains("<td style=\"text-align: center;\"><em>ok</em></td>"))
        #expect(html.contains("border-collapse: collapse;"))
    }

    @Test("PDF export renders single-page and multi-page Markdown tables cleanly")
    func exportsTableToPDF() {
        let rows = (1...45).map { idx in
            "| Tarefa **#\(idx)** | Descrição da tarefa número \(idx) com `código` | \(idx * 10)% |"
        }.joined(separator: "\n")

        let md = """
        ## Cronograma

        | Tarefa | Descrição | Progresso |
        | :--- | :--- | ---: |
        \(rows)
        """

        let pdfData = NoteExportEngine.exportPDF(title: "Tabela Longa", markdown: md)
        #expect(!pdfData.isEmpty)
        #expect(String(data: pdfData.prefix(5), encoding: .ascii) == "%PDF-")

        #if canImport(CoreGraphics)
        let provider = CGDataProvider(data: pdfData as CFData)!
        let document = CGPDFDocument(provider)
        #expect(document != nil)
        #expect((document?.numberOfPages ?? 0) >= 2)
        #endif
    }

    @Test("Plain text export formats Markdown tables with inline syntax stripped")
    func exportsTableToPlainText() {
        let md = """
        | Nome | Nota |
        | --- | ---: |
        | **Ana** | 10 |
        """
        let txt = NoteExportEngine.exportPlainText(title: "Boletim", markdown: md)
        #expect(txt.contains("Nome"))
        #expect(txt.contains("Ana"))
        #expect(txt.contains("10"))
        #expect(!txt.contains("**"))
    }
}

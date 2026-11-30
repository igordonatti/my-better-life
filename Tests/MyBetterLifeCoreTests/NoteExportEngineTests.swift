import Foundation
import Testing
#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif
@testable import MyBetterLifeCore

@Suite("NoteExportEngine")
struct NoteExportEngineTests {

    // MARK: - Helpers

    /// Generates a real valid PNG image of the given dimensions using CoreGraphics + ImageIO.
    private func makePNGData(width: Int = 24, height: Int = 16) -> Data {
        #if canImport(CoreGraphics) && canImport(ImageIO)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cgImage = ctx.makeImage()!

        let mutable = NSMutableData()
        let dest = CGImageDestinationCreateWithData(mutable as CFMutableData, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cgImage, nil)
        CGImageDestinationFinalize(dest)
        return mutable as Data
        #else
        return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        #endif
    }

    // MARK: - Filename Sanitization

    @Test("Sanitizes filenames across all export formats without duplicating extensions")
    func sanitizesFilenames() {
        #expect(NoteExportEngine.sanitizedFilename(from: "Plano: 2026/Q1", format: .pdf) == "Plano- 2026-Q1.pdf")
        #expect(NoteExportEngine.sanitizedFilename(from: "Resumo", format: .html) == "Resumo.html")
        #expect(NoteExportEngine.sanitizedFilename(from: "Notas.md", format: .markdown) == "Notas.md")
        #expect(NoteExportEngine.sanitizedFilename(from: "   ", format: .plainText) == "nota.txt")
    }

    // MARK: - HTML Export

    @Test("Exports standalone HTML with Markdown typography, escaping, and embedded inline + orphan images")
    func exportsHTMLWithEmbeddedImages() {
        let inlineID = UUID()
        let orphanID = UUID()
        let pngBytes = makePNGData(width: 20, height: 12)
        let expectedBase64 = pngBytes.base64EncodedString()

        let attachments = [
            BlockAttachment(id: inlineID, fileName: "diagrama.png", mimeType: "image/png", imageData: pngBytes),
            BlockAttachment(id: orphanID, fileName: "extra.png", mimeType: "image/png", imageData: pngBytes)
        ]

        let markdown = """
        ## Arquitetura

        Texto com **negrito**, *itálico*, `código` e [link](https://example.com) mais [[Outra Nota]].

        - [x] Tarefa concluída
        - [ ] Tarefa pendente
        - Item de lista

        ```swift
        let x = 1 < 2 && 3 > 1
        ```

        > Citação importante

        ![Diagrama do sistema](attachment://\(inlineID.uuidString))

        <details>
        <summary>Detalhes extras</summary>
        - Subitem oculto
        </details>
        """

        let html = NoteExportEngine.exportHTML(title: "Spec <v1>", markdown: markdown, attachments: attachments)

        #expect(html.hasPrefix("<!DOCTYPE html>"))
        #expect(html.contains("<title>Spec &lt;v1&gt;</title>"))
        #expect(html.contains("<h1 class=\"doc-title\">Spec &lt;v1&gt;</h1>"))
        #expect(html.contains("<h2>Arquitetura</h2>"))
        #expect(html.contains("<strong>negrito</strong>"))
        #expect(html.contains("<em>itálico</em>"))
        #expect(html.contains("<code>código</code>"))
        #expect(html.contains("<a href=\"https://example.com\""))
        #expect(html.contains("<span class=\"wikilink\">Outra Nota</span>"))
        #expect(html.contains("class=\"checked\""))
        #expect(html.contains("let x = 1 &lt; 2 &amp;&amp; 3 &gt; 1"))
        #expect(html.contains("<blockquote>"))
        #expect(html.contains("<details open><summary>Detalhes extras</summary>"))

        // Inline image embedded as base64 data URI with caption
        #expect(html.contains("src=\"data:image/png;base64,\(expectedBase64)\""))
        #expect(html.contains("<figcaption>Diagrama do sistema</figcaption>"))

        // Orphan attachment also embedded in attached images section
        #expect(html.contains("class=\"attached-images\""))
        #expect(html.contains("alt=\"extra.png\""))
        #expect(!html.contains("attachment://"))
    }

    // MARK: - PDF Export

    @Test("Exports valid multi-page PDF with %PDF- header and embedded inline + orphan images")
    func exportsPDFWithEmbeddedImages() {
        let inlineID = UUID()
        let orphanID = UUID()
        let pngBytes = makePNGData(width: 240, height: 180)
        let attachments = [
            BlockAttachment(id: inlineID, fileName: "captura.png", mimeType: "image/png", imageData: pngBytes),
            BlockAttachment(id: orphanID, fileName: "anexo.png", mimeType: "image/png", imageData: pngBytes)
        ]

        let repeatedParagraphs = (1...25).map { idx in
            "Parágrafo \(idx) com **texto em negrito**, *itálico* e `código inline` para testar quebra automática de página no PDF."
        }.joined(separator: "\n\n")

        let markdown = """
        ## Checklist de Lançamento
        - [x] Revisar código
        - [ ] Publicar versão

        1. Primeiro passo
        2. Segundo passo

        ```swift
        print("Hello PDF")
        ```

        > Nota em destaque

        ---

        ![Captura principal](attachment://\(inlineID.uuidString))

        \(repeatedParagraphs)
        """

        let pdfData = NoteExportEngine.exportPDF(title: "Relatório Completo", markdown: markdown, attachments: attachments)

        #expect(!pdfData.isEmpty)
        let header = String(data: pdfData.prefix(5), encoding: .ascii)
        #expect(header == "%PDF-")

        #if canImport(CoreGraphics)
        let provider = CGDataProvider(data: pdfData as CFData)!
        let document = CGPDFDocument(provider)
        #expect(document != nil)
        #expect((document?.numberOfPages ?? 0) >= 2)
        #endif
    }

    @Test("Exports valid single-page PDF even for an empty note")
    func exportsEmptyNotePDF() {
        let pdfData = NoteExportEngine.exportPDF(title: "", markdown: "", attachments: [])
        #expect(!pdfData.isEmpty)
        #expect(String(data: pdfData.prefix(5), encoding: .ascii) == "%PDF-")

        #if canImport(CoreGraphics)
        let provider = CGDataProvider(data: pdfData as CFData)!
        let document = CGPDFDocument(provider)
        #expect(document?.numberOfPages == 1)
        #endif
    }

    // MARK: - Markdown Export

    @Test("Exports self-contained Markdown replacing attachment:// URIs with data URIs and appending orphan images")
    func exportsMarkdownWithEmbeddedImages() {
        let inlineID = UUID()
        let orphanID = UUID()
        let pngBytes = makePNGData(width: 8, height: 8)
        let expectedURI = "data:image/png;base64,\(pngBytes.base64EncodedString())"

        let attachments = [
            BlockAttachment(id: inlineID, fileName: "inline.png", mimeType: "image/png", imageData: pngBytes),
            BlockAttachment(id: orphanID, fileName: "orphan.png", mimeType: "image/png", imageData: pngBytes)
        ]

        let markdown = "Intro\n\n![Minha foto](attachment://\(inlineID.uuidString))\n"
        let exported = NoteExportEngine.exportMarkdown(title: "Diário", markdown: markdown, attachments: attachments)

        #expect(exported.hasPrefix("# Diário\n\n"))
        #expect(exported.contains("![Minha foto](\(expectedURI))"))
        #expect(exported.contains("![orphan.png](\(expectedURI))"))
        #expect(!exported.contains("attachment://"))
    }

    // MARK: - Plain Text Export

    @Test("Exports clean plain text stripping Markdown formatting and labeling images")
    func exportsPlainText() {
        let imgID = UUID()
        let pngBytes = makePNGData(width: 4, height: 4)
        let attachments = [
            BlockAttachment(id: imgID, fileName: "quadro.png", mimeType: "image/png", imageData: pngBytes)
        ]

        let markdown = """
        ## Objetivos
        - [x] **Concluir** exportação
        - [ ] Revisar *layout*
        - Ver [[Backlinks]] e [Docs](https://apple.com)
        ![Quadro branco](attachment://\(imgID.uuidString))
        """

        let txt = NoteExportEngine.exportPlainText(title: "Sprint", markdown: markdown, attachments: attachments)

        #expect(txt.hasPrefix("Sprint\n\n"))
        #expect(txt.contains("Objetivos"))
        #expect(txt.contains("[x] Concluir exportação"))
        #expect(txt.contains("[ ] Revisar layout"))
        #expect(txt.contains("• Ver Backlinks e Docs (https://apple.com)"))
        #expect(txt.contains("[Imagem: Quadro branco]"))
        #expect(!txt.contains("**"))
        #expect(!txt.contains("[["))
        #expect(!txt.contains("attachment://"))
    }

    // MARK: - MIME Sniffing

    @Test("Sniffs MIME type from image magic bytes when declared mimeType is missing")
    func sniffsMimeTypeFallback() {
        let jpegBytes = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
        let att = BlockAttachment(fileName: "foto.jpg", mimeType: "", imageData: jpegBytes)
        #expect(NoteExportEngine.resolvedMimeType(for: att) == "image/jpeg")
        #expect(NoteExportEngine.dataURI(for: att).hasPrefix("data:image/jpeg;base64,"))
    }
}

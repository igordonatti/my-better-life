import Foundation
#if canImport(CoreGraphics) && canImport(CoreText) && canImport(ImageIO)
import CoreGraphics
import CoreText
import ImageIO
#endif

/// Supported export formats for notes.
public enum NoteExportFormat: String, CaseIterable, Identifiable, Sendable {
    case pdf
    case html
    case markdown
    case plainText

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .pdf: return "pdf"
        case .html: return "html"
        case .markdown: return "md"
        case .plainText: return "txt"
        }
    }

    public var displayName: String {
        switch self {
        case .pdf: return L10n.exportPDF
        case .html: return L10n.exportHTML
        case .markdown: return L10n.exportMarkdown
        case .plainText: return L10n.exportPlainText
        }
    }

    public var symbolName: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .html: return "globe"
        case .markdown: return "doc.text"
        case .plainText: return "doc.plaintext"
        }
    }
}

/// Stateless multi-format note export engine supporting PDF, self-contained HTML,
/// Markdown with embedded images, and clean Plain Text.
///
/// Resolves all inline `![caption](attachment://<UUID>)` references against the note's
/// `BlockAttachment` list and appends any remaining unreferenced attachments so no
/// embedded note image is ever lost during export.
public enum NoteExportEngine {

    // MARK: - Public API

    /// Exports a note into raw bytes for the requested format.
    public static func exportData(
        title: String,
        markdown: String,
        attachments: [BlockAttachment] = [],
        format: NoteExportFormat
    ) -> Data {
        switch format {
        case .pdf:
            return exportPDF(title: title, markdown: markdown, attachments: attachments)
        case .html:
            let html = exportHTML(title: title, markdown: markdown, attachments: attachments)
            return Data(html.utf8)
        case .markdown:
            let md = exportMarkdown(title: title, markdown: markdown, attachments: attachments)
            return Data(md.utf8)
        case .plainText:
            let txt = exportPlainText(title: title, markdown: markdown, attachments: attachments)
            return Data(txt.utf8)
        }
    }

    /// Generates a safe filename with the appropriate extension for the given format.
    public static func sanitizedFilename(from title: String, format: NoteExportFormat) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "nota" : trimmed
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = base.components(separatedBy: invalid).joined(separator: "-")
        let ext = format.fileExtension
        let suffix = ".\(ext)"
        if cleaned.lowercased().hasSuffix(suffix) {
            return cleaned
        }
        return "\(cleaned)\(suffix)"
    }

    /// Resolves a valid `image/*` MIME type for an attachment, falling back to magic-byte sniffing.
    public static func resolvedMimeType(for attachment: BlockAttachment) -> String {
        let declared = attachment.mimeType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if declared.hasPrefix("image/") {
            return declared
        }
        return sniffImageMimeType(from: attachment.imageData)
    }

    /// Builds a `data:<mime>;base64,...` URI for an attachment.
    public static func dataURI(for attachment: BlockAttachment) -> String {
        let mime = resolvedMimeType(for: attachment)
        return "data:\(mime);base64,\(attachment.imageData.base64EncodedString())"
    }

    // MARK: - Markdown Export

    /// Exports self-contained Markdown with all `attachment://<UUID>` image references
    /// converted to inline base64 data URIs, plus any orphan attachments appended at the end.
    public static func exportMarkdown(
        title: String,
        markdown: String,
        attachments: [BlockAttachment] = []
    ) -> String {
        let activeAttachments = activeAttachmentList(from: attachments)
        let attachmentMap = Dictionary(uniqueKeysWithValues: activeAttachments.map { ($0.id, $0) })

        var output = prependTitleIfNeeded(title: title, markdown: markdown)
        var referencedIDs = Set<UUID>()

        if let regex = inlineAttachmentRegex {
            let ns = output as NSString
            let matches = regex.matches(in: output, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                let mutable = NSMutableString(string: output)
                for match in matches.reversed() {
                    let caption = ns.substring(with: match.range(at: 1))
                    let uuidStr = ns.substring(with: match.range(at: 2))
                    if let uuid = UUID(uuidString: uuidStr), let att = attachmentMap[uuid] {
                        referencedIDs.insert(uuid)
                        let altText = caption.isEmpty ? att.fileName : caption
                        let replacement = "![\(altText)](\(dataURI(for: att)))"
                        mutable.replaceCharacters(in: match.range, with: replacement)
                    }
                }
                output = mutable as String
            }
        }

        let orphans = activeAttachments.filter { !referencedIDs.contains($0.id) }
        if !orphans.isEmpty {
            if !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !output.hasSuffix("\n") {
                output += "\n"
            }
            if !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                output += "\n"
            }
            let orphanLines = orphans.map { att in
                "![\(att.fileName)](\(dataURI(for: att)))"
            }
            output += orphanLines.joined(separator: "\n\n") + "\n"
        }

        return output
    }

    // MARK: - Plain Text Export

    /// Exports clean, readable plain text with Markdown syntax stripped.
    public static func exportPlainText(
        title: String,
        markdown: String,
        attachments: [BlockAttachment] = []
    ) -> String {
        let activeAttachments = activeAttachmentList(from: attachments)
        let attachmentMap = Dictionary(uniqueKeysWithValues: activeAttachments.map { ($0.id, $0) })
        let blocks = parseBlocks(from: markdown)

        var lines: [String] = []
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstIsMatchingH1: Bool = {
            if case .heading(level: 1, text: let h1) = blocks.first {
                return stripInlineToPlainText(h1).caseInsensitiveCompare(trimmedTitle) == .orderedSame
            }
            return false
        }()

        if !trimmedTitle.isEmpty && !firstIsMatchingH1 {
            lines.append(trimmedTitle)
            lines.append("")
        }

        var referencedIDs = Set<UUID>()
        appendPlainTextBlocks(
            blocks,
            indent: "",
            attachmentMap: attachmentMap,
            referencedIDs: &referencedIDs,
            into: &lines
        )

        let orphans = activeAttachments.filter { !referencedIDs.contains($0.id) }
        if !orphans.isEmpty {
            if let last = lines.last, !last.isEmpty {
                lines.append("")
            }
            for att in orphans {
                lines.append("[Imagem: \(att.fileName)]")
            }
        }

        // Collapse excessive trailing blank lines
        while lines.last == "" {
            lines.removeLast()
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - HTML Export

    /// Exports a standalone, self-contained HTML document with embedded CSS typography
    /// and base64-encoded note images.
    public static func exportHTML(
        title: String,
        markdown: String,
        attachments: [BlockAttachment] = []
    ) -> String {
        let activeAttachments = activeAttachmentList(from: attachments)
        let attachmentMap = Dictionary(uniqueKeysWithValues: activeAttachments.map { ($0.id, $0) })
        let blocks = parseBlocks(from: markdown)

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let pageTitle = trimmedTitle.isEmpty ? L10n.untitledNote : trimmedTitle

        let firstIsMatchingH1: Bool = {
            if case .heading(level: 1, text: let h1) = blocks.first {
                return stripInlineToPlainText(h1).caseInsensitiveCompare(trimmedTitle) == .orderedSame
            }
            return false
        }()

        var bodyParts: [String] = []
        if !trimmedTitle.isEmpty && !firstIsMatchingH1 {
            bodyParts.append("<h1 class=\"doc-title\">\(escapeHTML(trimmedTitle))</h1>")
        }

        var referencedIDs = Set<UUID>()
        bodyParts.append(renderHTMLBlocks(blocks, attachmentMap: attachmentMap, referencedIDs: &referencedIDs))

        let orphans = activeAttachments.filter { !referencedIDs.contains($0.id) }
        if !orphans.isEmpty {
            var gallery = "<section class=\"attached-images\">"
            gallery += "<h2>\(escapeHTML(L10n.attachmentsTitle))</h2>"
            for att in orphans {
                let alt = escapeHTML(att.fileName)
                gallery += """
                <figure class="note-image">
                  <img src="\(dataURI(for: att))" alt="\(alt)" />
                  <figcaption>\(alt)</figcaption>
                </figure>
                """
            }
            gallery += "</section>"
            bodyParts.append(gallery)
        }

        let bodyHTML = bodyParts.joined(separator: "\n")

        return """
        <!DOCTYPE html>
        <html lang="pt-BR">
        <head>
          <meta charset="UTF-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1.0" />
          <title>\(escapeHTML(pageTitle))</title>
          <style>
            :root {
              color-scheme: light;
              --text: #1c1e21;
              --muted: #656d76;
              --border: #e5e7eb;
              --surface: #f6f8fa;
              --accent: #2563eb;
            }
            * { box-sizing: border-box; }
            body {
              margin: 0;
              padding: 32px 20px 56px;
              background: #ffffff;
              color: var(--text);
              font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
              font-size: 15px;
              line-height: 1.65;
              -webkit-font-smoothing: antialiased;
            }
            main {
              max-width: 760px;
              margin: 0 auto;
            }
            h1, h2, h3 {
              line-height: 1.3;
              margin: 1.4em 0 0.55em;
              font-weight: 700;
              letter-spacing: -0.015em;
            }
            h1.doc-title {
              margin-top: 0;
              padding-bottom: 12px;
              border-bottom: 1px solid var(--border);
              font-size: 28px;
            }
            h1 { font-size: 24px; }
            h2 { font-size: 19px; }
            h3 { font-size: 16px; }
            p { margin: 0 0 0.85em; }
            a { color: var(--accent); text-decoration: none; }
            a:hover { text-decoration: underline; }
            .wikilink {
              color: var(--accent);
              background: rgba(37, 99, 235, 0.08);
              padding: 1px 6px;
              border-radius: 5px;
              font-weight: 500;
            }
            ul, ol { margin: 0 0 0.9em; padding-left: 1.5em; }
            li { margin: 0.25em 0; }
            ul.checklist { list-style: none; padding-left: 0; }
            ul.checklist li {
              display: flex;
              align-items: flex-start;
              gap: 8px;
              margin: 0.3em 0;
            }
            ul.checklist input[type="checkbox"] {
              margin-top: 4px;
              accent-color: var(--accent);
            }
            ul.checklist li.checked span {
              color: var(--muted);
              text-decoration: line-through;
            }
            code {
              font-family: ui-monospace, "SF Mono", Menlo, Monaco, Consolas, monospace;
              font-size: 0.9em;
              background: var(--surface);
              padding: 2px 5px;
              border-radius: 4px;
            }
            pre {
              background: var(--surface);
              border: 1px solid var(--border);
              border-radius: 8px;
              padding: 12px 14px;
              overflow-x: auto;
              margin: 0.9em 0;
            }
            pre code {
              background: transparent;
              padding: 0;
              font-size: 13px;
              line-height: 1.5;
            }
            blockquote {
              margin: 0.9em 0;
              padding: 4px 0 4px 14px;
              border-left: 3px solid var(--accent);
              color: var(--muted);
            }
            hr {
              border: none;
              border-top: 1px solid var(--border);
              margin: 1.4em 0;
            }
            details {
              margin: 0.9em 0;
              padding: 10px 14px;
              background: var(--surface);
              border: 1px solid var(--border);
              border-radius: 8px;
            }
            summary {
              cursor: pointer;
              font-weight: 600;
            }
            table {
              width: 100%;
              border-collapse: collapse;
              margin: 1em 0;
              font-size: 14px;
              border: 1px solid var(--border);
            }
            th, td {
              padding: 8px 12px;
              border: 1px solid var(--border);
              vertical-align: top;
            }
            thead th {
              background: var(--surface);
              font-weight: 600;
            }
            tbody tr:nth-child(even) {
              background: rgba(246, 248, 250, 0.55);
            }
            figure.note-image {
              margin: 1.1em 0;
              text-align: center;
            }
            figure.note-image img {
              max-width: 100%;
              height: auto;
              border-radius: 8px;
              border: 1px solid var(--border);
            }
            figure.note-image figcaption {
              margin-top: 6px;
              font-size: 12px;
              color: var(--muted);
            }
            .attached-images {
              margin-top: 2em;
              padding-top: 1em;
              border-top: 1px solid var(--border);
            }
            @media print {
              body { padding: 0; }
              figure.note-image { break-inside: avoid; }
              pre, blockquote, table { break-inside: avoid; }
            }
          </style>
        </head>
        <body>
          <main>
        \(bodyHTML)
          </main>
        </body>
        </html>
        """
    }

    // MARK: - PDF Export

    /// Renders a multi-page A4 PDF with clean typography and all embedded note images.
    public static func exportPDF(
        title: String,
        markdown: String,
        attachments: [BlockAttachment] = []
    ) -> Data {
        #if canImport(CoreGraphics) && canImport(CoreText) && canImport(ImageIO)
        let activeAttachments = activeAttachmentList(from: attachments)
        let attachmentMap = Dictionary(uniqueKeysWithValues: activeAttachments.map { ($0.id, $0) })
        let blocks = parseBlocks(from: markdown)

        let renderer = PDFNoteRenderer(
            title: title,
            blocks: blocks,
            activeAttachments: activeAttachments,
            attachmentMap: attachmentMap
        )
        return renderer.render()
        #else
        return Data()
        #endif
    }

    // MARK: - Structured Block Parser

    fileprivate enum ExportBlock: Equatable {
        case heading(level: Int, text: String)
        case paragraph(text: String)
        case checklist(isChecked: Bool, text: String)
        case bullet(text: String)
        case numbered(index: String, text: String)
        case codeBlock(language: String, code: String)
        case blockquote(text: String)
        case horizontalRule
        case image(attachmentID: UUID, caption: String)
        case dataImage(dataURI: String, caption: String)
        case toggleList(summary: String, body: [ExportBlock])
        case table(MarkdownTable)
    }

    private static let inlineAttachmentRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"!\[([^\]\n]*)\]\(attachment://([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})\)"#,
        options: [.caseInsensitive]
    )

    private static let dataImageLineRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^!\[([^\]\n]*)\]\((data:image/[^)\s]+)\)$"#,
        options: [.caseInsensitive]
    )

    private static let numberedListRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^(\d+)\.\s+(.+)$"#
    )

    private static func parseBlocks(from markdown: String) -> [ExportBlock] {
        guard !markdown.isEmpty else { return [] }
        let rawLines = markdown.components(separatedBy: .newlines)
        return parseBlocks(from: rawLines, range: 0..<rawLines.count)
    }

    private static func parseBlocks(from rawLines: [String], range: Range<Int>) -> [ExportBlock] {
        var result: [ExportBlock] = []
        var i = range.lowerBound

        while i < range.upperBound {
            let rawLine = rawLines[i]
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Fenced code block: ```lang ... ```
            if trimmed.hasPrefix("```") {
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < range.upperBound {
                    let candidate = rawLines[i]
                    if candidate.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        i += 1
                        break
                    }
                    codeLines.append(candidate)
                    i += 1
                }
                result.append(.codeBlock(language: language, code: codeLines.joined(separator: "\n")))
                continue
            }

            // Collapsible toggle block: <details> ... <summary>...</summary> ... </details>
            if isDetailsOpenTag(trimmed),
               let closeIdx = findMatchingDetailsClose(in: rawLines, openIndex: i, upperBound: range.upperBound) {
                var summaryText = ""
                var bodyStart = i + 1

                if let inlineSummary = parseSummaryTag(trimmed) {
                    summaryText = inlineSummary
                } else {
                    var probe = i + 1
                    while probe < closeIdx && rawLines[probe].trimmingCharacters(in: .whitespaces).isEmpty {
                        probe += 1
                    }
                    if probe < closeIdx,
                       let parsedSummary = parseSummaryTag(rawLines[probe].trimmingCharacters(in: .whitespaces)) {
                        summaryText = parsedSummary
                        bodyStart = probe + 1
                    }
                }

                let bodyBlocks = bodyStart < closeIdx
                    ? parseBlocks(from: rawLines, range: bodyStart..<closeIdx)
                    : []
                result.append(.toggleList(summary: summaryText, body: bodyBlocks))
                i = closeIdx + 1
                continue
            }

            // Horizontal rule: --- / *** / ___
            if isHorizontalRule(trimmed) {
                result.append(.horizontalRule)
                i += 1
                continue
            }

            // Standalone attachment image line: ![caption](attachment://<UUID>)
            if let (uuid, caption) = parseStandaloneAttachmentImage(trimmed) {
                result.append(.image(attachmentID: uuid, caption: caption))
                i += 1
                continue
            }

            // Standalone data URI image line: ![caption](data:image/...)
            if let (uri, caption) = parseStandaloneDataImage(trimmed) {
                result.append(.dataImage(dataURI: uri, caption: caption))
                i += 1
                continue
            }

            // Heading: #, ##, ###
            if let (level, body) = parseHeading(trimmed) {
                result.append(.heading(level: level, text: body))
                i += 1
                continue
            }

            // Checklist item: - [ ] / - [x]
            if let (checked, body) = parseChecklist(trimmed) {
                result.append(.checklist(isChecked: checked, text: body))
                i += 1
                continue
            }

            // Bullet item: - / * / •
            if let body = parseBullet(trimmed) {
                result.append(.bullet(text: body))
                i += 1
                continue
            }

            // Numbered list item: 1. text
            if let (num, body) = parseNumbered(trimmed) {
                result.append(.numbered(index: num, text: body))
                i += 1
                continue
            }

            // Blockquote: > text
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < range.upperBound {
                    let t = rawLines[i].trimmingCharacters(in: .whitespaces)
                    guard t.hasPrefix(">") else { break }
                    var stripped = String(t.dropFirst())
                    if stripped.hasPrefix(" ") { stripped.removeFirst() }
                    quoteLines.append(stripped)
                    i += 1
                }
                result.append(.blockquote(text: quoteLines.joined(separator: "\n")))
                continue
            }

            // Markdown pipe table: | Col A | Col B |
            if let (table, nextIndex) = MarkdownTableParser.parseTable(
                in: rawLines,
                startingAt: i,
                upperBound: range.upperBound
            ) {
                result.append(.table(table))
                i = nextIndex
                continue
            }

            // Regular paragraph (also splits out any inline attachment tokens embedded inside a line)
            result.append(contentsOf: splitParagraphWithInlineImages(rawLine))
            i += 1
        }

        return result
    }

    private static func splitParagraphWithInlineImages(_ line: String) -> [ExportBlock] {
        guard let regex = inlineAttachmentRegex else {
            return [.paragraph(text: line)]
        }
        let ns = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else {
            return [.paragraph(text: line)]
        }

        var blocks: [ExportBlock] = []
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                let before = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                    .trimmingCharacters(in: .whitespaces)
                if !before.isEmpty {
                    blocks.append(.paragraph(text: before))
                }
            }
            let caption = ns.substring(with: match.range(at: 1))
            let uuidStr = ns.substring(with: match.range(at: 2))
            if let uuid = UUID(uuidString: uuidStr) {
                blocks.append(.image(attachmentID: uuid, caption: caption))
            }
            cursor = NSMaxRange(match.range)
        }
        if cursor < ns.length {
            let after = ns.substring(from: cursor).trimmingCharacters(in: .whitespaces)
            if !after.isEmpty {
                blocks.append(.paragraph(text: after))
            }
        }
        return blocks
    }

    // MARK: - Line Matchers

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let stripped = trimmed.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        return stripped.allSatisfy { $0 == "-" }
            || stripped.allSatisfy { $0 == "*" }
            || stripped.allSatisfy { $0 == "_" }
    }

    private static func parseHeading(_ trimmed: String) -> (Int, String)? {
        if trimmed.hasPrefix("### ") { return (3, String(trimmed.dropFirst(4))) }
        if trimmed.hasPrefix("## ") { return (2, String(trimmed.dropFirst(3))) }
        if trimmed.hasPrefix("# ") { return (1, String(trimmed.dropFirst(2))) }
        return nil
    }

    private static func parseChecklist(_ trimmed: String) -> (Bool, String)? {
        let prefixes: [(String, Bool)] = [
            ("- [ ] ", false), ("- [x] ", true), ("- [X] ", true),
            ("* [ ] ", false), ("* [x] ", true), ("* [X] ", true),
            ("- [ ]", false), ("- [x]", true), ("- [X]", true)
        ]
        for (prefix, checked) in prefixes where trimmed.hasPrefix(prefix) {
            return (checked, String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private static func parseBullet(_ trimmed: String) -> String? {
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
            return String(trimmed.dropFirst(2))
        }
        return nil
    }

    private static func parseNumbered(_ trimmed: String) -> (String, String)? {
        guard let regex = numberedListRegex else { return nil }
        let ns = trimmed as NSString
        guard let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return (ns.substring(with: match.range(at: 1)), ns.substring(with: match.range(at: 2)))
    }

    private static func parseStandaloneAttachmentImage(_ trimmed: String) -> (UUID, String)? {
        guard let regex = inlineAttachmentRegex else { return nil }
        let ns = trimmed as NSString
        guard let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
              match.range.location == 0,
              match.range.length == ns.length else {
            return nil
        }
        let caption = ns.substring(with: match.range(at: 1))
        let uuidStr = ns.substring(with: match.range(at: 2))
        guard let uuid = UUID(uuidString: uuidStr) else { return nil }
        return (uuid, caption)
    }

    private static func parseStandaloneDataImage(_ trimmed: String) -> (String, String)? {
        guard let regex = dataImageLineRegex else { return nil }
        let ns = trimmed as NSString
        guard let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return (ns.substring(with: match.range(at: 2)), ns.substring(with: match.range(at: 1)))
    }

    private static func isDetailsOpenTag(_ trimmed: String) -> Bool {
        let lower = trimmed.lowercased()
        return lower == "<details>" || lower.hasPrefix("<details>") || (lower.hasPrefix("<details ") && lower.contains(">"))
    }

    private static func isDetailsCloseTag(_ trimmed: String) -> Bool {
        trimmed.lowercased() == "</details>"
    }

    private static func findMatchingDetailsClose(in rawLines: [String], openIndex: Int, upperBound: Int) -> Int? {
        var depth = 1
        var cursor = openIndex + 1
        while cursor < upperBound {
            let trimmed = rawLines[cursor].trimmingCharacters(in: .whitespaces)
            if isDetailsOpenTag(trimmed) {
                depth += 1
            } else if isDetailsCloseTag(trimmed) {
                depth -= 1
                if depth == 0 { return cursor }
            }
            cursor += 1
        }
        return nil
    }

    private static func parseSummaryTag(_ trimmed: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"<summary>(.*?)</summary>"#, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = trimmed as NSString
        guard let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Helpers

    private static func activeAttachmentList(from attachments: [BlockAttachment]) -> [BlockAttachment] {
        attachments.filter { $0.deletedAt == nil && !$0.imageData.isEmpty }
    }

    private static func prependTitleIfNeeded(title: String, markdown: String) -> String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTitle.isEmpty {
            return markdown
        }
        if markdown.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("# ") {
            return markdown
        }
        if markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "# \(trimmedTitle)\n"
        }
        return "# \(trimmedTitle)\n\n\(markdown)"
    }

    private static func sniffImageMimeType(from data: Data) -> String {
        let bytes = [UInt8](data.prefix(12))
        if bytes.count >= 4, bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 {
            return "image/png"
        }
        if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF {
            return "image/jpeg"
        }
        if bytes.count >= 4, bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x38 {
            return "image/gif"
        }
        if bytes.count >= 12,
           bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
            return "image/webp"
        }
        return "image/png"
    }

    // MARK: - Plain Text Rendering Helpers

    private static func appendPlainTextBlocks(
        _ blocks: [ExportBlock],
        indent: String,
        attachmentMap: [UUID: BlockAttachment],
        referencedIDs: inout Set<UUID>,
        into lines: inout [String]
    ) {
        for block in blocks {
            switch block {
            case .heading(_, let text):
                if let last = lines.last, !last.isEmpty { lines.append("") }
                lines.append("\(indent)\(stripInlineToPlainText(text))")
                lines.append("")
            case .paragraph(let text):
                lines.append("\(indent)\(stripInlineToPlainText(text))")
            case .checklist(let isChecked, let text):
                let box = isChecked ? "[x]" : "[ ]"
                lines.append("\(indent)\(box) \(stripInlineToPlainText(text))")
            case .bullet(let text):
                lines.append("\(indent)• \(stripInlineToPlainText(text))")
            case .numbered(let num, let text):
                lines.append("\(indent)\(num). \(stripInlineToPlainText(text))")
            case .codeBlock(_, let code):
                if let last = lines.last, !last.isEmpty { lines.append("") }
                for codeLine in code.components(separatedBy: .newlines) {
                    lines.append("\(indent)    \(codeLine)")
                }
                lines.append("")
            case .blockquote(let text):
                for qLine in text.components(separatedBy: .newlines) {
                    lines.append("\(indent)| \(stripInlineToPlainText(qLine))")
                }
            case .horizontalRule:
                lines.append("\(indent)────────────────────")
            case .image(let attachmentID, let caption):
                referencedIDs.insert(attachmentID)
                let label = !caption.isEmpty ? caption : (attachmentMap[attachmentID]?.fileName ?? "Imagem")
                lines.append("\(indent)[Imagem: \(label)]")
            case .dataImage(_, let caption):
                let label = caption.isEmpty ? "Imagem" : caption
                lines.append("\(indent)[Imagem: \(label)]")
            case .toggleList(let summary, let body):
                lines.append("\(indent)▸ \(stripInlineToPlainText(summary))")
                appendPlainTextBlocks(
                    body,
                    indent: indent + "  ",
                    attachmentMap: attachmentMap,
                    referencedIDs: &referencedIDs,
                    into: &lines
                )
            case .table(let table):
                let plainTable = MarkdownTable(
                    headers: table.headers.map(stripInlineToPlainText),
                    alignments: table.alignments,
                    rows: table.rows.map { $0.map(stripInlineToPlainText) }
                )
                if let last = lines.last, !last.isEmpty { lines.append("") }
                for tableLine in MarkdownTableFormatter.formatTable(plainTable).components(separatedBy: .newlines) {
                    lines.append("\(indent)\(tableLine)")
                }
                lines.append("")
            }
        }
    }

    fileprivate static func stripInlineToPlainText(_ text: String) -> String {
        var out = text
        // [label](url) -> label (url)
        if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\((https?://[^\s\)]+)\)"#) {
            let range = NSRange(out.startIndex..<out.endIndex, in: out)
            out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "$1 ($2)")
        }
        // [[WikiLink]] -> WikiLink
        if let regex = try? NSRegularExpression(pattern: #"\[\[([^\]]+)\]\]"#) {
            let range = NSRange(out.startIndex..<out.endIndex, in: out)
            out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "$1")
        }
        out = out
            .replacingOccurrences(of: "***", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "~~", with: "")
            .replacingOccurrences(of: "`", with: "")
        // Strip paired single *italic* without eating standalone asterisks
        if let regex = try? NSRegularExpression(pattern: #"(?<!\*)\*([^*\n]+)\*(?!\*)"#) {
            let range = NSRange(out.startIndex..<out.endIndex, in: out)
            out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "$1")
        }
        return out
    }

    // MARK: - HTML Rendering Helpers

    private static func renderHTMLBlocks(
        _ blocks: [ExportBlock],
        attachmentMap: [UUID: BlockAttachment],
        referencedIDs: inout Set<UUID>
    ) -> String {
        var html: [String] = []
        var i = 0
        while i < blocks.count {
            switch blocks[i] {
            case .heading(let level, let text):
                let tag = "h\(max(1, min(3, level)))"
                html.append("<\(tag)>\(renderInlineHTML(text))</\(tag)>")
                i += 1

            case .paragraph(let text):
                html.append("<p>\(renderInlineHTML(text))</p>")
                i += 1

            case .checklist:
                var items: [String] = []
                while i < blocks.count, case .checklist(let checked, let text) = blocks[i] {
                    let cls = checked ? " class=\"checked\"" : ""
                    let checkedAttr = checked ? " checked" : ""
                    items.append("<li\(cls)><input type=\"checkbox\" disabled\(checkedAttr) /><span>\(renderInlineHTML(text))</span></li>")
                    i += 1
                }
                html.append("<ul class=\"checklist\">\n\(items.joined(separator: "\n"))\n</ul>")

            case .bullet:
                var items: [String] = []
                while i < blocks.count, case .bullet(let text) = blocks[i] {
                    items.append("<li>\(renderInlineHTML(text))</li>")
                    i += 1
                }
                html.append("<ul>\n\(items.joined(separator: "\n"))\n</ul>")

            case .numbered:
                var items: [String] = []
                while i < blocks.count, case .numbered(_, let text) = blocks[i] {
                    items.append("<li>\(renderInlineHTML(text))</li>")
                    i += 1
                }
                html.append("<ol>\n\(items.joined(separator: "\n"))\n</ol>")

            case .codeBlock(let lang, let code):
                let langAttr = lang.isEmpty ? "" : " class=\"language-\(escapeHTML(lang))\""
                html.append("<pre><code\(langAttr)>\(escapeHTML(code))</code></pre>")
                i += 1

            case .blockquote(let text):
                let inner = text.components(separatedBy: .newlines)
                    .map { renderInlineHTML($0) }
                    .joined(separator: "<br />")
                html.append("<blockquote><p>\(inner)</p></blockquote>")
                i += 1

            case .horizontalRule:
                html.append("<hr />")
                i += 1

            case .image(let attachmentID, let caption):
                referencedIDs.insert(attachmentID)
                if let att = attachmentMap[attachmentID] {
                    let alt = escapeHTML(caption.isEmpty ? att.fileName : caption)
                    let figcaption = caption.isEmpty ? "" : "<figcaption>\(escapeHTML(caption))</figcaption>"
                    html.append("<figure class=\"note-image\"><img src=\"\(dataURI(for: att))\" alt=\"\(alt)\" />\(figcaption)</figure>")
                } else {
                    let fallback = escapeHTML(caption.isEmpty ? "Imagem indisponível" : caption)
                    html.append("<p><em>[\(fallback)]</em></p>")
                }
                i += 1

            case .dataImage(let uri, let caption):
                let alt = escapeHTML(caption.isEmpty ? "Imagem" : caption)
                let figcaption = caption.isEmpty ? "" : "<figcaption>\(escapeHTML(caption))</figcaption>"
                html.append("<figure class=\"note-image\"><img src=\"\(escapeHTML(uri))\" alt=\"\(alt)\" />\(figcaption)</figure>")
                i += 1

            case .toggleList(let summary, let body):
                let innerHTML = renderHTMLBlocks(body, attachmentMap: attachmentMap, referencedIDs: &referencedIDs)
                html.append("<details open><summary>\(renderInlineHTML(summary))</summary>\n\(innerHTML)\n</details>")
                i += 1

            case .table(let table):
                html.append(renderHTMLTable(table))
                i += 1
            }
        }
        return html.joined(separator: "\n")
    }

    private static func htmlTextAlign(for alignment: MarkdownTableAlignment) -> String {
        switch alignment {
        case .leading: return "left"
        case .center: return "center"
        case .trailing: return "right"
        }
    }

    private static func renderHTMLTable(_ table: MarkdownTable) -> String {
        guard table.columnCount > 0 else { return "" }
        var parts: [String] = ["<table>", "<thead>", "<tr>"]
        for col in 0..<table.columnCount {
            let align = col < table.alignments.count ? htmlTextAlign(for: table.alignments[col]) : "left"
            parts.append("<th style=\"text-align: \(align);\">\(renderInlineHTML(table.headers[col]))</th>")
        }
        parts.append("</tr>")
        parts.append("</thead>")
        parts.append("<tbody>")
        for row in table.rows {
            parts.append("<tr>")
            for col in 0..<table.columnCount {
                let align = col < table.alignments.count ? htmlTextAlign(for: table.alignments[col]) : "left"
                let cell = col < row.count ? row[col] : ""
                parts.append("<td style=\"text-align: \(align);\">\(renderInlineHTML(cell))</td>")
            }
            parts.append("</tr>")
        }
        parts.append("</tbody>")
        parts.append("</table>")
        return parts.joined(separator: "\n")
    }

    private static func escapeHTML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private static func renderInlineHTML(_ text: String) -> String {
        let spans = parseInlineSpans(text)
        return spans.map { span in
            switch span {
            case .plain(let s):
                return escapeHTML(s)
            case .bold(let s):
                return "<strong>\(escapeHTML(s))</strong>"
            case .italic(let s):
                return "<em>\(escapeHTML(s))</em>"
            case .boldItalic(let s):
                return "<strong><em>\(escapeHTML(s))</em></strong>"
            case .code(let s):
                return "<code>\(escapeHTML(s))</code>"
            case .strikethrough(let s):
                return "<del>\(escapeHTML(s))</del>"
            case .link(let label, let url):
                return "<a href=\"\(escapeHTML(url))\" target=\"_blank\" rel=\"noopener noreferrer\">\(escapeHTML(label))</a>"
            case .wikiLink(let target):
                return "<span class=\"wikilink\">\(escapeHTML(target))</span>"
            }
        }.joined()
    }

    // MARK: - Inline Span Parser (shared by HTML and PDF)

    fileprivate enum InlineSpan: Equatable {
        case plain(String)
        case bold(String)
        case italic(String)
        case boldItalic(String)
        case code(String)
        case strikethrough(String)
        case link(label: String, url: String)
        case wikiLink(String)
    }

    private static let inlineTokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"`([^`\n]+)`|\[([^\]\n]+)\]\((https?://[^\s\)]+)\)|\[\[([^\]\n]+)\]\]|\*\*\*([^*\n]+)\*\*\*|\*\*([^*\n]+)\*\*|~~([^~\n]+)~~|(?<!\*)\*([^*\n]+)\*(?!\*)"#
    )

    fileprivate static func parseInlineSpans(_ text: String) -> [InlineSpan] {
        guard let regex = inlineTokenRegex, !text.isEmpty else {
            return text.isEmpty ? [] : [.plain(text)]
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [.plain(text)] }

        var spans: [InlineSpan] = []
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                spans.append(.plain(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))))
            }
            if match.range(at: 1).location != NSNotFound {
                spans.append(.code(ns.substring(with: match.range(at: 1))))
            } else if match.range(at: 2).location != NSNotFound, match.range(at: 3).location != NSNotFound {
                spans.append(.link(label: ns.substring(with: match.range(at: 2)), url: ns.substring(with: match.range(at: 3))))
            } else if match.range(at: 4).location != NSNotFound {
                spans.append(.wikiLink(ns.substring(with: match.range(at: 4))))
            } else if match.range(at: 5).location != NSNotFound {
                spans.append(.boldItalic(ns.substring(with: match.range(at: 5))))
            } else if match.range(at: 6).location != NSNotFound {
                spans.append(.bold(ns.substring(with: match.range(at: 6))))
            } else if match.range(at: 7).location != NSNotFound {
                spans.append(.strikethrough(ns.substring(with: match.range(at: 7))))
            } else if match.range(at: 8).location != NSNotFound {
                spans.append(.italic(ns.substring(with: match.range(at: 8))))
            }
            cursor = NSMaxRange(match.range)
        }

        if cursor < ns.length {
            spans.append(.plain(ns.substring(from: cursor)))
        }
        return spans
    }
}

// MARK: - CoreGraphics + CoreText Multi-Page PDF Renderer (macOS & iOS)

#if canImport(CoreGraphics) && canImport(CoreText) && canImport(ImageIO)
private final class PDFNoteRenderer {
    // A4 page dimensions in PDF points (72 DPI)
    private let pageWidth: CGFloat = 595.2
    private let pageHeight: CGFloat = 841.8
    private let marginLeft: CGFloat = 50
    private let marginRight: CGFloat = 50
    private let marginTop: CGFloat = 52
    private let marginBottom: CGFloat = 54

    private var contentWidth: CGFloat { pageWidth - marginLeft - marginRight }
    private var usableHeight: CGFloat { pageHeight - marginTop - marginBottom }

    private let title: String
    private let blocks: [NoteExportEngine.ExportBlock]
    private let activeAttachments: [BlockAttachment]
    private let attachmentMap: [UUID: BlockAttachment]

    private var context: CGContext?
    private var cursorY: CGFloat = 0 // Distance from top of page (increases downward)
    private var pageNumber: Int = 0
    private var referencedAttachmentIDs = Set<UUID>()

    // Colors
    private let textColor = CGColor(red: 0.11, green: 0.12, blue: 0.13, alpha: 1.0)
    private let mutedColor = CGColor(red: 0.42, green: 0.45, blue: 0.49, alpha: 1.0)
    private let accentColor = CGColor(red: 0.15, green: 0.39, blue: 0.92, alpha: 1.0)
    private let hairlineColor = CGColor(red: 0.87, green: 0.89, blue: 0.91, alpha: 1.0)
    private let codeFillColor = CGColor(red: 0.96, green: 0.97, blue: 0.98, alpha: 1.0)
    private let codeBorderColor = CGColor(red: 0.88, green: 0.90, blue: 0.92, alpha: 1.0)
    private let tableStripeColor = CGColor(red: 0.985, green: 0.988, blue: 0.992, alpha: 1.0)
    private let whiteColor = CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)

    // Fonts
    private let bodyFont = CTFontCreateWithName("HelveticaNeue" as CFString, 11.0, nil)
    private let boldFont = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 11.0, nil)
    private let italicFont = CTFontCreateWithName("HelveticaNeue-Italic" as CFString, 11.0, nil)
    private let boldItalicFont = CTFontCreateWithName("HelveticaNeue-BoldItalic" as CFString, 11.0, nil)
    private let tableHeaderFont = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 10.0, nil)
    private let tableBodyFont = CTFontCreateWithName("HelveticaNeue" as CFString, 10.0, nil)
    private let codeFont = CTFontCreateWithName("Menlo-Regular" as CFString, 9.5, nil)
    private let inlineCodeFont = CTFontCreateWithName("Menlo-Regular" as CFString, 10.0, nil)
    private let captionFont = CTFontCreateWithName("HelveticaNeue-Italic" as CFString, 9.5, nil)
    private let footerFont = CTFontCreateWithName("HelveticaNeue" as CFString, 8.5, nil)

    private let titleFont = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 22.0, nil)
    private let h1Font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 18.0, nil)
    private let h2Font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 14.5, nil)
    private let h3Font = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, 12.5, nil)

    init(
        title: String,
        blocks: [NoteExportEngine.ExportBlock],
        activeAttachments: [BlockAttachment],
        attachmentMap: [UUID: BlockAttachment]
    ) {
        self.title = title
        self.blocks = blocks
        self.activeAttachments = activeAttachments
        self.attachmentMap = attachmentMap
    }

    func render() -> Data {
        let pdfData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let metadata: [CFString: Any] = [
            kCGPDFContextTitle: trimmedTitle.isEmpty ? L10n.untitledNote : trimmedTitle,
            kCGPDFContextCreator: L10n.appName
        ]

        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, metadata as CFDictionary) else {
            return Data()
        }
        self.context = ctx

        beginNewPage()

        // Document title header (unless the first block is already an identical H1)
        let firstIsMatchingH1: Bool = {
            if case .heading(level: 1, text: let h1) = blocks.first {
                return NoteExportEngine.stripInlineToPlainText(h1).caseInsensitiveCompare(trimmedTitle) == .orderedSame
            }
            return false
        }()

        if !trimmedTitle.isEmpty && !firstIsMatchingH1 {
            let attr = attributedPlain(trimmedTitle, font: titleFont, color: textColor, lineSpacing: 4)
            drawAttributedText(attr, indent: 0, spacingAfter: 8)
            drawHorizontalRule(spacingBefore: 0, spacingAfter: 14)
        }

        renderBlocks(blocks, indent: 0)

        // Append any attachments that were not referenced inline
        let orphans = activeAttachments.filter { !referencedAttachmentIDs.contains($0.id) }
        if !orphans.isEmpty {
            cursorY += 10
            drawHorizontalRule(spacingBefore: 4, spacingAfter: 10)
            let headingAttr = attributedPlain(L10n.attachmentsTitle, font: h2Font, color: textColor, lineSpacing: 3)
            drawAttributedText(headingAttr, indent: 0, spacingAfter: 8)
            for att in orphans {
                drawImageData(att.imageData, caption: att.fileName, indent: 0)
            }
        }

        endCurrentPage()
        ctx.closePDF()
        return pdfData as Data
    }

    // MARK: - Pagination

    private var remainingHeight: CGFloat {
        (pageHeight - marginBottom) - cursorY
    }

    private func beginNewPage() {
        guard let ctx = context else { return }
        ctx.beginPDFPage(nil)
        pageNumber += 1
        cursorY = marginTop
    }

    private func endCurrentPage() {
        guard let ctx = context else { return }
        // Draw subtle page number footer
        let footerText = "\(pageNumber)"
        let attr = attributedPlain(footerText, font: footerFont, color: mutedColor, lineSpacing: 0)
        let line = CTLineCreateWithAttributedString(attr)
        let bounds = CTLineGetBoundsWithOptions(line, [])
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: (pageWidth - bounds.width) * 0.5, y: 24)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
        ctx.endPDFPage()
    }

    private func startNextPage() {
        endCurrentPage()
        beginNewPage()
    }

    private func ensureSpace(_ needed: CGFloat) {
        if needed > remainingHeight && cursorY > marginTop + 1 {
            startNextPage()
        }
    }

    // MARK: - Block Rendering

    private func renderBlocks(_ blocks: [NoteExportEngine.ExportBlock], indent: CGFloat) {
        for block in blocks {
            switch block {
            case .heading(let level, let text):
                let font: CTFont = switch level {
                case 1: h1Font
                case 2: h2Font
                default: h3Font
                }
                let spacingBefore: CGFloat = cursorY > marginTop + 4 ? (level == 1 ? 14 : 10) : 0
                cursorY += spacingBefore
                let attr = attributedInline(text, baseFont: font, baseColor: textColor, lineSpacing: 3.5)
                drawAttributedText(attr, indent: indent, spacingAfter: 6)

            case .paragraph(let text):
                let attr = attributedInline(text, baseFont: bodyFont, baseColor: textColor, lineSpacing: 4.5)
                drawAttributedText(attr, indent: indent, spacingAfter: 7)

            case .checklist(let isChecked, let text):
                drawChecklistItem(isChecked: isChecked, text: text, indent: indent)

            case .bullet(let text):
                drawBulletItem(marker: "•", text: text, indent: indent)

            case .numbered(let index, let text):
                drawBulletItem(marker: "\(index).", text: text, indent: indent)

            case .codeBlock(_, let code):
                drawCodeBlock(code, indent: indent)

            case .blockquote(let text):
                drawBlockquote(text, indent: indent)

            case .horizontalRule:
                drawHorizontalRule(spacingBefore: 8, spacingAfter: 10)

            case .image(let attachmentID, let caption):
                referencedAttachmentIDs.insert(attachmentID)
                if let att = attachmentMap[attachmentID] {
                    drawImageData(att.imageData, caption: caption, indent: indent)
                } else {
                    let placeholder = caption.isEmpty ? "[Imagem indisponível]" : "[Imagem: \(caption)]"
                    let attr = attributedPlain(placeholder, font: captionFont, color: mutedColor, lineSpacing: 3)
                    drawAttributedText(attr, indent: indent, spacingAfter: 6)
                }

            case .dataImage(let uri, let caption):
                if let decoded = decodeDataURI(uri) {
                    drawImageData(decoded, caption: caption, indent: indent)
                } else {
                    let placeholder = caption.isEmpty ? "[Imagem]" : "[Imagem: \(caption)]"
                    let attr = attributedPlain(placeholder, font: captionFont, color: mutedColor, lineSpacing: 3)
                    drawAttributedText(attr, indent: indent, spacingAfter: 6)
                }

            case .toggleList(let summary, let body):
                let summaryAttr = attributedInline("▾ \(summary)", baseFont: boldFont, baseColor: textColor, lineSpacing: 3.5)
                drawAttributedText(summaryAttr, indent: indent, spacingAfter: 4)
                renderBlocks(body, indent: indent + 16)
                cursorY += 4

            case .table(let table):
                drawTable(table, indent: indent)
            }
        }
    }

    // MARK: - Primitives

    private func drawChecklistItem(isChecked: Bool, text: String, indent: CGFloat) {
        let boxSize: CGFloat = 10.5
        let textIndent = indent + boxSize + 8
        let color = isChecked ? mutedColor : textColor
        let attr = attributedInline(text, baseFont: bodyFont, baseColor: color, lineSpacing: 4)

        // Ensure at least first line fits
        ensureSpace(18)

        let boxX = marginLeft + indent
        let boxTopY = cursorY + 2
        let boxPDFRect = CGRect(
            x: boxX,
            y: pageHeight - boxTopY - boxSize,
            width: boxSize,
            height: boxSize
        )

        if let ctx = context {
            ctx.saveGState()
            let path = CGPath(roundedRect: boxPDFRect, cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
            if isChecked {
                ctx.setFillColor(accentColor)
                ctx.addPath(path)
                ctx.fillPath()

                // Draw white checkmark
                ctx.setStrokeColor(whiteColor)
                ctx.setLineWidth(1.5)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.move(to: CGPoint(x: boxPDFRect.minX + 2.5, y: boxPDFRect.midY))
                ctx.addLine(to: CGPoint(x: boxPDFRect.minX + 4.5, y: boxPDFRect.minY + 2.8))
                ctx.addLine(to: CGPoint(x: boxPDFRect.maxX - 2.3, y: boxPDFRect.maxY - 2.8))
                ctx.strokePath()
            } else {
                ctx.setStrokeColor(mutedColor)
                ctx.setLineWidth(1.0)
                ctx.addPath(path)
                ctx.strokePath()
            }
            ctx.restoreGState()
        }

        drawAttributedText(attr, indent: textIndent, spacingAfter: 4.5)
    }

    private func drawBulletItem(marker: String, text: String, indent: CGFloat) {
        let markerWidth: CGFloat = max(14, CGFloat(marker.count) * 7 + 4)
        let textIndent = indent + markerWidth
        let attr = attributedInline(text, baseFont: bodyFont, baseColor: textColor, lineSpacing: 4)

        ensureSpace(18)

        if let ctx = context {
            let markerAttr = attributedPlain(marker, font: bodyFont, color: mutedColor, lineSpacing: 0)
            let line = CTLineCreateWithAttributedString(markerAttr)
            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.textPosition = CGPoint(x: marginLeft + indent, y: pageHeight - cursorY - 10.5)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }

        drawAttributedText(attr, indent: textIndent, spacingAfter: 4.5)
    }

    private func drawCodeBlock(_ code: String, indent: CGFloat) {
        let paddingX: CGFloat = 10
        let paddingY: CGFloat = 8
        let blockWidth = max(80, contentWidth - indent)
        let innerWidth = max(40, blockWidth - paddingX * 2)
        let attr = attributedPlain(code.isEmpty ? " " : code, font: codeFont, color: textColor, lineSpacing: 3.5)

        let totalTextHeight = measureHeight(of: attr, width: innerWidth)
        let boxHeight = totalTextHeight + paddingY * 2

        if boxHeight <= usableHeight {
            ensureSpace(boxHeight + 8)
            if let ctx = context {
                let rect = CGRect(
                    x: marginLeft + indent,
                    y: pageHeight - cursorY - boxHeight,
                    width: blockWidth,
                    height: boxHeight
                )
                ctx.saveGState()
                let path = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
                ctx.setFillColor(codeFillColor)
                ctx.addPath(path)
                ctx.fillPath()
                ctx.setStrokeColor(codeBorderColor)
                ctx.setLineWidth(0.75)
                ctx.addPath(path)
                ctx.strokePath()
                ctx.restoreGState()
            }
            cursorY += paddingY
            drawAttributedText(attr, indent: indent + paddingX, maxWidth: innerWidth, spacingAfter: paddingY + 8)
        } else {
            // Very long code block: paginate line-by-line cleanly
            drawAttributedText(attr, indent: indent + paddingX, maxWidth: innerWidth, spacingAfter: 8)
        }
    }

    private func ctAlignment(for alignment: MarkdownTableAlignment) -> CTTextAlignment {
        switch alignment {
        case .leading: return .left
        case .center: return .center
        case .trailing: return .right
        }
    }

    private func drawTable(_ table: MarkdownTable, indent: CGFloat) {
        let colCount = table.columnCount
        guard colCount > 0 else { return }

        let tableX = marginLeft + indent
        let tableWidth = max(80, contentWidth - indent)
        let colWidth = tableWidth / CGFloat(colCount)
        let colWidths = Array(repeating: colWidth, count: colCount)

        cursorY += 4

        // Draw header row
        drawTableRow(
            cells: table.headers,
            alignments: table.alignments,
            isHeader: true,
            isStriped: false,
            colWidths: colWidths,
            tableX: tableX,
            tableWidth: tableWidth
        )

        // Draw body rows
        for (rowIdx, row) in table.rows.enumerated() {
            let pageBefore = pageNumber
            let needed = measureTableRowHeight(
                cells: row,
                alignments: table.alignments,
                isHeader: false,
                colWidths: colWidths
            )
            if needed + 2 > remainingHeight && cursorY > marginTop + 1 {
                startNextPage()
                if pageNumber != pageBefore {
                    // Repeat header row cleanly on the new page
                    drawTableRow(
                        cells: table.headers,
                        alignments: table.alignments,
                        isHeader: true,
                        isStriped: false,
                        colWidths: colWidths,
                        tableX: tableX,
                        tableWidth: tableWidth
                    )
                }
            }

            drawTableRow(
                cells: row,
                alignments: table.alignments,
                isHeader: false,
                isStriped: rowIdx % 2 == 1,
                colWidths: colWidths,
                tableX: tableX,
                tableWidth: tableWidth
            )
        }

        cursorY += 10
    }

    private func measureTableRowHeight(
        cells: [String],
        alignments: [MarkdownTableAlignment],
        isHeader: Bool,
        colWidths: [CGFloat]
    ) -> CGFloat {
        let padX: CGFloat = 6
        let padY: CGFloat = 5
        let baseFont = isHeader ? tableHeaderFont : tableBodyFont
        var maxTextHeight: CGFloat = 12
        for col in 0..<colWidths.count {
            let cellText = col < cells.count ? cells[col] : ""
            let align = col < alignments.count ? ctAlignment(for: alignments[col]) : .left
            let attr = attributedInline(cellText.isEmpty ? " " : cellText, baseFont: baseFont, baseColor: textColor, lineSpacing: 3, alignment: align)
            let innerW = max(16, colWidths[col] - padX * 2)
            maxTextHeight = max(maxTextHeight, measureHeight(of: attr, width: innerW))
        }
        return max(maxTextHeight + padY * 2, isHeader ? 22 : 20)
    }

    private func drawTableRow(
        cells: [String],
        alignments: [MarkdownTableAlignment],
        isHeader: Bool,
        isStriped: Bool,
        colWidths: [CGFloat],
        tableX: CGFloat,
        tableWidth: CGFloat
    ) {
        let padX: CGFloat = 6
        let padY: CGFloat = 5
        let baseFont = isHeader ? tableHeaderFont : tableBodyFont

        var cellAttrs: [NSAttributedString] = []
        var cellTextHeights: [CGFloat] = []
        var maxTextHeight: CGFloat = 12

        for col in 0..<colWidths.count {
            let cellText = col < cells.count ? cells[col] : ""
            let align = col < alignments.count ? ctAlignment(for: alignments[col]) : .left
            let attr = attributedInline(cellText.isEmpty ? " " : cellText, baseFont: baseFont, baseColor: textColor, lineSpacing: 3, alignment: align)
            let innerW = max(16, colWidths[col] - padX * 2)
            let h = measureHeight(of: attr, width: innerW)
            cellAttrs.append(attr)
            cellTextHeights.append(h)
            maxTextHeight = max(maxTextHeight, h)
        }

        let rowHeight = max(maxTextHeight + padY * 2, isHeader ? 22 : 20)
        ensureSpace(rowHeight + 2)

        let rowBottomY = pageHeight - cursorY - rowHeight
        let rowRect = CGRect(x: tableX, y: rowBottomY, width: tableWidth, height: rowHeight)

        if let ctx = context {
            // Background fill for header or alternating body row
            if isHeader || isStriped {
                ctx.saveGState()
                ctx.setFillColor(isHeader ? codeFillColor : tableStripeColor)
                ctx.fill(rowRect)
                ctx.restoreGState()
            }

            // Outer border & vertical column dividers
            ctx.saveGState()
            ctx.setStrokeColor(codeBorderColor)
            ctx.setLineWidth(0.6)
            ctx.stroke(rowRect)

            var dividerX = tableX
            for col in 0..<(colWidths.count - 1) {
                dividerX += colWidths[col]
                ctx.move(to: CGPoint(x: dividerX, y: rowBottomY))
                ctx.addLine(to: CGPoint(x: dividerX, y: rowBottomY + rowHeight))
            }
            ctx.strokePath()
            ctx.restoreGState()

            // Draw cell text
            var cellX = tableX
            for col in 0..<colWidths.count {
                let innerW = max(16, colWidths[col] - padX * 2)
                let textH = cellTextHeights[col]
                let cellRect = CGRect(
                    x: cellX + padX,
                    y: pageHeight - (cursorY + padY) - textH,
                    width: innerW,
                    height: textH
                )
                let framesetter = CTFramesetterCreateWithAttributedString(cellAttrs[col])
                let path = CGPath(rect: cellRect, transform: nil)
                let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: cellAttrs[col].length), path, nil)
                ctx.saveGState()
                ctx.textMatrix = .identity
                CTFrameDraw(frame, ctx)
                ctx.restoreGState()
                cellX += colWidths[col]
            }
        }

        cursorY += rowHeight
    }

    private func drawBlockquote(_ text: String, indent: CGFloat) {
        let barOffset: CGFloat = indent
        let textIndent = indent + 12
        let attr = attributedInline(text, baseFont: italicFont, baseColor: mutedColor, lineSpacing: 4)
        let width = max(60, contentWidth - textIndent)
        let height = measureHeight(of: attr, width: width)

        if height <= usableHeight {
            ensureSpace(height + 6)
            if let ctx = context {
                ctx.saveGState()
                ctx.setFillColor(accentColor)
                let barRect = CGRect(
                    x: marginLeft + barOffset,
                    y: pageHeight - cursorY - height,
                    width: 2.5,
                    height: max(12, height)
                )
                ctx.fill(barRect)
                ctx.restoreGState()
            }
        }
        drawAttributedText(attr, indent: textIndent, spacingAfter: 8)
    }

    private func drawHorizontalRule(spacingBefore: CGFloat, spacingAfter: CGFloat) {
        cursorY += spacingBefore
        ensureSpace(6)
        if let ctx = context {
            let y = pageHeight - cursorY
            ctx.saveGState()
            ctx.setStrokeColor(hairlineColor)
            ctx.setLineWidth(0.75)
            ctx.move(to: CGPoint(x: marginLeft, y: y))
            ctx.addLine(to: CGPoint(x: pageWidth - marginRight, y: y))
            ctx.strokePath()
            ctx.restoreGState()
        }
        cursorY += spacingAfter
    }

    private func drawImageData(_ data: Data, caption: String, indent: CGFloat) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            let fallback = caption.isEmpty ? "[Imagem]" : "[Imagem: \(caption)]"
            let attr = attributedPlain(fallback, font: captionFont, color: mutedColor, lineSpacing: 3)
            drawAttributedText(attr, indent: indent, spacingAfter: 6)
            return
        }

        let pixelW = max(1, CGFloat(cgImage.width))
        let pixelH = max(1, CGFloat(cgImage.height))
        let availableW = max(80, contentWidth - indent)
        let captionHeight: CGFloat = caption.isEmpty ? 0 : 18
        let maxImageH = min(380, usableHeight - captionHeight - 16)

        let scale = min(availableW / pixelW, maxImageH / pixelH, 1.0)
        // Ensure small images still have sensible point size, while huge retina screenshots scale down cleanly
        let drawW = pixelW * scale
        let drawH = pixelH * scale
        let totalNeeded = drawH + captionHeight + 14

        ensureSpace(totalNeeded)

        let drawX = marginLeft + indent + (availableW - drawW) * 0.5
        let drawY = pageHeight - cursorY - drawH
        let imageRect = CGRect(x: drawX, y: drawY, width: drawW, height: drawH)

        if let ctx = context {
            ctx.saveGState()
            let clipPath = CGPath(roundedRect: imageRect, cornerWidth: 5, cornerHeight: 5, transform: nil)
            ctx.addPath(clipPath)
            ctx.clip()
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: imageRect)
            ctx.restoreGState()

            // Subtle hairline border around the image
            ctx.saveGState()
            ctx.setStrokeColor(hairlineColor)
            ctx.setLineWidth(0.6)
            ctx.addPath(clipPath)
            ctx.strokePath()
            ctx.restoreGState()
        }

        cursorY += drawH + 5

        if !caption.isEmpty {
            let capAttr = attributedPlain(caption, font: captionFont, color: mutedColor, lineSpacing: 2, alignment: .center)
            drawAttributedText(capAttr, indent: indent, spacingAfter: 10)
        } else {
            cursorY += 8
        }
    }

    // MARK: - CoreText Flow & Measurement

    private func drawAttributedText(
        _ attr: NSAttributedString,
        indent: CGFloat,
        maxWidth: CGFloat? = nil,
        spacingAfter: CGFloat
    ) {
        guard attr.length > 0, let ctx = context else { return }
        let width = maxWidth ?? max(60, contentWidth - indent)
        let framesetter = CTFramesetterCreateWithAttributedString(attr)

        var currentIndex = 0
        let totalLength = attr.length

        while currentIndex < totalLength {
            if remainingHeight < 16 {
                startNextPage()
            }

            let availableH = remainingHeight
            let fitRange = CFRange(location: currentIndex, length: 0)
            var visibleRange = CFRange(location: 0, length: 0)
            let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
                framesetter,
                fitRange,
                nil,
                CGSize(width: width, height: availableH),
                &visibleRange
            )

            if visibleRange.length == 0 {
                if cursorY > marginTop + 1 {
                    startNextPage()
                    continue
                } else {
                    break
                }
            }

            let drawHeight = ceil(suggested.height) + 1
            let rect = CGRect(
                x: marginLeft + indent,
                y: pageHeight - cursorY - drawHeight,
                width: width,
                height: drawHeight
            )
            let path = CGPath(rect: rect, transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: currentIndex, length: visibleRange.length), path, nil)

            ctx.saveGState()
            ctx.textMatrix = .identity
            CTFrameDraw(frame, ctx)
            ctx.restoreGState()

            cursorY += drawHeight
            currentIndex += visibleRange.length

            if currentIndex < totalLength {
                startNextPage()
            }
        }

        cursorY += spacingAfter
    }

    private func measureHeight(of attr: NSAttributedString, width: CGFloat) -> CGFloat {
        guard attr.length > 0 else { return 0 }
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        let size = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: attr.length),
            nil,
            CGSize(width: width, height: .greatestFiniteMagnitude),
            nil
        )
        return ceil(size.height) + 1
    }

    // MARK: - Attributed String Builders

    private func makeParagraphStyle(lineSpacing: CGFloat, alignment: CTTextAlignment = .natural) -> CTParagraphStyle {
        var spacing = lineSpacing
        var align = alignment
        return withUnsafeBytes(of: &spacing) { spacingPtr in
            withUnsafeBytes(of: &align) { alignPtr in
                let settings: [CTParagraphStyleSetting] = [
                    CTParagraphStyleSetting(
                        spec: .lineSpacingAdjustment,
                        valueSize: MemoryLayout<CGFloat>.size,
                        value: spacingPtr.baseAddress!
                    ),
                    CTParagraphStyleSetting(
                        spec: .alignment,
                        valueSize: MemoryLayout<CTTextAlignment>.size,
                        value: alignPtr.baseAddress!
                    )
                ]
                return CTParagraphStyleCreate(settings, settings.count)
            }
        }
    }

    private func attributedPlain(
        _ text: String,
        font: CTFont,
        color: CGColor,
        lineSpacing: CGFloat,
        alignment: CTTextAlignment = .natural
    ) -> NSAttributedString {
        let style = makeParagraphStyle(lineSpacing: lineSpacing, alignment: alignment)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style
        ]
        return NSAttributedString(string: text, attributes: attrs)
    }

    private func attributedInline(
        _ text: String,
        baseFont: CTFont,
        baseColor: CGColor,
        lineSpacing: CGFloat,
        alignment: CTTextAlignment = .natural
    ) -> NSAttributedString {
        let style = makeParagraphStyle(lineSpacing: lineSpacing, alignment: alignment)
        let result = NSMutableAttributedString()
        let spans = NoteExportEngine.parseInlineSpans(text)
        let isBody = CTFontGetSize(baseFont) <= 11.5

        for span in spans {
            var content: String
            var font: CTFont = baseFont
            var color: CGColor = baseColor
            var underline = false

            switch span {
            case .plain(let s):
                content = s
            case .bold(let s):
                content = s
                font = isBody ? boldFont : baseFont
            case .italic(let s):
                content = s
                font = isBody ? italicFont : baseFont
            case .boldItalic(let s):
                content = s
                font = isBody ? boldItalicFont : baseFont
            case .code(let s):
                content = s
                font = inlineCodeFont
                color = accentColor
            case .strikethrough(let s):
                content = s
                color = mutedColor
            case .link(let label, _):
                content = label
                color = accentColor
                underline = true
            case .wikiLink(let target):
                content = target
                color = accentColor
            }

            var attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style
            ]
            if underline {
                attrs[NSAttributedString.Key(kCTUnderlineStyleAttributeName as String)] = CTUnderlineStyle.single.rawValue
            }
            result.append(NSAttributedString(string: content, attributes: attrs))
        }

        return result
    }

    private func decodeDataURI(_ uri: String) -> Data? {
        guard let commaIndex = uri.firstIndex(of: ",") else { return nil }
        let base64Part = String(uri[uri.index(after: commaIndex)...])
        return Data(base64Encoded: base64Part, options: [.ignoreUnknownCharacters])
    }
}
#endif

import Foundation

/// Parsed elements of a continuous Apple Notes / Markdown note inside a time block.
public enum RichNoteLine: Identifiable, Equatable, Sendable {
    case heading(id: Int, level: Int, text: String)
    case checklist(id: Int, isChecked: Bool, text: String)
    case bullet(id: Int, text: String)
    case image(id: Int, attachmentID: UUID, caption: String)
    case toggleList(id: Int, summary: String, bodyLines: [RichNoteLine])
    case table(id: Int, table: MarkdownTable)
    case paragraph(id: Int, text: String)
    case empty(id: Int)

    public var id: Int {
        switch self {
        case .heading(let id, _, _),
             .checklist(let id, _, _),
             .bullet(let id, _),
             .image(let id, _, _),
             .toggleList(let id, _, _),
             .table(let id, _),
             .paragraph(let id, _),
             .empty(let id):
            return id
        }
    }
}

/// UTF-16 range metadata for a `<details><summary>...</summary>...</details>` block in Markdown.
public struct MarkdownToggleBlockRange: Equatable, Sendable {
    public let fullRange: NSRange
    public let openDetailsRange: NSRange
    public let summaryLineRange: NSRange?
    public let summaryOpenTagRange: NSRange?
    public let summaryTextRange: NSRange?
    public let summaryCloseTagRange: NSRange?
    public let bodyRange: NSRange
    public let closeDetailsRange: NSRange
    public let summaryText: String
    public let bodyItemCount: Int

    public init(
        fullRange: NSRange,
        openDetailsRange: NSRange,
        summaryLineRange: NSRange?,
        summaryOpenTagRange: NSRange?,
        summaryTextRange: NSRange?,
        summaryCloseTagRange: NSRange?,
        bodyRange: NSRange,
        closeDetailsRange: NSRange,
        summaryText: String,
        bodyItemCount: Int
    ) {
        self.fullRange = fullRange
        self.openDetailsRange = openDetailsRange
        self.summaryLineRange = summaryLineRange
        self.summaryOpenTagRange = summaryOpenTagRange
        self.summaryTextRange = summaryTextRange
        self.summaryCloseTagRange = summaryCloseTagRange
        self.bodyRange = bodyRange
        self.closeDetailsRange = closeDetailsRange
        self.summaryText = summaryText
        self.bodyItemCount = bodyItemCount
    }
}

public struct ChecklistStats: Equatable, Sendable {
    public let completed: Int
    public let total: Int

    public init(completed: Int, total: Int) {
        self.completed = completed
        self.total = total
    }

    public var hasItems: Bool { total > 0 }
    public var isAllCompleted: Bool { total > 0 && completed == total }
}

public struct ExtractedLink: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let url: URL

    public init(title: String, url: URL) {
        self.id = "\(title)|\(url.absoluteString)"
        self.title = title
        self.url = url
    }
}

public struct RichNoteSummary: Equatable, Sendable {
    public let checklist: ChecklistStats
    public let previewText: String
    public let linkCount: Int
    public let imageCount: Int
    public let plainTextIndex: String
}

/// Stateless parser and mutator for continuous Markdown-backed rich notes.
public enum RichNoteDocument {
    public static let attachmentScheme = "attachment://"

    /// Parses markdown text into renderable continuous lines.
    public static func parseLines(from markdown: String) -> [RichNoteLine] {
        guard !markdown.isEmpty else { return [] }
        let rawLines = markdown.components(separatedBy: .newlines)
        return parseLines(from: rawLines, range: 0..<rawLines.count)
    }

    private static func parseLines(from rawLines: [String], range: Range<Int>) -> [RichNoteLine] {
        var result: [RichNoteLine] = []
        result.reserveCapacity(range.count)

        var index = range.lowerBound
        while index < range.upperBound {
            let rawLine = rawLines[index]
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                result.append(.empty(id: index))
                index += 1
                continue
            }

            // Collapsible toggle block: <details> ... <summary>...</summary> ... </details>
            if isDetailsOpenTag(trimmed),
               let closeIndex = findMatchingDetailsClose(in: rawLines, openIndex: index, upperBound: range.upperBound) {
                var summaryText = ""
                var bodyStart = index + 1

                // Support inline `<details><summary>Title</summary>` on the opening line
                if let inlineSummary = parseSummaryTag(trimmed) {
                    summaryText = inlineSummary
                } else {
                    // Find first non-empty line inside <details> to check for <summary>
                    var probe = index + 1
                    while probe < closeIndex && rawLines[probe].trimmingCharacters(in: .whitespaces).isEmpty {
                        probe += 1
                    }
                    if probe < closeIndex, let parsedSummary = parseSummaryTag(rawLines[probe].trimmingCharacters(in: .whitespaces)) {
                        summaryText = parsedSummary
                        bodyStart = probe + 1
                    }
                }

                var bodyLines = bodyStart < closeIndex
                    ? parseLines(from: rawLines, range: bodyStart..<closeIndex)
                    : []
                // Trim leading/trailing empty lines so formatted preview stays crisp
                while case .empty = bodyLines.first {
                    bodyLines.removeFirst()
                }
                while case .empty = bodyLines.last {
                    bodyLines.removeLast()
                }

                result.append(.toggleList(id: index, summary: summaryText, bodyLines: bodyLines))
                index = closeIndex + 1
                continue
            }

            // Inline image token: ![caption](attachment://<UUID>)
            if let (uuid, caption) = parseAttachmentImageLine(trimmed) {
                result.append(.image(id: index, attachmentID: uuid, caption: caption))
                index += 1
                continue
            }

            // Checklist item: - [ ] or - [x] / - [X] / * [ ]
            if let (checked, body) = parseChecklistLine(trimmed) {
                result.append(.checklist(id: index, isChecked: checked, text: body))
                index += 1
                continue
            }

            // Heading: #, ##, ###
            if let (level, body) = parseHeadingLine(trimmed) {
                result.append(.heading(id: index, level: level, text: body))
                index += 1
                continue
            }

            // Bullet item: - text or * text
            if let body = parseBulletLine(trimmed) {
                result.append(.bullet(id: index, text: body))
                index += 1
                continue
            }

            // Markdown pipe table: | Col A | Col B |
            if let (table, nextIndex) = MarkdownTableParser.parseTable(
                in: rawLines,
                startingAt: index,
                upperBound: range.upperBound
            ) {
                result.append(.table(id: index, table: table))
                index = nextIndex
                continue
            }

            result.append(.paragraph(id: index, text: rawLine))
            index += 1
        }

        return result
    }

    /// Finds top-level `<details><summary>...</summary>...</details>` blocks with exact UTF-16 ranges
    /// for live editor styling and lossless collapse/expand.
    public static func findToggleBlockRanges(in markdown: String) -> [MarkdownToggleBlockRange] {
        guard !markdown.isEmpty else { return [] }
        let ns = markdown as NSString
        let totalLength = ns.length

        // Collect all line ranges (UTF-16) and trimmed content
        struct LineInfo {
            let lineRange: NSRange      // includes trailing newline if present
            let contentRange: NSRange   // excludes trailing newline
            let content: String
            let trimmed: String
        }

        var lines: [LineInfo] = []
        var pos = 0
        while pos < totalLength {
            let lineRange = ns.lineRange(for: NSRange(location: pos, length: 0))
            let raw = ns.substring(with: lineRange)
            var contentLen = lineRange.length
            if raw.hasSuffix("\r\n") {
                contentLen -= 2
            } else if raw.hasSuffix("\n") || raw.hasSuffix("\r") {
                contentLen -= 1
            }
            let contentRange = NSRange(location: lineRange.location, length: max(0, contentLen))
            let content = ns.substring(with: contentRange)
            lines.append(LineInfo(
                lineRange: lineRange,
                contentRange: contentRange,
                content: content,
                trimmed: content.trimmingCharacters(in: .whitespaces)
            ))
            pos = NSMaxRange(lineRange)
        }

        var blocks: [MarkdownToggleBlockRange] = []
        var i = 0
        while i < lines.count {
            guard isDetailsOpenTag(lines[i].trimmed) else {
                i += 1
                continue
            }

            // Find matching closing </details> with depth tracking
            var depth = 1
            var closeIdx: Int? = nil
            var j = i + 1
            while j < lines.count {
                if isDetailsOpenTag(lines[j].trimmed) {
                    depth += 1
                } else if isDetailsCloseTag(lines[j].trimmed) {
                    depth -= 1
                    if depth == 0 {
                        closeIdx = j
                        break
                    }
                }
                j += 1
            }

            guard let closeIndex = closeIdx else {
                i += 1
                continue
            }

            let openLine = lines[i]
            let closeLine = lines[closeIndex]
            let fullStart = openLine.contentRange.location
            let fullEnd = NSMaxRange(closeLine.contentRange)
            let fullRange = NSRange(location: fullStart, length: max(0, fullEnd - fullStart))

            // Locate <summary>...</summary>
            var summaryLineRange: NSRange? = nil
            var summaryOpenTagRange: NSRange? = nil
            var summaryTextRange: NSRange? = nil
            var summaryCloseTagRange: NSRange? = nil
            var summaryText = ""
            var bodyStartLine = i + 1

            let summaryRegex = try? NSRegularExpression(
                pattern: #"(<summary>)(.*?)(</summary>)"#,
                options: [.caseInsensitive]
            )

            // Check opening line first (inline), then first non-empty line inside block
            var candidateSummaryLineIndex: Int? = nil
            if let summaryRegex,
               summaryRegex.firstMatch(in: openLine.content, range: NSRange(location: 0, length: (openLine.content as NSString).length)) != nil {
                candidateSummaryLineIndex = i
            } else {
                var probe = i + 1
                while probe < closeIndex && lines[probe].trimmed.isEmpty {
                    probe += 1
                }
                if probe < closeIndex,
                   let summaryRegex,
                   summaryRegex.firstMatch(in: lines[probe].content, range: NSRange(location: 0, length: (lines[probe].content as NSString).length)) != nil {
                    candidateSummaryLineIndex = probe
                    bodyStartLine = probe + 1
                }
            }

            if let sIdx = candidateSummaryLineIndex,
               let summaryRegex {
                let sLine = lines[sIdx]
                let sNS = sLine.content as NSString
                if let match = summaryRegex.firstMatch(in: sLine.content, range: NSRange(location: 0, length: sNS.length)) {
                    summaryLineRange = sLine.contentRange
                    summaryOpenTagRange = NSRange(
                        location: sLine.contentRange.location + match.range(at: 1).location,
                        length: match.range(at: 1).length
                    )
                    summaryTextRange = NSRange(
                        location: sLine.contentRange.location + match.range(at: 2).location,
                        length: match.range(at: 2).length
                    )
                    summaryCloseTagRange = NSRange(
                        location: sLine.contentRange.location + match.range(at: 3).location,
                        length: match.range(at: 3).length
                    )
                    summaryText = sNS.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                }
            }

            let bodyStartOffset: Int
            if bodyStartLine < closeIndex {
                bodyStartOffset = lines[bodyStartLine].lineRange.location
            } else {
                bodyStartOffset = closeLine.lineRange.location
            }
            let bodyEndOffset = closeLine.lineRange.location
            let bodyRange = NSRange(location: bodyStartOffset, length: max(0, bodyEndOffset - bodyStartOffset))

            var nonEmptyBodyCount = 0
            if bodyStartLine < closeIndex {
                for k in bodyStartLine..<closeIndex where !lines[k].trimmed.isEmpty {
                    nonEmptyBodyCount += 1
                }
            }

            blocks.append(MarkdownToggleBlockRange(
                fullRange: fullRange,
                openDetailsRange: openLine.contentRange,
                summaryLineRange: summaryLineRange,
                summaryOpenTagRange: summaryOpenTagRange,
                summaryTextRange: summaryTextRange,
                summaryCloseTagRange: summaryCloseTagRange,
                bodyRange: bodyRange,
                closeDetailsRange: closeLine.contentRange,
                summaryText: summaryText,
                bodyItemCount: nonEmptyBodyCount
            ))

            i = closeIndex + 1
        }

        return blocks
    }

    /// Finds Markdown pipe table blocks with exact UTF-16 ranges for live editor styling.
    public static func findTableBlockRanges(in markdown: String) -> [MarkdownTableBlockRange] {
        MarkdownTableParser.findTableBlockRanges(in: markdown)
    }

    /// Supported local image file extensions for clipboard/drop detection.
    public static let supportedImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "webp", "gif", "tiff", "tif"
    ]

    /// Returns true if the URL is a local file URL with a supported image extension.
    public static func isSupportedImageFileURL(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        return supportedImageExtensions.contains(url.pathExtension.lowercased())
    }

    /// Toggles the checkbox state on a specific line index and returns updated markdown.
    public static func toggleChecklist(at lineIndex: Int, in markdown: String) -> String {
        var rawLines = markdown.components(separatedBy: .newlines)
        guard lineIndex >= 0 && lineIndex < rawLines.count else { return markdown }

        let line = rawLines[lineIndex]
        let leadingWhitespace = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
        let trimmed = String(line.dropFirst(leadingWhitespace.count))

        if let (isChecked, body) = parseChecklistLine(trimmed) {
            let marker = isChecked ? "- [ ] " : "- [x] "
            rawLines[lineIndex] = leadingWhitespace + marker + body
            return rawLines.joined(separator: "\n")
        }
        return markdown
    }

    /// Appends a markdown image reference for a stored BlockAttachment UUID.
    public static func appendImageReference(attachmentID: UUID, caption: String = "", to markdown: String) -> String {
        let token = "![\(caption)](\(attachmentScheme)\(attachmentID.uuidString))"
        if markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return token + "\n"
        }
        let separator = markdown.hasSuffix("\n") ? "\n" : "\n\n"
        return markdown + separator + token + "\n"
    }

    /// Removes any inline image references matching the given attachment UUID.
    public static func removeImageReference(attachmentID: UUID, from markdown: String) -> String {
        let target = "\(attachmentScheme)\(attachmentID.uuidString)"
        let lines = markdown.components(separatedBy: .newlines)
        let filtered = lines.filter { !$0.localizedCaseInsensitiveContains(target) }
        return filtered.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    /// Computes checklist stats, preview text, link/image counts, and searchable plain text.
    public static func summarize(markdown: String, attachmentCount: Int = 0) -> RichNoteSummary {
        let lines = parseLines(from: markdown)
        var completed = 0
        var total = 0
        var inlineImages = 0
        var preview = ""
        var plainParts: [String] = []

        collectSummary(
            from: lines,
            completed: &completed,
            total: &total,
            inlineImages: &inlineImages,
            preview: &preview,
            plainParts: &plainParts
        )

        let links = extractLinks(from: markdown)
        return RichNoteSummary(
            checklist: ChecklistStats(completed: completed, total: total),
            previewText: preview,
            linkCount: links.count,
            imageCount: max(inlineImages, attachmentCount),
            plainTextIndex: plainParts.joined(separator: " ")
        )
    }

    private static func collectSummary(
        from lines: [RichNoteLine],
        completed: inout Int,
        total: inout Int,
        inlineImages: inout Int,
        preview: inout String,
        plainParts: inout [String]
    ) {
        for line in lines {
            switch line {
            case .heading(_, _, let text):
                let clean = stripInlineMarkdown(text)
                if preview.isEmpty && !clean.isEmpty { preview = clean }
                if !clean.isEmpty { plainParts.append(clean) }
            case .checklist(_, let isChecked, let text):
                total += 1
                if isChecked { completed += 1 }
                let clean = stripInlineMarkdown(text)
                if preview.isEmpty && !clean.isEmpty { preview = clean }
                if !clean.isEmpty { plainParts.append(clean) }
            case .bullet(_, let text):
                let clean = stripInlineMarkdown(text)
                if preview.isEmpty && !clean.isEmpty { preview = clean }
                if !clean.isEmpty { plainParts.append(clean) }
            case .toggleList(_, let summary, let bodyLines):
                let cleanSummary = stripInlineMarkdown(summary)
                if preview.isEmpty && !cleanSummary.isEmpty { preview = cleanSummary }
                if !cleanSummary.isEmpty { plainParts.append(cleanSummary) }
                collectSummary(
                    from: bodyLines,
                    completed: &completed,
                    total: &total,
                    inlineImages: &inlineImages,
                    preview: &preview,
                    plainParts: &plainParts
                )
            case .paragraph(_, let text):
                let clean = stripInlineMarkdown(text)
                if preview.isEmpty && !clean.isEmpty { preview = clean }
                if !clean.isEmpty { plainParts.append(clean) }
            case .table(_, let table):
                let headerText = table.headers.map(stripInlineMarkdown).filter { !$0.isEmpty }.joined(separator: " ")
                if preview.isEmpty && !headerText.isEmpty { preview = headerText }
                if !headerText.isEmpty { plainParts.append(headerText) }
                for row in table.rows {
                    let rowText = row.map(stripInlineMarkdown).filter { !$0.isEmpty }.joined(separator: " ")
                    if !rowText.isEmpty { plainParts.append(rowText) }
                }
            case .image(_, _, let caption):
                inlineImages += 1
                if !caption.isEmpty { plainParts.append(caption) }
            case .empty:
                break
            }
        }
    }

    /// Extracts both Markdown `[title](https://...)` links and raw `http(s)://...` URLs.
    public static func extractLinks(from markdown: String) -> [ExtractedLink] {
        var found: [ExtractedLink] = []
        var seenURLs = Set<String>()

        // 1. Markdown links [label](https://...) excluding images ![...](...)
        let mdPattern = #"(?<!!)\[([^\]]+)\]\((https?://[^\s\)]+)\)"#
        if let regex = try? NSRegularExpression(pattern: mdPattern, options: [.caseInsensitive]) {
            let range = NSRange(markdown.startIndex..<markdown.endIndex, in: markdown)
            for match in regex.matches(in: markdown, options: [], range: range) {
                guard let labelRange = Range(match.range(at: 1), in: markdown),
                      let urlRange = Range(match.range(at: 2), in: markdown) else { continue }
                let label = String(markdown[labelRange]).trimmingCharacters(in: .whitespaces)
                let urlString = String(markdown[urlRange])
                if let url = URL(string: urlString), !seenURLs.contains(urlString) {
                    seenURLs.insert(urlString)
                    found.append(ExtractedLink(title: label.isEmpty ? (url.host ?? urlString) : label, url: url))
                }
            }
        }

        // 2. Bare URLs
        let barePattern = #"(?<![\(\"])(https?://[^\s\)\]\>]+)"#
        if let regex = try? NSRegularExpression(pattern: barePattern, options: [.caseInsensitive]) {
            let range = NSRange(markdown.startIndex..<markdown.endIndex, in: markdown)
            for match in regex.matches(in: markdown, options: [], range: range) {
                guard let urlRange = Range(match.range(at: 1), in: markdown) else { continue }
                var urlString = String(markdown[urlRange])
                while let last = urlString.last, [".", ",", ";", ":", ")"].contains(String(last)) {
                    urlString.removeLast()
                }
                if let url = URL(string: urlString), !seenURLs.contains(urlString) {
                    seenURLs.insert(urlString)
                    let display = url.host ?? urlString
                    found.append(ExtractedLink(title: display, url: url))
                }
            }
        }

        return found
    }

    /// Strips basic Markdown markers for clean search indexing & timeline previews.
    public static func stripInlineMarkdown(_ text: String) -> String {
        var output = text
        // Replace [label](url) with label
        if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\(([^\)]+)\)"#) {
            let range = NSRange(output.startIndex..<output.endIndex, in: output)
            output = regex.stringByReplacingMatches(in: output, options: [], range: range, withTemplate: "$1")
        }
        output = output
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "~~", with: "")
            .replacingOccurrences(of: "`", with: "")
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Private Line Parsers

    private static func isDetailsOpenTag(_ trimmed: String) -> Bool {
        let lower = trimmed.lowercased()
        if lower == "<details>" { return true }
        if lower.hasPrefix("<details>") { return true }
        if lower.hasPrefix("<details ") && lower.contains(">") { return true }
        return false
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
                if depth == 0 {
                    return cursor
                }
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

    private static func parseAttachmentImageLine(_ trimmed: String) -> (UUID, String)? {
        guard trimmed.hasPrefix("!["),
              let closeBracket = trimmed.range(of: "]("),
              trimmed.hasSuffix(")") else {
            return nil
        }
        let caption = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 2)..<closeBracket.lowerBound])
        let urlPart = String(trimmed[closeBracket.upperBound..<trimmed.index(before: trimmed.endIndex)])
        guard urlPart.lowercased().hasPrefix(attachmentScheme) else { return nil }
        let uuidString = String(urlPart.dropFirst(attachmentScheme.count))
        guard let uuid = UUID(uuidString: uuidString) else { return nil }
        return (uuid, caption)
    }

    private static func parseChecklistLine(_ trimmed: String) -> (Bool, String)? {
        let prefixes: [(String, Bool)] = [
            ("- [ ] ", false),
            ("- [x] ", true),
            ("- [X] ", true),
            ("* [ ] ", false),
            ("* [x] ", true),
            ("* [X] ", true),
            ("- [ ]", false),
            ("- [x]", true),
            ("- [X]", true)
        ]
        for (prefix, checked) in prefixes {
            if trimmed.hasPrefix(prefix) {
                let body = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                return (checked, body)
            }
        }
        return nil
    }

    private static func parseHeadingLine(_ trimmed: String) -> (Int, String)? {
        if trimmed.hasPrefix("### ") {
            return (3, String(trimmed.dropFirst(4)))
        } else if trimmed.hasPrefix("## ") {
            return (2, String(trimmed.dropFirst(3)))
        } else if trimmed.hasPrefix("# ") {
            return (1, String(trimmed.dropFirst(2)))
        }
        return nil
    }

    private static func parseBulletLine(_ trimmed: String) -> String? {
        if trimmed.hasPrefix("- ") {
            return String(trimmed.dropFirst(2))
        } else if trimmed.hasPrefix("* ") {
            return String(trimmed.dropFirst(2))
        } else if trimmed.hasPrefix("• ") {
            return String(trimmed.dropFirst(2))
        }
        return nil
    }
}

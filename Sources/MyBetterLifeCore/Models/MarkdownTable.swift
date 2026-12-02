import Foundation

/// Column horizontal alignment parsed from a GFM Markdown table delimiter row.
public enum MarkdownTableAlignment: String, Equatable, Sendable {
    case leading
    case center
    case trailing
}

/// Structured representation of a GitHub-Flavored Markdown (GFM) pipe table.
public struct MarkdownTable: Equatable, Sendable {
    public let headers: [String]
    public let alignments: [MarkdownTableAlignment]
    public let rows: [[String]]

    public var columnCount: Int { headers.count }

    public init(
        headers: [String],
        alignments: [MarkdownTableAlignment],
        rows: [[String]]
    ) {
        self.headers = headers
        self.alignments = alignments
        self.rows = rows
    }
}

/// Exact UTF-16 range metadata for a single line in a Markdown table.
public struct MarkdownTableRowRange: Equatable, Sendable {
    /// Full line range including trailing newline (if any).
    public let lineRange: NSRange
    /// Line content range excluding trailing newline characters.
    public let contentRange: NSRange
    /// Exact UTF-16 ranges of unescaped `|` pipe delimiters on this line.
    public let pipeRanges: [NSRange]

    public init(lineRange: NSRange, contentRange: NSRange, pipeRanges: [NSRange]) {
        self.lineRange = lineRange
        self.contentRange = contentRange
        self.pipeRanges = pipeRanges
    }
}

/// Exact UTF-16 range metadata for a Markdown pipe table block, used by the live editor.
public struct MarkdownTableBlockRange: Equatable, Sendable {
    public let fullRange: NSRange
    public let headerRow: MarkdownTableRowRange
    public let delimiterRow: MarkdownTableRowRange
    public let bodyRows: [MarkdownTableRowRange]
    public let table: MarkdownTable

    public init(
        fullRange: NSRange,
        headerRow: MarkdownTableRowRange,
        delimiterRow: MarkdownTableRowRange,
        bodyRows: [MarkdownTableRowRange],
        table: MarkdownTable
    ) {
        self.fullRange = fullRange
        self.headerRow = headerRow
        self.delimiterRow = delimiterRow
        self.bodyRows = bodyRows
        self.table = table
    }
}

/// Stateless parser for GitHub-Flavored Markdown pipe tables.
public enum MarkdownTableParser {

    /// Attempts to parse a GFM pipe table starting at `index` inside `rawLines` within `..<upperBound`.
    /// Returns the parsed table and the next line index after the table, or `nil` if not a valid table.
    public static func parseTable(
        in rawLines: [String],
        startingAt index: Int,
        upperBound: Int
    ) -> (table: MarkdownTable, nextIndex: Int)? {
        guard index + 1 < upperBound else { return nil }

        let headerLine = rawLines[index]
        let delimiterLine = rawLines[index + 1]

        guard !isNonTableBlockStart(headerLine.trimmingCharacters(in: .whitespaces)),
              let headers = splitRow(headerLine),
              !headers.isEmpty,
              let alignments = parseDelimiterRow(delimiterLine),
              alignments.count == headers.count else {
            return nil
        }

        let colCount = headers.count
        var rows: [[String]] = []
        var cursor = index + 2

        while cursor < upperBound {
            let candidate = rawLines[cursor]
            let trimmed = candidate.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || isNonTableBlockStart(trimmed) {
                break
            }
            guard var cells = splitRow(candidate) else {
                break
            }
            if cells.count < colCount {
                cells.append(contentsOf: repeatElement("", count: colCount - cells.count))
            } else if cells.count > colCount {
                cells = Array(cells.prefix(colCount))
            }
            rows.append(cells)
            cursor += 1
        }

        return (
            MarkdownTable(headers: headers, alignments: alignments, rows: rows),
            cursor
        )
    }

    /// Finds all Markdown pipe table blocks in `markdown` with exact UTF-16 ranges for live styling.
    /// Ignores pipe tables inside fenced code blocks (```` ``` ````).
    public static func findTableBlockRanges(in markdown: String) -> [MarkdownTableBlockRange] {
        guard !markdown.isEmpty else { return [] }
        let ns = markdown as NSString
        let totalLength = ns.length

        struct LineInfo {
            let lineRange: NSRange
            let contentRange: NSRange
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

        let rawLines = lines.map(\.content)
        var blocks: [MarkdownTableBlockRange] = []
        var inFencedCode = false
        var i = 0

        while i < lines.count {
            if lines[i].trimmed.hasPrefix("```") {
                inFencedCode.toggle()
                i += 1
                continue
            }
            if inFencedCode {
                i += 1
                continue
            }

            if let (table, nextIndex) = parseTable(in: rawLines, startingAt: i, upperBound: lines.count) {
                let headerInfo = lines[i]
                let delimiterInfo = lines[i + 1]
                let lastRowInfo = lines[nextIndex - 1]

                let fullStart = headerInfo.contentRange.location
                let fullEnd = NSMaxRange(lastRowInfo.contentRange)
                let fullRange = NSRange(location: fullStart, length: max(0, fullEnd - fullStart))

                let headerRow = MarkdownTableRowRange(
                    lineRange: headerInfo.lineRange,
                    contentRange: headerInfo.contentRange,
                    pipeRanges: unescapedPipeRanges(in: headerInfo.content, baseOffset: headerInfo.contentRange.location)
                )
                let delimiterRow = MarkdownTableRowRange(
                    lineRange: delimiterInfo.lineRange,
                    contentRange: delimiterInfo.contentRange,
                    pipeRanges: unescapedPipeRanges(in: delimiterInfo.content, baseOffset: delimiterInfo.contentRange.location)
                )

                var bodyRowRanges: [MarkdownTableRowRange] = []
                if nextIndex > i + 2 {
                    bodyRowRanges.reserveCapacity(nextIndex - (i + 2))
                    for rowIdx in (i + 2)..<nextIndex {
                        let info = lines[rowIdx]
                        bodyRowRanges.append(MarkdownTableRowRange(
                            lineRange: info.lineRange,
                            contentRange: info.contentRange,
                            pipeRanges: unescapedPipeRanges(in: info.content, baseOffset: info.contentRange.location)
                        ))
                    }
                }

                blocks.append(MarkdownTableBlockRange(
                    fullRange: fullRange,
                    headerRow: headerRow,
                    delimiterRow: delimiterRow,
                    bodyRows: bodyRowRanges,
                    table: table
                ))
                i = nextIndex
            } else {
                i += 1
            }
        }

        return blocks
    }

    /// Splits a Markdown table row into trimmed, unescaped cell strings.
    /// Returns `nil` if the line does not contain any unescaped `|` pipe separator.
    public static func splitRow(_ line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        var rawCells: [String] = []
        var current = ""
        var foundPipe = false
        var isEscaped = false

        for ch in trimmed {
            if isEscaped {
                if ch == "|" {
                    current.append("|")
                } else {
                    current.append("\\")
                    current.append(ch)
                }
                isEscaped = false
            } else if ch == "\\" {
                isEscaped = true
            } else if ch == "|" {
                foundPipe = true
                rawCells.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        if isEscaped {
            current.append("\\")
        }
        rawCells.append(current)

        guard foundPipe else { return nil }

        // Strip leading empty cell caused by outer leading `|`
        if trimmed.hasPrefix("|"), !rawCells.isEmpty {
            rawCells.removeFirst()
        }
        // Strip trailing empty cell caused by outer trailing unescaped `|`
        if hasUnescapedTrailingPipe(trimmed), !rawCells.isEmpty {
            rawCells.removeLast()
        }

        let cleaned = rawCells.map { $0.trimmingCharacters(in: .whitespaces) }
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Parses a GFM delimiter row (e.g. `| --- | :---: | ---: |`) into column alignments.
    /// Returns `nil` if any cell is not a valid alignment delimiter.
    public static func parseDelimiterRow(_ line: String) -> [MarkdownTableAlignment]? {
        guard let cells = splitRow(line), !cells.isEmpty else { return nil }
        var alignments: [MarkdownTableAlignment] = []
        alignments.reserveCapacity(cells.count)

        for cell in cells {
            guard !cell.isEmpty else { return nil }
            let startsColon = cell.hasPrefix(":")
            let endsColon = cell.hasSuffix(":")
            var middle = Substring(cell)
            if startsColon { middle = middle.dropFirst() }
            if endsColon && !middle.isEmpty { middle = middle.dropLast() }
            guard !middle.isEmpty, middle.allSatisfy({ $0 == "-" }) else {
                return nil
            }
            if startsColon && endsColon {
                alignments.append(.center)
            } else if endsColon {
                alignments.append(.trailing)
            } else {
                alignments.append(.leading)
            }
        }

        return alignments
    }

    // MARK: - Private Helpers

    private static func hasUnescapedTrailingPipe(_ trimmed: String) -> Bool {
        guard trimmed.last == "|" else { return false }
        var backslashCount = 0
        var idx = trimmed.index(before: trimmed.endIndex)
        while idx > trimmed.startIndex {
            idx = trimmed.index(before: idx)
            if trimmed[idx] == "\\" {
                backslashCount += 1
            } else {
                break
            }
        }
        return backslashCount % 2 == 0
    }

    private static func isNonTableBlockStart(_ trimmed: String) -> Bool {
        if trimmed.hasPrefix("```") || trimmed.hasPrefix(">") { return true }
        if trimmed.hasPrefix("# ") || trimmed.hasPrefix("## ") || trimmed.hasPrefix("### ") { return true }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("<details") || lower == "</details>" { return true }
        return false
    }

    private static func unescapedPipeRanges(in line: String, baseOffset: Int) -> [NSRange] {
        var ranges: [NSRange] = []
        let ns = line as NSString
        let length = ns.length
        let pipeUnit: unichar = 0x7C      // '|'
        let backslashUnit: unichar = 0x5C // '\'
        var escaped = false

        for i in 0..<length {
            let unit = ns.character(at: i)
            if escaped {
                escaped = false
                continue
            }
            if unit == backslashUnit {
                escaped = true
            } else if unit == pipeUnit {
                ranges.append(NSRange(location: baseOffset + i, length: 1))
            }
        }
        return ranges
    }
}

/// Pure formatting utilities and starter templates for Markdown pipe tables.
public enum MarkdownTableFormatter {
    /// Clean 2-column starter table inserted by the editor toolbar.
    public static let starterTemplate: String = """
    | Coluna 1 | Coluna 2 |
    | --- | --- |
    | Item 1 | Item 2 |
    """

    /// Formats a structured `MarkdownTable` with evenly padded columns and alignment delimiters.
    public static func formatTable(_ table: MarkdownTable) -> String {
        let colCount = table.columnCount
        guard colCount > 0 else { return "" }

        let escapedHeaders = table.headers.map(escapeCell)
        let escapedRows = table.rows.map { row in
            (0..<colCount).map { col in
                col < row.count ? escapeCell(row[col]) : ""
            }
        }

        var colWidths = Array(repeating: 3, count: colCount)
        for col in 0..<colCount {
            colWidths[col] = max(colWidths[col], escapedHeaders[col].count)
            for row in escapedRows {
                colWidths[col] = max(colWidths[col], row[col].count)
            }
        }

        func formatRow(_ cells: [String]) -> String {
            let padded = (0..<colCount).map { col in
                let text = cells[col]
                let pad = max(0, colWidths[col] - text.count)
                return text + String(repeating: " ", count: pad)
            }
            return "| " + padded.joined(separator: " | ") + " |"
        }

        let delimiterCells = (0..<colCount).map { col -> String in
            let width = colWidths[col]
            let alignment = col < table.alignments.count ? table.alignments[col] : .leading
            switch alignment {
            case .leading:
                return String(repeating: "-", count: width)
            case .center:
                return ":" + String(repeating: "-", count: max(1, width - 2)) + ":"
            case .trailing:
                return String(repeating: "-", count: max(1, width - 1)) + ":"
            }
        }
        let delimiterLine = "| " + delimiterCells.joined(separator: " | ") + " |"

        var outputLines: [String] = [formatRow(escapedHeaders), delimiterLine]
        outputLines.append(contentsOf: escapedRows.map(formatRow))
        return outputLines.joined(separator: "\n")
    }

    /// Formats a raw Markdown table block string with padded columns.
    /// If the input is not a single valid Markdown table block, returns the input unchanged.
    public static func formatTableBlock(_ rawMarkdownBlock: String) -> String {
        let rawLines = rawMarkdownBlock.components(separatedBy: .newlines)
        var start = 0
        while start < rawLines.count && rawLines[start].trimmingCharacters(in: .whitespaces).isEmpty {
            start += 1
        }
        var end = rawLines.count
        while end > start && rawLines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty {
            end -= 1
        }
        guard start < end,
              let (table, nextIndex) = MarkdownTableParser.parseTable(in: rawLines, startingAt: start, upperBound: end),
              nextIndex == end else {
            return rawMarkdownBlock
        }
        return formatTable(table)
    }

    private static func escapeCell(_ cell: String) -> String {
        cell.replacingOccurrences(of: "|", with: "\\|")
    }
}

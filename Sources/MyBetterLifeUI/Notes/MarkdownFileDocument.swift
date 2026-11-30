import Foundation
import SwiftUI
import UniformTypeIdentifiers
import MyBetterLifeCore

public extension UTType {
    static let markdownDocument: UTType = UTType(filenameExtension: "md") ?? .plainText
}

public extension NoteExportFormat {
    var contentType: UTType {
        switch self {
        case .pdf: return .pdf
        case .html: return .html
        case .markdown: return .markdownDocument
        case .plainText: return .plainText
        }
    }
}

/// Multi-format SwiftUI `FileDocument` for exporting notes as PDF, HTML, Markdown, or Plain Text
/// with all embedded note images included.
public struct NoteExportDocument: FileDocument {
    public static var readableContentTypes: [UTType] {
        [.pdf, .html, .markdownDocument, .plainText]
    }

    public static var writableContentTypes: [UTType] {
        [.pdf, .html, .markdownDocument, .plainText]
    }

    public var data: Data
    public var format: NoteExportFormat

    public init(
        title: String,
        markdown: String,
        attachments: [BlockAttachment] = [],
        format: NoteExportFormat
    ) {
        self.format = format
        self.data = NoteExportEngine.exportData(
            title: title,
            markdown: markdown,
            attachments: attachments,
            format: format
        )
    }

    public init(data: Data, format: NoteExportFormat) {
        self.data = data
        self.format = format
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
        if configuration.contentType == .pdf {
            self.format = .pdf
        } else if configuration.contentType == .html {
            self.format = .html
        } else if configuration.contentType == .markdownDocument {
            self.format = .markdown
        } else {
            self.format = .plainText
        }
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Self-contained export payload bundling the generated `NoteExportDocument`, `UTType`, and filename.
public struct NoteExportRequest {
    public let document: NoteExportDocument
    public let format: NoteExportFormat
    public let filename: String

    public var contentType: UTType { format.contentType }

    public init(
        title: String,
        markdown: String,
        attachments: [BlockAttachment],
        format: NoteExportFormat
    ) {
        self.format = format
        self.document = NoteExportDocument(
            title: title,
            markdown: markdown,
            attachments: attachments,
            format: format
        )
        self.filename = NoteExportEngine.sanitizedFilename(from: title, format: format)
    }

    @MainActor
    public init(item: UnifiedNoteItem, store: PlannerStore, format: NoteExportFormat) {
        let attachments: [BlockAttachment] = switch item.source {
        case .standalone(let note):
            store.attachments(forNoteID: note.id)
        case .agendaBlock(let block):
            store.attachments(forBlockID: block.id)
        }
        self.init(
            title: item.title,
            markdown: item.noteMarkdown,
            attachments: attachments,
            format: format
        )
    }
}

/// Lightweight SwiftUI FileDocument used for exporting any note as a `.md` file.
public struct MarkdownFileDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.markdownDocument, .plainText] }
    public static var writableContentTypes: [UTType] { [.markdownDocument, .plainText] }

    public var content: String

    public init(title: String, markdown: String, attachments: [BlockAttachment] = []) {
        self.content = NoteExportEngine.exportMarkdown(
            title: title,
            markdown: markdown,
            attachments: attachments
        )
    }

    public init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let str = String(data: data, encoding: .utf8) {
            self.content = str
        } else {
            self.content = ""
        }
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = content.data(using: .utf8) ?? Data()
        return FileWrapper(regularFileWithContents: data)
    }

    public static func sanitizedFilename(from title: String) -> String {
        NoteExportEngine.sanitizedFilename(from: title, format: .markdown)
    }
}

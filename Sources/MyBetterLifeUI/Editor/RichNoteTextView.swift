import SwiftUI
import UniformTypeIdentifiers
import MyBetterLifeCore

#if os(macOS)
import AppKit
#endif

/// Full-bleed live Markdown document canvas (Bear / Obsidian style):
/// - Live Markdown typography as you type (# headings, **bold**, *italic*, `code`, links, checklists)
/// - Click checkboxes directly in the document to toggle [ ] <-> [x]
/// - Auto-continues `- [ ] ` and `- ` lists on Enter
/// - Supports ⌘V image paste, drag-and-drop images, and file picker
public struct RichNoteEditorView: View {
    @Binding public var markdown: String
    public let attachments: [BlockAttachment]
    public let accentColor: Color
    public let availableWikiTargets: [StandaloneNote]
    public let excludingNoteID: UUID?
    public let fillAvailableHeight: Bool
    public let onToggleChecklistLine: (Int) -> Void
    public let onAttachImage: (_ data: Data, _ fileName: String) -> Void
    public let onRemoveAttachment: (BlockAttachment) -> Void
    public let onOpenWikiLink: ((String) -> Void)?
    public let onCreateSubnoteInline: ((String) -> Void)?

    @Environment(\.openURL) private var openURL

    @State private var isRenderedPreview: Bool = false
    @State private var isFileImporterPresented: Bool = false
    @State private var isLinkPopoverPresented: Bool = false
    @State private var linkLabelDraft: String = ""
    @State private var linkURLDraft: String = ""
    @State private var isDropTargeted: Bool = false
    @State private var expandedAttachment: BlockAttachment? = nil
    @State private var pendingFormatCommand: PendingMarkdownFormat? = nil
    @State private var cursorState = EditorCursorState()
    @State private var expandedTogglesByScope: [String: Set<Int>] = [:]

    public init(
        markdown: Binding<String>,
        attachments: [BlockAttachment],
        accentColor: Color,
        availableWikiTargets: [StandaloneNote] = [],
        excludingNoteID: UUID? = nil,
        fillAvailableHeight: Bool = false,
        onToggleChecklistLine: @escaping (Int) -> Void,
        onAttachImage: @escaping (_ data: Data, _ fileName: String) -> Void,
        onRemoveAttachment: @escaping (BlockAttachment) -> Void,
        onOpenWikiLink: ((String) -> Void)? = nil,
        onCreateSubnoteInline: ((String) -> Void)? = nil
    ) {
        self._markdown = markdown
        self.attachments = attachments
        self.accentColor = accentColor
        self.availableWikiTargets = availableWikiTargets
        self.excludingNoteID = excludingNoteID
        self.fillAvailableHeight = fillAvailableHeight
        self.onToggleChecklistLine = onToggleChecklistLine
        self.onAttachImage = onAttachImage
        self.onRemoveAttachment = onRemoveAttachment
        self.onOpenWikiLink = onOpenWikiLink
        self.onCreateSubnoteInline = onCreateSubnoteInline
    }

    private var attachmentMap: [UUID: BlockAttachment] {
        Dictionary(uniqueKeysWithValues: attachments.map { ($0.id, $0) })
    }

    private var inlineReferencedAttachmentIDs: Set<UUID> {
        InlineAttachmentMarkdown.referencedAttachmentIDs(in: markdown)
    }

    private var orphanAttachments: [BlockAttachment] {
        let referenced = inlineReferencedAttachmentIDs
        return attachments.filter { !referenced.contains($0.id) }
    }

    private var galleryAttachments: [BlockAttachment] {
        #if os(macOS)
        return orphanAttachments
        #else
        return attachments
        #endif
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            minimalMarkdownToolbar

            if !isRenderedPreview, let wikiQuery = SecondBrainEngine.activeWikiLinkQuery(in: markdown) {
                wikiAutocompleteBar(query: wikiQuery)
            }

            Group {
                if isRenderedPreview {
                    if fillAvailableHeight {
                        ScrollView(.vertical) {
                            formattedMarkdownView
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        formattedMarkdownView
                    }
                } else {
                    ZStack(alignment: .topLeading) {
                        if markdown.isEmpty {
                            Text(L10n.notePlaceholder)
                                .font(.system(size: 14))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 6)
                                .allowsHitTesting(false)
                        }

                        #if os(macOS)
                        LiveMarkdownMacTextView(
                            text: $markdown,
                            attachments: attachments,
                            accentNSColor: NSColor(accentColor),
                            fillAvailableHeight: fillAvailableHeight,
                            pendingFormatCommand: $pendingFormatCommand,
                            cursorState: cursorState,
                            onPasteImage: { imageData in
                                attachImageAtCursor(imageData, fileName: "imagem-\(Int(Date().timeIntervalSince1970)).png")
                            },
                            onTapAttachment: { attachment in
                                expandedAttachment = attachment
                            },
                            onOpenURL: { url in
                                if url.scheme == "mbl-wikilink" {
                                    let target = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
                                    onOpenWikiLink?(target)
                                } else {
                                    openURL(url)
                                }
                            }
                        )
                        .frame(
                            maxWidth: .infinity,
                            minHeight: fillAvailableHeight ? 220 : 360,
                            maxHeight: fillAvailableHeight ? .infinity : nil
                        )
                        #else
                        TextEditor(text: $markdown)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .frame(
                                maxWidth: .infinity,
                                minHeight: fillAvailableHeight ? 220 : 320,
                                maxHeight: fillAvailableHeight ? .infinity : nil
                            )
                        #endif
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: fillAvailableHeight ? .infinity : nil, alignment: .topLeading)
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .background(accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .onDrop(of: [.image, .fileURL], isTargeted: $isDropTargeted) { providers in
                handleImageDrop(providers)
            }

            if !isRenderedPreview && !galleryAttachments.isEmpty {
                if fillAvailableHeight {
                    ScrollView(.vertical) {
                        attachmentsGallery(for: galleryAttachments)
                    }
                    .frame(maxHeight: 180)
                } else {
                    attachmentsGallery(for: galleryAttachments)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: fillAvailableHeight ? .infinity : nil, alignment: .topLeading)
        .onChange(of: attachments.map(\.id)) { _, _ in
            relocatePendingInsertedImagesIfNeeded()
        }
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: true
        ) { result in
            guard case .success(let urls) = result else { return }
            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    attachImageAtCursor(data, fileName: url.lastPathComponent)
                }
            }
        }
        .sheet(item: $expandedAttachment) { attachment in
            AttachmentLightboxSheet(attachment: attachment)
        }
    }

    // MARK: - Minimal Markdown Toolbar

    private var minimalMarkdownToolbar: some View {
        HStack(alignment: isRenderedPreview ? .center : .top, spacing: 6) {
            if !isRenderedPreview {
                FlowLayout(spacing: 2, lineSpacing: 4) {
                    toolbarButton(systemImage: "number", help: "\(L10n.insertHeading) (⌘⇧H · ⌘⌥1–3)") {
                        triggerFormat(.heading(level: nil))
                    }
                    toolbarButton(systemImage: "bold", help: "\(L10n.insertBold) (⌘B / ⌃B)") {
                        triggerFormat(.bold)
                    }
                    toolbarButton(systemImage: "italic", help: "\(L10n.insertItalic) (⌘I / ⌃I)") {
                        triggerFormat(.italic)
                    }
                    toolbarButton(systemImage: "strikethrough", help: "Tachado (⌘⇧X / ⌃⇧X)") {
                        triggerFormat(.strikethrough)
                    }
                    toolbarButton(systemImage: "chevron.left.forwardslash.chevron.right", help: "Código inline (⌘` / ⌘⇧C)") {
                        triggerFormat(.inlineCode)
                    }
                    toolbarButton(systemImage: "checklist", help: "\(L10n.insertChecklist) (⌘L · ⌘↩ marcar)") {
                        triggerFormat(.checklist)
                    }
                    toolbarButton(systemImage: "list.bullet", help: "Lista (⌘⇧8)") {
                        triggerFormat(.bulletList)
                    }
                    toolbarButton(systemImage: "chevron.right.square", help: "\(L10n.insertToggleList) (⌘⇧T)") {
                        triggerFormat(.toggleList)
                    }
                    toolbarButton(systemImage: "tablecells", help: "Inserir tabela") {
                        triggerFormat(.table)
                    }

                    Rectangle()
                        .fill(AppTheme.hairline.opacity(0.75))
                        .frame(width: 1, height: 14)
                        .padding(.horizontal, 3)

                    Button {
                        isLinkPopoverPresented = true
                    } label: {
                        Image(systemName: "link")
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.interactive(cornerRadius: 5))
                    .foregroundStyle(.secondary)
                    .help("\(L10n.insertLink) (⌘⇧K)")
                    .popover(isPresented: $isLinkPopoverPresented) {
                        linkPopoverContent
                    }

                    toolbarButton(systemImage: "photo", help: L10n.insertImage) {
                        isFileImporterPresented = true
                    }

                    toolbarButton(systemImage: "doc.on.clipboard", help: "Colar imagem do clipboard (⌘V)") {
                        #if os(macOS)
                        if let imgData = NoteClipboardImage.imageData(from: NSPasteboard.general) {
                            attachImageAtCursor(imgData, fileName: "colado-\(Int(Date().timeIntervalSince1970)).png")
                        }
                        #else
                        if let pngData = PlatformHelpers.pngDataFromClipboard() {
                            attachImageAtCursor(pngData, fileName: "colado-\(Int(Date().timeIntervalSince1970)).png")
                        }
                        #endif
                    }

                    toolbarButton(systemImage: "point.3.connected.trianglepath.dotted", help: "Citar ou criar subnota ([[ ou @)") {
                        appendInlineSnippet("[[")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Visualização formatada")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
            }

            // Single circular icon toggle: eye (switch to Formatted) <-> pencil (switch to MD)
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    isRenderedPreview.toggle()
                }
            } label: {
                Image(systemName: isRenderedPreview ? "pencil" : "eye")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isRenderedPreview ? accentColor : .secondary)
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(isRenderedPreview ? accentColor.opacity(0.14) : AppTheme.secondarySurface)
                    )
                    .overlay {
                        Circle()
                            .strokeBorder(
                                isRenderedPreview ? accentColor.opacity(0.35) : AppTheme.hairline.opacity(0.6),
                                lineWidth: 0.75
                            )
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(.interactiveCircle)
            .help(isRenderedPreview ? "Editar Markdown (⌘E)" : "Visualizar formatado (⌘E)")
            #if os(macOS)
            .keyboardShortcut("e", modifiers: .command)
            #endif
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(AppTheme.hairline.opacity(0.6))
                .frame(height: 0.75)
        }
    }

    private func wikiAutocompleteBar(query: String) -> some View {
        let suggestions = SecondBrainEngine.suggestWikiTargets(
            matching: query,
            in: availableWikiTargets,
            excludingNoteID: excludingNoteID
        )
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let exactMatchExists = suggestions.contains(where: {
            SecondBrainEngine.normalizeKey($0.title) == SecondBrainEngine.normalizeKey(trimmedQuery)
        })

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach(suggestions) { target in
                    Button {
                        markdown = SecondBrainEngine.completeTrailingWikiLink(in: markdown, with: target.title)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: target.isGlobal ? "globe" : "doc.text")
                                .font(.system(size: 10, weight: .semibold))
                            Text(target.title)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(target.isGlobal ? accentColor : .primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(target.isGlobal ? accentColor.opacity(0.14) : AppTheme.secondarySurface)
                        )
                    }
                    .buttonStyle(.interactiveCapsule)
                }

                if !trimmedQuery.isEmpty && !exactMatchExists {
                    Button {
                        markdown = SecondBrainEngine.completeTrailingWikiLink(in: markdown, with: trimmedQuery)
                        onCreateSubnoteInline?(trimmedQuery)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: onCreateSubnoteInline != nil ? "doc.badge.plus" : "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text(onCreateSubnoteInline != nil ? "Criar subnota \"\(trimmedQuery)\"" : "Criar \"\(trimmedQuery)\"")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(accentColor, in: Capsule())
                    }
                    .buttonStyle(.interactiveCapsule(hoverFill: AppTheme.prominentHoverOverlay))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .background(AppTheme.secondarySurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Formatted Markdown Reader View

    private var toggleScopeKey: String {
        excludingNoteID?.uuidString ?? "current-block"
    }

    private func isToggleExpanded(_ id: Int) -> Bool {
        expandedTogglesByScope[toggleScopeKey]?.contains(id) ?? false
    }

    private func toggleDisclosure(_ id: Int) {
        var set = expandedTogglesByScope[toggleScopeKey] ?? []
        if set.contains(id) {
            set.remove(id)
        } else {
            set.insert(id)
        }
        expandedTogglesByScope[toggleScopeKey] = set
    }

    private func collectRenderedAttachmentIDs(in lines: [RichNoteLine]) -> Set<UUID> {
        var ids = Set<UUID>()
        for line in lines {
            switch line {
            case .image(_, let id, _):
                ids.insert(id)
            case .toggleList(_, _, let bodyLines):
                ids.formUnion(collectRenderedAttachmentIDs(in: bodyLines))
            default:
                break
            }
        }
        return ids
    }

    private var formattedMarkdownView: some View {
        let lines = RichNoteDocument.parseLines(from: markdown)
        let renderedAttachmentIDs = collectRenderedAttachmentIDs(in: lines)
        let orphanAttachments = attachments.filter { !renderedAttachmentIDs.contains($0.id) }

        return VStack(alignment: .leading, spacing: 8) {
            if lines.isEmpty && attachments.isEmpty {
                Text("Nenhum conteúdo ainda. Clique em MD para começar a escrever.")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 12)
            } else {
                ForEach(lines) { line in
                    formattedLineView(line)
                }

                ForEach(orphanAttachments) { attachment in
                    formattedAttachmentView(attachment, caption: "")
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: fillAvailableHeight ? 220 : 360, alignment: .topLeading)
        .padding(.vertical, 6)
        .padding(.horizontal, 2)
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "mbl-wikilink" {
                let target = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
                onOpenWikiLink?(target)
                return .handled
            }
            return .systemAction
        })
    }

    @ViewBuilder
    private func formattedLineView(_ line: RichNoteLine) -> some View {
        switch line {
        case .empty:
            Spacer().frame(height: 6)

        case .heading(_, let level, let text):
            formattedInlineText(text)
                .font(
                    level == 1
                        ? .title2.weight(.bold)
                        : (level == 2 ? .title3.weight(.semibold) : .headline.weight(.semibold))
                )
                .foregroundStyle(.primary)
                .padding(.top, level == 1 ? 6 : 3)
                .textSelection(.enabled)

        case .checklist(let lineIndex, let isChecked, let text):
            Button {
                onToggleChecklistLine(lineIndex)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isChecked ? accentColor : .secondary)
                    formattedInlineText(text)
                        .font(.system(size: 14))
                        .strikethrough(isChecked, color: .secondary)
                        .foregroundStyle(isChecked ? .secondary : .primary)
                        .multilineTextAlignment(.leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.interactive(cornerRadius: 6))

        case .bullet(_, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(accentColor)
                formattedInlineText(text)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
            }

        case .image(_, let attachmentID, let caption):
            if let attachment = attachmentMap[attachmentID] {
                formattedAttachmentView(attachment, caption: caption)
            }

        case .toggleList(let id, let summary, let bodyLines):
            formattedToggleListView(id: id, summary: summary, bodyLines: bodyLines)

        case .table(_, let table):
            formattedTableView(table)

        case .paragraph(_, let text):
            formattedInlineText(text)
                .font(.system(size: 14))
                .foregroundStyle(.primary)
                .lineSpacing(4)
                .textSelection(.enabled)
        }
    }

    private func toggleBadgeText(for bodyLines: [RichNoteLine]) -> String? {
        var checklistDone = 0
        var checklistTotal = 0
        var contentCount = 0

        func walk(_ lines: [RichNoteLine]) {
            for item in lines {
                switch item {
                case .checklist(_, let checked, _):
                    checklistTotal += 1
                    if checked { checklistDone += 1 }
                    contentCount += 1
                case .toggleList(_, _, let nested):
                    contentCount += 1
                    walk(nested)
                case .empty:
                    break
                default:
                    contentCount += 1
                }
            }
        }
        walk(bodyLines)

        if checklistTotal > 0 {
            return "\(checklistDone)/\(checklistTotal)"
        }
        if contentCount > 0 {
            return "\(contentCount) \(contentCount == 1 ? "item" : "itens")"
        }
        return nil
    }

    private func formattedToggleListView(id: Int, summary: String, bodyLines: [RichNoteLine]) -> some View {
        let expanded = isToggleExpanded(id)
        let badge = toggleBadgeText(for: bodyLines)

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                    toggleDisclosure(id)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accentColor)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 14, height: 14)

                    formattedInlineText(summary.isEmpty ? "Detalhes" : summary)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 6)

                    if !expanded, let badge {
                        Text(badge)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(AppTheme.secondarySurface))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.interactive(cornerRadius: 9))

            if expanded {
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(accentColor.opacity(0.35))
                        .frame(width: 2)
                        .padding(.vertical, 2)

                    VStack(alignment: .leading, spacing: 6) {
                        if bodyLines.isEmpty {
                            Text("Lista vazia")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        } else {
                            ForEach(bodyLines) { child in
                                AnyView(formattedLineView(child))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 15)
                .padding(.trailing, 10)
                .padding(.bottom, 10)
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(AppTheme.secondarySurface.opacity(0.45))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(AppTheme.hairline.opacity(0.55), lineWidth: 0.75)
        }
    }

    private func swiftUIAlignment(for alignment: MarkdownTableAlignment) -> Alignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func swiftUITextAlignment(for alignment: MarkdownTableAlignment) -> TextAlignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func formattedTableView(_ table: MarkdownTable) -> some View {
        let colCount = table.columnCount
        return ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                // Header row
                GridRow {
                    ForEach(0..<colCount, id: \.self) { col in
                        let align = col < table.alignments.count ? table.alignments[col] : .leading
                        formattedInlineText(table.headers[col])
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(swiftUITextAlignment(for: align))
                            .frame(maxWidth: .infinity, alignment: swiftUIAlignment(for: align))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .textSelection(.enabled)
                            .overlay(alignment: .trailing) {
                                if col < colCount - 1 {
                                    Rectangle()
                                        .fill(AppTheme.hairline.opacity(0.6))
                                        .frame(width: 0.75)
                                }
                            }
                    }
                }
                .background(accentColor.opacity(0.09))

                if !table.rows.isEmpty {
                    Rectangle()
                        .fill(AppTheme.hairline.opacity(0.8))
                        .frame(height: 1)
                        .gridCellUnsizedAxes(.horizontal)
                }

                // Body rows
                ForEach(Array(table.rows.enumerated()), id: \.offset) { rowIndex, row in
                    if rowIndex > 0 {
                        Rectangle()
                            .fill(AppTheme.hairline.opacity(0.5))
                            .frame(height: 0.75)
                            .gridCellUnsizedAxes(.horizontal)
                    }
                    GridRow {
                        ForEach(0..<colCount, id: \.self) { col in
                            let align = col < table.alignments.count ? table.alignments[col] : .leading
                            let cellText = col < row.count ? row[col] : ""
                            formattedInlineText(cellText)
                                .font(.system(size: 13))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(swiftUITextAlignment(for: align))
                                .frame(maxWidth: .infinity, alignment: swiftUIAlignment(for: align))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .textSelection(.enabled)
                                .overlay(alignment: .trailing) {
                                    if col < colCount - 1 {
                                        Rectangle()
                                            .fill(AppTheme.hairline.opacity(0.45))
                                            .frame(width: 0.75)
                                    }
                                }
                        }
                    }
                    .background(rowIndex % 2 == 1 ? AppTheme.secondarySurface.opacity(0.45) : Color.clear)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(AppTheme.hairline.opacity(0.75), lineWidth: 0.75)
            }
        }
        .padding(.vertical, 2)
    }

    private func formattedInlineText(_ raw: String) -> Text {
        // Convert [[WikiLink]] to clickable Markdown links using custom scheme
        var transformed = raw
        if let regex = try? NSRegularExpression(pattern: #"\[\[([^\]\n]+)\]\]"#) {
            let ns = transformed as NSString
            let matches = regex.matches(in: transformed, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                let inner = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if let encoded = inner.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                   let swiftRange = Range(match.range, in: transformed) {
                    transformed.replaceSubrange(swiftRange, with: "[\(inner)](mbl-wikilink://open/\(encoded))")
                }
            }
        }
        if let attributed = try? AttributedString(
            markdown: transformed,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(raw)
    }

    private func formattedAttachmentView(_ attachment: BlockAttachment, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let img = PlatformHelpers.swiftUIImage(from: attachment.imageData) {
                ZStack(alignment: .topTrailing) {
                    img
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .onTapGesture {
                            expandedAttachment = attachment
                        }

                    Button {
                        onRemoveAttachment(attachment)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.callout)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.black.opacity(0.6))
                            .padding(6)
                    }
                    .buttonStyle(.interactiveIcon)
                    .help("Remover imagem")
                }
            }
            if !caption.isEmpty {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func toolbarButton(systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.interactive(cornerRadius: 5))
        .foregroundStyle(.secondary)
        .help(help)
    }

    private var linkPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Inserir Link")
                .font(.subheadline.weight(.semibold))
            TextField(L10n.linkLabelPlaceholder, text: $linkLabelDraft)
                .textFieldStyle(.roundedBorder)
            TextField(L10n.linkURLPlaceholder, text: $linkURLDraft)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(L10n.cancel) {
                    isLinkPopoverPresented = false
                }
                Button(L10n.add) {
                    let rawURL = linkURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !rawURL.isEmpty else { return }
                    let normalized = rawURL.contains("://") ? rawURL : "https://\(rawURL)"
                    let label = linkLabelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    let snippet = label.isEmpty ? normalized : "[\(label)](\(normalized))"
                    appendInlineSnippet(snippet)
                    linkLabelDraft = ""
                    linkURLDraft = ""
                    isLinkPopoverPresented = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(linkURLDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    // MARK: - Orphan Attachments Gallery

    private func attachmentsGallery(for items: [BlockAttachment]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            ForEach(items) { attachment in
                if let img = PlatformHelpers.swiftUIImage(from: attachment.imageData) {
                    ZStack(alignment: .topTrailing) {
                        img
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .onTapGesture {
                                expandedAttachment = attachment
                            }

                        Button {
                            onRemoveAttachment(attachment)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.callout)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.black.opacity(0.6))
                                .padding(6)
                        }
                        .buttonStyle(.interactiveIcon)
                        .help("Remover imagem")
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func attachImageAtCursor(_ data: Data, fileName: String) {
        if cursorState.pendingImageInsertion == nil {
            let fallbackOffset = (markdown as NSString).length
            let insertionOffset = min(cursorState.markdownOffset ?? fallbackOffset, fallbackOffset)
            cursorState.pendingImageInsertion = PendingImageInsertion(
                insertionOffset: insertionOffset,
                originalMarkdown: markdown,
                existingAttachmentIDs: Set(attachments.map(\.id))
            )
        }
        onAttachImage(data, fileName)
    }

    private func relocatePendingInsertedImagesIfNeeded() {
        guard let pending = cursorState.pendingImageInsertion else { return }
        let newAttachments = attachments.filter { !pending.existingAttachmentIDs.contains($0.id) }
        guard !newAttachments.isEmpty else { return }
        cursorState.pendingImageInsertion = nil

        let originalLength = (pending.originalMarkdown as NSString).length
        let clampedOffset = max(0, min(pending.insertionOffset, originalLength))

        // If cursor was already at the end of the note, PlannerViewModel's append is already in place.
        if clampedOffset >= originalLength {
            cursorState.desiredCursorMarkdownOffset = (markdown as NSString).length
            return
        }

        let tokens = newAttachments.map { "![](\(RichNoteDocument.attachmentScheme)\($0.id.uuidString))" }
        let result = InlineAttachmentMarkdown.insertTokens(
            tokens,
            into: pending.originalMarkdown,
            atUTF16Offset: clampedOffset
        )
        cursorState.desiredCursorMarkdownOffset = result.newCursorUTF16Offset
        if markdown != result.markdown {
            markdown = result.markdown
        }
    }

    private func triggerFormat(_ action: MarkdownFormatAction) {
        #if os(macOS)
        pendingFormatCommand = PendingMarkdownFormat(action: action)
        #else
        let ns = markdown as NSString
        let result = MarkdownFormattingEngine.apply(action, to: markdown, selection: NSRange(location: ns.length, length: 0))
        let mutable = NSMutableString(string: markdown)
        mutable.replaceCharacters(in: result.replaceRange, with: result.replacement)
        markdown = mutable as String
        #endif
    }

    private func appendBlockPrefix(_ prefix: String) {
        if markdown.isEmpty || markdown.hasSuffix("\n") {
            markdown += prefix
        } else {
            markdown += "\n" + prefix
        }
    }

    private func appendInlineSnippet(_ snippet: String) {
        if markdown.isEmpty || markdown.hasSuffix(" ") || markdown.hasSuffix("\n") {
            markdown += snippet
        } else {
            markdown += " " + snippet
        }
    }

    private func handleImageDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, let data = try? Data(contentsOf: url) else { return }
                    let fileName = url.lastPathComponent
                    DispatchQueue.main.async {
                        attachImageAtCursor(data, fileName: fileName)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                handled = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    DispatchQueue.main.async {
                        attachImageAtCursor(data, fileName: "anexo-\(Int(Date().timeIntervalSince1970)).png")
                    }
                }
            }
        }
        return handled
    }
}

/// Lightweight wrapping horizontal layout so toolbar controls wrap cleanly onto multiple rows with no horizontal scroll.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 2
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentLineWidth: CGFloat = 0
        var currentLineHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var maxLineWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentLineWidth > 0 && currentLineWidth + spacing + size.width > maxWidth {
                totalHeight += currentLineHeight + lineSpacing
                maxLineWidth = max(maxLineWidth, currentLineWidth)
                currentLineWidth = size.width
                currentLineHeight = size.height
            } else {
                currentLineWidth = currentLineWidth == 0 ? size.width : (currentLineWidth + spacing + size.width)
                currentLineHeight = max(currentLineHeight, size.height)
            }
        }

        totalHeight += currentLineHeight
        maxLineWidth = max(maxLineWidth, currentLineWidth)
        let resolvedWidth = maxWidth.isFinite ? maxWidth : maxLineWidth
        return CGSize(width: resolvedWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var lines: [[(subview: LayoutSubview, size: CGSize)]] = []
        var currentLine: [(subview: LayoutSubview, size: CGSize)] = []
        var currentLineWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if !currentLine.isEmpty && currentLineWidth + spacing + size.width > bounds.width {
                lines.append(currentLine)
                currentLine = [(subview, size)]
                currentLineWidth = size.width
            } else {
                currentLine.append((subview, size))
                currentLineWidth = currentLineWidth == 0 ? size.width : (currentLineWidth + spacing + size.width)
            }
        }
        if !currentLine.isEmpty {
            lines.append(currentLine)
        }

        var y = bounds.minY
        for line in lines {
            let lineHeight = line.map(\.size.height).max() ?? 0
            var x = bounds.minX
            for item in line {
                let itemY = y + (lineHeight - item.size.height) / 2
                item.subview.place(
                    at: CGPoint(x: x, y: itemY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(item.size)
                )
                x += item.size.width + spacing
            }
            y += lineHeight + lineSpacing
        }
    }
}

private struct PendingImageInsertion {
    let insertionOffset: Int
    let originalMarkdown: String
    let existingAttachmentIDs: Set<UUID>
}

@MainActor
private final class EditorCursorState {
    var markdownOffset: Int? = nil
    var pendingImageInsertion: PendingImageInsertion? = nil
    var desiredCursorMarkdownOffset: Int? = nil
}

/// Shared parser & cursor-insertion helpers for `![caption](attachment://<UUID>)` tokens.
private enum InlineAttachmentMarkdown {
    static let regex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"!\[([^\]\n]*)\]\(attachment://([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})\)"#,
        options: [.caseInsensitive]
    )

    static func referencedAttachmentIDs(in markdown: String) -> Set<UUID> {
        guard let regex, !markdown.isEmpty else { return [] }
        let ns = markdown as NSString
        let matches = regex.matches(in: markdown, range: NSRange(location: 0, length: ns.length))
        var ids = Set<UUID>()
        for match in matches {
            let uuidStr = ns.substring(with: match.range(at: 2))
            if let uuid = UUID(uuidString: uuidStr) {
                ids.insert(uuid)
            }
        }
        return ids
    }

    static func insertTokens(
        _ tokens: [String],
        into markdown: String,
        atUTF16Offset offset: Int
    ) -> (markdown: String, newCursorUTF16Offset: Int) {
        let ns = markdown as NSString
        let clamped = max(0, min(offset, ns.length))
        let prefix = ns.substring(to: clamped)
        let suffix = ns.substring(from: clamped)

        let leadingNewline = (!prefix.isEmpty && !prefix.hasSuffix("\n")) ? "\n" : ""
        let trailingNewline = (suffix.isEmpty || !suffix.hasPrefix("\n")) ? "\n" : ""
        let joinedTokens = tokens.joined(separator: "\n")
        let insertion = leadingNewline + joinedTokens + trailingNewline

        let updated = prefix + insertion + suffix
        let newCursor = (prefix as NSString).length + (insertion as NSString).length
        return (updated, newCursor)
    }
}

private struct PendingMarkdownFormat: Equatable {
    let id = UUID()
    let action: MarkdownFormatAction
}

/// Full-size preview sheet when tapping an attached image.
private struct AttachmentLightboxSheet: View {
    @Environment(\.dismiss) private var dismiss
    let attachment: BlockAttachment

    var body: some View {
        NavigationStack {
            Group {
                if let img = PlatformHelpers.swiftUIImage(from: attachment.imageData) {
                    img
                        .resizable()
                        .scaledToFit()
                        .padding()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.canvasBackground)
            .navigationTitle(attachment.fileName)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.close) { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 420)
        #endif
    }
}

#if os(macOS)
// MARK: - Live-Styled Markdown NSTextView (Bear / Obsidian / Apple Notes style)

private final class InlineImageAttachmentCell: NSTextAttachmentCell {
    private let originalImageSize: NSSize

    @MainActor
    init(inlineImage: NSImage) {
        self.originalImageSize = inlineImage.size
        super.init(imageCell: inlineImage)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        guard let image = self.image else { return }
        NSGraphicsContext.saveGraphicsState()
        let path = NSBezierPath(roundedRect: cellFrame, xRadius: 10, yRadius: 10)
        path.addClip()
        image.draw(
            in: cellFrame,
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
        NSColor.separatorColor.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 1.0
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func cellFrame(
        for textContainer: NSTextContainer,
        proposedLineFragment lineFrag: NSRect,
        glyphPosition position: NSPoint,
        characterIndex charIndex: Int
    ) -> NSRect {
        guard originalImageSize.width > 0, originalImageSize.height > 0 else {
            return NSRect(x: 0, y: 0, width: 120, height: 80)
        }
        let padding = textContainer.lineFragmentPadding * 2
        let availableWidth = max(120, textContainer.size.width - padding - 4)
        let maxHeight: CGFloat = 260
        let scale = min(availableWidth / originalImageSize.width, maxHeight / originalImageSize.height, 1.0)
        let width = max(48, floor(originalImageSize.width * scale))
        let height = max(48, floor(originalImageSize.height * scale))
        return NSRect(x: 0, y: -4, width: width, height: height)
    }
}

private protocol MarkdownTokenAttachment: AnyObject {
    var markdownToken: String { get }
}

private final class InlineImageTextAttachment: NSTextAttachment, MarkdownTokenAttachment {
    let attachmentID: UUID
    let markdownToken: String

    @MainActor
    init(attachmentID: UUID, markdownToken: String, image: NSImage) {
        self.attachmentID = attachmentID
        self.markdownToken = markdownToken
        super.init(data: nil, ofType: nil)
        let cell = InlineImageAttachmentCell(inlineImage: image)
        cell.attachment = self
        self.attachmentCell = cell
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private final class CollapsedToggleAttachmentCell: NSTextAttachmentCell {
    private let summaryText: String
    private let itemCount: Int
    private let accentColor: NSColor

    @MainActor
    init(summaryText: String, itemCount: Int, accentColor: NSColor) {
        self.summaryText = summaryText.isEmpty ? "Detalhes" : summaryText
        self.itemCount = itemCount
        self.accentColor = accentColor
        super.init(textCell: "")
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        NSGraphicsContext.saveGraphicsState()
        let rect = cellFrame.insetBy(dx: 0.5, dy: 1.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)

        NSColor.quaternaryLabelColor.withAlphaComponent(0.18).setFill()
        path.fill()
        NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
        path.lineWidth = 0.75
        path.stroke()

        // Draw crisp right-pointing triangle indicator `▸`
        let chevronAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: accentColor
        ]
        let chevron = NSAttributedString(string: "▸", attributes: chevronAttrs)
        let chevronSize = chevron.size()
        let chevronPoint = NSPoint(
            x: rect.minX + 10,
            y: rect.midY - chevronSize.height / 2 - 0.5
        )
        chevron.draw(at: chevronPoint)

        // Optional item count badge on the right
        var rightEdge = rect.maxX - 10
        if itemCount > 0 {
            let badgeText = "\(itemCount) \(itemCount == 1 ? "item" : "itens")"
            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            let badge = NSAttributedString(string: badgeText, attributes: badgeAttrs)
            let badgeSize = badge.size()
            let pillWidth = badgeSize.width + 12
            let pillHeight = badgeSize.height + 4
            let pillRect = NSRect(
                x: rightEdge - pillWidth,
                y: rect.midY - pillHeight / 2,
                width: pillWidth,
                height: pillHeight
            )
            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillHeight / 2, yRadius: pillHeight / 2)
            NSColor.quaternaryLabelColor.withAlphaComponent(0.25).setFill()
            pillPath.fill()
            badge.draw(at: NSPoint(x: pillRect.minX + 6, y: pillRect.midY - badgeSize.height / 2))
            rightEdge = pillRect.minX - 8
        }

        // Draw summary title
        let titleStyle = NSMutableParagraphStyle()
        titleStyle.lineBreakMode = .byTruncatingTail
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13.5, weight: .semibold),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: titleStyle
        ]
        let title = NSAttributedString(string: summaryText, attributes: titleAttrs)
        let titleHeight = title.size().height
        let titleX = chevronPoint.x + chevronSize.width + 8
        let titleRect = NSRect(
            x: titleX,
            y: rect.midY - titleHeight / 2,
            width: max(24, rightEdge - titleX),
            height: titleHeight
        )
        title.draw(in: titleRect)

        NSGraphicsContext.restoreGraphicsState()
    }

    override func cellFrame(
        for textContainer: NSTextContainer,
        proposedLineFragment lineFrag: NSRect,
        glyphPosition position: NSPoint,
        characterIndex charIndex: Int
    ) -> NSRect {
        let padding = textContainer.lineFragmentPadding * 2
        let availableWidth = max(160, textContainer.size.width - padding - 4)
        return NSRect(x: 0, y: -7, width: availableWidth, height: 30)
    }
}

private final class CollapsedToggleTextAttachment: NSTextAttachment, MarkdownTokenAttachment {
    let rawMarkdown: String
    let summaryText: String
    let itemCount: Int
    let toggleKey: String

    var markdownToken: String { rawMarkdown }

    @MainActor
    init(rawMarkdown: String, summaryText: String, itemCount: Int, toggleKey: String, accentColor: NSColor) {
        self.rawMarkdown = rawMarkdown
        self.summaryText = summaryText
        self.itemCount = itemCount
        self.toggleKey = toggleKey
        super.init(data: nil, ofType: nil)
        let cell = CollapsedToggleAttachmentCell(
            summaryText: summaryText,
            itemCount: itemCount,
            accentColor: accentColor
        )
        cell.attachment = self
        self.attachmentCell = cell
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private final class ConstrainedMarkdownScrollView: NSScrollView {
    var fillsAvailableHeight: Bool = false

    override var intrinsicContentSize: NSSize {
        NSSize(
            width: NSView.noIntrinsicMetric,
            height: fillsAvailableHeight ? NSView.noIntrinsicMetric : 380
        )
    }

    override func layout() {
        super.layout()
        if let textView = documentView as? NSTextView {
            let width = max(140, contentSize.width)
            let minHeight = max(220, contentSize.height)
            let widthChanged = abs(textView.frame.width - width) > 0.5
            if widthChanged {
                textView.frame.size.width = width
            }
            if abs(textView.minSize.height - minHeight) > 0.5 {
                textView.minSize = NSSize(width: 0, height: minHeight)
            }
            if textView.frame.height < minHeight {
                textView.frame.size.height = minHeight
            }
            textView.textContainer?.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
            if widthChanged, let storage = textView.textStorage, storage.length > 0 {
                textView.layoutManager?.invalidateLayout(
                    forCharacterRange: NSRange(location: 0, length: storage.length),
                    actualCharacterRange: nil
                )
            }
        }
    }
}

private struct LiveMarkdownMacTextView: NSViewRepresentable {
    @Binding var text: String
    let attachments: [BlockAttachment]
    let accentNSColor: NSColor
    let fillAvailableHeight: Bool
    @Binding var pendingFormatCommand: PendingMarkdownFormat?
    let cursorState: EditorCursorState
    let onPasteImage: (Data) -> Void
    let onTapAttachment: (BlockAttachment) -> Void
    let onOpenURL: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = ConstrainedMarkdownScrollView()
        scrollView.fillsAvailableHeight = fillAvailableHeight
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        scrollView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if fillAvailableHeight {
            scrollView.setContentHuggingPriority(.defaultLow, for: .vertical)
            scrollView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        }

        let textView = LiveMarkdownNSTextView()
        textView.delegate = context.coordinator
        textView.onPasteImage = onPasteImage
        textView.onOpenURL = onOpenURL
        textView.accentNSColor = accentNSColor
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 2, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.minSize = NSSize(width: 0, height: 340)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 320, height: CGFloat.greatestFiniteMagnitude)
        textView.linkTextAttributes = [
            .foregroundColor: accentNSColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]

        let attachmentsMap = Dictionary(uniqueKeysWithValues: attachments.map { ($0.id, $0) })
        context.coordinator.isProgrammaticUpdate = true
        textView.loadMarkdown(text, attachmentsByID: attachmentsMap)
        context.coordinator.isProgrammaticUpdate = false
        cursorState.markdownOffset = textView.markdownOffset(forDisplayOffset: textView.selectedRange().location)

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        if let constrained = nsView as? ConstrainedMarkdownScrollView,
           constrained.fillsAvailableHeight != fillAvailableHeight {
            constrained.fillsAvailableHeight = fillAvailableHeight
            constrained.invalidateIntrinsicContentSize()
        }
        guard let textView = nsView.documentView as? LiveMarkdownNSTextView else { return }
        context.coordinator.parent = self
        textView.onPasteImage = onPasteImage
        textView.onOpenURL = onOpenURL

        let accentChanged = textView.accentNSColor != accentNSColor
        textView.accentNSColor = accentNSColor
        textView.linkTextAttributes = [
            .foregroundColor: accentNSColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]

        let attachmentsMap = Dictionary(uniqueKeysWithValues: attachments.map { ($0.id, $0) })
        textView.pruneImageCache(validIDs: Set(attachmentsMap.keys))

        let currentSerialized = textView.serializedMarkdown()
        let expectedRenderedIDs = textView.resolvableAttachmentIDs(in: text, attachmentsByID: attachmentsMap)
        let actualRenderedIDs = textView.renderedAttachmentIDs(attachmentsByID: attachmentsMap)
        let needsReload = (currentSerialized != text) || (expectedRenderedIDs != actualRenderedIDs)

        if needsReload {
            let targetMarkdownCursor: Int
            let savedSelectionLength: Int
            if let desired = cursorState.desiredCursorMarkdownOffset {
                targetMarkdownCursor = desired
                savedSelectionLength = 0
                cursorState.desiredCursorMarkdownOffset = nil
            } else {
                let currentSel = textView.selectedRange()
                targetMarkdownCursor = textView.markdownOffset(forDisplayOffset: currentSel.location)
                savedSelectionLength = currentSel.length
            }

            context.coordinator.isProgrammaticUpdate = true
            textView.loadMarkdown(text, attachmentsByID: attachmentsMap)
            let storageLen = textView.textStorage?.length ?? 0
            let newLoc = min(textView.displayOffset(forMarkdownOffset: targetMarkdownCursor), storageLen)
            let newLen = min(savedSelectionLength, max(0, storageLen - newLoc))
            textView.setSelectedRange(NSRange(location: newLoc, length: newLen))
            cursorState.markdownOffset = textView.markdownOffset(forDisplayOffset: newLoc)
            context.coordinator.isProgrammaticUpdate = false
        } else if let desired = cursorState.desiredCursorMarkdownOffset {
            cursorState.desiredCursorMarkdownOffset = nil
            let storageLen = textView.textStorage?.length ?? 0
            let newLoc = min(textView.displayOffset(forMarkdownOffset: desired), storageLen)
            textView.setSelectedRange(NSRange(location: newLoc, length: 0))
            cursorState.markdownOffset = textView.markdownOffset(forDisplayOffset: newLoc)
        } else if accentChanged {
            textView.restyleMarkdown()
        }

        if let command = pendingFormatCommand, context.coordinator.lastHandledFormatID != command.id {
            context.coordinator.lastHandledFormatID = command.id
            textView.window?.makeFirstResponder(textView)
            textView.applyFormat(command.action)
            DispatchQueue.main.async {
                if pendingFormatCommand?.id == command.id {
                    pendingFormatCommand = nil
                }
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LiveMarkdownMacTextView
        var isProgrammaticUpdate = false
        var lastHandledFormatID: UUID? = nil

        init(_ parent: LiveMarkdownMacTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate,
                  let textView = notification.object as? LiveMarkdownNSTextView else { return }
            let current = textView.serializedMarkdown()
            textView.restyleMarkdown()
            parent.cursorState.markdownOffset = textView.markdownOffset(forDisplayOffset: textView.selectedRange().location)
            if parent.text != current {
                parent.text = current
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isProgrammaticUpdate,
                  let textView = notification.object as? LiveMarkdownNSTextView else { return }
            parent.cursorState.markdownOffset = textView.markdownOffset(forDisplayOffset: textView.selectedRange().location)
        }

        func textView(
            _ textView: NSTextView,
            clickedOn cell: NSTextAttachmentCellProtocol,
            in cellFrame: NSRect,
            at charIndex: Int
        ) {
            if let collapsedToggle = cell.attachment as? CollapsedToggleTextAttachment,
               let liveTextView = textView as? LiveMarkdownNSTextView {
                isProgrammaticUpdate = true
                liveTextView.expandToggle(at: charIndex, attachment: collapsedToggle)
                isProgrammaticUpdate = false
                return
            }
            if let inlineAttachment = cell.attachment as? InlineImageTextAttachment,
               let blockAttachment = parent.attachments.first(where: { $0.id == inlineAttachment.attachmentID }) {
                parent.onTapAttachment(blockAttachment)
            }
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            if let url = link as? URL {
                parent.onOpenURL(url)
                return true
            } else if let str = link as? String, let url = URL(string: str) {
                parent.onOpenURL(url)
                return true
            }
            return false
        }
    }
}

private final class LiveMarkdownNSTextView: ImagePasteTextView {
    var onOpenURL: ((URL) -> Void)?
    var accentNSColor: NSColor = .controlAccentColor
    private var imageCache: [UUID: NSImage] = [:]
    private var lastAttachmentsByID: [UUID: BlockAttachment] = [:]
    private var collapsedToggleKeys: Set<String> = []
    private var expandedToggleIndicators: [(hitRange: NSRange, block: MarkdownToggleBlockRange)] = []

    private static let baseFont = NSFont.systemFont(ofSize: 14, weight: .regular)
    private static let boldFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
    private static let italicFont: NSFont = {
        NSFontManager.shared.convert(NSFont.systemFont(ofSize: 14, weight: .regular), toHaveTrait: .italicFontMask)
    }()
    private static let codeFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private static let tableFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private static let tableHeaderFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .semibold)
    private static let h1Font = NSFont.systemFont(ofSize: 20, weight: .bold)
    private static let h2Font = NSFont.systemFont(ofSize: 16.5, weight: .semibold)
    private static let h3Font = NSFont.systemFont(ofSize: 14.5, weight: .semibold)
    private static let toggleTagFont = NSFont.systemFont(ofSize: 9.5, weight: .regular)
    private static let hiddenSummaryTagFont = NSFont.systemFont(ofSize: 3.0, weight: .regular)

    private static let baseParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4.5
        style.paragraphSpacing = 4
        return style
    }()

    private static let toggleTagParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 1
        style.paragraphSpacing = 1
        return style
    }()

    private static let toggleBodyParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4.5
        style.paragraphSpacing = 4
        style.firstLineHeadIndent = 16
        style.headIndent = 16
        return style
    }()

    private static let imageParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 2
        style.paragraphSpacingBefore = 4
        style.paragraphSpacing = 6
        return style
    }()

    private static let tableParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        style.paragraphSpacing = 1.5
        style.paragraphSpacingBefore = 0
        return style
    }()

    private static func toggleKey(for rawMarkdown: String) -> String {
        rawMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Inline Image Attachment Serialization & Loading

    func pruneImageCache(validIDs: Set<UUID>) {
        if imageCache.count > validIDs.count {
            imageCache = imageCache.filter { validIDs.contains($0.key) }
        }
    }

    private func cachedImage(for attachment: BlockAttachment) -> NSImage? {
        if let existing = imageCache[attachment.id] {
            return existing
        }
        guard let decoded = NSImage(data: attachment.imageData) else { return nil }
        imageCache[attachment.id] = decoded
        return decoded
    }

    func resolvableAttachmentIDs(in markdown: String, attachmentsByID: [UUID: BlockAttachment]) -> [UUID] {
        guard let regex = InlineAttachmentMarkdown.regex, !markdown.isEmpty else { return [] }
        let ns = markdown as NSString
        let matches = regex.matches(in: markdown, range: NSRange(location: 0, length: ns.length))
        var result: [UUID] = []
        for match in matches {
            let uuidStr = ns.substring(with: match.range(at: 2))
            if let uuid = UUID(uuidString: uuidStr),
               let att = attachmentsByID[uuid],
               cachedImage(for: att) != nil {
                result.append(uuid)
            }
        }
        return result
    }

    func renderedAttachmentIDs(attachmentsByID: [UUID: BlockAttachment]) -> [UUID] {
        guard let storage = textStorage, storage.length > 0 else { return [] }
        var ids: [UUID] = []
        let fullRange = NSRange(location: 0, length: storage.length)
        storage.enumerateAttribute(.attachment, in: fullRange, options: []) { value, range, _ in
            if let inline = value as? InlineImageTextAttachment {
                for _ in 0..<range.length {
                    ids.append(inline.attachmentID)
                }
            } else if let collapsed = value as? CollapsedToggleTextAttachment {
                let nestedIDs = resolvableAttachmentIDs(in: collapsed.rawMarkdown, attachmentsByID: attachmentsByID)
                for _ in 0..<range.length {
                    ids.append(contentsOf: nestedIDs)
                }
            }
        }
        return ids
    }

    private func buildInlineImageAttributedString(
        from markdown: String,
        attachmentsByID: [UUID: BlockAttachment]
    ) -> NSMutableAttributedString {
        let built = NSMutableAttributedString()
        let ns = markdown as NSString

        if let regex = InlineAttachmentMarkdown.regex, ns.length > 0 {
            let matches = regex.matches(in: markdown, range: NSRange(location: 0, length: ns.length))
            var cursor = 0
            for match in matches {
                if match.range.location > cursor {
                    let segment = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                    built.append(NSAttributedString(string: segment))
                }
                let fullToken = ns.substring(with: match.range)
                let uuidStr = ns.substring(with: match.range(at: 2))
                if let uuid = UUID(uuidString: uuidStr),
                   let att = attachmentsByID[uuid],
                   let nsImage = cachedImage(for: att) {
                    let textAttachment = InlineImageTextAttachment(
                        attachmentID: uuid,
                        markdownToken: fullToken,
                        image: nsImage
                    )
                    built.append(NSAttributedString(attachment: textAttachment))
                } else {
                    built.append(NSAttributedString(string: fullToken))
                }
                cursor = NSMaxRange(match.range)
            }
            if cursor < ns.length {
                built.append(NSAttributedString(string: ns.substring(from: cursor)))
            }
        } else {
            built.append(NSAttributedString(string: markdown))
        }
        return built
    }

    func loadMarkdown(_ markdown: String, attachmentsByID: [UUID: BlockAttachment]) {
        guard let storage = textStorage else { return }
        lastAttachmentsByID = attachmentsByID

        let built = NSMutableAttributedString()
        let ns = markdown as NSString
        let toggleBlocks = RichNoteDocument.findToggleBlockRanges(in: markdown)

        if !toggleBlocks.isEmpty && !collapsedToggleKeys.isEmpty {
            var cursor = 0
            for block in toggleBlocks {
                let rawBlock = ns.substring(with: block.fullRange)
                let key = Self.toggleKey(for: rawBlock)
                if collapsedToggleKeys.contains(key) {
                    if block.fullRange.location > cursor {
                        let segment = ns.substring(with: NSRange(location: cursor, length: block.fullRange.location - cursor))
                        built.append(buildInlineImageAttributedString(from: segment, attachmentsByID: attachmentsByID))
                    }
                    let collapsedAttachment = CollapsedToggleTextAttachment(
                        rawMarkdown: rawBlock,
                        summaryText: block.summaryText,
                        itemCount: block.bodyItemCount,
                        toggleKey: key,
                        accentColor: accentNSColor
                    )
                    built.append(NSAttributedString(attachment: collapsedAttachment))
                    cursor = NSMaxRange(block.fullRange)
                }
            }
            if cursor < ns.length {
                let tail = ns.substring(from: cursor)
                built.append(buildInlineImageAttributedString(from: tail, attachmentsByID: attachmentsByID))
            }
        } else {
            built.append(buildInlineImageAttributedString(from: markdown, attachmentsByID: attachmentsByID))
        }

        storage.beginEditing()
        storage.setAttributedString(built)
        storage.endEditing()
        restyleMarkdown()
    }

    func collapseToggle(block: MarkdownToggleBlockRange) {
        guard let storage = textStorage,
              NSMaxRange(block.fullRange) <= storage.length else { return }
        let rawBlock = serializedMarkdown(in: block.fullRange)
        let key = Self.toggleKey(for: rawBlock)
        collapsedToggleKeys.insert(key)

        let attachment = CollapsedToggleTextAttachment(
            rawMarkdown: rawBlock,
            summaryText: block.summaryText,
            itemCount: block.bodyItemCount,
            toggleKey: key,
            accentColor: accentNSColor
        )
        let replacement = NSAttributedString(attachment: attachment)

        storage.beginEditing()
        storage.replaceCharacters(in: block.fullRange, with: replacement)
        storage.endEditing()
        restyleMarkdown()
        let cursorAfter = min(block.fullRange.location + 1, storage.length)
        setSelectedRange(NSRange(location: cursorAfter, length: 0))
        needsDisplay = true
    }

    func expandToggle(at charIndex: Int, attachment: CollapsedToggleTextAttachment) {
        guard let storage = textStorage,
              charIndex >= 0,
              charIndex < storage.length else { return }
        collapsedToggleKeys.remove(attachment.toggleKey)

        let expanded = buildInlineImageAttributedString(
            from: attachment.rawMarkdown,
            attachmentsByID: lastAttachmentsByID
        )
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: charIndex, length: 1), with: expanded)
        storage.endEditing()
        restyleMarkdown()

        let cursorLocation = min(charIndex + expanded.length, storage.length)
        setSelectedRange(NSRange(location: cursorLocation, length: 0))
        needsDisplay = true
    }

    func serializedMarkdown(in targetRange: NSRange? = nil) -> String {
        guard let storage = textStorage else { return string }
        let range = targetRange ?? NSRange(location: 0, length: storage.length)
        guard range.length > 0, NSMaxRange(range) <= storage.length else { return "" }

        let nsString = storage.string as NSString
        var result = ""
        var cursor = range.location

        storage.enumerateAttribute(.attachment, in: range, options: []) { value, attrRange, _ in
            if let tokenAttachment = value as? MarkdownTokenAttachment {
                if attrRange.location > cursor {
                    result += nsString.substring(with: NSRange(location: cursor, length: attrRange.location - cursor))
                }
                for _ in 0..<attrRange.length {
                    result += tokenAttachment.markdownToken
                }
                cursor = NSMaxRange(attrRange)
            }
        }

        let end = NSMaxRange(range)
        if cursor < end {
            result += nsString.substring(with: NSRange(location: cursor, length: end - cursor))
        }
        return result
    }

    func markdownOffset(forDisplayOffset displayOffset: Int) -> Int {
        guard let storage = textStorage else { return displayOffset }
        let clamped = max(0, min(displayOffset, storage.length))
        guard clamped > 0 else { return 0 }
        let prefixRange = NSRange(location: 0, length: clamped)
        var mdOffset = 0
        var cursor = 0

        storage.enumerateAttribute(.attachment, in: prefixRange, options: []) { value, range, _ in
            if let tokenAttachment = value as? MarkdownTokenAttachment {
                if range.location > cursor {
                    mdOffset += (range.location - cursor)
                }
                mdOffset += (tokenAttachment.markdownToken as NSString).length * range.length
                cursor = NSMaxRange(range)
            }
        }
        if cursor < clamped {
            mdOffset += (clamped - cursor)
        }
        return mdOffset
    }

    func displayOffset(forMarkdownOffset targetMarkdownOffset: Int) -> Int {
        guard let storage = textStorage, storage.length > 0 else { return 0 }
        if targetMarkdownOffset <= 0 { return 0 }

        var mdPos = 0
        var displayPos = 0
        var resolved: Int? = nil
        let fullRange = NSRange(location: 0, length: storage.length)

        storage.enumerateAttribute(.attachment, in: fullRange, options: []) { value, range, stop in
            if range.location > displayPos {
                let plainLen = range.location - displayPos
                if targetMarkdownOffset <= mdPos + plainLen {
                    resolved = displayPos + (targetMarkdownOffset - mdPos)
                    stop.pointee = true
                    return
                }
                mdPos += plainLen
                displayPos = range.location
            }

            if let tokenAttachment = value as? MarkdownTokenAttachment {
                let tokenLen = (tokenAttachment.markdownToken as NSString).length * range.length
                if targetMarkdownOffset <= mdPos + tokenLen {
                    resolved = NSMaxRange(range)
                    stop.pointee = true
                    return
                }
                mdPos += tokenLen
                displayPos = NSMaxRange(range)
            } else {
                let plainLen = range.length
                if targetMarkdownOffset <= mdPos + plainLen {
                    resolved = displayPos + (targetMarkdownOffset - mdPos)
                    stop.pointee = true
                    return
                }
                mdPos += plainLen
                displayPos = NSMaxRange(range)
            }
        }

        if let resolved {
            return resolved
        }
        if displayPos < storage.length {
            let remaining = storage.length - displayPos
            if targetMarkdownOffset <= mdPos + remaining {
                return displayPos + (targetMarkdownOffset - mdPos)
            }
        }
        return storage.length
    }

    override func copy(_ sender: Any?) {
        let sel = selectedRange()
        guard sel.length > 0 else {
            super.copy(sender)
            return
        }
        let md = serializedMarkdown(in: sel)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(md, forType: .string)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Never swallow window panel toggle shortcuts (⌘\ and ⌘⇧\); let the View menu handle them.
        if MacPanelToggle.isPanelToggleKeyEquivalent(event) {
            return false
        }
        if window?.firstResponder === self {
            let mods = event.modifierFlags.intersection([.command, .control, .shift, .option])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            // ⌘⇧V: explicit Paste as Plain Text (bypasses image paste priority)
            if mods == [.command, .shift] && chars == "v" {
                pasteAsPlainText(nil)
                return true
            }
            if let action = formattingAction(for: event) {
                applyFormat(action)
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        // Intercept Control-based formatting shortcuts (e.g. ⌃B, ⌃I, ⌃⇧X, ⌃`, ⌃L)
        // before NSTextView's default Emacs keybindings consume them.
        if let action = formattingAction(for: event) {
            applyFormat(action)
            return
        }
        super.keyDown(with: event)
    }

    private func formattingAction(for event: NSEvent) -> MarkdownFormatAction? {
        let mods = event.modifierFlags.intersection([.command, .control, .shift, .option])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        // Primary modifier: Command (macOS) OR Control (cross-platform muscle memory)
        let isPrimary = (mods == .command || mods == .control)
        let isPrimaryShift = (mods == [.command, .shift] || mods == [.control, .shift])

        // ⌘↩ / ⌃↩: toggle checklist [ ] <-> [x] on current line
        if isPrimary && (event.keyCode == 36 || event.keyCode == 76) {
            return .toggleChecklistCheck
        }

        if isPrimary {
            switch chars {
            case "b":
                return .bold
            case "i":
                return .italic
            case "`":
                return .inlineCode
            case "l":
                return .checklist
            default:
                break
            }
        }

        if isPrimaryShift {
            switch chars {
            case "x", "s":
                return .strikethrough
            case "c":
                return .inlineCode
            case "l":
                return .checklist
            case "8", "*":
                return .bulletList
            case "t":
                return .toggleList
            case "h":
                return .heading(level: nil)
            case "k":
                return .link
            default:
                break
            }
        }

        // ⌘⌥1 / ⌘⌥2 / ⌘⌥3: explicit H1 / H2 / H3 heading levels
        if mods == [.command, .option] {
            switch chars {
            case "1":
                return .heading(level: 1)
            case "2":
                return .heading(level: 2)
            case "3":
                return .heading(level: 3)
            default:
                break
            }
        }

        return nil
    }

    func applyFormat(_ action: MarkdownFormatAction) {
        let result = MarkdownFormattingEngine.apply(action, to: string, selection: selectedRange())
        if shouldChangeText(in: result.replaceRange, replacementString: result.replacement) {
            textStorage?.replaceCharacters(in: result.replaceRange, with: result.replacement)
            didChangeText()
            setSelectedRange(result.newSelection)
        }
    }

    override func insertNewline(_ sender: Any?) {
        let nsText = string as NSString
        let sel = selectedRange()
        let lineRange = nsText.lineRange(for: NSRange(location: sel.location, length: 0))
        let lineText = nsText.substring(with: lineRange).trimmingCharacters(in: .newlines)

        // Smart Markdown list continuation for checklists and bullets
        let leadingSpaces = String(lineText.prefix(while: { $0 == " " || $0 == "\t" }))
        let trimmed = String(lineText.dropFirst(leadingSpaces.count))

        if trimmed == "- [ ]" || trimmed == "- [ ] " || trimmed == "- [x]" || trimmed == "- [x] " || trimmed == "-" || trimmed == "- " {
            // Empty list marker -> exit list cleanly
            let replaceRange = NSRange(location: lineRange.location, length: lineText.utf16.count)
            if shouldChangeText(in: replaceRange, replacementString: "") {
                textStorage?.replaceCharacters(in: replaceRange, with: "")
                didChangeText()
            }
            return
        }

        if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ") {
            super.insertNewline(sender)
            insertText("\(leadingSpaces)- [ ] ", replacementRange: selectedRange())
            return
        }

        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            let bullet = String(trimmed.prefix(2))
            super.insertNewline(sender)
            insertText("\(leadingSpaces)\(bullet)", replacementRange: selectedRange())
            return
        }

        super.insertNewline(sender)
    }

    private func indicatorRect(for charRange: NSRange) -> NSRect? {
        guard let lm = layoutManager,
              let tc = textContainer,
              let storage = textStorage,
              NSMaxRange(charRange) <= storage.length else { return nil }
        let glyphRange = lm.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return nil }
        var rect = lm.boundingRect(forGlyphRange: glyphRange, in: tc)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        return rect
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard !expandedToggleIndicators.isEmpty else { return }

        let chevronAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: accentNSColor
        ]
        let chevron = NSAttributedString(string: "▾", attributes: chevronAttrs)
        let chevronSize = chevron.size()

        for indicator in expandedToggleIndicators {
            guard let rect = indicatorRect(for: indicator.hitRange) else { continue }
            let drawRect = NSRect(
                x: rect.minX,
                y: rect.midY - chevronSize.height / 2,
                width: max(rect.width, chevronSize.width + 4),
                height: chevronSize.height
            )
            if drawRect.intersects(dirtyRect) {
                chevron.draw(at: NSPoint(x: rect.minX + 1, y: rect.midY - chevronSize.height / 2 - 0.5))
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        // 1. Click on `▾` indicator of an expanded `<details><summary>` toggle -> collapse cleanly
        for indicator in expandedToggleIndicators {
            if let rect = indicatorRect(for: indicator.hitRange) {
                let hitBox = NSRect(
                    x: max(0, rect.minX - 6),
                    y: rect.minY - 4,
                    width: max(rect.width, 18) + 10,
                    height: max(rect.height, 18) + 8
                )
                if hitBox.contains(point) {
                    collapseToggle(block: indicator.block)
                    return
                }
            }
        }

        // 2. Allow clicking directly on `[ ]` or `[x]` to toggle a checklist item inline!
        let charIndex = characterIndexForInsertion(at: point)
        let nsText = string as NSString

        if charIndex < nsText.length {
            let lineRange = nsText.lineRange(for: NSRange(location: charIndex, length: 0))
            let lineString = nsText.substring(with: lineRange)
            if let regex = try? NSRegularExpression(pattern: #"^(\s*[-*]\s+)(\[[ xX]\])"#),
               let match = regex.firstMatch(in: lineString, range: NSRange(location: 0, length: (lineString as NSString).length)) {
                let boxLocalRange = match.range(at: 2)
                let boxGlobalRange = NSRange(
                    location: lineRange.location + boxLocalRange.location,
                    length: boxLocalRange.length
                )
                // Hit-test generously around `- [ ]`
                let hitStart = max(lineRange.location, boxGlobalRange.location - 2)
                let hitEnd = boxGlobalRange.location + boxGlobalRange.length + 1
                if charIndex >= hitStart && charIndex <= hitEnd {
                    let currentToken = nsText.substring(with: boxGlobalRange)
                    let replacement = (currentToken == "[ ]") ? "[x]" : "[ ]"
                    if shouldChangeText(in: boxGlobalRange, replacementString: replacement) {
                        textStorage?.replaceCharacters(in: boxGlobalRange, with: replacement)
                        didChangeText()
                        setSelectedRange(NSRange(location: boxGlobalRange.location + boxGlobalRange.length + 1, length: 0))
                    }
                    return
                }
            }
        }

        super.mouseDown(with: event)
    }

    func restyleMarkdown() {
        guard let storage = textStorage else { return }
        let fullText = storage.string
        let fullLength = (fullText as NSString).length
        let fullRange = NSRange(location: 0, length: fullLength)

        storage.beginEditing()
        defer {
            storage.endEditing()
            typingAttributes = [
                .font: Self.baseFont,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: Self.baseParagraphStyle
            ]
        }

        guard fullLength > 0 else {
            expandedToggleIndicators = []
            return
        }

        // 1. Reset base text styling WITHOUT wiping `.attachment` attributes
        let styleKeysToClear: [NSAttributedString.Key] = [
            .backgroundColor,
            .strikethroughStyle,
            .strikethroughColor,
            .underlineStyle,
            .link
        ]
        for key in styleKeysToClear {
            storage.removeAttribute(key, range: fullRange)
        }
        storage.addAttributes([
            .font: Self.baseFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: Self.baseParagraphStyle
        ], range: fullRange)

        // Apply clean vertical spacing around inline image attachments
        storage.enumerateAttribute(.attachment, in: fullRange, options: []) { value, range, _ in
            if value is InlineImageTextAttachment {
                storage.addAttribute(.paragraphStyle, value: Self.imageParagraphStyle, range: range)
            }
        }

        let mutedColor = NSColor.tertiaryLabelColor
        let secondaryColor = NSColor.secondaryLabelColor

        // 2. Line-level patterns (Headings, Checklists, Bullets, Attachment tokens)
        let nsText = fullText as NSString
        var pos = 0
        while pos < fullLength {
            let lineRange = nsText.lineRange(for: NSRange(location: pos, length: 0))
            let line = nsText.substring(with: lineRange)
            let trimmed = line.trimmingCharacters(in: .newlines)
            let lineLen = (trimmed as NSString).length
            let contentRange = NSRange(location: lineRange.location, length: lineLen)

            if trimmed.hasPrefix("# ") {
                storage.addAttribute(.font, value: Self.h1Font, range: contentRange)
                storage.addAttribute(.foregroundColor, value: mutedColor, range: NSRange(location: lineRange.location, length: 2))
            } else if trimmed.hasPrefix("## ") {
                storage.addAttribute(.font, value: Self.h2Font, range: contentRange)
                storage.addAttribute(.foregroundColor, value: mutedColor, range: NSRange(location: lineRange.location, length: 3))
            } else if trimmed.hasPrefix("### ") {
                storage.addAttribute(.font, value: Self.h3Font, range: contentRange)
                storage.addAttribute(.foregroundColor, value: mutedColor, range: NSRange(location: lineRange.location, length: 4))
            } else if let checkRegex = try? NSRegularExpression(pattern: #"^(\s*[-*]\s+\[)([ xX])(\]\s*)(.*)$"#),
                      let m = checkRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: lineLen)) {
                let markerRange = NSRange(location: lineRange.location, length: m.range(at: 1).length + m.range(at: 2).length + m.range(at: 3).length)
                let stateChar = (trimmed as NSString).substring(with: m.range(at: 2))
                let isChecked = stateChar.lowercased() == "x"
                let bodyRange = NSRange(location: lineRange.location + m.range(at: 4).location, length: m.range(at: 4).length)

                storage.addAttributes([
                    .font: Self.codeFont,
                    .foregroundColor: accentNSColor
                ], range: markerRange)

                if isChecked && bodyRange.length > 0 {
                    storage.addAttributes([
                        .foregroundColor: secondaryColor,
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .strikethroughColor: secondaryColor
                    ], range: bodyRange)
                }
            } else if let bulletRegex = try? NSRegularExpression(pattern: #"^(\s*[-*]\s+)"#),
                      let m = bulletRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: lineLen)) {
                let markerRange = NSRange(location: lineRange.location, length: m.range(at: 1).length)
                storage.addAttribute(.foregroundColor, value: accentNSColor, range: markerRange)
            } else if trimmed.hasPrefix("![") && trimmed.contains("](attachment://") {
                storage.addAttributes([
                    .font: Self.codeFont,
                    .foregroundColor: mutedColor
                ], range: contentRange)
            }

            pos = NSMaxRange(lineRange)
        }

        // 3. Inline Bold: **text**
        applyRegex(#"(\*\*)([^\*\n]+)(\*\*)"#, in: fullText, storage: storage) { match in
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 1))
            storage.addAttribute(.font, value: Self.boldFont, range: match.range(at: 2))
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 3))
        }

        // 4. Inline Italic: *text*
        applyRegex(#"(?<!\*)(\*)([^\*\n]+)(\*)(?!\*)"#, in: fullText, storage: storage) { match in
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 1))
            storage.addAttribute(.font, value: Self.italicFont, range: match.range(at: 2))
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 3))
        }

        // 4b. Inline Strikethrough: ~~text~~
        applyRegex(#"(~~)([^~\n]+)(~~)"#, in: fullText, storage: storage) { match in
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 1))
            storage.addAttributes([
                .foregroundColor: secondaryColor,
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .strikethroughColor: secondaryColor
            ], range: match.range(at: 2))
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 3))
        }

        // 5. Inline Code: `code`
        applyRegex(#"(`)([^`\n]+)(`)"#, in: fullText, storage: storage) { match in
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 1))
            storage.addAttributes([
                .font: Self.codeFont,
                .backgroundColor: NSColor.quaternaryLabelColor.withAlphaComponent(0.35)
            ], range: match.range(at: 2))
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 3))
        }

        // 6. Markdown Links: [label](https://...)
        applyRegex(#"(?<!!)(\[)([^\]]+)(\]\()(https?://[^\s\)]+)(\))"#, in: fullText, storage: storage) { match in
            let urlString = nsText.substring(with: match.range(at: 4))
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 1))
            storage.addAttributes([
                .foregroundColor: accentNSColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ], range: match.range(at: 2))
            if let url = URL(string: urlString) {
                storage.addAttribute(.link, value: url, range: match.range(at: 2))
            }
            let tailStart = match.range(at: 3).location
            let tailEnd = NSMaxRange(match.range(at: 5))
            storage.addAttributes([
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: mutedColor
            ], range: NSRange(location: tailStart, length: tailEnd - tailStart))
        }

        // 7. Bare URLs
        applyRegex(#"(?<![\(\"])(https?://[^\s\)\]\>]+)"#, in: fullText, storage: storage) { match in
            let urlString = nsText.substring(with: match.range(at: 1))
            if let url = URL(string: urlString) {
                storage.addAttributes([
                    .link: url,
                    .foregroundColor: accentNSColor,
                    .underlineStyle: NSUnderlineStyle.single.rawValue
                ], range: match.range(at: 1))
            }
        }

        // 8. Second-Brain WikiLinks: [[Note Title]]
        applyRegex(#"(\[\[)([^\]\n]+)(\]\])"#, in: fullText, storage: storage) { match in
            let title = nsText.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 1))
            storage.addAttributes([
                .foregroundColor: accentNSColor,
                .font: Self.boldFont,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ], range: match.range(at: 2))
            if let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let url = URL(string: "mbl-wikilink://open/\(encoded)") {
                storage.addAttribute(.link, value: url, range: match.range(at: 2))
            }
            storage.addAttribute(.foregroundColor, value: mutedColor, range: match.range(at: 3))
        }

        // 8b. Markdown Pipe Tables (Bear / Obsidian live styling)
        let tableBlocks = RichNoteDocument.findTableBlockRanges(in: fullText)
        if !tableBlocks.isEmpty {
            let pipeColor = NSColor.tertiaryLabelColor.withAlphaComponent(0.55)
            let delimiterColor = NSColor.tertiaryLabelColor.withAlphaComponent(0.45)
            let headerBgColor = accentNSColor.withAlphaComponent(0.10)
            let delimiterBgColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.12)
            let oddRowBgColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.12)

            for tableBlock in tableBlocks {
                guard NSMaxRange(tableBlock.fullRange) <= fullLength else { continue }

                // Header row: monospaced semibold, accent-tinted text & subtle background
                let headerRange = tableBlock.headerRow.contentRange
                if headerRange.length > 0 && NSMaxRange(headerRange) <= fullLength {
                    storage.addAttributes([
                        .font: Self.tableHeaderFont,
                        .foregroundColor: accentNSColor,
                        .backgroundColor: headerBgColor,
                        .paragraphStyle: Self.tableParagraphStyle
                    ], range: headerRange)
                    for pipeRange in tableBlock.headerRow.pipeRanges where NSMaxRange(pipeRange) <= fullLength {
                        storage.addAttribute(.foregroundColor, value: pipeColor, range: pipeRange)
                    }
                }

                // Delimiter row (`| --- | :---: |`): muted monospaced separator
                let delimRange = tableBlock.delimiterRow.contentRange
                if delimRange.length > 0 && NSMaxRange(delimRange) <= fullLength {
                    storage.addAttributes([
                        .font: Self.tableFont,
                        .foregroundColor: delimiterColor,
                        .backgroundColor: delimiterBgColor,
                        .paragraphStyle: Self.tableParagraphStyle
                    ], range: delimRange)
                }

                // Body rows: monospaced for clean alignment, muted pipes, alternating subtle background
                for (rowIdx, bodyRow) in tableBlock.bodyRows.enumerated() {
                    let rowRange = bodyRow.contentRange
                    guard rowRange.length > 0 && NSMaxRange(rowRange) <= fullLength else { continue }
                    var rowAttrs: [NSAttributedString.Key: Any] = [
                        .font: Self.tableFont,
                        .paragraphStyle: Self.tableParagraphStyle
                    ]
                    if rowIdx % 2 == 1 {
                        rowAttrs[.backgroundColor] = oddRowBgColor
                    }
                    storage.addAttributes(rowAttrs, range: rowRange)
                    for pipeRange in bodyRow.pipeRanges where NSMaxRange(pipeRange) <= fullLength {
                        storage.addAttribute(.foregroundColor, value: pipeColor, range: pipeRange)
                    }
                }
            }
        }

        // 9. Collapsible Toggle Lists: <details><summary>...</summary>...</details>
        expandedToggleIndicators = []
        let toggleBlocks = RichNoteDocument.findToggleBlockRanges(in: fullText)
        let dimTagColor = NSColor.tertiaryLabelColor.withAlphaComponent(0.42)
        let closeSummaryColor = NSColor.tertiaryLabelColor.withAlphaComponent(0.32)

        for block in toggleBlocks {
            guard NSMaxRange(block.fullRange) <= fullLength else { continue }

            storage.addAttributes([
                .font: Self.toggleTagFont,
                .foregroundColor: dimTagColor,
                .paragraphStyle: Self.toggleTagParagraphStyle
            ], range: block.openDetailsRange)

            storage.addAttributes([
                .font: Self.toggleTagFont,
                .foregroundColor: dimTagColor,
                .paragraphStyle: Self.toggleTagParagraphStyle
            ], range: block.closeDetailsRange)

            if let openSummary = block.summaryOpenTagRange {
                storage.addAttributes([
                    .font: Self.hiddenSummaryTagFont,
                    .foregroundColor: NSColor.clear
                ], range: openSummary)
                expandedToggleIndicators.append((hitRange: openSummary, block: block))
            } else {
                expandedToggleIndicators.append((hitRange: block.openDetailsRange, block: block))
            }

            if let textRange = block.summaryTextRange, textRange.length > 0 {
                storage.addAttributes([
                    .font: Self.boldFont,
                    .foregroundColor: NSColor.labelColor
                ], range: textRange)
            }

            if let closeSummary = block.summaryCloseTagRange {
                storage.addAttributes([
                    .font: Self.toggleTagFont,
                    .foregroundColor: closeSummaryColor
                ], range: closeSummary)
            }

            if block.bodyRange.length > 0 {
                storage.addAttribute(.paragraphStyle, value: Self.toggleBodyParagraphStyle, range: block.bodyRange)
                // Keep inline images using their own image paragraph style
                storage.enumerateAttribute(.attachment, in: block.bodyRange, options: []) { value, range, _ in
                    if value is InlineImageTextAttachment {
                        storage.addAttribute(.paragraphStyle, value: Self.imageParagraphStyle, range: range)
                    }
                }
            }
        }
        needsDisplay = true
    }

    private func applyRegex(
        _ pattern: String,
        in text: String,
        storage: NSTextStorage,
        handler: (NSTextCheckingResult) -> Void
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let range = NSRange(location: 0, length: (text as NSString).length)
        for match in regex.matches(in: text, range: range) {
            handler(match)
        }
    }
}
#endif

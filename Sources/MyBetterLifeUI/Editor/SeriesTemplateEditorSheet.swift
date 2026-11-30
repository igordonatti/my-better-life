import SwiftUI
import MyBetterLifeCore

/// Edits the inherited note template of a recurring series in the normal rich note editor.
/// Changes apply only to days that were not edited yet; edited days keep their own content.
public struct SeriesTemplateEditorSheet: View {
    public let store: PlannerStore
    public let seriesID: UUID
    @Bindable public var viewModel: PlannerViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var titleDraft: String = ""
    @State private var isRecurrencePickerPresented: Bool = false
    @State private var isDeleteConfirmationPresented: Bool = false

    public init(store: PlannerStore, seriesID: UUID, viewModel: PlannerViewModel) {
        self.store = store
        self.seriesID = seriesID
        self.viewModel = viewModel
    }

    private var series: RecurrenceSeries? {
        store.series(for: seriesID)
    }

    private var linkedGlobalNote: StandaloneNote? {
        series?.globalNoteID.flatMap { store.note(for: $0) }
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let series {
                    content(for: series)
                } else {
                    ContentUnavailableView(
                        "Template não encontrado",
                        systemImage: "repeat",
                        description: Text("Esta série recorrente foi apagada.")
                    )
                }
            }
            .navigationTitle("Editar template")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Concluído") { close() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 640, minHeight: 520, idealHeight: 680)
        #endif
        .onAppear {
            titleDraft = linkedGlobalNote?.title ?? series?.title ?? ""
        }
        .sheet(isPresented: $isRecurrencePickerPresented) {
            if let series {
                RecurrencePickerSheet(
                    initialRule: series.ruleType,
                    initialMask: series.weekdaysMask,
                    allowsDisabling: false
                ) { ruleType, mask in
                    guard let ruleType else { return }
                    viewModel.updateSeriesTemplateRecurrence(
                        ruleType: ruleType,
                        weekdaysMask: mask,
                        seriesID: series.id,
                        in: store
                    )
                }
            }
        }
        .confirmationDialog(
            "Excluir template?",
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Excluir série inteira", role: .destructive) {
                viewModel.deleteSeriesTemplate(seriesID: seriesID, in: store)
                dismiss()
            }
            Button(L10n.cancel, role: .cancel) {}
        } message: {
            Text("Remove o template e todos os dias desta série, inclusive os já editados. Você pode desfazer com ⌘Z.")
        }
    }

    private func close() {
        viewModel.closeSeriesTemplateEditor()
        dismiss()
    }

    private func accentColor(for series: RecurrenceSeries) -> Color {
        let categoryID = linkedGlobalNote?.categoryID ?? series.categoryID
        return Color(hex: store.category(for: categoryID)?.colorHex ?? AppTheme.defaultAccentHex)
    }

    @ViewBuilder
    private func content(for series: RecurrenceSeries) -> some View {
        let accent = accentColor(for: series)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "repeat")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(accent)

                    TextField(L10n.titlePlaceholder, text: $titleDraft)
                        .font(.title3.weight(.semibold))
                        .textFieldStyle(.plain)
                        .disabled(linkedGlobalNote != nil)
                        .onChange(of: titleDraft) { _, newValue in
                            guard linkedGlobalNote == nil, newValue != series.title else { return }
                            viewModel.updateSeriesTemplateTitle(newValue, seriesID: series.id, in: store)
                        }

                    Button(role: .destructive) {
                        isDeleteConfirmationPresented = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.interactive(cornerRadius: 6))
                    .help("Excluir template")
                }

                HStack(spacing: 8) {
                    Label(RecurringTemplateEngine.scheduleSummary(for: series), systemImage: "calendar")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button {
                        isRecurrencePickerPresented = true
                    } label: {
                        Label("Alterar repetição…", systemImage: "slider.horizontal.3")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.interactive(cornerRadius: 5))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AppTheme.secondarySurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                if let global = linkedGlobalNote {
                    linkedGlobalBanner(global, accent: accent)
                } else {
                    scopeHint(for: series)

                    RichNoteEditorView(
                        markdown: Binding(
                            get: { store.series(for: series.id)?.templateMarkdown ?? series.templateMarkdown },
                            set: { newMarkdown in
                                viewModel.updateSeriesTemplateMarkdown(newMarkdown, seriesID: series.id, in: store)
                            }
                        ),
                        attachments: store.attachments(forSeriesID: series.id),
                        accentColor: accent,
                        availableWikiTargets: store.notes,
                        onToggleChecklistLine: { lineIndex in
                            viewModel.toggleSeriesTemplateChecklistLine(at: lineIndex, seriesID: series.id, in: store)
                        },
                        onAttachImage: { data, fileName in
                            viewModel.attachImageToSeriesTemplate(rawData: data, fileName: fileName, seriesID: series.id, in: store)
                        },
                        onRemoveAttachment: { attachment in
                            viewModel.removeSeriesTemplateAttachment(attachment, seriesID: series.id, in: store)
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
        }
        .background(AppTheme.canvasBackground)
    }

    private func scopeHint(for series: RecurrenceSeries) -> some View {
        let editedCount = RecurringTemplateEngine.editedDayCount(for: series.id, blocks: store.blocks)
        let base = "Alterações valem para os próximos dias que ainda não foram editados."
        let detail: String
        switch editedCount {
        case 0: detail = ""
        case 1: detail = " 1 dia já editado mantém o próprio conteúdo."
        default: detail = " \(editedCount) dias já editados mantêm o próprio conteúdo."
        }
        return Label(base + detail, systemImage: "info.circle")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func linkedGlobalBanner(_ global: StandaloneNote, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                "Este template está vinculado ao Bloco Global “\(global.title.isEmpty ? L10n.untitledNote : global.title)”. O conteúdo de todos os dias vem dessa nota.",
                systemImage: "globe"
            )
            .font(.caption.weight(.medium))
            .foregroundStyle(accent)
            .fixedSize(horizontal: false, vertical: true)

            Button("Abrir nota global") {
                close()
                viewModel.openGlobalNoteInNotes(global)
            }
            .font(.caption.weight(.semibold))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

import SwiftUI
import MyBetterLifeCore

/// Sidebar section listing every recurring series ("Templates"), so their inherited note can be
/// reviewed and edited after a block was set to repeat. Click opens the template editor;
/// the context menu also changes the recurrence or deletes the series.
public struct RecurringTemplatesSidebarSection: View {
    public let store: PlannerStore
    @Bindable public var viewModel: PlannerViewModel

    @State private var recurrencePickerSeries: RecurrenceSeries? = nil
    @State private var pendingDeleteSeries: RecurrenceSeries? = nil

    public init(store: PlannerStore, viewModel: PlannerViewModel) {
        self.store = store
        self.viewModel = viewModel
    }

    private var templates: [RecurrenceSeries] {
        RecurringTemplateEngine.templates(from: store.seriesList)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Templates".uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
                Spacer()
                if !templates.isEmpty {
                    Text("\(templates.count)")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 4)
                }
            }
            .padding(.horizontal, 6)

            if templates.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "repeat")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Text("Use “Repetir” em um bloco para criar um template")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            } else {
                ForEach(templates) { series in
                    templateRow(for: series)
                }
            }
        }
        .sheet(item: $recurrencePickerSeries) { series in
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
        .confirmationDialog(
            "Excluir template?",
            isPresented: Binding(
                get: { pendingDeleteSeries != nil },
                set: { if !$0 { pendingDeleteSeries = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeleteSeries
        ) { series in
            Button("Excluir série inteira", role: .destructive) {
                viewModel.deleteSeriesTemplate(seriesID: series.id, in: store)
                pendingDeleteSeries = nil
            }
            Button(L10n.cancel, role: .cancel) {
                pendingDeleteSeries = nil
            }
        } message: { series in
            Text("Remove “\(displayTitle(for: series))” e todos os dias desta série, inclusive os já editados. Você pode desfazer com ⌘Z.")
        }
    }

    private func displayTitle(for series: RecurrenceSeries) -> String {
        let linkedTitle = series.globalNoteID.flatMap { store.note(for: $0) }?.title
        let title = (linkedTitle ?? series.title).trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? L10n.untitledNote : title
    }

    private func templateRow(for series: RecurrenceSeries) -> some View {
        let linkedGlobal = series.globalNoteID.flatMap { store.note(for: $0) }
        let categoryID = linkedGlobal?.categoryID ?? series.categoryID
        let color = Color(hex: store.category(for: categoryID)?.colorHex ?? AppTheme.defaultAccentHex)
        let isEditing = viewModel.seriesTemplateEditorTarget?.seriesID == series.id

        return HStack(spacing: 9) {
            Image(systemName: linkedGlobal == nil ? "repeat" : "globe")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(displayTitle(for: series))
                    .font(.subheadline.weight(isEditing ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(RecurringTemplateEngine.scheduleSummary(for: series))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background {
            if isEditing {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.12))
            }
        }
        .contentShape(Rectangle())
        .interactiveHover(cornerRadius: 8)
        .onTapGesture {
            viewModel.openSeriesTemplateEditor(seriesID: series.id)
        }
        .help("Editar template")
        .contextMenu {
            Button {
                viewModel.openSeriesTemplateEditor(seriesID: series.id)
            } label: {
                Label("Editar template", systemImage: "square.and.pencil")
            }

            Button {
                recurrencePickerSeries = series
            } label: {
                Label("Alterar repetição…", systemImage: "slider.horizontal.3")
            }

            Divider()

            Button(role: .destructive) {
                pendingDeleteSeries = series
            } label: {
                Label("Excluir template…", systemImage: "trash")
            }
        }
    }
}

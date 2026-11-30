import SwiftUI
import MyBetterLifeCore
#if os(macOS)
import AppKit
#endif

/// Spotlight / Raycast-style `⌘K` Command Palette:
/// - Full keyboard navigation (`↑`, `↓`, `↵`, `Esc`) on macOS
/// - Portuguese natural-language date jumps ("hoje", "amanha", "sexta", "25/11", "+3")
/// - Quick actions, Global Blocks (Second Brain), Inbox items, Notes, and Timeline Blocks
public struct CommandPaletteView: View {
    @Environment(\.dismiss) private var dismiss

    public let store: PlannerStore
    @Binding public var query: String
    public let onSelectItem: (PaletteItem) -> Void

    @FocusState private var isSearchFocused: Bool
    @State private var selectedIndex: Int = 0
    @State private var scrollRequestID: Int = 0
    @State private var isPickingTheme: Bool = false
    @State private var themeQuery: String = ""
    @State private var hasExecuted: Bool = false

    public init(
        store: PlannerStore,
        query: Binding<String>,
        onSelectItem: @escaping (PaletteItem) -> Void
    ) {
        self.store = store
        self._query = query
        self.onSelectItem = onSelectItem
    }

    private var rawItems: [PaletteItem] {
        if isPickingTheme {
            return CommandPaletteEngine.themeItems(query: themeQuery)
        }
        #if os(macOS)
        let includeSplit = true
        #else
        let includeSplit = false
        #endif
        return CommandPaletteEngine.results(
            query: query,
            blocks: store.blocks,
            seriesList: store.seriesList,
            notes: store.notes,
            inboxItems: store.inboxItems,
            categories: store.categories,
            includeSplitDayOption: includeSplit
        )
    }

    /// Groups items in display order with contiguous visual indices (`0..<orderedItems.count`)
    /// so `↑`/`↓` navigation and `↵` execution always match the exact visual row order.
    private var displayData: (sections: [PaletteDisplaySection], orderedItems: [PaletteItem]) {
        CommandPaletteEngine.displaySections(from: rawItems)
    }

    private var orderedItems: [PaletteItem] {
        displayData.orderedItems
    }

    private var clampedSelectedIndex: Int {
        CommandPaletteEngine.clampedIndex(selectedIndex, count: orderedItems.count)
    }

    public var body: some View {
        let display = displayData
        VStack(spacing: 0) {
            searchHeader
            Divider()
            resultsList(sections: display.sections, items: display.orderedItems)
            #if os(macOS)
            Divider()
            keyboardHintsFooter
            #endif
        }
        .background(AppTheme.canvasBackground)
        .applyAppTheme()
        #if os(macOS)
        .frame(width: 580, height: 480)
        .background(
            CommandPaletteKeyMonitor(
                onMoveDown: {
                    moveSelection(by: 1)
                },
                onMoveUp: {
                    moveSelection(by: -1)
                },
                onConfirm: {
                    executeSelected()
                },
                onCancel: {
                    if isPickingTheme {
                        exitThemePicker()
                    } else {
                        dismiss()
                    }
                }
            )
        )
        #endif
        .onChange(of: query) { _, _ in
            if !isPickingTheme {
                selectedIndex = 0
                scrollRequestID += 1
            }
        }
        .onChange(of: themeQuery) { _, _ in
            if isPickingTheme {
                selectedIndex = 0
                scrollRequestID += 1
            }
        }
        .onChange(of: display.orderedItems.count) { _, newCount in
            let clamped = CommandPaletteEngine.clampedIndex(selectedIndex, count: newCount)
            if selectedIndex != clamped {
                selectedIndex = clamped
            }
        }
        .onAppear {
            hasExecuted = false
            isPickingTheme = false
            themeQuery = ""
            selectedIndex = 0
            scrollRequestID += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                isSearchFocused = true
            }
        }
    }

    private var searchHeader: some View {
        HStack(spacing: 11) {
            if isPickingTheme {
                Button {
                    exitThemePicker()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(AppTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.interactive(cornerRadius: 6))
                .help("Voltar à paleta (Esc)")

                Image(systemName: "paintbrush.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.accentColor)

                TextField("Filtrar temas (Nord, Papel, OLED, Floresta...)", text: $themeQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isSearchFocused)
                    .onSubmit {
                        executeSelected()
                    }

                if !themeQuery.isEmpty {
                    Button {
                        themeQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.interactiveIcon)
                    .help("Limpar busca")
                }
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField(L10n.commandPalettePlaceholder, text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isSearchFocused)
                    .onSubmit {
                        executeSelected()
                    }

                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.interactiveIcon)
                    .help("Limpar busca")
                }
            }

            Button {
                if isPickingTheme {
                    exitThemePicker()
                } else {
                    dismiss()
                }
            } label: {
                Text(isPickingTheme ? "voltar" : "esc")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(AppTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .buttonStyle(.interactive(cornerRadius: 5))
            .help(isPickingTheme ? "Voltar à paleta (Esc)" : "Fechar (Esc)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func resultsList(
        sections: [PaletteDisplaySection],
        items: [PaletteItem]
    ) -> some View {
        let activeIndex = CommandPaletteEngine.clampedIndex(selectedIndex, count: items.count)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if items.isEmpty {
                        ContentUnavailableView(
                            isPickingTheme ? "Nenhum tema encontrado" : L10n.searchEmpty,
                            systemImage: isPickingTheme ? "paintbrush" : "doc.text.magnifyingglass",
                            description: Text(
                                isPickingTheme
                                    ? "Tente \"Nord\", \"Papel\", \"Floresta\", \"OLED\" ou \"Claro\"."
                                    : "Tente uma palavra, data (ex.: \"amanhã\", \"sexta\") ou ação."
                            )
                        )
                        .padding(.vertical, 40)
                    } else {
                        ForEach(sections) { group in
                            Text(group.section.rawValue.uppercased())
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .tracking(0.6)
                                .padding(.horizontal, 16)
                                .padding(.top, 10)
                                .padding(.bottom, 4)

                            ForEach(group.entries) { entry in
                                Button {
                                    selectedIndex = entry.index
                                    executeItem(entry.item)
                                } label: {
                                    paletteRow(item: entry.item, isSelected: entry.index == activeIndex)
                                }
                                .buttonStyle(.plain)
                                .id(entry.item.id)
                                #if os(macOS)
                                .onHover { hovering in
                                    if hovering && selectedIndex != entry.index {
                                        selectedIndex = entry.index
                                    }
                                }
                                .pointingHandCursor()
                                #endif
                            }
                        }
                    }
                }
                .padding(.bottom, 10)
            }
            .onChange(of: scrollRequestID) { _, _ in
                let currentItems = orderedItems
                let targetIdx = CommandPaletteEngine.clampedIndex(selectedIndex, count: currentItems.count)
                guard currentItems.indices.contains(targetIdx) else { return }
                let targetID = currentItems[targetIdx].id
                withAnimation(.easeOut(duration: 0.08)) {
                    proxy.scrollTo(targetID, anchor: nil)
                }
            }
        }
    }

    private func paletteRow(item: PaletteItem, isSelected: Bool) -> some View {
        let iconColor: Color = item.accentHex.map { Color(hex: $0) }
            ?? (item.section == .dates ? Color.accentColor : .secondary)
        let activeThemePreset: AppThemePreset? = {
            if case .selectTheme(let preset) = item.payload {
                return preset
            }
            return nil
        }()
        let isCurrentTheme = activeThemePreset != nil && activeThemePreset == AppThemeManager.shared.selectedTheme

        return HStack(spacing: 11) {
            if let preset = activeThemePreset {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(hex: preset.canvasHex))
                        .frame(width: 28, height: 28)
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color(hex: preset.hairlineHex), lineWidth: 1)
                        }

                    Circle()
                        .fill(Color(hex: preset.accentHex))
                        .frame(width: 11, height: 11)
                }
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? iconColor.opacity(0.20) : AppTheme.secondarySurface)
                        .frame(width: 28, height: 28)

                    Image(systemName: item.systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? iconColor : iconColor.opacity(0.85))
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if isCurrentTheme {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                    Text("Ativo")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Color.accentColor.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
            }

            if let badge = item.trailingBadge {
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        (isSelected ? Color.accentColor.opacity(0.14) : AppTheme.secondarySurface),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.accentColor.opacity(0.11))
            }
        }
        .padding(.horizontal, 8)
        .contentShape(Rectangle())
    }

    #if os(macOS)
    private var keyboardHintsFooter: some View {
        HStack(spacing: 14) {
            hintChip(keys: "↑↓", label: "Navegar")
            hintChip(keys: "↵", label: isPickingTheme ? "Aplicar tema" : "Abrir / Executar")
            hintChip(keys: "esc", label: isPickingTheme ? "Voltar" : "Fechar")
            Spacer()
            Text(isPickingTheme ? "\(AppThemePreset.allCases.count) temas disponíveis" : "Dica: digite \"amanhã\", \"sexta\" ou \"25/11\"")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(AppTheme.secondarySurface.opacity(0.45))
    }

    private func hintChip(keys: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(keys)
                .font(.caption2.weight(.semibold).monospaced())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(AppTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 4))
            Text(label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }
    #endif

    private func moveSelection(by delta: Int) {
        let count = orderedItems.count
        guard count > 0 else { return }
        selectedIndex = CommandPaletteEngine.steppedIndex(from: selectedIndex, delta: delta, count: count)
        scrollRequestID += 1
    }

    private func executeSelected() {
        let items = orderedItems
        let idx = CommandPaletteEngine.clampedIndex(selectedIndex, count: items.count)
        guard items.indices.contains(idx) else { return }
        executeItem(items[idx])
    }

    private func executeItem(_ item: PaletteItem) {
        if case .action(.changeTheme) = item.payload {
            enterThemePicker()
            return
        }
        guard !hasExecuted else { return }
        hasExecuted = true
        onSelectItem(item)
        dismiss()
    }

    private func enterThemePicker() {
        themeQuery = ""
        isPickingTheme = true
        let current = AppThemeManager.shared.selectedTheme
        selectedIndex = AppThemePreset.allCases.firstIndex(of: current) ?? 0
        scrollRequestID += 1
        DispatchQueue.main.async {
            isSearchFocused = true
        }
    }

    private func exitThemePicker() {
        isPickingTheme = false
        themeQuery = ""
        selectedIndex = 0
        scrollRequestID += 1
        DispatchQueue.main.async {
            isSearchFocused = true
        }
    }
}

#if os(macOS)
/// Local AppKit key monitor scoped to the Command Palette's sheet window.
/// SwiftUI's `.onKeyPress` on a parent container is swallowed by AppKit's `NSTextField`
/// field editor when the search box is focused; intercepting at the `NSEvent` level
/// guarantees reliable `↑`, `↓`, `Return`, and `Escape` handling without interfering
/// with normal typing, keyboard shortcuts, or IME/dead-key composition.
private struct CommandPaletteKeyMonitor: NSViewRepresentable {
    let onMoveDown: () -> Void
    let onMoveUp: () -> Void
    let onConfirm: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onMoveDown: onMoveDown,
            onMoveUp: onMoveUp,
            onConfirm: onConfirm,
            onCancel: onCancel
        )
    }

    func makeNSView(context: Context) -> WindowTrackingNSView {
        let view = WindowTrackingNSView()
        let coordinator = context.coordinator
        view.onWindowChange = { [weak coordinator] window in
            coordinator?.hostWindow = window
        }
        coordinator.startMonitoring()
        return view
    }

    func updateNSView(_ nsView: WindowTrackingNSView, context: Context) {
        if let window = nsView.window {
            context.coordinator.hostWindow = window
        }
        context.coordinator.onMoveDown = onMoveDown
        context.coordinator.onMoveUp = onMoveUp
        context.coordinator.onConfirm = onConfirm
        context.coordinator.onCancel = onCancel
    }

    static func dismantleNSView(_ nsView: WindowTrackingNSView, coordinator: Coordinator) {
        nsView.onWindowChange = nil
        coordinator.stopMonitoring()
    }

    final class WindowTrackingNSView: NSView {
        var onWindowChange: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindowChange?(window)
        }
    }

    @MainActor
    final class Coordinator {
        weak var hostWindow: NSWindow?
        var onMoveDown: () -> Void
        var onMoveUp: () -> Void
        var onConfirm: () -> Void
        var onCancel: () -> Void
        private var monitor: Any?

        init(
            onMoveDown: @escaping () -> Void,
            onMoveUp: @escaping () -> Void,
            onConfirm: @escaping () -> Void,
            onCancel: @escaping () -> Void
        ) {
            self.onMoveDown = onMoveDown
            self.onMoveUp = onMoveUp
            self.onConfirm = onConfirm
            self.onCancel = onCancel
        }

        func startMonitoring() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                // Only handle events directed at the Command Palette's own sheet window.
                guard let hostWindow = self.hostWindow, event.window === hostWindow else {
                    return event
                }
                // Never break IME / Portuguese dead-key composition while marked text is active.
                if let inputClient = hostWindow.firstResponder as? NSTextInputClient,
                   inputClient.hasMarkedText() {
                    return event
                }
                // Preserve modifier shortcuts (⌘A/⌘C/⌘V, ⌥←, ⇧←, etc.).
                // Note: Arrow keys carry `.numericPad` & `.function`, so we only check command/option/control/shift.
                let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
                guard mods.isEmpty else { return event }

                switch event.keyCode {
                case 125: // Down Arrow
                    self.onMoveDown()
                    return nil
                case 126: // Up Arrow
                    self.onMoveUp()
                    return nil
                case 36, 76: // Return / Keypad Enter
                    self.onConfirm()
                    return nil
                case 53: // Escape
                    self.onCancel()
                    return nil
                default:
                    return event
                }
            }
        }

        func stopMonitoring() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}
#endif

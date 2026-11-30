import SwiftUI
import UniformTypeIdentifiers
import MyBetterLifeCore

/// Local profile, version/update status and "about" info. No login, no cloud, no paywall.
struct ProfileAndSettingsSheet: View {
    @Bindable var userProfile: LocalUserProfile
    @Bindable var updateChecker: AppUpdateChecker
    var themeManager: AppThemeManager = .shared

    @Environment(\.dismiss) private var dismiss
    @State private var isUpdateSheetPresented = false
    @State private var isAvatarImporterPresented = false
    @State private var isAvatarHovered = false

    private static let repositoryURL = URL(string: "https://github.com/igordonatti/my-better-life")!

    var body: some View {
        NavigationStack {
            Form {
                profileSection
                appearanceSection
                versionSection
                aboutSection
            }
            .formStyle(.grouped)
            .navigationTitle(L10n.profileSettingsTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.close) { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(width: 520, height: 640)
        #endif
        .applyAppTheme(themeManager)
        .sheet(isPresented: $isUpdateSheetPresented) {
            if let release = updateChecker.availableUpdate {
                UpdateAvailableSheet(release: release, updateChecker: updateChecker)
            }
        }
        .fileImporter(
            isPresented: $isAvatarImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            handleAvatarImport(result)
        }
    }

    // MARK: - Sections

    private var profileSection: some View {
        let hasPhoto = userProfile.avatarImageData != nil
        let photoButtonTitle = hasPhoto ? L10n.changeProfilePhoto : L10n.chooseProfilePhoto

        return Section {
            HStack(alignment: .center, spacing: 14) {
                Button {
                    isAvatarImporterPresented = true
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        ProfileAvatarView(
                            initials: userProfile.initials,
                            imageData: userProfile.avatarImageData,
                            size: 56
                        )
                        .overlay {
                            if isAvatarHovered {
                                Circle()
                                    .fill(Color.black.opacity(0.32))
                                    .overlay {
                                        Image(systemName: "camera.fill")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                    .transition(.opacity)
                            }
                        }

                        Image(systemName: "camera.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Color.accentColor, in: Circle())
                            .overlay(
                                Circle()
                                    .strokeBorder(AppTheme.canvasBackground, lineWidth: 1.5)
                            )
                            .offset(x: 2, y: 2)
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(.interactivePlain)
                .onHover { hovering in
                    withAnimation(.easeInOut(duration: 0.14)) {
                        isAvatarHovered = hovering
                    }
                }
                .help(photoButtonTitle)
                .accessibilityLabel(photoButtonTitle)

                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L10n.profileNameLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField(L10n.profileNamePlaceholder, text: $userProfile.displayName)
                            .textFieldStyle(.roundedBorder)
                            #if os(iOS)
                            .textContentType(.name)
                            .textInputAutocapitalization(.words)
                            #endif
                            .accessibilityLabel(L10n.profileNameLabel)
                    }

                    HStack(spacing: 8) {
                        Button {
                            isAvatarImporterPresented = true
                        } label: {
                            Label(photoButtonTitle, systemImage: "photo")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        if hasPhoto {
                            Button(role: .destructive) {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    userProfile.removeAvatar()
                                }
                            } label: {
                                Text(L10n.removeProfilePhoto)
                            }
                            .buttonStyle(.borderless)
                            .controlSize(.small)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text(L10n.profileSectionTitle)
        } footer: {
            Text(L10n.profileLocalFootnote)
        }
    }

    private var appearanceSection: some View {
        let columns = [
            GridItem(.adaptive(minimum: 104, maximum: 140), spacing: 10)
        ]

        return Section {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(AppThemePreset.allCases) { preset in
                    ThemePresetCard(
                        preset: preset,
                        isSelected: themeManager.selectedTheme == preset
                    ) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            themeManager.select(preset)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text(L10n.appearanceSectionTitle)
        } footer: {
            Text(L10n.appearanceFootnote)
        }
    }

    private var versionSection: some View {
        Section(L10n.versionSectionTitle) {
            LabeledContent(L10n.currentVersionLabel) {
                Text("v\(AppVersionInfo.shortVersion)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            LabeledContent(L10n.lastCheckedLabel) {
                Text(lastCheckedText)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                statusIcon
                Text(updateChecker.statusMessage)
                    .font(.callout)
                    .foregroundStyle(statusColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)

            Button {
                Task { await updateChecker.checkForUpdates(manual: true) }
            } label: {
                HStack(spacing: 8) {
                    if updateChecker.isChecking {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    Text(L10n.checkForUpdates)
                }
            }
            .disabled(updateChecker.isChecking)

            if let update = updateChecker.availableUpdate {
                Button {
                    isUpdateSheetPresented = true
                } label: {
                    Label("\(L10n.viewUpdate) v\(update.versionString)", systemImage: "arrow.down.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if updateChecker.skippedVersion == update.versionString {
                    Text(L10n.skippedVersionNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var aboutSection: some View {
        Section(L10n.aboutSectionTitle) {
            Text(L10n.aboutDescription)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Label(L10n.aboutLicense, systemImage: "checkmark.seal")
                .font(.callout)
                .foregroundStyle(.secondary)
            Link(destination: Self.repositoryURL) {
                Label(L10n.aboutRepositoryLink, systemImage: "arrow.up.right.square")
            }
        }
    }

    // MARK: - Helpers

    private var lastCheckedText: String {
        guard let date = updateChecker.lastCheckedAt else { return L10n.neverChecked }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = AppTheme.ptBRLocale
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch updateChecker.state {
        case .checking:
            ProgressView().controlSize(.small)
        case .upToDate:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .updateAvailable:
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.accentColor)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .idle:
            Image(systemName: "clock").foregroundStyle(.secondary)
        }
    }

    private func handleAvatarImport(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let rawData = try? Data(contentsOf: url),
              let preparedData = LocalUserProfile.prepareAvatarImageData(from: rawData) else {
            return
        }
        withAnimation(.easeInOut(duration: 0.15)) {
            userProfile.setAvatarImageData(preparedData)
        }
    }

    private var statusColor: Color {
        if case .failed = updateChecker.state { return .orange }
        return .secondary
    }
}

/// Circular avatar (photo when available, initials gradient fallback) used by the sidebar card and settings.
struct ProfileAvatarView: View {
    let initials: String
    var imageData: Data? = nil
    var size: CGFloat = 30

    var body: some View {
        Group {
            if let imageData, let image = PlatformHelpers.swiftUIImage(from: imageData) {
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(AppTheme.hairline.opacity(0.9), lineWidth: 1)
                    )
            } else {
                Text(initials)
                    .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(
                        Circle().fill(
                            LinearGradient(
                                colors: [Color.accentColor, Color.accentColor.opacity(0.7)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    )
            }
        }
        .accessibilityHidden(true)
    }
}

/// Visual mini-window preview swatch for each curated theme in Settings.
private struct ThemePresetCard: View {
    let preset: AppThemePreset
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        let accent = Color(hex: preset.accentHex)
        let canvas = Color(hex: preset.canvasHex)
        let sidebar = Color(hex: preset.sidebarHex)
        let hairline = Color(hex: preset.hairlineHex)

        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                // Mini macOS window mockup preview
                ZStack(alignment: .topTrailing) {
                    HStack(spacing: 0) {
                        // Left mini sidebar
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 2.5) {
                                Circle().fill(Color(hex: "#FF5F56")).frame(width: 4, height: 4)
                                Circle().fill(Color(hex: "#FFBD2E")).frame(width: 4, height: 4)
                                Circle().fill(Color(hex: "#27C93F")).frame(width: 4, height: 4)
                            }
                            .padding(.bottom, 2)

                            RoundedRectangle(cornerRadius: 2)
                                .fill(accent.opacity(0.85))
                                .frame(width: 18, height: 3.5)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(hairline)
                                .frame(width: 14, height: 3)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(hairline.opacity(0.75))
                                .frame(width: 16, height: 3)
                            Spacer(minLength: 0)
                        }
                        .padding(5)
                        .frame(width: 30)
                        .frame(maxHeight: .infinity, alignment: .topLeading)
                        .background(sidebar)

                        Rectangle()
                            .fill(hairline)
                            .frame(width: 0.75)

                        // Right mini timeline canvas with 2 signature left-accent time blocks
                        VStack(alignment: .leading, spacing: 4) {
                            miniBlock(accent: accent)
                            miniBlock(accent: Color(hex: "#10B981"))
                            Spacer(minLength: 0)
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(canvas)
                    }
                    .frame(height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                isSelected ? accent : hairline.opacity(0.9),
                                lineWidth: isSelected ? 2 : 0.8
                            )
                    }

                    // Split diagonal badge for "Sistema" (auto Light/Dark)
                    if preset == .system {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(4)
                    } else if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white, accent)
                            .padding(4)
                    }
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(preset.displayName)
                        .font(.caption.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? accent : .primary)
                        .lineLimit(1)

                    Text(preset.subtitle)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.interactive(cornerRadius: 8))
        .accessibilityLabel("\(preset.displayName) — \(preset.subtitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func miniBlock(accent: Color) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 1)
                .fill(accent)
                .frame(width: 2.5, height: 11)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(accent.opacity(0.55))
                .frame(maxWidth: .infinity, maxHeight: 4)
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 3)
        .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

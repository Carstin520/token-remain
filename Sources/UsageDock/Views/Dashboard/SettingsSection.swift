import AppKit
import SwiftUI

/// 会自动换行排列的 provider 开关胶囊(菜单栏自选用):点亮即上菜单栏。
private struct FlowToggleRow: View {
    private static let spacing: CGFloat = 8
    private static let cornerRadius: CGFloat = 9
    private static let reorderCoordinateSpace = "tokenremain.settings.menubar-reorder"

    let providers: [ProviderQuota.Provider]
    let isOn: (ProviderQuota.Provider) -> Bool
    let toggle: (ProviderQuota.Provider) -> Void
    let move: (ProviderQuota.Provider, ProviderQuota.Provider) -> Void

    @State private var reorderInteraction = DirectReorderInteraction<ProviderQuota.Provider>()

    var body: some View {
        QuotaGridLayout(minimumColumnWidth: 148, maximumColumnWidth: 220, spacing: Self.spacing) {
            ForEach(providers, id: \.self) { provider in
                tile(for: provider)
                    .directReorder(
                        item: provider,
                        candidates: providers,
                        coordinateSpace: Self.reorderCoordinateSpace,
                        interaction: reorderInteraction,
                        layout: .grid(spacing: Self.spacing),
                        cornerRadius: Self.cornerRadius,
                        move: move
                    )
                    .zIndex(reorderInteraction.isDragging(provider) ? 10_000 : 0)
            }
        }
        .coordinateSpace(name: Self.reorderCoordinateSpace)
    }

    private func tile(for provider: ProviderQuota.Provider) -> some View {
        let active = isOn(provider)
        return HStack(spacing: 0) {
            // The grip sits outside the button, so a drag never toggles the app.
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(DashboardTheme.mutedText)
                .padding(.leading, 9)
                .padding(.trailing, 6)
                .frame(maxHeight: .infinity)
                .directReorderHandle()
                .accessibilityHidden(true)

            Button {
                toggle(provider)
            } label: {
                HStack(spacing: 6) {
                    BrandIcon(provider: provider)
                        .foregroundStyle(DashboardTheme.text)
                        .frame(width: 14, height: 14)
                    Text(provider.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DashboardTheme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.86)
                        .layoutPriority(1)
                    Spacer(minLength: 2)
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 12))
                        .foregroundStyle(active ? DashboardTheme.success : DashboardTheme.mutedText)
                }
                .padding(.trailing, 9)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(provider.displayName)
            .accessibilityValue(active ? L10n.text("settings.menubar_shown") : L10n.text("settings.menubar_hidden"))
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .fill(active ? DashboardSurface.surface3 : DashboardSurface.surface2)
        )
    }
}

/// A picture-first chooser: each option previews the exact menu-bar density
/// before the user applies it.
private struct MenuBarDisplayModePicker: View {
    let selectedMode: MenuBarDisplayMode
    let coloredIcons: Bool
    let select: (MenuBarDisplayMode) -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 10)
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(MenuBarDisplayMode.allCases) { mode in
                let isSelected = mode == selectedMode
                Button {
                    select(mode)
                } label: {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text(title(for: mode))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DashboardTheme.text)
                            Spacer(minLength: 6)
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(
                                    isSelected ? DashboardTheme.violet : DashboardTheme.mutedText
                                )
                        }

                        MenuBarModePreview(mode: mode, coloredIcons: coloredIcons)

                        Text(description(for: mode))
                            .font(.system(size: 10.5))
                            .foregroundStyle(DashboardTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(isSelected ? DashboardSurface.surface3 : DashboardSurface.surface2)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(
                                isSelected
                                    ? AnyShapeStyle(DashboardTheme.violet)
                                    : AnyShapeStyle(DashboardSurface.border),
                                lineWidth: isSelected ? 1.5 : 1
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title(for: mode))
                .accessibilityValue(
                    isSelected
                        ? L10n.text("settings.menubar_mode_selected")
                        : L10n.text("settings.menubar_mode_not_selected")
                )
                .accessibilityHint(description(for: mode))
            }
        }
    }

    private func title(for mode: MenuBarDisplayMode) -> String {
        switch mode {
        case .full: return L10n.text("settings.menubar_mode_full")
        case .compact: return L10n.text("settings.menubar_mode_compact")
        case .minimal: return L10n.text("settings.menubar_mode_minimal")
        }
    }

    private func description(for mode: MenuBarDisplayMode) -> String {
        switch mode {
        case .full: return L10n.text("settings.menubar_mode_full_description")
        case .compact: return L10n.text("settings.menubar_mode_compact_description")
        case .minimal: return L10n.text("settings.menubar_mode_minimal_description")
        }
    }
}

private struct MenuBarModePreview: View {
    let mode: MenuBarDisplayMode
    let coloredIcons: Bool

    private var segments: [(ProviderQuota.Provider, String?)] {
        switch mode {
        case .full:
            return [(.claude, "99%"), (.codex, "52%")]
        case .compact:
            return [(.claude, nil), (.codex, nil)]
        case .minimal:
            return [(.codex, "52%")]
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Spacer(minLength: 0)
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                if index > 0 {
                    Text(mode == .compact ? "" : "·")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.82))
                }
                // The same glyphs the status item draws, so the preview
                // follows the monochrome / brand-color setting.
                let icon = BrandIcon.menuBarImage(for: segment.0, size: 14, colored: coloredIcons)
                Image(nsImage: icon)
                    .resizable()
                    .renderingMode(icon.isTemplate ? .template : .original)
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                if let value = segment.1 {
                    Text(value)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.92))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 34)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.72))
        )
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)
        }
        .accessibilityHidden(true)
    }
}

/// Dashboard Settings: the fuller home for the popover's legacy actions —
/// launch-at-login, manual refresh, restart, quit — plus about / privacy info.
/// Every control is wired to the same live objects as the popover.
struct SettingsSection: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    @ObservedObject var preferences: PreferencesStore = .shared
    @ObservedObject var tracked: TrackedProvidersStore = .shared
    @ObservedObject var currencyStore: CurrencyStore = .shared
    @State private var selectedCategory: SettingsCategory = .general

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitleHeader(
                title: DashboardSection.settings.title,
                subtitle: DashboardSection.settings.subtitle
            )

            SettingsCategoryBar(selection: $selectedCategory)

            VStack(alignment: .leading, spacing: 10) {
                Text(selectedCategory.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(DashboardTheme.secondaryText)

                ScrollView(.vertical) {
                    selectedSettingsContent
                        .padding(.trailing, 5)
                        .padding(.bottom, 4)
                }
                .scrollIndicators(.automatic)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var selectedSettingsContent: some View {
        switch selectedCategory {
        case .general:
            generalSettings
        case .menuBar:
            menuBarSettings
        case .refreshAndSync:
            refreshAndSyncSettings
        case .about:
            aboutSettings
        }
    }

    private var generalSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            DashboardCard {
                VStack(alignment: .leading, spacing: 12) {
                    PanelHeader(title: L10n.text("settings.general"))

                    preferenceToggle(
                        title: L10n.text("action.launch_at_login"),
                        detail: L10n.text("settings.login_item_note"),
                        isOn: launchAtLoginBinding
                    )

                    if let error = launchAtLogin.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(DashboardTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Divider().overlay(DashboardSurface.border)

                    preferenceToggle(
                        title: L10n.text("settings.show_dock_icon"),
                        detail: L10n.text("settings.show_dock_icon_hint"),
                        isOn: dockIconVisibleBinding
                    )

                    if !preferences.dockIconHidden {
                        dockLogoSettings
                    }

                    Divider().overlay(DashboardSurface.border)

                    preferenceToggle(
                        title: L10n.text("settings.floating_widget"),
                        detail: L10n.text("settings.floating_widget_hint"),
                        isOn: floatingBinding
                    )
                }
            }

            appearanceSettings

            DashboardCard {
                VStack(alignment: .leading, spacing: 12) {
                    PanelHeader(title: L10n.text("settings.quota_details"))
                    HStack(alignment: .center, spacing: 16) {
                        preferenceLabel(
                            title: L10n.text("settings.quota_summary_title"),
                            detail: L10n.text("settings.quota_summary_hint")
                        )
                        Spacer(minLength: 16)
                        Picker("", selection: quotaSummaryStrategyBinding) {
                            Text(L10n.text("settings.quota_summary_shortest"))
                                .tag(QuotaSummaryStrategy.shortestWindow)
                            Text(L10n.text("settings.quota_summary_tightest"))
                                .tag(QuotaSummaryStrategy.lowestRemaining)
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 180)
                        .accessibilityLabel(L10n.text("settings.quota_summary_title"))
                        .accessibilityHint(L10n.text("settings.quota_summary_hint"))
                    }
                }
            }

            currencySettings
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var currencySettings: some View {
        DashboardCard {
            VStack(alignment: .leading, spacing: 12) {
                PanelHeader(title: L10n.text("settings.currency_title"))
                HStack(alignment: .center, spacing: 16) {
                    preferenceLabel(
                        title: L10n.text("settings.currency_display"),
                        detail: L10n.text("settings.currency_hint")
                    )
                    Spacer(minLength: 16)
                    Picker("", selection: currencyBinding) {
                        ForEach(DisplayCurrency.allCases) { currency in
                            Text("\(currency.rawValue) · \(currency.localizedName())").tag(currency)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 220)
                    .accessibilityLabel(L10n.text("settings.currency_display"))
                    .accessibilityHint(L10n.text("settings.currency_hint"))
                }

                if currencyStore.selected != .usd {
                    Divider().overlay(DashboardSurface.border)
                    currencyRateStatus
                }
            }
        }
    }

    /// Rate, freshness and the one action a user can take. While a refresh is
    /// in flight the previous rate stays visible; failure keeps it too.
    private var currencyRateStatus: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                if let rate = currencyStore.rates?.rate(for: currencyStore.selected) {
                    Text(L10n.format("settings.currency_rate", Self.rateLabel(rate), currencyStore.selected.rawValue))
                        .numericFont(12, .semibold)
                        .foregroundStyle(DashboardTheme.text)
                    if let rates = currencyStore.rates {
                        Text(L10n.format(
                            "settings.currency_updated",
                            (rates.publishedAt ?? rates.fetchedAt).formatted(date: .abbreviated, time: .shortened)
                        ))
                        .font(.system(size: 11))
                        .foregroundStyle(DashboardTheme.secondaryText)
                    }
                } else {
                    Label(L10n.text("settings.currency_fallback"), systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(DashboardTheme.warning)
                }
                Spacer(minLength: 8)
                if currencyStore.status == .loading {
                    ProgressView().controlSize(.small)
                }
                Button(L10n.text("settings.currency_refresh")) {
                    currencyStore.refresh()
                }
                .disabled(currencyStore.status == .loading)
            }

            if case .failed(let message) = currencyStore.status {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(DashboardTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Link(L10n.text("settings.currency_attribution"), destination: ExchangeRateService.attributionURL)
                .font(.system(size: 10))
                .foregroundStyle(DashboardTheme.mutedText)
        }
    }

    private static func rateLabel(_ rate: Double) -> String {
        if rate >= 100 { return String(format: "%.2f", rate) }
        if rate >= 1 { return String(format: "%.4f", rate) }
        return String(format: "%.6f", rate)
    }

    private var currencyBinding: Binding<DisplayCurrency> {
        Binding(
            get: { currencyStore.selected },
            set: { currencyStore.select($0) }
        )
    }

    /// One selected app drives the single Dock ring.
    /// The preview is the real Dock artwork with live values, so a choice is
    /// confirmed on the spot rather than by looking down at the Dock.
    private var dockLogoSettings: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: TokenRemainHeadLogoArtwork.image(slots: dockLogoSlots, size: 128, style: .dockTile))
                .resizable()
                .interpolation(.high)
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                preferenceLabel(
                    title: L10n.text("settings.dock_logo_title"),
                    detail: L10n.text("settings.dock_logo_hint")
                )
                dockLogoSlotPicker(slot: 0, title: L10n.text("settings.dock_logo_top"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dockLogoSlots: [TokenRemainHeadLogoArtwork.Slot] {
        let strategy = preferences.quotaSummaryStrategy
        return StatusBarPresentation.headLogoSlots(
            providers: preferences.dockLogoProviders,
            strategy: strategy,
            quota: { store.headlineQuota(for: $0, strategy: strategy) }
        )
    }

    /// Tracked apps, plus whatever is already selected so a provider the user
    /// stopped tracking still reads as the current choice instead of blank.
    private var dockLogoCandidates: [ProviderQuota.Provider] {
        let selected = Set(preferences.dockLogoProviders.prefix(1))
        let available = Set(tracked.enabledOrdered).union(selected)
        return ProviderQuota.Provider.displayOrder.filter(available.contains)
    }

    private func dockLogoSlotPicker(slot: Int, title: String) -> some View {
        let selection = Binding<ProviderQuota.Provider>(
            get: { preferences.dockLogoProviders[slot] },
            set: { preferences.setDockLogoProvider($0, slot: slot) }
        )
        return HStack(spacing: 6) {
            Circle()
                .fill(Color(red: 62.0 / 255, green: 207.0 / 255, blue: 224.0 / 255))
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(DashboardTheme.secondaryText)
                .lineLimit(1)
            Picker(title, selection: selection) {
                ForEach(dockLogoCandidates, id: \.self) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel(title)
        }
    }

    /// Appearance lives in General because it is the first thing a user reaches
    /// for after "the window is too dark to look at", and it is the only
    /// window-wide visual control the Dashboard has. The popup owns the
    /// equivalent control for itself, in the popup.
    private var appearanceSettings: some View {
        DashboardCard {
            VStack(alignment: .leading, spacing: 12) {
                PanelHeader(
                    title: L10n.text("settings.appearance"),
                    subtitle: L10n.text("settings.dashboard_background_hint")
                )

                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(L10n.text("settings.dashboard_background"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DashboardTheme.text)

                        Spacer(minLength: 12)

                        Text(backgroundLightnessLabel)
                            .numericFont(12, .semibold)
                            .foregroundStyle(DashboardTheme.secondaryText)
                            .frame(width: 46, alignment: .trailing)
                    }

                    // Continuous, live: the window behind the card is the
                    // preview, exactly like the popup's opacity slider.
                    Slider(
                        value: backgroundLightnessBinding,
                        in: PreferencesStore.dashboardBackgroundLightnessRange
                    )
                    .tint(DashboardTheme.violet)
                    .accessibilityLabel(L10n.text("settings.dashboard_background"))
                    .accessibilityHint(L10n.text("settings.dashboard_background_hint"))
                    .accessibilityValue(backgroundLightnessLabel)

                    HStack {
                        Text(L10n.text("settings.dashboard_background_deeper"))
                        Spacer()
                        Text(L10n.text("settings.dashboard_background_lighter"))
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(DashboardTheme.mutedText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var menuBarSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            DashboardCard {
                VStack(alignment: .leading, spacing: 8) {
                    PanelHeader(
                        title: L10n.text("settings.menubar_title"),
                        subtitle: L10n.text("settings.menubar_hint")
                    )
                    FlowToggleRow(
                        providers: preferences.menuBarOrder.filter(tracked.isEnabled),
                        isOn: { preferences.isInMenuBar($0) },
                        toggle: { preferences.toggleMenuBar($0) },
                        move: { preferences.moveMenuBar($0, to: $1) }
                    )

                    if tracked.isEnabled(.cursor) {
                        Divider().overlay(DashboardSurface.border)
                        cursorHeadlinePoolRow
                    }
                }
            }

            DashboardCard {
                VStack(alignment: .leading, spacing: 9) {
                    PanelHeader(
                        title: L10n.text("settings.menubar_mode_title"),
                        subtitle: L10n.text("settings.menubar_mode_hint")
                    )
                    MenuBarDisplayModePicker(
                        selectedMode: preferences.menuBarDisplayMode,
                        coloredIcons: preferences.menuBarIconsColored,
                        select: { preferences.setMenuBarDisplayMode($0) }
                    )

                    Divider().overlay(DashboardSurface.border)

                    preferenceToggle(
                        title: L10n.text("settings.menubar_icon_color"),
                        detail: L10n.text("settings.menubar_icon_color_hint"),
                        isOn: Binding(
                            get: { preferences.menuBarIconsColored },
                            set: { preferences.setMenuBarIconsColored($0) }
                        )
                    )
                }
            }

            modelQuotaSettings
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 每个应用一节:池的语义各不相同,平铺列表放不下 7 类开关。
    /// 只渲染"已接入"的应用,尾部一行 muted 说明兜底空态。
    private var modelQuotaSettings: some View {
        DashboardCard {
            VStack(alignment: .leading, spacing: 12) {
                PanelHeader(
                    title: L10n.text("settings.model_quotas"),
                    subtitle: L10n.text("settings.model_quotas_hint")
                )

                ForEach(Array(scopedPoolGroups.enumerated()), id: \.element.id) { index, group in
                    if index > 0 {
                        Divider().overlay(DashboardSurface.border)
                    }
                    scopedPoolGroup(group)
                }

                Text(L10n.text("settings.model_quotas_footer"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(DashboardTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func scopedPoolGroup(_ group: ScopedPoolToggleCatalog.ProviderGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                BrandIcon(provider: group.provider)
                    .frame(width: 14, height: 14)
                Text(group.provider.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DashboardTheme.text)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(group.provider.displayName)

            ForEach(group.entries) { entry in
                preferenceToggle(
                    title: L10n.text(entry.titleKey),
                    detail: L10n.text(entry.detailKey),
                    isOn: scopedPoolBinding(for: entry)
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var refreshAndSyncSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            DashboardCard {
                VStack(alignment: .leading, spacing: 12) {
                    PanelHeader(title: L10n.text("settings.refresh_rate"))

                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(L10n.text("settings.refresh_rate_hint"))
                            .font(.system(size: 11))
                            .foregroundStyle(DashboardTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 12)
                        Picker("", selection: refreshBinding) {
                            ForEach(PreferencesStore.refreshChoices, id: \.self) { minutes in
                                Text(
                                    minutes == 0
                                        ? L10n.text("settings.manual_only")
                                        : L10n.format("settings.minutes_format", minutes)
                                )
                                .tag(minutes)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 110)
                    }

                    Divider().overlay(DashboardSurface.border)

                    HStack {
                        Spacer()
                        Button {
                            Task { await store.refresh(forceCCUsage: true, forceClaude: true) }
                        } label: {
                            Label(
                                store.isRefreshing
                                    ? L10n.text("settings.refreshing")
                                    : L10n.text("settings.refresh_now"),
                                systemImage: "arrow.clockwise"
                            )
                        }
                        .disabled(store.isRefreshing)
                        .usageDockActionButtonStyle()
                    }
                }
            }

#if TOKENREMAIN_CLOUD_SYNC
            CrossDeviceSyncSettingsCard()
#endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var aboutSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            DashboardCard {
                VStack(alignment: .leading, spacing: 10) {
                    PanelHeader(title: L10n.text("settings.about"))
                    InfoRow(label: L10n.text("settings.version"), value: appVersion)
                    InfoRow(label: L10n.text("settings.data_label"), value: L10n.text("settings.data_value"))
                    HStack {
                        Text(L10n.text("settings.stats_source"))
                            .font(.system(size: 12))
                            .foregroundStyle(DashboardTheme.secondaryText)
                        Spacer()
                        Link("ccusage.com", destination: URL(string: "https://ccusage.com/")!)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DashboardTheme.link)
                    }
                }
            }

            DashboardCard {
                VStack(alignment: .leading, spacing: 12) {
                    PanelHeader(title: L10n.text("settings.actions"))
                    HStack(spacing: 10) {
                        Button {
                            launchAtLogin.restart()
                        } label: {
                            Label(L10n.text("action.restart_app"), systemImage: "arrow.clockwise.circle")
                        }

                        Spacer()

                        Button(role: .destructive) {
                            NSApplication.shared.terminate(nil)
                        } label: {
                            Label(L10n.text("action.quit"), systemImage: "power")
                        }
                    }
                    .usageDockActionButtonStyle()
                    .controlSize(.large)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func preferenceLabel(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DashboardTheme.text)
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(DashboardTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func preferenceToggle(
        title: String,
        detail: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            preferenceLabel(title: title, detail: detail)
                .accessibilityHidden(true)
            Spacer(minLength: 16)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(ElasticSwitchToggleStyle(showsLabel: false))
                .tint(DashboardTheme.violet)
                .accessibilityHint(detail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var refreshBinding: Binding<Int> {
        Binding(
            get: { preferences.refreshMinutes },
            set: { preferences.setRefreshMinutes($0) }
        )
    }

    /// Same shape as the popup's opacity slider: continuous drag, stored at 2%
    /// granularity so the value reads cleanly and a dragged slider does not
    /// write a new float on every pixel.
    private var backgroundLightnessBinding: Binding<Double> {
        Binding(
            get: { preferences.dashboardBackgroundLightness },
            set: { lightness in
                let rounded = (lightness / 0.02).rounded() * 0.02
                guard rounded != preferences.dashboardBackgroundLightness else { return }
                preferences.setDashboardBackgroundLightness(rounded)
            }
        )
    }

    private var backgroundLightnessLabel: String {
        "\(Int((preferences.dashboardBackgroundLightness * 100).rounded()))%"
    }

    private var floatingBinding: Binding<Bool> {
        Binding(
            get: { preferences.floatingWidgetEnabled },
            set: { preferences.setFloatingWidgetEnabled($0) }
        )
    }

    private var dockIconVisibleBinding: Binding<Bool> {
        Binding(
            get: { !preferences.dockIconHidden },
            set: { preferences.setDockIconHidden(!$0) }
        )
    }

    /// 目录里有条目、且当前有额度数据的应用才成节——没接入的整节不渲染。
    private var scopedPoolGroups: [ScopedPoolToggleCatalog.ProviderGroup] {
        ScopedPoolToggleCatalog.settingsGroups(
            order: tracked.enabledOrdered,
            isConnected: { store.quotaValue(for: $0) != nil }
        )
    }

    /// 池开关是 tri-state 存储:没存过时开关显示的就是挂件/卡片实际用的
    /// 智能默认(该池当前有没有用量),存过就永远听用户的。set 一律写显式值。
    private func scopedPoolBinding(
        for entry: ScopedPoolToggleCatalog.Entry
    ) -> Binding<Bool> {
        let isActive = poolIsActive(entry)
        return Binding(
            get: {
                preferences.resolvedScopedPoolVisibility(
                    provider: entry.provider,
                    poolKey: entry.poolKey,
                    poolIsActive: isActive
                )
            },
            set: {
                preferences.setScopedPoolVisibility(
                    $0,
                    provider: entry.provider,
                    poolKey: entry.poolKey
                )
            }
        )
    }

    /// 该池当前是否在用。拿不到对应窗口(应用接入了但这个池没出现)时退回
    /// 目录里的保守默认,而不是一律当成"没在用"。有窗口时走与挂件/卡片
    /// 过滤共享的整组判定(ScopedPoolToggleCatalog.poolIsActive):组内任一
    /// 行有用量或正余额即活跃,开关读数与行显隐永远一致。
    private func poolIsActive(_ entry: ScopedPoolToggleCatalog.Entry) -> Bool {
        guard let quota = store.quotaValue(for: entry.provider) else {
            return entry.visibilityFallbackWithoutData
        }
        let poolHasWindows = quota.uniqueScopedWindows.contains { scoped in
            ScopedPoolToggleCatalog.entry(
                for: scoped,
                provider: quota.provider
            )?.id == entry.id
        }
        guard poolHasWindows else { return entry.visibilityFallbackWithoutData }
        return ScopedPoolToggleCatalog.poolIsActive(entry: entry, in: quota)
    }

    private var cursorHeadlinePoolRow: some View {
        HStack(alignment: .center, spacing: 16) {
            preferenceLabel(
                title: L10n.text("settings.cursor_headline_pool_title"),
                detail: L10n.text("settings.cursor_headline_pool_hint")
            )
            Spacer(minLength: 16)
            Picker("", selection: Binding(
                get: { preferences.cursorHeadlinePool },
                set: { preferences.setCursorHeadlinePool($0) }
            )) {
                Text(L10n.text("settings.cursor_headline_pool_busiest"))
                    .tag(CursorHeadlinePool.busiest)
                // Cursor 仪表盘上的池名,与卡片行一致,不翻译。
                Text(CursorAPIUsageParser.autoPoolName)
                    .tag(CursorHeadlinePool.cursorModels)
                Text(CursorAPIUsageParser.apiPoolName)
                    .tag(CursorHeadlinePool.otherModels)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 180)
            .accessibilityLabel(L10n.text("settings.cursor_headline_pool_title"))
            .accessibilityHint(L10n.text("settings.cursor_headline_pool_hint"))
        }
    }

    private var quotaSummaryStrategyBinding: Binding<QuotaSummaryStrategy> {
        Binding(
            get: { preferences.quotaSummaryStrategy },
            set: { preferences.setQuotaSummaryStrategy($0) }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin.isEnabled },
            set: { launchAtLogin.setEnabled($0) }
        )
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return version.map { "TokenRemain \($0)" } ?? "TokenRemain"
    }
}

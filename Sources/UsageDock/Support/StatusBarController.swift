import AppKit
import Combine
import SwiftUI

enum StatusBarPresentation {
    /// Menu-bar choices are display preferences, not ranking candidates. Keep
    /// every configured provider that is still tracked, in the user's order.
    static func visibleProviders(
        configured: [ProviderQuota.Provider],
        tracked: Set<ProviderQuota.Provider>
    ) -> [ProviderQuota.Provider] {
        configured.filter(tracked.contains)
    }

    /// The display mode controls density only. The provider selection remains
    /// the user's source of truth; only minimal mode intentionally reduces it.
    static func displayedProviders(
        mode: MenuBarDisplayMode,
        selected: [ProviderQuota.Provider],
        remainingPercent: [ProviderQuota.Provider: Double]
    ) -> [ProviderQuota.Provider] {
        guard mode == .minimal else { return selected }
        guard let mostConstrained = selected.min(by: { lhs, rhs in
            (remainingPercent[lhs] ?? .infinity) < (remainingPercent[rhs] ?? .infinity)
        }) else {
            return []
        }
        return [mostConstrained]
    }

    static func headlineRemainingPercent(
        in quota: ProviderQuota?,
        strategy: QuotaSummaryStrategy = .shortestWindow
    ) -> Double? {
        quota?.generalQuotaSummary(strategy: strategy).remainingPercent
    }

    static func remainingText(
        for quota: ProviderQuota?,
        strategy: QuotaSummaryStrategy = .shortestWindow
    ) -> String {
        if let balance = quota?.generalQuotaSummary(strategy: strategy).remainingBalance {
            return balance.displayText
        }
        guard let remaining = headlineRemainingPercent(in: quota, strategy: strategy) else { return "—" }
        return UsageFormatting.percent(remaining)
    }

    /// One app drives the single dot ring. Keep the legacy pair on disk for
    /// downgrade compatibility, but never read its second app as a fallback.
    @MainActor
    static func headLogoSlots(
        providers: [ProviderQuota.Provider],
        strategy: QuotaSummaryStrategy,
        quota: (ProviderQuota.Provider) -> ProviderQuota?
    ) -> [TokenRemainHeadLogoArtwork.Slot] {
        providers.prefix(1).map { provider in
            TokenRemainHeadLogoArtwork.Slot(
                provider: provider,
                remainingPercent: UsageStore.logoQuotaSelection(
                    from: [quota(provider)],
                    strategy: strategy
                )?.remainingPercent
            )
        }
    }

    static func tooltipProviderLabel(
        _ provider: ProviderQuota.Provider,
        quota: ProviderQuota?,
        strategy: QuotaSummaryStrategy = .shortestWindow
    ) -> String {
        guard let summary = quota?.generalQuotaSummary(strategy: strategy) else { return provider.displayName }
        let identity: String
        if let source = quota?.attribution?.displayName {
            identity = "\(provider.displayName) · \(source)"
        } else {
            identity = provider.displayName
        }
        return "\(identity) · \(UsageFormatting.windowName(minutes: summary.window.windowMinutes))"
    }
}

@MainActor
final class StatusBarController: NSObject {
    private let store: UsageStore
    private let launchAtLogin: LaunchAtLoginManager
    private let popoverLayout = PopoverLayoutStore()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    /// macOS 14/15 fallback. macOS 26 uses a transparent panel so NSPopover's
    /// fixed vibrant backdrop cannot flatten Frosted and Clear into one look.
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()
    /// Exists only while the Dashboard window is open.
    private var dashboardController: DashboardWindowController?

    private func makeDashboardController() -> DashboardWindowController {
        if let dashboardController { return dashboardController }
        let controller = DashboardWindowController(
            store: store,
            launchAtLogin: launchAtLogin,
            onBecameVisible: { [weak self] in
                self?.refreshVisibleSurface()
            },
            onClosed: { [weak self] in
                self?.dashboardController = nil
                BackgroundMemory.trimAfterClosingSurface()
            }
        )
        dashboardController = controller
        return controller
    }

    /// Exists only while the floating widget is switched on.
    private var floatingWidgetController: FloatingWidgetWindowController?

    private func makeFloatingWidgetController() -> FloatingWidgetWindowController {
        if let floatingWidgetController { return floatingWidgetController }
        let controller = FloatingWidgetWindowController(
            store: store,
            launchAtLogin: launchAtLogin,
            layout: popoverLayout,
            onOpenDashboard: { [weak self] section in
                self?.openDashboard(section)
            },
            onBecameVisible: { [weak self] in
                self?.refreshVisibleSurface()
            }
        )
        controller.onUserClose = {
            PreferencesStore.shared.setFloatingWidgetEnabled(false)
        }
        floatingWidgetController = controller
        return controller
    }

    /// 上一次真正应用到菜单栏/Dock 的显示内容指纹与 Dock 图标内容键。
    private var lastStatusFingerprint: String?
    private var lastDockIconKey: String?

    private var liquidGlassPopupController: MenuBarPopupWindowController?

    private func makeLiquidGlassPopupController() -> MenuBarPopupWindowController {
        if let liquidGlassPopupController {
            return liquidGlassPopupController
        }
        let store = self.store
        let launchAtLogin = self.launchAtLogin
        let popoverLayout = self.popoverLayout
        let controller = MenuBarPopupWindowController { onResolvedHeightChange in
            UsageMenuView(
                store: store,
                launchAtLogin: launchAtLogin,
                layout: popoverLayout,
                onOpenDashboard: { [weak self] section in
                    self?.openDashboard(section)
                },
                onResolvedHeightChange: onResolvedHeightChange
            )
        }
        liquidGlassPopupController = controller
        return controller
    }

    private func setFloatingWidget(visible: Bool) {
        if visible {
            BackgroundMemory.cancelPendingTrim()
            popoverLayout.prepareForPresentation()
            store.refreshLocalUsage()
            makeFloatingWidgetController().show()
        } else if let controller = floatingWidgetController {
            controller.hide()
            floatingWidgetController = nil
            BackgroundMemory.trimAfterClosingSurface()
        }
    }
    init(store: UsageStore, launchAtLogin: LaunchAtLoginManager) {
        self.store = store
        self.launchAtLogin = launchAtLogin
        super.init()

        // AppKit cannot choose a fixed right-edge position: macOS owns status
        // item ordering and the user may Command-drag it. A stable autosave name
        // preserves that user-selected position and visibility across launches.
        statusItem.autosaveName = "TokenRemainPrimaryStatusItem"
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover)
            button.sendAction(on: [.leftMouseUp])
            button.imagePosition = .noImage
            button.font = Self.statusFont
        }

        // 任意额度数据变化都重绘菜单栏(objectWillChange 覆盖全部 provider,
        // receive(on:) 把执行推迟到赋值完成后的下一个 runloop)。
        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusImage() }
            .store(in: &cancellables)

        // 一轮刷新静下来、又没有界面开着时,把解析留下的空闲内存还给系统。
        store.objectWillChange
            .debounce(for: .seconds(5), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, !self.isPrimarySurfaceVisible else { return }
                BackgroundMemory.returnFreedPages()
            }
            .store(in: &cancellables)

        // 追踪集合与菜单栏自选变化(onboarding 确认、额度页增删、设置调整)
        // 即时反映到菜单栏。
        TrackedProvidersStore.shared.$enabled
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusImage() }
            .store(in: &cancellables)

        // TokenRemain 运行期间检测到用户后来安装的新工具时，主动打开额度页
        // 并由 Dashboard 询问是否接入。队列只包含尚未追踪的新安装。
        TrackedProvidersStore.shared.$pendingDetectionSuggestions
            .dropFirst()
            .compactMap { $0.first }
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.openDashboard(.limits) }
            .store(in: &cancellables)

        PreferencesStore.shared.$menuBarProviders
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusImage() }
            .store(in: &cancellables)

        PreferencesStore.shared.$menuBarOrder
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusImage() }
            .store(in: &cancellables)

        PreferencesStore.shared.$menuBarDisplayMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusImage() }
            .store(in: &cancellables)

        PreferencesStore.shared.$menuBarIconsColored
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusImage() }
            .store(in: &cancellables)

        PreferencesStore.shared.$quotaSummaryStrategy
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusImage() }
            .store(in: &cancellables)

        PreferencesStore.shared.$cursorHeadlinePool
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusImage() }
            .store(in: &cancellables)

        PreferencesStore.shared.$dockIconHidden
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusImage() }
            .store(in: &cancellables)

        PreferencesStore.shared.$dockLogoProviders
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusImage() }
            .store(in: &cancellables)

        // 桌面浮窗随设置开关。
        PreferencesStore.shared.$floatingWidgetEnabled
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in self?.setFloatingWidget(visible: enabled) }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusImage()
                // 切回前台不强制扫描:相关界面可见时分钟级节奏本就在跑,
                // 都不可见时按用户刷新偏好补扫即可。
                self?.store.refreshLocalUsage(force: false)
                TrackedProvidersStore.shared.scanForNewInstallations()
            }
            .store(in: &cancellables)

        updateStatusImage()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.updateStatusImage()
        }
        store.localUsageUIVisibilityProvider = { [weak self] in
            self?.isPrimarySurfaceVisible ?? false
        }
        store.start()
        TrackedProvidersStore.shared.startDetectionMonitoring()
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if menuBarPopupIsShown {
            closeMenuBarPopup()
        } else {
            popoverLayout.prepareForPresentation()
            showMenuBarPopup(relativeTo: button)
            store.refreshLocalUsage()
            refreshVisibleSurface()
        }
    }

    /// Presentation catches up only sources whose active-surface interval is
    /// due. Repeated opens or occlusion notifications therefore preserve both
    /// freshness and the energy win instead of forcing every provider request.
    private func refreshVisibleSurface() {
        Task { [weak self] in
            await self?.store.refreshForVisibleSurface()
        }
    }

    private func openDashboard(_ section: DashboardSection) {
        let popupWasShown = menuBarPopupIsShown
        // Building the Dashboard's view tree holds the main thread for ~0.3s.
        // The glass panel's hand-off fade runs on the render server, so the
        // build starts right away and overlaps it instead of following it.
        let overlapsFade = popupWasShown && usesLiquidGlassPopup
        if overlapsFade {
            liquidGlassPopupController?.performHandoffClose()
        } else {
            closeMenuBarPopup()
        }
        store.refreshLocalUsage()
        guard popupWasShown, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            showDashboardWindow(section)
            return
        }
        // The classic popover's close animation is stepped on the main thread
        // and would freeze under the build, so that path lets it finish first.
        let delay = overlapsFade ? 0 : MotionTiming.popupFadeOut
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.showDashboardWindow(section)
        }
    }

    private func showDashboardWindow(_ section: DashboardSection) {
        BackgroundMemory.cancelPendingTrim()
        makeDashboardController().show(section: section)
    }

    /// 本地用量是否正被某个界面展示。仅在这些界面可见时,
    /// 才值得维持分钟级 ccusage 扫描(Apple 设备同步开启时
    /// ccusage 另行保持分钟级)。
    ///
    /// 每个 surface 都必须先经过 `SurfaceState`,把"还没建出来"显式说出口。
    /// 这不是绕弯:1.3.0-1.3.4 正是在这里读了一次 lazy 控制器的 isShown,
    /// 就把 Liquid Glass 面板建了出来,启动后无人操作即崩(issue #34)。
    private var isPrimarySurfaceVisible: Bool {
        PrimarySurfaceVisibility.isVisible(
            popup: menuBarPopupState,
            dashboard: .forWindow(dashboardController?.window, created: dashboardController != nil),
            floatingWidget: .forWindow(
                floatingWidgetController?.window,
                created: floatingWidgetController != nil
            )
        )
    }

    /// Opens the primary desktop window from app launch, Dock reopen, or menu UI.
    func showDashboard(section: DashboardSection = .overview) {
        openDashboard(section)
    }

    /// Opens the dashboard when the app is launched with the development-only
    /// `--open-dashboard` argument.
    func openDashboardForPreview(section: DashboardSection = .overview) {
        showDashboard(section: section)
    }

    /// Closes an already-created Dashboard for the hidden-idle performance
    /// launch hook. Regular user flows continue to close the native window.
    func closeDashboardForPerformanceMeasurement() {
        dashboardController?.close()
    }

    /// Opens the menu popover for visual QA when launched with
    /// `--open-popover`. Regular launches still wait for a status-item click.
    func openPopoverForPreview() {
        popoverLayout.prepareForPresentation()
        store.refreshLocalUsage()
        guard let button = statusItem.button, !menuBarPopupIsShown else { return }
        if usesLiquidGlassPopup {
            makeLiquidGlassPopupController().show(
                relativeTo: button,
                activateForVisualTesting: true
            )
        } else {
            showMenuBarPopup(relativeTo: button)
        }
    }

    /// 弹窗是否走 macOS 26 的 Liquid Glass 面板。
    ///
    /// 隐藏开关是给"新系统上玻璃又出问题"留的安全阀,用户不必整版回退:
    ///   defaults write com.jamesli.usagedock \
    ///     tokenRemain.forceLegacyPopover.v1 -bool YES
    /// 这是一条逃生通道,不是外观偏好,所以不进设置面板。
    private var usesLiquidGlassPopup: Bool {
        var systemSupportsLiquidGlass = false
        if #available(macOS 26.0, *) { systemSupportsLiquidGlass = true }
        return LiquidGlassPopupAvailability.usesLiquidGlass(
            systemSupportsLiquidGlass: systemSupportsLiquidGlass,
            forceLegacyPopover: LiquidGlassPopupAvailability.forceLegacyPopover()
        )
    }

    /// 读弹窗状态绝不允许把弹窗建出来。Liquid Glass 面板是懒建的,没建就是
    /// `.notCreated`;legacy NSPopover 随控制器一起创建(内容在弹出时才建),读它是安全的。
    private var menuBarPopupState: SurfaceState {
        guard usesLiquidGlassPopup else {
            return .created(visible: popover.isShown)
        }
        guard let liquidGlassPopupController else { return .notCreated }
        return .created(visible: liquidGlassPopupController.isShown)
    }

    private var menuBarPopupIsShown: Bool {
        menuBarPopupState.countsAsVisible
    }

    private func showMenuBarPopup(relativeTo button: NSStatusBarButton) {
        if usesLiquidGlassPopup {
            makeLiquidGlassPopupController().show(relativeTo: button)
        } else {
            BackgroundMemory.cancelPendingTrim()
            if popover.contentViewController == nil {
                popover.contentViewController = makePopoverContent()
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    /// Built for each presentation and dropped when the popover closes.
    private func makePopoverContent() -> NSViewController {
        NSHostingController(
            rootView: UsageMenuView(
                store: store,
                launchAtLogin: launchAtLogin,
                layout: popoverLayout,
                onOpenDashboard: { [weak self] section in
                    self?.openDashboard(section)
                }
            )
        )
    }

    private func closeMenuBarPopup() {
        if usesLiquidGlassPopup {
            liquidGlassPopupController?.performClose()
        } else {
            popover.performClose(nil)
        }
    }

    private func updateStatusImage() {
        // provider 选择与显示密度是两个独立设置。完整/紧凑模式保留全部
        // 勾选项；只有用户明确选择极简模式时才显示最低余额的一项。
        let tracked = TrackedProvidersStore.shared
        let selectedProviders = StatusBarPresentation.visibleProviders(
            configured: PreferencesStore.shared.menuBarProviders,
            tracked: tracked.enabled
        )
        let summaryStrategy = PreferencesStore.shared.quotaSummaryStrategy
        let remainingPercent = Dictionary(
            uniqueKeysWithValues: selectedProviders.compactMap { provider in
                let quota = store.headlineQuota(for: provider, strategy: summaryStrategy)
                return StatusBarPresentation.headlineRemainingPercent(
                    in: quota,
                    strategy: summaryStrategy
                )
                    .map { (provider, $0) }
            }
        )
        let displayMode = PreferencesStore.shared.menuBarDisplayMode
        let coloredIcons = PreferencesStore.shared.menuBarIconsColored
        let displayedProviders = StatusBarPresentation.displayedProviders(
            mode: displayMode,
            selected: selectedProviders,
            remainingPercent: remainingPercent
        )
        let segments: [(ProviderQuota.Provider, String)] = displayedProviders.map { provider in
            let remaining = StatusBarPresentation.remainingText(
                for: store.headlineQuota(for: provider, strategy: summaryStrategy),
                strategy: summaryStrategy
            )
            return (provider, remaining)
        }

        let logoSlots = StatusBarPresentation.headLogoSlots(
            providers: PreferencesStore.shared.dockLogoProviders,
            strategy: summaryStrategy,
            quota: { store.headlineQuota(for: $0, strategy: summaryStrategy) }
        )
        let dockIconKey = TokenRemainHeadLogoArtwork.renderKey(slots: logoSlots)
        let dockIconHidden = PreferencesStore.shared.dockIconHidden

        let insights = UsageInsights(
            claude: nil,
            codex: nil,
            others: store.headlineQuotas,
            daily: nil
        )
        // Dock dots follow the selected app; the menu bar keeps its own selection.
        var tooltipLines = [
            TokenRemainHeadLogoArtwork.accessibilityLabel(slots: logoSlots),
            insights.decisionHeadline()
        ]
        for provider in PreferencesStore.shared.menuBarOrder {
            guard let quota = store.headlineQuota(for: provider, strategy: summaryStrategy) else { continue }
            let remaining = StatusBarPresentation.remainingText(for: quota, strategy: summaryStrategy)
            let providerLabel = StatusBarPresentation.tooltipProviderLabel(
                provider,
                quota: quota,
                strategy: summaryStrategy
            )
            tooltipLines.append(L10n.format("statusbar.tooltip_remaining", providerLabel, remaining))
        }
        let tooltip = tooltipLines.joined(separator: L10n.text("statusbar.tooltip_separator"))

        // objectWillChange 覆盖 UsageStore 的每一次 @Published 赋值,一轮
        // 刷新会触发本方法十余次,其中绝大多数并不改变任何可见内容。
        // 先算显示指纹,不变就整体跳过,避免反复重建富文本与 Dock 重绘。
        let fingerprint = [
            displayMode.rawValue,
            coloredIcons ? "icons-colored" : "icons-monochrome",
            summaryStrategy.rawValue,
            segments.map { "\($0.0.rawValue):\($0.1)" }.joined(separator: ","),
            dockIconKey,
            dockIconHidden ? "dock-hidden" : "dock-visible",
            tooltip
        ].joined(separator: "|")
        guard fingerprint != lastStatusFingerprint else { return }
        lastStatusFingerprint = fingerprint

        let title = Self.statusTitle(
            segments: segments,
            displayMode: displayMode,
            coloredIcons: coloredIcons
        )

        statusItem.button?.image = nil
        statusItem.button?.attributedTitle = title
        statusItem.isVisible = true
        statusItem.button?.toolTip = tooltip
        statusItem.length = ceil(title.size().width) + 4

        // 给 applicationIconImage 赋值本身就会强制一次完整的 Dock 瓦片
        // 渲染(含色彩转换),与图片对象是否复用无关,必须按内容去重。
        // Dock 与应用切换器的实际显示不超过 128pt@2x,256px 渲染足够,
        // 单张位图成本也从 ~4MB 降到 ~256KB。
        if dockIconHidden {
            // Force one fresh render if the icon is shown again after quota
            // values changed while the app was in menu-bar-only mode.
            lastDockIconKey = nil
        } else if dockIconKey != lastDockIconKey {
            lastDockIconKey = dockIconKey
            NSApp.applicationIconImage = TokenRemainHeadLogoArtwork.image(
                slots: logoSlots,
                size: 256,
                style: .dockTile
            )
        }
    }

    static var statusFont: NSFont { .monospacedSystemFont(ofSize: 12, weight: .regular) }
    /// Brand marks sit inside padded vendor canvases, so the glyph needs a
    /// slightly larger slot than the 12pt numerals to read at the same weight.
    static let statusIconSize: CGFloat = 15
    /// Narrows each space in the status title by about half its width.
    static let statusSpaceKern: CGFloat = -3.5

    static func statusTitle(
        segments: [(ProviderQuota.Provider, String)],
        displayMode: MenuBarDisplayMode,
        coloredIcons: Bool
    ) -> NSAttributedString {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: statusFont,
            .foregroundColor: NSColor.labelColor
        ]
        // A monospaced space is as wide as a digit; narrow only the spaces so
        // the item stays compact while the numerals keep their tabular width.
        var gapAttributes = attributes
        gapAttributes[.kern] = statusSpaceKern
        let gap = NSAttributedString(string: " ", attributes: gapAttributes)
        let title = NSMutableAttributedString()
        if segments.isEmpty {
            title.append(NSAttributedString(string: "TR", attributes: attributes))
        }
        for (index, segment) in segments.enumerated() {
            if index > 0 {
                title.append(gap)
                if displayMode != .compact {
                    title.append(NSAttributedString(string: "·", attributes: attributes))
                    title.append(gap)
                }
            }
            title.append(statusIcon(segment.0, size: statusIconSize, colored: coloredIcons))
            if displayMode != .compact {
                title.append(gap)
                title.append(NSAttributedString(string: segment.1, attributes: attributes))
            }
        }
        return title
    }

    static func statusIcon(
        _ provider: ProviderQuota.Provider,
        size: CGFloat,
        colored: Bool = false
    ) -> NSAttributedString {
        // Normalize size/padding first, then let the cell apply template-image
        // colors for the current appearance. Assigning attachment.image draws
        // the black template pixels literally on dark menu-bar backgrounds.
        let image = BrandIcon.menuBarImage(for: provider, size: size, colored: colored)

        let attachment = NSTextAttachment()
        let cell = StatusIconAttachmentCell(imageCell: image)
        // The cell lays the glyph out on the baseline. Draw it lower so it is
        // centered on the numerals' cap height, snapped to half points for
        // Retina menu bars.
        cell.drawingDrop = ((size - statusFont.capHeight) / 2 * 2).rounded() / 2
        attachment.attachmentCell = cell
        return NSAttributedString(attachment: attachment)
    }
}

extension StatusBarController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        guard !popover.isShown else { return }
        popover.contentViewController = nil
        BackgroundMemory.trimAfterClosingSurface()
    }
}

/// An attachment cell ignores `NSTextAttachment.bounds` and sits its image on
/// the baseline, well above the numerals. Moving the layout slot instead
/// (`cellBaselineOffset`) would grow the line box and shift the numerals, so
/// only the drawing moves; layout and the numerals stay exactly in place.
final class StatusIconAttachmentCell: NSTextAttachmentCell {
    var drawingDrop: CGFloat = 0

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        let flipped = NSGraphicsContext.current?.isFlipped ?? controlView?.isFlipped ?? false
        super.draw(withFrame: cellFrame.offsetBy(dx: 0, dy: flipped ? drawingDrop : -drawingDrop), in: controlView)
    }
}

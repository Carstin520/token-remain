import Foundation
import Testing
@testable import UsageDock

@Suite("Popover widget layout")
struct PopoverLayoutStoreTests {
    @Test("Default order keeps providers first and local usage last")
    func defaultOrder() {
        let defaults = testDefaults()
        let store = PopoverLayoutStore(defaults: defaults)

        // 主流三家之外的 provider 挂件首次出现默认隐藏,由 "+" 菜单按需添加。
        #expect(store.visibleWidgets == [.claude, .codex, .cursor, .localUsage])
        #expect(store.availableWidgets == PopoverLayoutStore.defaultOrder.filter(PopoverLayoutStore.defaultHidden.contains))
    }

    @Test("A second signed-in account earns its own popover row")
    func multipleEnabledAccountsShowSeparateRows() {
        let current = ProviderAccountSnapshot(
            profile: ProviderAccountProfile.system(.claude),
            state: ProviderAccountState(quota: quota(used: 13))
        )
        let work = ProviderAccountSnapshot(
            profile: ProviderAccountProfile(
                id: .managed(UUID()),
                provider: .claude,
                displayName: "Work",
                kind: .managed,
                configurationDirectory: "/tmp/opaque-test-account",
                isEnabled: true,
                createdAt: .now
            ),
            state: ProviderAccountState(quota: quota(used: 40))
        )
        let paused = ProviderAccountSnapshot(
            profile: ProviderAccountProfile(
                id: .managed(UUID()),
                provider: .claude,
                displayName: "Paused",
                kind: .managed,
                configurationDirectory: "/tmp/opaque-paused-account",
                isEnabled: false,
                createdAt: .now
            ),
            state: ProviderAccountState(quota: quota(used: 90))
        )

        #expect(PopoverQuotaWidget.showsAccountRows([current, work]))
        #expect(!PopoverQuotaWidget.showsAccountRows([current]))
        #expect(!PopoverQuotaWidget.showsAccountRows([current, paused]))
        #expect(!PopoverQuotaWidget.showsAccountRows([]))

        // Only a non-default account among several is named above its rows.
        #expect(PopoverQuotaWidget.accountCaption(for: work, among: [current, work]) == "Work")
        #expect(PopoverQuotaWidget.accountCaption(for: current, among: [current, work]) == nil)
        #expect(PopoverQuotaWidget.accountCaption(for: work, among: [work]) == nil)
        #expect(PopoverQuotaWidget.accountCaption(for: work, among: [work, paused]) == nil)
    }

    @Test("Collapsed provider card always chooses the shortest quota window")
    func shortestWindowWinsOverLowestRemaining() throws {
        let quota = ProviderQuota(
            provider: .claude,
            primary: QuotaWindow(usedPercent: 95, windowMinutes: 10_080, resetsAt: nil),
            secondary: QuotaWindow(usedPercent: 10, windowMinutes: 300, resetsAt: nil),
            planName: nil,
            capturedAt: .now
        )

        let window = try #require(PopoverQuotaWidget.shortestWindow(in: quota))
        #expect(window.windowMinutes == 300)
        #expect(window.usedPercent == 10)
    }

    @Test("Hidden widgets can be restored without losing their order")
    func hideAndRestore() {
        let defaults = testDefaults()
        let store = PopoverLayoutStore(defaults: defaults)

        store.hide(.localUsage)
        #expect(store.visibleWidgets == [.claude, .codex, .cursor])
        #expect(Set(store.availableWidgets) == PopoverLayoutStore.defaultHidden.union([.localUsage]))

        store.show(.localUsage)
        #expect(store.visibleWidgets == [.claude, .codex, .cursor, .localUsage])
    }

    @Test("A layout saved with the removed AI Feed widget keeps everything else")
    func removedWidgetIsIgnored() {
        let defaults = testDefaults()
        let saved = #"{"order":["aiFeed","codex","claude"],"hidden":["aiFeed","cursor"],"pinned":["aiFeed"],"known":["aiFeed","codex","claude","cursor"]}"#
        defaults.set(Data(saved.utf8), forKey: PopoverLayoutStore.defaultsKey)

        let store = PopoverLayoutStore(defaults: defaults)

        #expect(store.visibleWidgets == [.codex, .claude, .localUsage])
        #expect(store.pinnedWidgets.isEmpty)
    }

    @Test("Order and pinned expansion survive a new store")
    func persistence() {
        let defaults = testDefaults()
        var store = PopoverLayoutStore(defaults: defaults)
        store.move(.localUsage, before: .claude)
        store.togglePinned(.codex)

        store = PopoverLayoutStore(defaults: defaults)
        #expect(store.visibleWidgets == [.localUsage, .claude, .codex, .cursor])
        #expect(store.isPinned(.codex))
        #expect(store.isExpanded(.codex))
    }

    @Test("Dragging across an adjacent widget swaps into its current slot")
    func dragMovesIntoDestinationSlot() {
        let store = PopoverLayoutStore(defaults: testDefaults())

        store.move(.claude, to: .codex)

        #expect(Array(store.order.prefix(3)) == [.codex, .claude, .cursor])
    }

    @Test("A newly shown default-hidden widget stays visible across stores")
    func defaultHiddenWidgetStaysVisibleOnceShown() {
        let defaults = testDefaults()
        var store = PopoverLayoutStore(defaults: defaults)
        store.show(.grok)
        #expect(store.visibleWidgets.contains(.grok))

        // 用户显示过一次后,该决定持久化——新 store 不再强制隐藏。
        store = PopoverLayoutStore(defaults: defaults)
        #expect(store.visibleWidgets.contains(.grok))
        #expect(Set(store.availableWidgets) == PopoverLayoutStore.defaultHidden.subtracting([.grok]))
    }

    @Test("Collapsing a pinned widget unpins it in one action")
    func collapsingPinnedUnpins() {
        let defaults = testDefaults()
        var store = PopoverLayoutStore(defaults: defaults)

        store.togglePinned(.codex)
        #expect(store.isPinned(.codex))
        #expect(store.isExpanded(.codex))

        // Collapsing the pinned widget releases the pin AND collapses — no
        // blocking prompt, no separate unpin step.
        store.toggleExpanded(.codex)
        #expect(!store.isPinned(.codex))
        #expect(!store.isExpanded(.codex))

        // The unpin is durable across a fresh store.
        store = PopoverLayoutStore(defaults: defaults)
        #expect(!store.isPinned(.codex))
        #expect(!store.isExpanded(.codex))
    }

    @Test("Only pinned widgets reopen expanded")
    func expansionSemantics() {
        let defaults = testDefaults()
        let store = PopoverLayoutStore(defaults: defaults)

        store.toggleExpanded(.claude)
        store.togglePinned(.codex)
        #expect(store.isExpanded(.claude))
        #expect(store.isExpanded(.codex))

        store.prepareForPresentation()
        #expect(!store.isExpanded(.claude))
        #expect(store.isExpanded(.codex))
    }

    private func testDefaults() -> UserDefaults {
        let suiteName = "PopoverLayoutStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private func quota(used: Double) -> ProviderQuota {
        ProviderQuota(
            provider: .claude,
            primary: QuotaWindow(usedPercent: used, windowMinutes: 300, resetsAt: nil),
            secondary: nil,
            planName: nil,
            capturedAt: .now
        )
    }
}

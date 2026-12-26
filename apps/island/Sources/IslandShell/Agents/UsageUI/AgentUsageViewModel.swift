import AppKit
import Foundation
import NookApp
import SwiftUI
import UniformTypeIdentifiers

enum AgentUsageDashboardTab: String, CaseIterable, Identifiable {
    case overview
    case achievements
    case poster

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "总览"
        case .achievements: return "成就"
        case .poster: return "海报"
        }
    }
}

/// Editorial monochrome palette with native macOS restraint.
/// Color is reserved strictly for deltas, health dots, amber unpriced notes, and medal surfaces.
enum UsageVisualPalette {
    static var posterSize: CGSize { UsagePosterRenderer.defaultSize }

    // MARK: Surfaces & Typography

    static func canvas(dark: Bool) -> Color {
        dark ? Color(red: 0.055, green: 0.055, blue: 0.063) : Color(red: 0.969, green: 0.961, blue: 0.945) // #0E0E10 / #F7F5F1
    }

    static func stage(dark: Bool) -> Color {
        dark ? Color(red: 0.031, green: 0.031, blue: 0.039) : Color(red: 0.933, green: 0.922, blue: 0.898) // #08080A / #EEEBE5
    }

    static func surface(dark: Bool) -> Color {
        dark ? Color(red: 0.086, green: 0.086, blue: 0.094) : .white // #161618 / #FFFFFF
    }

    static func subtleSurface(dark: Bool) -> Color {
        dark ? Color(red: 0.114, green: 0.114, blue: 0.125) : Color(red: 0.941, green: 0.929, blue: 0.906) // #1D1D20 / #F0EDE7
    }

    static func inkPrimary(dark: Bool) -> Color {
        dark ? Color(red: 0.957, green: 0.953, blue: 0.937) : Color(red: 0.078, green: 0.078, blue: 0.071) // #F4F3EF / #141412
    }

    static func inkSecondary(dark: Bool) -> Color {
        dark ? Color(red: 0.631, green: 0.627, blue: 0.604) : Color(red: 0.353, green: 0.349, blue: 0.329) // #A1A09A / #5A5954
    }

    static func inkTertiary(dark: Bool) -> Color {
        dark ? Color(red: 0.451, green: 0.447, blue: 0.427) : Color(red: 0.541, green: 0.533, blue: 0.510) // #73726D / #8A8882
    }

    static func hairline(dark: Bool) -> Color {
        dark ? Color.white.opacity(0.09) : Color.black.opacity(0.08)
    }

    static func hairlineStrong(dark: Bool) -> Color {
        dark ? Color.white.opacity(0.16) : Color.black.opacity(0.15)
    }

    static func primaryCTAFill(dark: Bool) -> Color {
        inkPrimary(dark: dark)
    }

    static func primaryCTAInk(dark: Bool) -> Color {
        dark ? Color(red: 0.055, green: 0.055, blue: 0.063) : .white
    }

    // MARK: Semantic Signals (Used Sparingly)

    static func positive(dark: Bool) -> Color {
        dark ? Color(red: 0.35, green: 0.76, blue: 0.56) : Color(red: 0.11, green: 0.43, blue: 0.28)
    }

    static func error(dark: Bool) -> Color {
        dark ? Color(red: 0.88, green: 0.44, blue: 0.38) : Color(red: 0.72, green: 0.23, blue: 0.16) // vermilion
    }

    static func warningColor(dark: Bool) -> Color {
        dark ? Color(red: 0.89, green: 0.70, blue: 0.37) : Color(red: 0.60, green: 0.39, blue: 0.08)
    }

    static func trendColor(_ trend: UsageTrend, dark: Bool) -> Color {
        switch trend {
        case .up, .newStart:
            return positive(dark: dark)
        case .down:
            return inkSecondary(dark: dark)
        case .flat:
            return inkTertiary(dark: dark)
        }
    }

    static func trendSymbol(_ trend: UsageTrend) -> String {
        switch trend {
        case .up: return "arrow.up.right"
        case .down: return "arrow.down.right"
        case .flat: return "minus"
        case .newStart: return "sparkle"
        }
    }

    static func sourceHealthColor(_ health: UsageSourceHealth, dark: Bool) -> Color {
        switch health {
        case .active:
            return positive(dark: dark)
        case .stale:
            return warningColor(dark: dark)
        case .error:
            return error(dark: dark)
        case .empty, .missing:
            return inkTertiary(dark: dark)
        }
    }

    // MARK: Editorial Breakdown Shades (Monochrome + Warm Stone)

    static func breakdownShades(dark: Bool) -> (input: Color, output: Color, cacheRead: Color, cacheWrite: Color) {
        if dark {
            return (
                input: Color(red: 0.94, green: 0.93, blue: 0.90),
                output: Color(red: 0.76, green: 0.66, blue: 0.52),
                cacheRead: Color(red: 0.52, green: 0.52, blue: 0.50),
                cacheWrite: Color(red: 0.28, green: 0.28, blue: 0.30)
            )
        } else {
            return (
                input: Color(red: 0.09, green: 0.09, blue: 0.08),
                output: Color(red: 0.56, green: 0.45, blue: 0.31),
                cacheRead: Color(red: 0.54, green: 0.53, blue: 0.50),
                cacheWrite: Color(red: 0.80, green: 0.79, blue: 0.76)
            )
        }
    }

    // MARK: Metallic Medal Palette (Scoped strictly to AchievementMedalView)

    static func medalPalette(_ rarity: AchievementRarity, dark: Bool) -> (rim: Color, faceTop: Color, faceBottom: Color, ink: Color, accent: Color) {
        switch rarity {
        case .bronze:
            return dark
                ? (
                    rim: Color(red: 0.76, green: 0.55, blue: 0.38),
                    faceTop: Color(red: 0.26, green: 0.19, blue: 0.14),
                    faceBottom: Color(red: 0.14, green: 0.10, blue: 0.08),
                    ink: Color(red: 0.88, green: 0.69, blue: 0.52),
                    accent: Color(red: 0.76, green: 0.55, blue: 0.38)
                )
                : (
                    rim: Color(red: 0.58, green: 0.38, blue: 0.23),
                    faceTop: Color(red: 0.95, green: 0.91, blue: 0.86),
                    faceBottom: Color(red: 0.86, green: 0.78, blue: 0.70),
                    ink: Color(red: 0.44, green: 0.26, blue: 0.14),
                    accent: Color(red: 0.62, green: 0.40, blue: 0.23)
                )
        case .silver:
            return dark
                ? (
                    rim: Color(red: 0.74, green: 0.77, blue: 0.81),
                    faceTop: Color(red: 0.22, green: 0.23, blue: 0.25),
                    faceBottom: Color(red: 0.12, green: 0.13, blue: 0.15),
                    ink: Color(red: 0.89, green: 0.91, blue: 0.93),
                    accent: Color(red: 0.68, green: 0.72, blue: 0.77)
                )
                : (
                    rim: Color(red: 0.44, green: 0.48, blue: 0.53),
                    faceTop: Color(red: 0.96, green: 0.97, blue: 0.98),
                    faceBottom: Color(red: 0.84, green: 0.86, blue: 0.89),
                    ink: Color(red: 0.24, green: 0.27, blue: 0.31),
                    accent: Color(red: 0.46, green: 0.50, blue: 0.56)
                )
        case .gold:
            return dark
                ? (
                    rim: Color(red: 0.86, green: 0.71, blue: 0.38),
                    faceTop: Color(red: 0.26, green: 0.21, blue: 0.11),
                    faceBottom: Color(red: 0.13, green: 0.10, blue: 0.06),
                    ink: Color(red: 0.94, green: 0.83, blue: 0.55),
                    accent: Color(red: 0.85, green: 0.68, blue: 0.34)
                )
                : (
                    rim: Color(red: 0.68, green: 0.50, blue: 0.14),
                    faceTop: Color(red: 0.98, green: 0.95, blue: 0.86),
                    faceBottom: Color(red: 0.90, green: 0.82, blue: 0.62),
                    ink: Color(red: 0.42, green: 0.29, blue: 0.06),
                    accent: Color(red: 0.71, green: 0.52, blue: 0.13)
                )
        case .legendary:
            return dark
                ? (
                    rim: Color(red: 0.89, green: 0.75, blue: 0.47),
                    faceTop: Color(red: 0.16, green: 0.13, blue: 0.09),
                    faceBottom: Color(red: 0.06, green: 0.05, blue: 0.04),
                    ink: Color(red: 0.96, green: 0.87, blue: 0.64),
                    accent: Color(red: 0.83, green: 0.65, blue: 0.31)
                )
                : (
                    rim: Color(red: 0.72, green: 0.23, blue: 0.16), // cinnabar seal rim on archival paper
                    faceTop: Color(red: 0.13, green: 0.11, blue: 0.09),
                    faceBottom: Color(red: 0.07, green: 0.06, blue: 0.05),
                    ink: Color(red: 0.93, green: 0.82, blue: 0.56),
                    accent: Color(red: 0.83, green: 0.68, blue: 0.36)
                )
        case .mythic:
            return dark
                ? (
                    rim: Color(red: 0.95, green: 0.82, blue: 0.54),
                    faceTop: Color(red: 0.24, green: 0.11, blue: 0.09),
                    faceBottom: Color(red: 0.07, green: 0.04, blue: 0.04),
                    ink: Color(red: 0.98, green: 0.90, blue: 0.68),
                    accent: Color(red: 0.92, green: 0.73, blue: 0.38)
                )
                : (
                    rim: Color(red: 0.55, green: 0.12, blue: 0.10), // deep imperial lacquer rim
                    faceTop: Color(red: 0.18, green: 0.07, blue: 0.06),
                    faceBottom: Color(red: 0.08, green: 0.04, blue: 0.04),
                    ink: Color(red: 0.96, green: 0.85, blue: 0.57),
                    accent: Color(red: 0.75, green: 0.52, blue: 0.16)
                )
        }
    }

    static func rarityColor(_ rarity: AchievementRarity, dark: Bool) -> Color {
        medalPalette(rarity, dark: dark).accent
    }

    static func providerMonogram(_ provider: TokenProvider) -> String {
        switch provider {
        case .openai: return "OA"
        case .anthropic: return "CL"
        case .google: return "GM"
        case .deepseek: return "DS"
        case .cursor: return "CU"
        case .workbuddy: return "WB"
        case .qwen: return "QW"
        case .moonshot: return "KM"
        case .zhipu: return "ZP"
        case .xai: return "XA"
        case .other: return "AI"
        }
    }

    // MARK: Formatting Helpers

    static func splitHeroTokens(_ count: Int64, style: TokenNumberStyle) -> (number: String, unit: String) {
        let formatted = TokenUsageFormatter.formatTokens(count, style: style)
        switch style {
        case .chinese:
            for suffix in [" 亿", " 万"] where formatted.hasSuffix(suffix) {
                return (String(formatted.dropLast(suffix.count)), suffix.trimmingCharacters(in: .whitespaces))
            }
            return (formatted, "Tokens")
        case .international:
            for suffix in ["B", "M", "K"] where formatted.hasSuffix(suffix) {
                return (String(formatted.dropLast()), suffix)
            }
            return (formatted, "")
        }
    }

    static func formatDateShort(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/MM/dd"
        return f.string(from: date)
    }

    static func formatMonthDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M/d"
        return f.string(from: date)
    }

    static func formatRangeCompact(_ range: UsageDateRange) -> String {
        let s = formatMonthDay(range.start)
        let e = formatMonthDay(range.inclusiveEndDisplay)
        return s == e ? s : "\(s) – \(e)"
    }

    static func formatTimeShort(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    static func formatExportFilenameDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return f.string(from: date)
    }

    static func formatAchievementValue(_ value: Double, unitLabel: String, style: TokenNumberStyle) -> String {
        if unitLabel.localizedCaseInsensitiveContains("token") {
            return TokenUsageFormatter.formatTokens(Int64(max(0, value).rounded()), style: style)
        }
        if unitLabel == "USD" || unitLabel == "$" {
            return TokenUsageFormatter.formatUSD(value)
        }
        let rounded = value.rounded()
        if abs(value - rounded) < 0.05 {
            return "\(Int64(rounded)) \(unitLabel)"
        }
        return String(format: "%.1f %@", value, unitLabel)
    }
}

/// Editorial primary / secondary buttons (single solid CTA + quiet hairline secondary).
struct UsagePrimaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let dark = colorScheme == .dark
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(UsageVisualPalette.primaryCTAInk(dark: dark))
            .background(UsageVisualPalette.primaryCTAFill(dark: dark), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.78 : 1)
    }
}

struct UsageSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let dark = colorScheme == .dark
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(UsageVisualPalette.inkPrimary(dark: dark))
            .background(UsageVisualPalette.surface(dark: dark).opacity(dark ? 0.6 : 0.9), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(UsageVisualPalette.hairlineStrong(dark: dark), lineWidth: 0.8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.7 : 1)
    }
}

enum AchievementUnlockFilter: String, CaseIterable, Identifiable {
    case all
    case unlocked
    case locked

    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: return "全部"
        case .unlocked: return "已解锁"
        case .locked: return "未解锁"
        }
    }
}

@MainActor
final class AgentUsageViewModel: ObservableObject {
    static let shared = AgentUsageViewModel()
    private static let numberStyleKey = "island.usage.numberStyle"
    private static let posterThemeKey = "island.usage.posterTheme"
    private static let posterShowUSDKey = "island.usage.poster.showUSD"
    private static let posterShowBadgesKey = "island.usage.poster.showBadges"

    @Published var snapshot: TokenUsageSnapshot
    @Published var stripSnapshot: TokenUsageSnapshot
    @Published var selectedTab: AgentUsageDashboardTab = .overview {
        didSet {
            guard selectedTab != oldValue else { return }
            if selectedTab == .poster {
                if hasLoadedOnce { refreshPosterPreview() }
            } else {
                clearTransientPreviewImage()
            }
        }
    }
    @Published var selectedKind: UsageComparisonKind = .todayVsYesterday
    @Published var customStart: Date
    @Published var customEnd: Date
    @Published var numberStyle: TokenNumberStyle {
        didSet {
            if !isPreviewMode {
                UserDefaults.standard.set(numberStyle.rawValue, forKey: Self.numberStyleKey)
            }
            if hasLoadedOnce { refreshPosterPreviewIfVisible() }
        }
    }
    @Published var leaderboardSort: UsageLeaderboardSort = .tokens
    @Published var posterTheme: UsagePosterTheme {
        didSet {
            if !isPreviewMode {
                UserDefaults.standard.set(posterTheme.rawValue, forKey: Self.posterThemeKey)
            }
            if hasLoadedOnce { refreshPosterPreviewIfVisible() }
        }
    }
    @Published var posterOptions: UsagePosterOptions {
        didSet {
            if !isPreviewMode {
                UserDefaults.standard.set(posterOptions.showUSD, forKey: Self.posterShowUSDKey)
                UserDefaults.standard.set(posterOptions.showBadges, forKey: Self.posterShowBadgesKey)
            }
            if hasLoadedOnce { refreshPosterPreviewIfVisible() }
        }
    }
    @Published var posterSubtitleDraft: String = ""
    @Published var expandedModelID: String?
    @Published var sourcesExpanded = false
    @Published var selectedSourceID: TokenDataSourceID?
    @Published var selectedAchievementID: String?
    @Published var isLoading = false
    @Published var isExportingPoster = false
    @Published var copyFeedback = false
    @Published var toastMessage: String?
    @Published var toastIsError = false
    @Published var dismissedAlertIDs: Set<String> = []
    @Published var posterPreviewImage: NSImage?
    @Published var selectedAchievementCategory: AchievementCategory?
    @Published var selectedAchievementRarity: AchievementRarity?
    @Published var achievementUnlockFilter: AchievementUnlockFilter = .all
    var onPreviewAchievementAlert: ((UsageAchievementAlert) -> Void)?
    var onPendingAlerts: (([UsageAchievementAlert]) -> Void)?

    let isPreviewMode: Bool
    private let provider: any TokenUsageProviding
    private let calendar: Calendar
    private var loadTask: Task<Void, Never>?
    private var posterPreviewTask: Task<Void, Never>?
    private var copyFeedbackTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private(set) var hasLoadedOnce = false
    private let fixedNow: Date?

    init(
        provider: any TokenUsageProviding = TokenUsageAggregator.shared,
        initialSnapshot: TokenUsageSnapshot? = nil,
        isPreviewMode: Bool = false,
        fixedNow: Date? = nil,
        calendar: Calendar = .current
    ) {
        self.provider = provider
        self.isPreviewMode = isPreviewMode
        self.fixedNow = fixedNow
        self.calendar = calendar

        let referenceNow = fixedNow ?? Date()
        let todayStart = calendar.startOfDay(for: referenceNow)
        let defaultStart = calendar.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
        self.customStart = defaultStart
        self.customEnd = todayStart

        let defaults = UserDefaults.standard
        let storedStyle = defaults.string(forKey: Self.numberStyleKey).flatMap(TokenNumberStyle.init(rawValue:))
        self.numberStyle = storedStyle ?? .chinese

        let storedTheme = defaults.string(forKey: Self.posterThemeKey).flatMap(UsagePosterTheme.init(rawValue:))
        self.posterTheme = storedTheme ?? .minimalLight

        let showUSD = defaults.object(forKey: Self.posterShowUSDKey) == nil ? true : defaults.bool(forKey: Self.posterShowUSDKey)
        let showBadges = defaults.object(forKey: Self.posterShowBadgesKey) == nil ? true : defaults.bool(forKey: Self.posterShowBadgesKey)
        self.posterOptions = UsagePosterOptions(showUSD: showUSD, showBadges: showBadges, customSubtitle: nil)

        let empty = initialSnapshot ?? TokenUsageSnapshot.empty(period: .todayVsYesterday, now: referenceNow, calendar: calendar)
        self.snapshot = empty
        self.stripSnapshot = empty

        if let initialSnapshot {
            self.selectedKind = initialSnapshot.comparisonPeriod.kind
            self.hasLoadedOnce = true
        }
    }

    static func preview(
        kind: UsageComparisonKind = .thisMonthVsLastMonth,
        tab: AgentUsageDashboardTab = .overview,
        posterTheme: UsagePosterTheme = .obsidian,
        posterOptions: UsagePosterOptions = .init(),
        numberStyle: TokenNumberStyle = .chinese,
        now: Date = Date()
    ) -> AgentUsageViewModel {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let start = cal.date(byAdding: .day, value: -6, to: today) ?? today
        let period: UsageComparisonPeriod = {
            switch kind {
            case .todayVsYesterday: return .todayVsYesterday
            case .thisWeekVsLastWeek: return .thisWeekVsLastWeek
            case .thisMonthVsLastMonth: return .thisMonthVsLastMonth
            case .custom: return .customRollingPrevious(start: start, end: today, calendar: cal)
            }
        }()
        let sample = TokenUsageAggregator.makeSyntheticPreview(period: period, now: now)
        let vm = AgentUsageViewModel(
            provider: SyntheticPreviewProvider(now: now),
            initialSnapshot: sample,
            isPreviewMode: true,
            fixedNow: now,
            calendar: cal
        )
        vm.selectedTab = tab
        vm.selectedKind = kind
        vm.posterTheme = posterTheme
        vm.posterOptions = posterOptions
        vm.posterSubtitleDraft = posterOptions.customSubtitle ?? ""
        vm.numberStyle = numberStyle
        vm.stripSnapshot = TokenUsageAggregator.makeSyntheticPreview(period: .todayVsYesterday, now: now)
        if tab == .poster {
            vm.refreshPosterPreview()
        }
        return vm
    }

    var activePeriod: UsageComparisonPeriod {
        switch selectedKind {
        case .todayVsYesterday:
            return .todayVsYesterday
        case .thisWeekVsLastWeek:
            return .thisWeekVsLastWeek
        case .thisMonthVsLastMonth:
            return .thisMonthVsLastMonth
        case .custom:
            return .customRollingPrevious(start: customStart, end: customEnd, calendar: calendar)
        }
    }

    var sortedLeaderboard: [ModelUsageRankItem] {
        snapshot.sortedLeaderboard(by: leaderboardSort)
    }

    func topModels(limit: Int = 3, forToday: Bool = true) -> [ModelUsageRankItem] {
        let target = forToday ? stripSnapshot : snapshot
        return Array(target.sortedLeaderboard(by: .tokens).prefix(max(0, limit)))
    }

    var unacknowledgedAlerts: [UsageAchievementAlert] {
        snapshot.pendingAlerts.filter { !dismissedAlertIDs.contains($0.id) }
    }

    var highlightedAlert: UsageAchievementAlert? {
        unacknowledgedAlerts.max { lhs, rhs in
            if lhs.rarity != rhs.rarity { return lhs.rarity < rhs.rarity }
            return lhs.occurredAt < rhs.occurredAt
        }
    }

    var effectivePosterOptions: UsagePosterOptions {
        UsagePosterOptions(
            showUSD: posterOptions.showUSD,
            showBadges: posterOptions.showBadges,
            customSubtitle: posterSubtitleDraft
        )
    }

    var currentPosterPayload: UsagePosterPayload {
        snapshot.posterPayload(theme: posterTheme, numberStyle: numberStyle)
    }

    var hasSourceIssue: Bool {
        snapshot.sources.contains { $0.health == .error || $0.health == .stale }
    }

    func loadIfNeeded() {
        guard !hasLoadedOnce, !isPreviewMode else { return }
        refresh()
    }

    func refresh() {
        loadTask?.cancel()
        let period = activePeriod
        let now = fixedNow ?? Date()
        isLoading = true
        loadTask = Task { [weak self] in
            guard let self else { return }
            let nextSnapshot = await self.provider.loadSnapshot(period: period, now: now)
            guard !Task.isCancelled else { return }
            let nextStrip: TokenUsageSnapshot
            if period == .todayVsYesterday {
                nextStrip = nextSnapshot
            } else {
                nextStrip = await self.provider.loadSnapshot(period: .todayVsYesterday, now: now)
            }
            guard !Task.isCancelled else { return }
            self.snapshot = nextSnapshot
            self.stripSnapshot = nextStrip
            self.hasLoadedOnce = true
            self.isLoading = false
            self.expandedModelID = self.expandedModelID.flatMap { id in
                nextSnapshot.leaderboard.contains(where: { $0.id == id }) ? id : nil
            }
            self.refreshPosterPreviewIfVisible()
            let freshAlerts = nextSnapshot.pendingAlerts.filter { !self.dismissedAlertIDs.contains($0.id) }
            if !self.isPreviewMode && !freshAlerts.isEmpty {
                self.onPendingAlerts?(freshAlerts)
            }
        }
    }

    func selectPeriod(_ kind: UsageComparisonKind) {
        guard selectedKind != kind else { return }
        selectedKind = kind
        refresh()
    }

    func applyCustomDates() {
        if customStart > customEnd {
            let tmp = customStart
            customStart = customEnd
            customEnd = tmp
        }
        selectedKind = .custom
        refresh()
    }

    func toggleNumberStyle() {
        numberStyle = numberStyle == .chinese ? .international : .chinese
    }

    func selectPosterTheme(_ theme: UsagePosterTheme) {
        posterTheme = theme
    }

    func applyPosterSubtitle() {
        posterOptions = effectivePosterOptions
    }

    func toggleModelExpansion(_ id: String) {
        expandedModelID = expandedModelID == id ? nil : id
    }

    func toggleSourceSelection(_ id: TokenDataSourceID) {
        selectedSourceID = selectedSourceID == id ? nil : id
    }

    func acknowledgeAllPendingAlerts() {
        let ids = unacknowledgedAlerts.map(\.id)
        guard !ids.isEmpty else { return }
        dismissedAlertIDs.formUnion(ids)
        guard !isPreviewMode else { return }
        Task {
            await TokenUsageAggregator.shared.acknowledgeAlerts(ids: ids)
        }
    }

    func triggerSampleAlert() {
        let sample = UsageAchievementAlert.makeSample()
        if let onPreviewAchievementAlert {
            onPreviewAchievementAlert(sample)
            showToast("已发送预览弹幕：\(sample.bannerText)", isError: false)
        } else {
            showToast("预览：\(sample.bannerText)", isError: false)
        }
    }

    func refreshPosterPreviewIfVisible() {
        if selectedTab == .poster {
            refreshPosterPreview()
        } else {
            posterPreviewTask?.cancel()
            posterPreviewImage = nil
        }
    }

    func schedulePosterPreviewRefresh() {
        posterPreviewTask?.cancel()
        guard selectedTab == .poster else {
            posterPreviewImage = nil
            return
        }
        posterPreviewTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, !Task.isCancelled, self.selectedTab == .poster else { return }
            self.refreshPosterPreview()
        }
    }

    func clearTransientPreviewImage() {
        posterPreviewTask?.cancel()
        posterPreviewImage = nil
    }

    func refreshPosterPreview() {
        posterPreviewTask?.cancel()
        let payload = currentPosterPayload
        let opts = effectivePosterOptions
        // 1x (900x1260) stays sharp inside the 540pt preview stage while cutting RAM/CPU 4x;
        // copyPoster() and savePosterWithPanel() still export at print-grade 2x (1800x2520).
        posterPreviewImage = UsagePosterRenderer.renderImage(
            payload: payload,
            theme: posterTheme,
            scale: 1.0,
            size: UsageVisualPalette.posterSize,
            options: opts
        )
    }

    func copyPoster() {
        isExportingPoster = true
        defer { isExportingPoster = false }
        let ok = UsagePosterRenderer.copyToPasteboard(
            payload: currentPosterPayload,
            theme: posterTheme,
            size: UsageVisualPalette.posterSize,
            options: effectivePosterOptions
        )
        if ok {
            copyFeedback = true
            showToast("已复制海报图片到剪贴板", isError: false)
            copyFeedbackTask?.cancel()
            copyFeedbackTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.copyFeedback = false
            }
        } else {
            showToast("未能写入剪贴板，请改用「保存 PNG」重试。", isError: true)
        }
    }

    func savePosterWithPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "一切在岛-Token用量-\(UsageVisualPalette.formatExportFilenameDate(snapshot.generatedAt)).png"
        let payload = currentPosterPayload
        let theme = posterTheme
        let opts = effectivePosterOptions
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isExportingPoster = true
                defer { self.isExportingPoster = false }
                do {
                    try UsagePosterRenderer.savePNG(
                        payload: payload,
                        theme: theme,
                        to: url,
                        size: UsageVisualPalette.posterSize,
                        options: opts
                    )
                    self.showToast("已保存 PNG：\(url.lastPathComponent)", isError: false)
                } catch {
                    self.showToast("保存失败：请确认目标目录可写且磁盘空间充足。", isError: true)
                }
            }
        }
    }

    func showToast(_ message: String, isError: Bool) {
        toastMessage = message
        toastIsError = isError
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(isError ? 5 : 2.8))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    func formatTokens(_ count: Int64) -> String {
        TokenUsageFormatter.formatTokens(count, style: numberStyle)
    }

    func formatSignedTokenDiff(_ delta: UsageDelta) -> String {
        delta.formattedTokenDiff(style: numberStyle)
    }
}

private struct SyntheticPreviewProvider: TokenUsageProviding {
    let now: Date
    func loadSnapshot(period: UsageComparisonPeriod, now _: Date) async -> TokenUsageSnapshot {
        TokenUsageAggregator.makeSyntheticPreview(period: period, now: now)
    }
}

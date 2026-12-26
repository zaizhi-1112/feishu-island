import AppKit
import NookApp
import SwiftUI

/// Standalone document-style window hosting the Token Usage & Quota Center (920×700).
/// Opens only on explicit user action; never blocks or dims the desktop.
@MainActor
final class AgentUsageDashboardWindowController: NSObject, NSWindowDelegate {
    static let shared = AgentUsageDashboardWindowController()
    private var window: NSWindow?
    private weak var hostedViewModel: AgentUsageViewModel?
    private weak var hostedAppState: AppState?

    func open(
        viewModel: AgentUsageViewModel? = nil,
        tab: AgentUsageDashboardTab? = nil,
        appState: AppState? = nil
    ) {
        let model = viewModel ?? .shared
        if let tab { model.selectedTab = tab }
        let resolvedAppState = appState ?? hostedAppState
        if let panel = window {
            if hostedViewModel !== model || hostedAppState !== resolvedAppState {
                panel.contentView = NSHostingView(
                    rootView: AgentUsageDashboardWindowRoot(viewModel: model, appState: resolvedAppState)
                )
                hostedViewModel = model
                hostedAppState = resolvedAppState
            }
        } else {
            let panel = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 920, height: 700),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            panel.title = "Token 用量"
            panel.titlebarAppearsTransparent = true
            panel.identifier = .init("feibao.agentUsage")
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            panel.level = .normal
            panel.hidesOnDeactivate = false
            panel.minSize = NSSize(width: 800, height: 580)
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            panel.setFrameAutosaveName("FeibaoTokenUsageDashboard")
            panel.contentView = NSHostingView(
                rootView: AgentUsageDashboardWindowRoot(viewModel: model, appState: resolvedAppState)
            )
            panel.center()
            window = panel
            hostedViewModel = model
            hostedAppState = resolvedAppState
        }
        model.loadIfNeeded()
        if model.selectedTab == .poster && model.hasLoadedOnce {
            model.refreshPosterPreview()
        }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        hostedViewModel?.clearTransientPreviewImage()
    }
}

private struct AgentUsageDashboardWindowRoot: View {
    @ObservedObject var viewModel: AgentUsageViewModel
    var appState: AppState?
    @Environment(\.colorScheme) private var systemScheme

    private var preferredScheme: ColorScheme {
        if let appState {
            return appState.appearancePreferences.effectiveColorScheme(
                systemScheme: NSApplication.shared.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
            )
        }
        return systemScheme
    }

    private var resolvedTheme: NookResolvedTheme {
        let prefs = appState?.appearancePreferences ?? NookAppearancePreferences()
        return NookResolvedTheme.resolve(
            theme: IslandDesign.chrome,
            preferences: prefs,
            effectiveColorScheme: preferredScheme,
            reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        )
    }

    var body: some View {
        AgentUsageDashboardView(viewModel: viewModel)
            .environment(\.nookResolvedTheme, resolvedTheme)
            .environment(\.colorScheme, preferredScheme)
    }
}

/// Editorial monochrome Token Usage & Quota Center aligned with native macOS typography.
struct AgentUsageDashboardView: View {
    @ObservedObject var viewModel: AgentUsageViewModel
    var embedded = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDark: Bool { colorScheme == .dark }
    private var canvas: Color { UsageVisualPalette.canvas(dark: isDark) }
    private var ink: Color { UsageVisualPalette.inkPrimary(dark: isDark) }
    private var secondaryInk: Color { UsageVisualPalette.inkSecondary(dark: isDark) }
    private var tertiaryInk: Color { UsageVisualPalette.inkTertiary(dark: isDark) }
    private var hairline: Color { UsageVisualPalette.hairline(dark: isDark) }
    private var snapshot: TokenUsageSnapshot { viewModel.snapshot }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                headerBar

                if viewModel.selectedKind == .custom && viewModel.selectedTab == .overview {
                    customDateBar
                }

                if viewModel.selectedTab == .overview, let alert = viewModel.highlightedAlert {
                    AchievementAlertRibbon(
                        alerts: viewModel.unacknowledgedAlerts,
                        highlighted: alert,
                        onInspect: { viewModel.selectedTab = .achievements },
                        onAcknowledge: { viewModel.acknowledgeAllPendingAlerts() }
                    )
                }

                switch viewModel.selectedTab {
                case .overview:
                    overviewContent
                case .achievements:
                    AgentUsageAchievementsView(viewModel: viewModel)
                case .poster:
                    AgentUsagePosterPreview(viewModel: viewModel)
                }
            }
            .padding(.horizontal, embedded ? 20 : 34)
            .padding(.vertical, embedded ? 18 : 26)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(canvas)
        .onAppear { viewModel.loadIfNeeded() }
        .foregroundStyle(ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.usage.dashboard")
    }

    // MARK: - Single-Line Calm Header

    private var headerBar: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Token 用量")
                        .font(.system(size: embedded ? 17 : 20, weight: .semibold))
                        .foregroundStyle(ink)
                    Text(UsageVisualPalette.formatRangeCompact(snapshot.currentRange))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(tertiaryInk)
                    if snapshot.isSyntheticPreview {
                        Text("示例")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(tertiaryInk)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .overlay(Capsule().strokeBorder(hairline, lineWidth: 0.7))
                    }
                }

                Spacer(minLength: 10)

                if viewModel.selectedTab != .achievements {
                    Picker("对比周期", selection: Binding(
                        get: { viewModel.selectedKind },
                        set: { viewModel.selectPeriod($0) }
                    )) {
                        ForEach(UsageComparisonKind.allCases) { kind in
                            Text(kind.shortTitle).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 212)
                    .accessibilityLabel("统计对比周期")
                    .accessibilityIdentifier("agent.usage.period")
                }

                Picker("页面", selection: Binding(
                    get: { viewModel.selectedTab },
                    set: { viewModel.selectedTab = $0 }
                )) {
                    ForEach(AgentUsageDashboardTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 158)
                .accessibilityLabel("切换页面")
                .accessibilityIdentifier("agent.usage.tabs")

                Button {
                    viewModel.refresh()
                } label: {
                    Group {
                        if viewModel.isLoading {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(secondaryInk)
                        }
                    }
                    .frame(width: 28, height: 26)
                    .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isLoading)
                .help("重新读取本机用量")
                .accessibilityLabel("重新读取本机 Token 用量")
                .accessibilityIdentifier("agent.usage.refresh")
            }

            Rectangle().fill(hairline).frame(height: 0.8)
        }
    }

    private var customDateBar: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                DatePicker("开始", selection: $viewModel.customStart, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .font(.system(size: 12))
                Text("至")
                    .font(.system(size: 12))
                    .foregroundStyle(tertiaryInk)
                DatePicker("结束", selection: $viewModel.customEnd, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .font(.system(size: 12))
                Spacer()
                Text("对比前 \(snapshot.currentRange.dayCount) 天（\(UsageVisualPalette.formatRangeCompact(snapshot.previousRange))）")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(tertiaryInk)
                Button("应用") {
                    viewModel.applyCustomDates()
                }
                .buttonStyle(UsagePrimaryButtonStyle())
                .accessibilityIdentifier("agent.usage.custom.apply")
            }
            Rectangle().fill(hairline).frame(height: 0.8)
        }
    }

    // MARK: - Overview Content

    private var overviewContent: some View {
        VStack(alignment: .leading, spacing: 28) {
            heroSection
            trendAndBreakdownSection
            leaderboardSection
            sourcesFooter
        }
    }

    // MARK: - Frameless Editorial Hero

    private var heroSection: some View {
        let heroSplit = UsageVisualPalette.splitHeroTokens(snapshot.currentTokens.total, style: viewModel.numberStyle)
        let deltaColor = UsageVisualPalette.trendColor(snapshot.tokenDelta.trend, dark: isDark)
        let warnColor = UsageVisualPalette.warningColor(dark: isDark)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(snapshot.comparisonPeriod.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(tertiaryInk)

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(heroSplit.number)
                            .font(.system(size: 54, weight: .light, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if !heroSplit.unit.isEmpty {
                            Text(heroSplit.unit)
                                .font(.system(size: 20, weight: .regular))
                                .foregroundStyle(secondaryInk)
                        }
                        if snapshot.currentTokens.total > 0 {
                            Text("Tokens")
                                .font(.system(size: 12))
                                .foregroundStyle(tertiaryInk)
                                .padding(.leading, 4)
                        }
                    }

                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Image(systemName: UsageVisualPalette.trendSymbol(snapshot.tokenDelta.trend))
                                .font(.system(size: 10, weight: .semibold))
                            Text(snapshot.tokenDelta.formattedPercent)
                                .monospacedDigit()
                            Text(viewModel.formatSignedTokenDiff(snapshot.tokenDelta))
                                .monospacedDigit()
                                .foregroundStyle(deltaColor.opacity(0.82))
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(deltaColor)

                        Text("·")
                            .foregroundStyle(tertiaryInk)

                        Text("\(snapshot.previousRange.label) \(viewModel.formatTokens(snapshot.previousTokens.total))")
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(tertiaryInk)

                        Text("·")
                            .foregroundStyle(tertiaryInk)

                        Button {
                            viewModel.toggleNumberStyle()
                        } label: {
                            HStack(spacing: 3) {
                                Text("万/亿")
                                    .fontWeight(viewModel.numberStyle == .chinese ? .semibold : .regular)
                                    .foregroundStyle(viewModel.numberStyle == .chinese ? ink : tertiaryInk)
                                Text("/")
                                    .foregroundStyle(tertiaryInk)
                                Text("K/M/B")
                                    .fontWeight(viewModel.numberStyle == .international ? .semibold : .regular)
                                    .foregroundStyle(viewModel.numberStyle == .international ? ink : tertiaryInk)
                            }
                            .font(.system(size: 11))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("切换数字格式为万亿或国际 K/M/B")
                        .accessibilityIdentifier("agent.usage.numberStyle")
                    }
                }

                Spacer(minLength: 20)

                VStack(alignment: .trailing, spacing: 6) {
                    Text("参考估算 · USD")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(tertiaryInk)

                    if snapshot.currentCost.unpricedModelCount > 0 && snapshot.currentCost.pricedUSD == 0 {
                        Text("未定价")
                            .font(.system(size: 28, weight: .light, design: .rounded))
                            .foregroundStyle(warnColor)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(TokenUsageFormatter.formatUSD(snapshot.currentCost.pricedUSD))
                                .font(.system(size: 32, weight: .light, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(ink)
                            if snapshot.currentCost.hasUnpricedModels {
                                Text("*")
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(warnColor)
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        if snapshot.currentCost.cacheSavedUSD > 0.005 {
                            Text("缓存已省 \(TokenUsageFormatter.formatUSD(snapshot.currentCost.cacheSavedUSD))")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(UsageVisualPalette.positive(dark: isDark))
                        }
                        if snapshot.previousCost.pricedUSD > 0 {
                            Text("\(snapshot.previousRange.label) \(TokenUsageFormatter.formatUSD(snapshot.previousCost.pricedUSD))")
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(tertiaryInk)
                        }
                    }
                }
            }

            if snapshot.currentCost.hasUnpricedModels {
                let modelList = snapshot.currentCost.unpricedModels.prefix(3).joined(separator: "、")
                let suffix = snapshot.currentCost.unpricedModelCount > 3 ? " 等" : ""
                Text("含 \(snapshot.currentCost.unpricedModelCount) 个未定价模型（\(modelList)\(suffix)），另有 \(viewModel.formatTokens(snapshot.currentCost.unpricedTokens)) Tokens 未计入金额，不按 $0 处理。")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(warnColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Interactive Sculptural Trend Chart + Breakdown Rail

    private var trendAndBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            SculpturalComparisonChart(
                snapshot: snapshot,
                numberStyle: viewModel.numberStyle,
                reduceMotion: reduceMotion
            )

            breakdownRail
        }
    }

    private var breakdownRail: some View {
        let total = max(1, snapshot.currentTokens.total)
        let shades = UsageVisualPalette.breakdownShades(dark: isDark)
        let segments: [(label: String, count: Int64, color: Color)] = [
            ("输入", snapshot.currentTokens.input, shades.input),
            ("缓存读", snapshot.currentTokens.cacheRead, shades.cacheRead),
            ("输出", snapshot.currentTokens.output, shades.output),
            ("缓存写", snapshot.currentTokens.cacheWrite, shades.cacheWrite)
        ]

        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 1.5) {
                    ForEach(segments, id: \.label) { seg in
                        if seg.count > 0 {
                            let w = max(2, geo.size.width * (Double(seg.count) / Double(total)))
                            Rectangle()
                                .fill(seg.color)
                                .frame(width: w, height: 4)
                        }
                    }
                    if snapshot.currentTokens.total == 0 {
                        Rectangle().fill(hairline).frame(height: 4)
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 4)

            HStack(spacing: 18) {
                ForEach(segments, id: \.label) { seg in
                    HStack(spacing: 5) {
                        Rectangle()
                            .fill(seg.color)
                            .frame(width: 8, height: 3)
                        Text(seg.label)
                            .foregroundStyle(tertiaryInk)
                        Text(viewModel.formatTokens(seg.count))
                            .fontWeight(.medium)
                            .monospacedDigit()
                            .foregroundStyle(ink)
                        Text(TokenUsageFormatter.formatPercent01(Double(seg.count) / Double(total)))
                            .monospacedDigit()
                            .foregroundStyle(tertiaryInk)
                    }
                    .font(.system(size: 11))
                }
                Spacer()
                if snapshot.currentTokens.cacheRead > 0 {
                    Text("命中率 \(TokenUsageFormatter.formatPercent01(snapshot.currentTokens.cacheHitRate))")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(secondaryInk)
                }
            }
        }
    }

    // MARK: - Frameless Hairline Leaderboard

    private var leaderboardSection: some View {
        let items = viewModel.sortedLeaderboard
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("模型排行")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ink)
                    Text("\(items.count)")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(tertiaryInk)
                }
                Spacer()
                HStack(spacing: 14) {
                    ForEach(UsageLeaderboardSort.allCases) { sort in
                        let active = viewModel.leaderboardSort == sort
                        Button {
                            viewModel.leaderboardSort = sort
                        } label: {
                            VStack(spacing: 4) {
                                Text(shortSortLabel(sort))
                                    .font(.system(size: 11, weight: active ? .semibold : .regular))
                                    .foregroundStyle(active ? ink : tertiaryInk)
                                Rectangle()
                                    .fill(active ? ink : .clear)
                                    .frame(height: 1.4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? [.isSelected] : [])
                    }
                }
                .accessibilityIdentifier("agent.usage.leaderboard.sort")
            }

            Rectangle().fill(hairline).frame(height: 0.8)

            if items.isEmpty {
                VStack(spacing: 10) {
                    Text("当前周期暂无模型消耗记录")
                        .font(.system(size: 13))
                        .foregroundStyle(secondaryInk)
                    HStack(spacing: 10) {
                        if viewModel.selectedKind != .thisMonthVsLastMonth {
                            Button("切换到本月") {
                                viewModel.selectPeriod(.thisMonthVsLastMonth)
                            }
                            .buttonStyle(UsagePrimaryButtonStyle())
                        }
                        Button("重新读取") {
                            viewModel.refresh()
                        }
                        .buttonStyle(UsageSecondaryButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
            } else {
                VStack(spacing: 0) {
                    let best = maxMetricValue(in: items, sort: viewModel.leaderboardSort)
                    ForEach(items) { item in
                        FramelessLeaderboardRow(
                            item: item,
                            sort: viewModel.leaderboardSort,
                            numberStyle: viewModel.numberStyle,
                            isExpanded: viewModel.expandedModelID == item.id,
                            maxValue: best,
                            reduceMotion: reduceMotion,
                            onToggleExpand: { viewModel.toggleModelExpansion(item.id) }
                        )
                        Rectangle().fill(hairline).frame(height: 0.7)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.usage.leaderboard")
    }

    private func shortSortLabel(_ sort: UsageLeaderboardSort) -> String {
        switch sort {
        case .tokens: return "用量"
        case .cost: return "费用"
        case .cacheSavings: return "省费"
        case .dailyAverage: return "日均"
        }
    }

    private func maxMetricValue(in items: [ModelUsageRankItem], sort: UsageLeaderboardSort) -> Double {
        let best: Double
        switch sort {
        case .tokens: best = Double(items.map(\.tokens.total).max() ?? 1)
        case .cost: best = items.compactMap(\.costUSD).max() ?? 1
        case .cacheSavings: best = items.map(\.cacheSavedUSD).max() ?? 1
        case .dailyAverage: best = items.map(\.dailyAverageTokens).max() ?? 1
        }
        return max(1e-6, best)
    }

    // MARK: - Minimal Expandable Sources Footer

    private var sourcesFooter: some View {
        let activeNames = snapshot.sources.filter { $0.health == .active }.map(\.name)
        let summaryNames = activeNames.isEmpty ? snapshot.sources.map(\.name) : activeNames
        let issueCount = snapshot.sources.filter { $0.health == .error || $0.health == .stale }.count

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                viewModel.sourcesExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text(summaryNames.isEmpty ? "来源：暂未检测到" : "来源：\(summaryNames.joined(separator: " · "))")
                        .font(.system(size: 11))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)

                    if snapshot.dedupRemovedCount > 0 {
                        Text("·  已去重 \(snapshot.dedupRemovedCount.formatted()) 条")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(tertiaryInk)
                    }

                    if issueCount > 0 {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(UsageVisualPalette.warningColor(dark: isDark))
                                .frame(width: 5, height: 5)
                            Text("\(issueCount) 项待关注")
                                .font(.system(size: 11))
                                .foregroundStyle(UsageVisualPalette.warningColor(dark: isDark))
                        }
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        Text(viewModel.sourcesExpanded ? "收起" : "详情")
                        Image(systemName: viewModel.sourcesExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .medium))
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(tertiaryInk)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("展开或收起数据来源状态")

            if viewModel.sourcesExpanded {
                VStack(spacing: 0) {
                    ForEach(snapshot.sources) { source in
                        let dot = UsageVisualPalette.sourceHealthColor(source.health, dark: isDark)
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(dot)
                                .frame(width: 6, height: 6)
                                .padding(.top, 5)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 8) {
                                    Text(source.name)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(ink)
                                    Text(source.statusText)
                                        .font(.system(size: 11))
                                        .foregroundStyle(source.health == .error || source.health == .stale ? dot : secondaryInk)
                                    if source.recordCount > 0 || source.dedupedOutCount > 0 {
                                        Text("采纳 \(source.recordCount) · 去重 \(source.dedupedOutCount)")
                                            .font(.system(size: 10))
                                            .monospacedDigit()
                                            .foregroundStyle(tertiaryInk)
                                    }
                                    Spacer()
                                    if let updated = source.lastUpdated {
                                        Text(UsageVisualPalette.formatTimeShort(updated))
                                            .font(.system(size: 10))
                                            .monospacedDigit()
                                            .foregroundStyle(tertiaryInk)
                                    }
                                }
                                if let hint = source.nextStepHint, !hint.isEmpty {
                                    Text(hint)
                                        .font(.system(size: 11))
                                        .foregroundStyle(secondaryInk)
                                } else if source.health == .error {
                                    Text("请确认该工具已启动或数据目录可读，随后点击右上角刷新。")
                                        .font(.system(size: 11))
                                        .foregroundStyle(secondaryInk)
                                }
                            }
                        }
                        .padding(.vertical, 8)
                        Rectangle().fill(hairline.opacity(0.65)).frame(height: 0.6)
                    }
                    Text("仅读取汇总 Token 与时间戳，不读取任何对话正文。")
                        .font(.system(size: 10))
                        .foregroundStyle(tertiaryInk)
                        .padding(.top, 8)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.usage.sources")
    }
}

// MARK: - Interactive Sculptural Trend Chart

private struct SculpturalComparisonChart: View {
    let snapshot: TokenUsageSnapshot
    let numberStyle: TokenNumberStyle
    let reduceMotion: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredIndex: Int?

    private var isDark: Bool { colorScheme == .dark }
    private var ink: Color { UsageVisualPalette.inkPrimary(dark: isDark) }
    private var secondaryInk: Color { UsageVisualPalette.inkSecondary(dark: isDark) }
    private var tertiaryInk: Color { UsageVisualPalette.inkTertiary(dark: isDark) }
    private var hairline: Color { UsageVisualPalette.hairline(dark: isDark) }
    private var hairlineStrong: Color { UsageVisualPalette.hairlineStrong(dark: isDark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                HStack(spacing: 6) {
                    Rectangle().fill(ink).frame(width: 10, height: 3)
                    Text(snapshot.currentRange.label)
                        .foregroundStyle(secondaryInk)
                }
                HStack(spacing: 6) {
                    HatchedLegendSwatch(color: tertiaryInk.opacity(0.55))
                        .frame(width: 10, height: 6)
                    Text(snapshot.previousRange.label)
                        .foregroundStyle(tertiaryInk)
                }
                Spacer()
                if snapshot.comparisonPeriod.kind != .todayVsYesterday,
                   let idx = hoveredIndex,
                   let detail = hoverSummary(at: idx) {
                    HStack(spacing: 8) {
                        Text(detail.dateText)
                            .fontWeight(.semibold)
                            .foregroundStyle(ink)
                        Text(detail.currentText)
                            .foregroundStyle(ink)
                        if let usd = detail.usdText {
                            Text(usd)
                                .foregroundStyle(secondaryInk)
                        }
                        Text("·")
                            .foregroundStyle(tertiaryInk)
                        Text(detail.prevText)
                            .foregroundStyle(tertiaryInk)
                    }
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(UsageVisualPalette.surface(dark: isDark), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(hairlineStrong, lineWidth: 0.7))
                } else if let peak = peakInCurrentSeries {
                    Text("周期峰值 \(TokenUsageFormatter.formatTokens(peak.tokens.total, style: numberStyle))")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(tertiaryInk)
                }
            }
            .font(.system(size: 11))

            if snapshot.comparisonPeriod.kind == .todayVsYesterday {
                singleDayBars
            } else {
                multiDaySculpturalChart
            }
        }
    }

    private var peakInCurrentSeries: DailyUsageBucket? {
        snapshot.currentDaily.max { $0.tokens.total < $1.tokens.total }.flatMap { $0.tokens.total > 0 ? $0 : nil }
    }

    private var slotCount: Int {
        max(snapshot.currentDaily.count, snapshot.previousDaily.count)
    }

    private var maxTokens: Int64 {
        let curMax = snapshot.currentDaily.map(\.tokens.total).max() ?? 0
        let prevMax = snapshot.previousDaily.map(\.tokens.total).max() ?? 0
        return max(1, max(curMax, prevMax))
    }

    private var singleDayBars: some View {
        let cur = snapshot.currentTokens.total
        let prev = snapshot.previousTokens.total
        let best = max(1, max(cur, prev))
        return VStack(spacing: 12) {
            singleDayRow(
                label: snapshot.currentRange.label,
                tokens: cur,
                cost: snapshot.currentCost.shortDisplayText,
                ratio: Double(cur) / Double(best),
                solid: true
            )
            singleDayRow(
                label: snapshot.previousRange.label,
                tokens: prev,
                cost: snapshot.previousCost.shortDisplayText,
                ratio: Double(prev) / Double(best),
                solid: false
            )
        }
        .padding(.vertical, 10)
    }

    private func singleDayRow(label: String, tokens: Int64, cost: String, ratio: Double, solid: Bool) -> some View {
        HStack(spacing: 14) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(solid ? ink : tertiaryInk)
                .frame(width: 36, alignment: .leading)
            GeometryReader { geo in
                let w = max(tokens > 0 ? 4 : 0, geo.size.width * min(1, max(0, ratio)))
                ZStack(alignment: .leading) {
                    Rectangle().fill(hairline).frame(height: 1)
                    if solid {
                        Rectangle()
                            .fill(ink)
                            .frame(width: w, height: 10)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: ratio)
                    } else {
                        HatchedRectCanvas(color: tertiaryInk.opacity(0.45))
                            .frame(width: w, height: 10)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 18)
            HStack(spacing: 10) {
                Text(TokenUsageFormatter.formatTokens(tokens, style: numberStyle))
                    .font(.system(size: 13, weight: solid ? .semibold : .regular, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(solid ? ink : secondaryInk)
                    .frame(width: 72, alignment: .trailing)
                Text(cost)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(tertiaryInk)
                    .frame(width: 56, alignment: .trailing)
            }
        }
    }

    private var multiDaySculpturalChart: some View {
        let count = slotCount
        guard count > 0 else {
            return AnyView(
                Text("暂无每日趋势数据")
                    .font(.system(size: 12))
                    .foregroundStyle(tertiaryInk)
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
            )
        }
        let maxVal = Double(maxTokens)
        let peakIdx = snapshot.currentDaily.enumerated().max(by: { $0.element.tokens.total < $1.element.tokens.total }).flatMap { $0.element.tokens.total > 0 ? $0.offset : nil }
        let labelStep = count <= 8 ? 1 : max(2, Int(ceil(Double(count) / 7.0)))
        let chartHeight: CGFloat = 148

        return AnyView(
            VStack(spacing: 6) {
                ZStack(alignment: .bottom) {
                    Canvas { context, size in
                        let slotW = size.width / CGFloat(count)
                        let usableH = size.height - 22
                        let barW = min(10, max(4, slotW * 0.28))

                        // Subtle horizontal mid-line
                        var mid = Path()
                        mid.move(to: CGPoint(x: 0, y: size.height - usableH * 0.5))
                        mid.addLine(to: CGPoint(x: size.width, y: size.height - usableH * 0.5))
                        context.stroke(mid, with: .color(hairline.opacity(0.7)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 4]))

                        for idx in 0..<count {
                            let centerX = slotW * (CGFloat(idx) + 0.5)
                            let isDimmed = hoveredIndex != nil && hoveredIndex != idx
                            let curBucket = idx < snapshot.currentDaily.count ? snapshot.currentDaily[idx] : nil
                            let prevBucket = idx < snapshot.previousDaily.count ? snapshot.previousDaily[idx] : nil

                            if hoveredIndex == idx {
                                var guide = Path()
                                guide.move(to: CGPoint(x: centerX, y: 0))
                                guide.addLine(to: CGPoint(x: centerX, y: size.height))
                                context.stroke(guide, with: .color(hairlineStrong), lineWidth: 0.9)
                            }

                            // Previous period bar: delicate 45° diagonal hatch
                            if let prev = prevBucket, prev.tokens.total > 0 {
                                let ph = max(3, usableH * CGFloat(min(1, Double(prev.tokens.total) / maxVal)))
                                let pr = CGRect(x: centerX - barW - 1.5, y: size.height - ph, width: barW, height: ph)
                                let pPath = Path(pr)
                                context.drawLayer { layer in
                                    layer.clip(to: pPath)
                                    let strokeCol = tertiaryInk.opacity(isDimmed ? 0.16 : 0.42)
                                    var x = pr.minX - pr.height
                                    while x < pr.maxX + pr.height {
                                        var diag = Path()
                                        diag.move(to: CGPoint(x: x, y: pr.maxY))
                                        diag.addLine(to: CGPoint(x: x + pr.height, y: pr.minY))
                                        layer.stroke(diag, with: .color(strokeCol), lineWidth: 0.85)
                                        x += 4.2
                                    }
                                }
                                context.stroke(pPath, with: .color(tertiaryInk.opacity(isDimmed ? 0.12 : 0.25)), lineWidth: 0.5)
                            }

                            // Current period bar: razor-sharp solid vertical column
                            if let cur = curBucket, cur.tokens.total > 0 {
                                let ch = max(3, usableH * CGFloat(min(1, Double(cur.tokens.total) / maxVal)))
                                let cr = CGRect(x: centerX + 1.5, y: size.height - ch, width: barW, height: ch)
                                let opacity: Double = hoveredIndex == idx ? 1.0 : (isDimmed ? 0.25 : (idx == peakIdx ? 1.0 : 0.78))
                                let cPath = Path(roundedRect: cr, cornerRadii: .init(topLeading: 1.5, bottomLeading: 0, bottomTrailing: 0, topTrailing: 1.5))
                                context.fill(cPath, with: .color(ink.opacity(opacity)))

                                // Sculptural peak marker (vertical micro-leader + solid dot)
                                if idx == peakIdx {
                                    let leaderTop = max(4, cr.minY - 14)
                                    var leader = Path()
                                    leader.move(to: CGPoint(x: cr.midX, y: cr.minY - 1))
                                    leader.addLine(to: CGPoint(x: cr.midX, y: leaderTop))
                                    context.stroke(leader, with: .color(ink.opacity(0.65)), lineWidth: 0.9)
                                    let dotRect = CGRect(x: cr.midX - 2.5, y: leaderTop - 2.5, width: 5, height: 5)
                                    context.fill(Path(ellipseIn: dotRect), with: .color(ink))
                                }
                            }
                        }

                        // Crisp single baseline
                        var baseline = Path()
                        baseline.move(to: CGPoint(x: 0, y: size.height - 0.5))
                        baseline.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
                        context.stroke(baseline, with: .color(hairlineStrong), lineWidth: 1.0)
                    }

                    // Invisible hover scrub hit columns
                    HStack(spacing: 0) {
                        ForEach(0..<count, id: \.self) { idx in
                            Rectangle()
                                .fill(Color.clear)
                                .contentShape(Rectangle())
                                .onHover { inside in
                                    hoveredIndex = inside ? idx : (hoveredIndex == idx ? nil : hoveredIndex)
                                }
                        }
                    }
                }
                .frame(height: chartHeight)

                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { idx in
                        let showLabel = idx % labelStep == 0 || idx == count - 1
                        let text: String = {
                            guard showLabel else { return "" }
                            if idx < snapshot.currentDaily.count {
                                return UsageVisualPalette.formatMonthDay(snapshot.currentDaily[idx].date)
                            }
                            return "第 \(idx + 1) 日"
                        }()
                        Text(text)
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(hoveredIndex == idx ? ink : tertiaryInk)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        )
    }

    private func hoverSummary(at idx: Int) -> (dateText: String, currentText: String, usdText: String?, prevText: String)? {
        let cur = idx < snapshot.currentDaily.count ? snapshot.currentDaily[idx] : nil
        let prev = idx < snapshot.previousDaily.count ? snapshot.previousDaily[idx] : nil
        guard cur != nil || prev != nil else { return nil }
        let dateText = cur.map { UsageVisualPalette.formatMonthDay($0.date) } ?? "第 \(idx + 1) 日"
        let currentText = cur.map { TokenUsageFormatter.formatTokens($0.tokens.total, style: numberStyle) } ?? "—"
        let usdText = cur.flatMap { $0.cost.pricedUSD > 0 ? $0.cost.shortDisplayText : nil }
        let prevText = prev.map { "\(snapshot.previousRange.label) \(TokenUsageFormatter.formatTokens($0.tokens.total, style: numberStyle))" } ?? "\(snapshot.previousRange.label) —"
        return (dateText, currentText, usdText, prevText)
    }
}

private struct HatchedLegendSwatch: View {
    let color: Color
    var body: some View {
        HatchedRectCanvas(color: color)
            .overlay(Rectangle().strokeBorder(color.opacity(0.6), lineWidth: 0.5))
    }
}

private struct HatchedRectCanvas: View {
    let color: Color
    var body: some View {
        Canvas { context, size in
            var x = -size.height
            while x < size.width + size.height {
                var p = Path()
                p.move(to: CGPoint(x: x, y: size.height))
                p.addLine(to: CGPoint(x: x + size.height, y: 0))
                context.stroke(p, with: .color(color), lineWidth: 0.9)
                x += 3.5
            }
        }
    }
}

// MARK: - Frameless Hairline Leaderboard Row

private struct FramelessLeaderboardRow: View {
    let item: ModelUsageRankItem
    let sort: UsageLeaderboardSort
    let numberStyle: TokenNumberStyle
    let isExpanded: Bool
    let maxValue: Double
    let reduceMotion: Bool
    let onToggleExpand: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var isDark: Bool { colorScheme == .dark }
    private var ink: Color { UsageVisualPalette.inkPrimary(dark: isDark) }
    private var secondaryInk: Color { UsageVisualPalette.inkSecondary(dark: isDark) }
    private var tertiaryInk: Color { UsageVisualPalette.inkTertiary(dark: isDark) }
    private var hairline: Color { UsageVisualPalette.hairline(dark: isDark) }

    private var barRatio: Double {
        let val: Double
        switch sort {
        case .tokens: val = Double(item.tokens.total)
        case .cost: val = item.costUSD ?? 0
        case .cacheSavings: val = item.cacheSavedUSD
        case .dailyAverage: val = item.dailyAverageTokens
        }
        return min(1, max(0, val / max(1e-6, maxValue)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggleExpand) {
                HStack(spacing: 14) {
                    Text(String(format: "%02d", item.rank))
                        .font(.system(size: 13, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(item.rank == 1 ? ink : tertiaryInk)
                        .frame(width: 24, alignment: .leading)

                    ZStack {
                        Circle()
                            .fill(ink.opacity(isDark ? 0.08 : 0.055))
                            .frame(width: 26, height: 26)
                        Text(UsageVisualPalette.providerMonogram(item.provider))
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(secondaryInk)
                    }
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(item.displayName)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                        Text(item.providerName)
                            .font(.system(size: 10))
                            .foregroundStyle(tertiaryInk)
                            .lineLimit(1)
                    }
                    .frame(minWidth: 160, maxWidth: 210, alignment: .leading)

                    GeometryReader { geo in
                        Rectangle()
                            .fill(hairline)
                            .frame(height: 3)
                            .overlay(alignment: .leading) {
                                Rectangle()
                                    .fill(item.isPriced || sort != .cost ? ink.opacity(item.rank == 1 ? 0.92 : 0.52) : UsageVisualPalette.warningColor(dark: isDark).opacity(0.45))
                                    .frame(width: max(barRatio > 0 ? 3 : 0, geo.size.width * barRatio), height: 3)
                                    .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: barRatio)
                            }
                            .frame(maxHeight: .infinity)
                    }
                    .frame(height: 18)

                    Text(primaryMetricText)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ink)
                        .frame(width: 82, alignment: .trailing)

                    Text(shareText)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(tertiaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(width: 52, alignment: .trailing)

                    Text(item.isPriced ? item.formattedCost : "未定价")
                        .font(.system(size: 12, weight: item.isPriced ? .regular : .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(item.isPriced ? secondaryInk : UsageVisualPalette.warningColor(dark: isDark))
                        .frame(width: 74, alignment: .trailing)

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(tertiaryInk.opacity(isHovered || isExpanded ? 1 : 0.55))
                        .frame(width: 12)
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 6)
                .background((isHovered || isExpanded) ? ink.opacity(isDark ? 0.035 : 0.025) : Color.clear)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .accessibilityLabel("\(item.rank). \(item.displayName)，\(TokenUsageFormatter.formatTokens(item.tokens.total, style: numberStyle)) Tokens，\(item.formattedCost)")
            .accessibilityHint("点击展开或收起分项明细")

            if isExpanded {
                expandedDrawer
                    .padding(.leading, 78)
                    .padding(.trailing, 24)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
            }
        }
    }

    private var shareText: String {
        switch sort {
        case .cost:
            guard let s = item.costShare else { return "—" }
            return TokenUsageFormatter.formatPercent01(s)
        case .cacheSavings:
            return item.cacheSavedUSD > 0 ? TokenUsageFormatter.formatUSD(item.cacheSavedUSD) : "—"
        case .tokens, .dailyAverage:
            return TokenUsageFormatter.formatPercent01(item.tokenShare)
        }
    }

    private var primaryMetricText: String {
        switch sort {
        case .dailyAverage:
            return TokenUsageFormatter.formatTokens(Int64(item.dailyAverageTokens.rounded()), style: numberStyle) + "/天"
        case .cacheSavings:
            return TokenUsageFormatter.formatUSD(item.cacheSavedUSD)
        case .tokens, .cost:
            return TokenUsageFormatter.formatTokens(item.tokens.total, style: numberStyle)
        }
    }

    private var expandedDrawer: some View {
        let total = max(1, item.tokens.total)
        let columns: [(String, String, String)] = [
            ("Input", TokenUsageFormatter.formatTokens(item.tokens.input, style: numberStyle), TokenUsageFormatter.formatPercent01(Double(item.tokens.input) / Double(total))),
            ("Output", TokenUsageFormatter.formatTokens(item.tokens.output, style: numberStyle), TokenUsageFormatter.formatPercent01(Double(item.tokens.output) / Double(total))),
            ("Cache Read", TokenUsageFormatter.formatTokens(item.tokens.cacheRead, style: numberStyle), TokenUsageFormatter.formatPercent01(Double(item.tokens.cacheRead) / Double(total))),
            ("Cache Write", TokenUsageFormatter.formatTokens(item.tokens.cacheWrite, style: numberStyle), TokenUsageFormatter.formatPercent01(Double(item.tokens.cacheWrite) / Double(total)))
        ]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 24) {
                ForEach(columns, id: \.0) { col in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(col.0)
                            .font(.system(size: 10))
                            .foregroundStyle(tertiaryInk)
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(col.1)
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(ink)
                            Text(col.2)
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .foregroundStyle(tertiaryInk)
                        }
                    }
                    .frame(minWidth: 96, alignment: .leading)
                }
                Spacer()
            }

            HStack(spacing: 16) {
                if item.tokens.reasoning > 0 {
                    metaChip("Reasoning", TokenUsageFormatter.formatTokens(item.tokens.reasoning, style: numberStyle))
                }
                metaChip("缓存命中率", TokenUsageFormatter.formatPercent01(item.tokens.cacheHitRate))
                metaChip("缓存省费", item.cacheSavedUSD > 0 ? TokenUsageFormatter.formatUSD(item.cacheSavedUSD) : "—")
                metaChip("日均", TokenUsageFormatter.formatTokens(Int64(item.dailyAverageTokens.rounded()), style: numberStyle))
                metaChip("活跃天数", "\(item.activeDays) 天")
                if !item.sources.isEmpty {
                    metaChip("来源", item.sources.map(\.displayName).joined(separator: " / "))
                }
                Spacer()
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(UsageVisualPalette.subtleSurface(dark: isDark).opacity(isDark ? 0.55 : 0.72), in: RoundedRectangle(cornerRadius: 8))
    }

    private func metaChip(_ title: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .foregroundStyle(tertiaryInk)
            Text(value)
                .fontWeight(.medium)
                .monospacedDigit()
                .foregroundStyle(secondaryInk)
        }
        .font(.system(size: 10))
    }
}

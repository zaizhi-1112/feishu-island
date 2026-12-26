import NookApp
import SwiftUI

/// Zero-scroll compact Token usage micro-tab for the expanded Agent island page (~152-168pt tall, ~372pt wide).
/// Strictly NEVER displays historical already-completed achievements.
struct AgentUsageIslandTabView: View {
    @Environment(\.colorScheme) private var colorScheme

    private let snapshot: TokenUsageSnapshot
    private let numberStyle: TokenNumberStyle
    private let isLoading: Bool
    private let onOpenDashboard: () -> Void
    private let onOpenPoster: (() -> Void)?
    private let onOpenAchievements: (() -> Void)?

    init(
        viewModel: AgentUsageViewModel,
        onOpenDashboard: @escaping () -> Void,
        onOpenPoster: (() -> Void)? = nil,
        onOpenAchievements: (() -> Void)? = nil
    ) {
        self.snapshot = viewModel.stripSnapshot
        self.numberStyle = viewModel.numberStyle
        self.isLoading = viewModel.isLoading
        self.onOpenDashboard = onOpenDashboard
        self.onOpenPoster = onOpenPoster
        self.onOpenAchievements = onOpenAchievements
    }

    init(
        snapshot: TokenUsageSnapshot,
        numberStyle: TokenNumberStyle = .chinese,
        isLoading: Bool = false,
        onOpenDashboard: @escaping () -> Void,
        onOpenPoster: (() -> Void)? = nil,
        onOpenAchievements: (() -> Void)? = nil
    ) {
        self.snapshot = snapshot
        self.numberStyle = numberStyle
        self.isLoading = isLoading
        self.onOpenDashboard = onOpenDashboard
        self.onOpenPoster = onOpenPoster
        self.onOpenAchievements = onOpenAchievements
    }

    private var isDark: Bool { colorScheme == .dark }
    private var ink: Color { UsageVisualPalette.inkPrimary(dark: isDark) }
    private var secondaryInk: Color { UsageVisualPalette.inkSecondary(dark: isDark) }
    private var tertiaryInk: Color { UsageVisualPalette.inkTertiary(dark: isDark) }
    private var hairline: Color { UsageVisualPalette.hairline(dark: isDark) }

    private var hasData: Bool { snapshot.currentTokens.total > 0 || !snapshot.leaderboard.isEmpty }
    private var heroSplit: (number: String, unit: String) {
        UsageVisualPalette.splitHeroTokens(snapshot.currentTokens.total, style: numberStyle)
    }
    private var topModels: [ModelUsageRankItem] {
        Array(snapshot.sortedLeaderboard(by: .tokens).prefix(3))
    }
    private var maxModelTokens: Int64 {
        max(1, topModels.map(\.tokens.total).max() ?? 1)
    }

    enum IslandStatusCue {
        case todayAlert(UsageAchievementAlert)
        case grandSlam(total: Int)
        case quests(done: Int, total: Int, nextProgress: Double)
    }

    static func resolveStatusCue(from snapshot: TokenUsageSnapshot) -> IslandStatusCue? {
        if let alert = snapshot.pendingAlerts.max(by: { $0.rarity < $1.rarity }) {
            return .todayAlert(alert)
        }
        guard !snapshot.dailyQuests.isEmpty else { return nil }
        if snapshot.allDailyQuestsCompletedToday {
            return .grandSlam(total: snapshot.dailyQuests.count)
        }
        let nextProgress = snapshot.dailyQuests.first(where: { !$0.completedToday })?.progress ?? 0
        return .quests(
            done: snapshot.completedDailyQuestCount,
            total: snapshot.dailyQuests.count,
            nextProgress: nextProgress
        )
    }

    private var statusCue: IslandStatusCue? { Self.resolveStatusCue(from: snapshot) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isLoading && !hasData {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在读取今日用量…")
                        .islandFont(size: 12)
                        .foregroundStyle(secondaryInk)
                }
                .frame(maxWidth: .infinity, minHeight: 82, alignment: .center)
            } else {
                // Hero line: single light figure + delta + right-aligned USD
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(hasData ? heroSplit.number : "0")
                            .islandFont(size: 30, weight: .light, design: .rounded)
                            .monospacedDigit()
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        if hasData && !heroSplit.unit.isEmpty {
                            Text(heroSplit.unit)
                                .islandFont(size: 12, weight: .regular)
                                .foregroundStyle(secondaryInk)
                        }
                    }

                    if hasData || snapshot.previousTokens.total > 0 {
                        let deltaColor = UsageVisualPalette.trendColor(snapshot.tokenDelta.trend, dark: isDark)
                        HStack(spacing: 2) {
                            Image(systemName: UsageVisualPalette.trendSymbol(snapshot.tokenDelta.trend))
                                .islandFont(size: 8, weight: .semibold)
                            Text(snapshot.tokenDelta.formattedPercent)
                                .monospacedDigit()
                        }
                        .islandFont(size: 10, weight: .medium)
                        .foregroundStyle(deltaColor)
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: 1) {
                        Text(hasData ? snapshot.currentCost.shortDisplayText : "—")
                            .islandFont(size: 14, weight: .medium, design: .rounded)
                            .monospacedDigit()
                            .foregroundStyle(snapshot.currentCost.hasUnpricedModels ? UsageVisualPalette.warningColor(dark: isDark) : ink)
                            .lineLimit(1)
                        Text(snapshot.isSyntheticPreview ? "今日 · 示例" : "今日估算")
                            .islandFont(size: 9)
                            .foregroundStyle(tertiaryInk)
                    }
                }

                // Top 3 ultra-thin proportional rows
                if !topModels.isEmpty {
                    VStack(spacing: 5) {
                        ForEach(topModels) { item in
                            HStack(spacing: 8) {
                                Text(item.displayName)
                                    .islandFont(size: 10, weight: .regular)
                                    .foregroundStyle(secondaryInk)
                                    .lineLimit(1)
                                    .frame(width: 112, alignment: .leading)
                                GeometryReader { geo in
                                    let ratio = min(1, max(0.02, Double(item.tokens.total) / Double(maxModelTokens)))
                                    Rectangle()
                                        .fill(hairline)
                                        .frame(height: 2.5)
                                        .overlay(alignment: .leading) {
                                            Rectangle()
                                                .fill(ink.opacity(item.rank == 1 ? 0.90 : 0.45))
                                                .frame(width: max(3, geo.size.width * ratio), height: 2.5)
                                        }
                                        .frame(maxHeight: .infinity)
                                }
                                .frame(height: 10)
                                Text(TokenUsageFormatter.formatTokens(item.tokens.total, style: numberStyle))
                                    .islandFont(size: 10, weight: .medium)
                                    .monospacedDigit()
                                    .foregroundStyle(ink)
                                    .frame(width: 58, alignment: .trailing)
                            }
                            .frame(height: 13)
                        }
                    }
                } else {
                    Text("今日暂无模型消耗记录")
                        .islandFont(size: 11)
                        .foregroundStyle(tertiaryInk)
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                }
            }

            Rectangle()
                .fill(hairline)
                .frame(height: 0.7)

            // Bottom row: ONLY today alert / today quest progress (never stale historical achievements) + actions
            HStack(spacing: 8) {
                if let cue = statusCue {
                    Button {
                        if let onOpenAchievements { onOpenAchievements() } else { onOpenDashboard() }
                    } label: {
                        statusCueView(cue)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("agent.usage.tab.achievement")
                }

                Spacer(minLength: 4)

                Button {
                    if let onOpenPoster { onOpenPoster() } else { onOpenDashboard() }
                } label: {
                    Text("导出海报")
                        .islandFont(size: 10, weight: .medium)
                        .foregroundStyle(ink)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(UsageVisualPalette.hairlineStrong(dark: isDark), lineWidth: 0.7))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("agent.usage.tab.poster")

                Button(action: onOpenDashboard) {
                    Text("打开看板")
                        .islandFont(size: 10, weight: .medium)
                        .foregroundStyle(UsageVisualPalette.primaryCTAInk(dark: isDark))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(UsageVisualPalette.primaryCTAFill(dark: isDark), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("agent.usage.tab.open")
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.usage.islandTab")
    }

    @ViewBuilder
    private func statusCueView(_ cue: IslandStatusCue) -> some View {
        switch cue {
        case .todayAlert(let alert):
            HStack(spacing: 5) {
                Circle()
                    .fill(UsageVisualPalette.rarityColor(alert.rarity, dark: isDark))
                    .frame(width: 5, height: 5)
                Text("今日达成 · \(alert.title)")
                    .islandFont(size: 10, weight: .medium)
                    .foregroundStyle(ink)
                    .lineLimit(1)
            }
        case .grandSlam(let total):
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .islandFont(size: 9)
                    .foregroundStyle(UsageVisualPalette.positive(dark: isDark))
                Text("今日满贯 \(total) / \(total)")
                    .islandFont(size: 10, weight: .medium)
                    .monospacedDigit()
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
            }
        case .quests(let done, let total, let nextProgress):
            HStack(spacing: 6) {
                Text("今日任务 \(done) / \(total)")
                    .islandFont(size: 10, weight: .medium)
                    .monospacedDigit()
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
                GeometryReader { geo in
                    Capsule()
                        .fill(hairline)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(ink.opacity(0.75))
                                .frame(width: max(nextProgress > 0 ? 3 : 0, geo.size.width * min(1, max(0, nextProgress))))
                        }
                }
                .frame(width: 34, height: 3)
            }
        }
    }
}

/// Ultra-slim single-line (~36pt) Token summary strip preserved for backward compatibility.
/// Never displays historical completed achievements.
struct AgentUsageIslandStrip: View {
    @Environment(\.colorScheme) private var colorScheme

    private let snapshot: TokenUsageSnapshot
    private let numberStyle: TokenNumberStyle
    private let isLoading: Bool
    private let onOpenDashboard: () -> Void
    private let onOpenAchievements: (() -> Void)?

    init(
        viewModel: AgentUsageViewModel,
        onOpenDashboard: @escaping () -> Void,
        onOpenAchievements: (() -> Void)? = nil
    ) {
        self.snapshot = viewModel.stripSnapshot
        self.numberStyle = viewModel.numberStyle
        self.isLoading = viewModel.isLoading
        self.onOpenDashboard = onOpenDashboard
        self.onOpenAchievements = onOpenAchievements
    }

    init(
        snapshot: TokenUsageSnapshot,
        numberStyle: TokenNumberStyle = .chinese,
        isLoading: Bool = false,
        onOpenDashboard: @escaping () -> Void,
        onOpenAchievements: (() -> Void)? = nil
    ) {
        self.snapshot = snapshot
        self.numberStyle = numberStyle
        self.isLoading = isLoading
        self.onOpenDashboard = onOpenDashboard
        self.onOpenAchievements = onOpenAchievements
    }

    private var isDark: Bool { colorScheme == .dark }
    private var ink: Color { UsageVisualPalette.inkPrimary(dark: isDark) }
    private var secondaryInk: Color { UsageVisualPalette.inkSecondary(dark: isDark) }
    private var tertiaryInk: Color { UsageVisualPalette.inkTertiary(dark: isDark) }
    private var hasData: Bool { snapshot.currentTokens.total > 0 || !snapshot.leaderboard.isEmpty }
    private var totalText: String { TokenUsageFormatter.formatTokens(snapshot.currentTokens.total, style: numberStyle) }
    private var statusCue: AgentUsageIslandTabView.IslandStatusCue? {
        AgentUsageIslandTabView.resolveStatusCue(from: snapshot)
    }

    var body: some View {
        Button(action: onOpenDashboard) {
            HStack(spacing: 8) {
                Text("今日")
                    .islandFont(size: 10, weight: .medium)
                    .foregroundStyle(tertiaryInk)

                if isLoading && !hasData {
                    ProgressView().controlSize(.mini)
                    Text("读取中")
                        .islandFont(size: 11)
                        .foregroundStyle(secondaryInk)
                } else {
                    Text(hasData ? totalText : "0")
                        .islandFont(size: 13, weight: .semibold, design: .rounded)
                        .monospacedDigit()
                        .foregroundStyle(ink)
                        .lineLimit(1)

                    if hasData || snapshot.previousTokens.total > 0 {
                        let color = UsageVisualPalette.trendColor(snapshot.tokenDelta.trend, dark: isDark)
                        Text(snapshot.tokenDelta.formattedPercent)
                            .islandFont(size: 10, weight: .medium)
                            .monospacedDigit()
                            .foregroundStyle(color)
                            .lineLimit(1)
                    }

                    Text("·")
                        .foregroundStyle(tertiaryInk)

                    Text(hasData ? snapshot.currentCost.shortDisplayText : "—")
                        .islandFont(size: 11, weight: .medium)
                        .monospacedDigit()
                        .foregroundStyle(snapshot.currentCost.hasUnpricedModels ? UsageVisualPalette.warningColor(dark: isDark) : secondaryInk)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if case .todayAlert(let alert) = statusCue {
                    Circle()
                        .fill(UsageVisualPalette.rarityColor(alert.rarity, dark: isDark))
                        .frame(width: 5, height: 5)
                } else if case .quests(let done, let total, _) = statusCue {
                    Text("\(done)/\(total)")
                        .islandFont(size: 10)
                        .monospacedDigit()
                        .foregroundStyle(tertiaryInk)
                }

                Image(systemName: "chevron.right")
                    .islandFont(size: 9, weight: .semibold)
                    .foregroundStyle(tertiaryInk)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(UsageVisualPalette.surface(dark: isDark).opacity(isDark ? 0.55 : 0.85), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(UsageVisualPalette.hairline(dark: isDark), lineWidth: 0.7))
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("今日用量 \(totalText) Tokens，点开查看看板")
        .accessibilityIdentifier("agent.usage.strip")
    }
}

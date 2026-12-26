import NookApp
import SwiftUI

/// Three-tier Achievement Hall:
/// 1) Pending alert ribbon (only for truly new / today-achieved alerts, never historical unlocks)
/// 2) Today Rituals: 4 Daily Quests + Daily Achievement Cards with historical ×N multipliers
/// 3) Frameless Lifetime Medal Gallery (60+ vector seals including Mythic tier)
struct AgentUsageAchievementsView: View {
    @ObservedObject var viewModel: AgentUsageViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDark: Bool { colorScheme == .dark }
    private var ink: Color { UsageVisualPalette.inkPrimary(dark: isDark) }
    private var secondaryInk: Color { UsageVisualPalette.inkSecondary(dark: isDark) }
    private var tertiaryInk: Color { UsageVisualPalette.inkTertiary(dark: isDark) }
    private var hairline: Color { UsageVisualPalette.hairline(dark: isDark) }
    private var snapshot: TokenUsageSnapshot { viewModel.snapshot }

    private var legendarySpotlight: UsageAchievement? {
        if let exact = snapshot.achievements.first(where: {
            ($0.rarity == .legendary || $0.rarity == .mythic) && (
                $0.id.localizedCaseInsensitiveContains("1b") ||
                $0.id.localizedCaseInsensitiveContains("billion") ||
                $0.title.contains("10 亿") ||
                $0.title.contains("10亿") ||
                $0.title.contains("十亿")
            )
        }) {
            return exact
        }
        return snapshot.achievements
            .sorted { lhs, rhs in
                if lhs.rarity != rhs.rarity { return lhs.rarity > rhs.rarity }
                if lhs.isFeatured != rhs.isFeatured { return lhs.isFeatured && !rhs.isFeatured }
                return lhs.targetValue > rhs.targetValue
            }
            .first
    }

    private var filteredAchievements: [UsageAchievement] {
        let spotlightID = legendarySpotlight?.id
        let isUnfiltered = viewModel.selectedAchievementCategory == nil && viewModel.selectedAchievementRarity == nil && viewModel.achievementUnlockFilter == .all
        return snapshot.achievements
            .filter { item in
                if isUnfiltered && item.id == spotlightID {
                    return false
                }
                if let category = viewModel.selectedAchievementCategory, item.category != category {
                    return false
                }
                if let rarity = viewModel.selectedAchievementRarity, item.rarity != rarity {
                    return false
                }
                switch viewModel.achievementUnlockFilter {
                case .all: break
                case .unlocked: if !item.isUnlocked { return false }
                case .locked: if item.isUnlocked { return false }
                }
                return true
            }
            .sorted { lhs, rhs in
                if lhs.isUnlocked != rhs.isUnlocked { return lhs.isUnlocked && !rhs.isUnlocked }
                if lhs.rarity != rhs.rarity { return lhs.rarity > rhs.rarity }
                if abs(lhs.progress - rhs.progress) > 1e-6 { return lhs.progress > rhs.progress }
                return lhs.id < rhs.id
            }
    }

    private var unlockedCount: Int { snapshot.unlockedAchievements.count }
    private var apexCount: Int {
        snapshot.unlockedAchievements.filter { $0.rarity >= .legendary }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            if let alert = viewModel.highlightedAlert {
                AchievementAlertRibbon(
                    alerts: viewModel.unacknowledgedAlerts,
                    highlighted: alert,
                    onInspect: nil,
                    onAcknowledge: { viewModel.acknowledgeAllPendingAlerts() }
                )
            }

            // Top summary + subtle danmu preview trigger
            HStack(alignment: .center, spacing: 24) {
                inlineStat(label: "已解锁", value: "\(unlockedCount) / \(snapshot.achievements.count)")
                inlineStat(label: "传说/神话", value: "\(apexCount)")
                inlineStat(label: "连续记录", value: "\(snapshot.currentStreakDays) 天")
                if !snapshot.dailyQuests.isEmpty {
                    inlineStat(label: "今日任务", value: "\(snapshot.completedDailyQuestCount) / \(snapshot.dailyQuests.count)")
                }
                Spacer()
                if let toast = viewModel.toastMessage {
                    Text(toast)
                        .font(.system(size: 11))
                        .foregroundStyle(viewModel.toastIsError ? UsageVisualPalette.error(dark: isDark) : UsageVisualPalette.positive(dark: isDark))
                        .lineLimit(1)
                }
                Button {
                    viewModel.triggerSampleAlert()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "bell.badge")
                            .font(.system(size: 10))
                        Text("预览弹幕")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(secondaryInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(hairline, lineWidth: 0.8))
                    .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("预览成就达成桌面弹幕")
                .accessibilityIdentifier("agent.usage.achievements.previewAlert")
            }

            // Upper Tier: Today Rituals (Daily Quests + Daily Multiplier Cards)
            if !snapshot.dailyQuests.isEmpty || !snapshot.dailyAchievements.isEmpty {
                todayRitualsSection
            }

            // Lower Tier: Lifetime Medal Gallery
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline) {
                    Text("终身勋章馆")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ink)
                    Text("\(snapshot.achievements.count) 枚")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(tertiaryInk)
                    Spacer()
                    Text("点击勋章查看条件")
                        .font(.system(size: 11))
                        .foregroundStyle(tertiaryInk)
                }

                if let spotlight = legendarySpotlight {
                    LegendaryPedestalView(
                        achievement: spotlight,
                        numberStyle: viewModel.numberStyle,
                        peakDay: snapshot.peakDay,
                        reduceMotion: reduceMotion
                    )
                }

                filterRail

                if filteredAchievements.isEmpty {
                    VStack(spacing: 10) {
                        Text("当前筛选条件下没有勋章")
                            .font(.system(size: 13))
                            .foregroundStyle(secondaryInk)
                        Button("重置筛选") {
                            viewModel.selectedAchievementCategory = nil
                            viewModel.selectedAchievementRarity = nil
                            viewModel.achievementUnlockFilter = .all
                        }
                        .buttonStyle(UsageSecondaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                } else {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(minimum: 150), spacing: 20, alignment: .top), count: 4),
                        spacing: 28
                    ) {
                        ForEach(filteredAchievements) { item in
                            GalleryMedalCell(
                                achievement: item,
                                numberStyle: viewModel.numberStyle,
                                reduceMotion: reduceMotion,
                                isPopoverPresented: Binding(
                                    get: { viewModel.selectedAchievementID == item.id },
                                    set: { shown in
                                        viewModel.selectedAchievementID = shown ? item.id : (viewModel.selectedAchievementID == item.id ? nil : viewModel.selectedAchievementID)
                                    }
                                )
                            )
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.usage.achievements")
    }

    // MARK: - Upper Tier: Today Rituals

    private var todayRitualsSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !snapshot.dailyQuests.isEmpty {
                DailyQuestsPanel(
                    quests: snapshot.dailyQuests,
                    completedCount: snapshot.completedDailyQuestCount,
                    allCompleted: snapshot.allDailyQuestsCompletedToday,
                    numberStyle: viewModel.numberStyle
                )
            }

            if !snapshot.dailyAchievements.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("每日成就")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ink)
                        Text("今日达成 \(snapshot.achievedDailyCardCountToday) / \(snapshot.dailyAchievements.count)")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(secondaryInk)
                        Spacer()
                        Text("×N 为历史累计达成天数")
                            .font(.system(size: 10))
                            .foregroundStyle(tertiaryInk)
                    }

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 186, maximum: 260), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(snapshot.dailyAchievements) { card in
                            DailyAchievementMultiplierCard(
                                card: card,
                                numberStyle: viewModel.numberStyle
                            )
                        }
                    }
                }
            }

            Rectangle().fill(hairline).frame(height: 0.8)
        }
    }

    private func inlineStat(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(tertiaryInk)
            Text(value)
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink)
        }
    }

    private var filterRail: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        categoryLink(title: "全部", category: nil)
                        ForEach(AchievementCategory.allCases, id: \.self) { category in
                            categoryLink(title: category.label, category: category)
                        }
                    }
                }
                Spacer(minLength: 8)
                Picker("解锁筛选", selection: $viewModel.achievementUnlockFilter) {
                    ForEach(AchievementUnlockFilter.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 158)
                .accessibilityIdentifier("agent.usage.achievements.unlockFilter")
            }

            Rectangle().fill(hairline).frame(height: 0.8)

            HStack(spacing: 8) {
                Text("稀有度")
                    .font(.system(size: 10))
                    .foregroundStyle(tertiaryInk)
                rarityFilterChip(title: "全部", rarity: nil)
                ForEach(AchievementRarity.allCases, id: \.self) { rarity in
                    rarityFilterChip(title: rarity.label, rarity: rarity)
                }
                Spacer()
            }
        }
    }

    private func categoryLink(title: String, category: AchievementCategory?) -> some View {
        let selected = viewModel.selectedAchievementCategory == category
        return Button {
            viewModel.selectedAchievementCategory = category
        } label: {
            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? ink : tertiaryInk)
                Rectangle()
                    .fill(selected ? ink : .clear)
                    .frame(height: 1.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func rarityFilterChip(title: String, rarity: AchievementRarity?) -> some View {
        let selected = viewModel.selectedAchievementRarity == rarity
        let accent = rarity.map { UsageVisualPalette.rarityColor($0, dark: isDark) } ?? ink
        return Button {
            viewModel.selectedAchievementRarity = rarity
        } label: {
            HStack(spacing: 4) {
                if rarity != nil {
                    Circle().fill(accent).frame(width: 5, height: 5)
                }
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? ink : secondaryInk)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(selected ? ink.opacity(isDark ? 0.12 : 0.08) : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? ink.opacity(0.28) : hairline, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

// MARK: - Pending Alert Ribbon (Only New / Today Alerts)

struct AchievementAlertRibbon: View {
    let alerts: [UsageAchievementAlert]
    var highlighted: UsageAchievementAlert? = nil
    let onInspect: (() -> Void)?
    let onAcknowledge: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }

    private var picked: UsageAchievementAlert? {
        highlighted ?? alerts.max { $0.rarity < $1.rarity }
    }

    var body: some View {
        if let first = picked {
            let ink = UsageVisualPalette.inkPrimary(dark: isDark)
            let secondary = UsageVisualPalette.inkSecondary(dark: isDark)
            let accent = UsageVisualPalette.rarityColor(first.rarity, dark: isDark)
            let hairline = UsageVisualPalette.hairline(dark: isDark)
            VStack(spacing: 0) {
                Rectangle().fill(hairline).frame(height: 0.8)
                HStack(spacing: 12) {
                    AchievementMedalView(
                        rarity: first.rarity,
                        symbol: first.kind == .dailyGrandSlam ? "crown.fill" : "seal.fill",
                        isUnlocked: true,
                        progress: 1,
                        size: 28
                    )
                    Text(alerts.count > 1 ? "\(first.bannerText)（共 \(alerts.count) 条新达成）" : first.bannerText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                    Text(first.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(secondary)
                        .lineLimit(1)
                    Spacer()
                    if let onInspect {
                        Button("查看", action: onInspect)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accent)
                            .buttonStyle(.plain)
                    }
                    Button("知道了", action: onAcknowledge)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(hairline, lineWidth: 0.7))
                        .buttonStyle(.plain)
                        .accessibilityLabel("确认并收起新达成提醒")
                }
                .padding(.vertical, 10)
                Rectangle().fill(hairline).frame(height: 0.8)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("新达成提醒：\(first.bannerText)")
        }
    }
}

// MARK: - Daily Quests Panel

private struct DailyQuestsPanel: View {
    let quests: [DailyQuestItem]
    let completedCount: Int
    let allCompleted: Bool
    let numberStyle: TokenNumberStyle

    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let ink = UsageVisualPalette.inkPrimary(dark: isDark)
        let secondary = UsageVisualPalette.inkSecondary(dark: isDark)
        let tertiary = UsageVisualPalette.inkTertiary(dark: isDark)
        let hairline = UsageVisualPalette.hairline(dark: isDark)
        let positive = UsageVisualPalette.positive(dark: isDark)
        let ratio = quests.isEmpty ? 0 : Double(completedCount) / Double(quests.count)

        HStack(alignment: .center, spacing: 24) {
            // Minimal circular ring gauge
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(hairline, lineWidth: 3.5)
                    Circle()
                        .trim(from: 0, to: ratio)
                        .stroke(allCompleted ? positive : ink, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(completedCount)/\(quests.count)")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(ink)
                    }
                }
                .frame(width: 62, height: 62)

                Text(allCompleted ? "今日满贯" : "今日任务")
                    .font(.system(size: 10, weight: allCompleted ? .semibold : .medium))
                    .foregroundStyle(allCompleted ? positive : secondary)
            }
            .frame(width: 78)

            // 4 crisp checklist rows separated by hairlines
            VStack(spacing: 0) {
                ForEach(Array(quests.enumerated()), id: \.element.id) { idx, quest in
                    HStack(spacing: 12) {
                        Image(systemName: quest.completedToday ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 13))
                            .foregroundStyle(quest.completedToday ? positive : tertiary)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(quest.title)
                                    .font(.system(size: 12, weight: quest.completedToday ? .semibold : .medium))
                                    .foregroundStyle(quest.completedToday ? secondary : ink)
                                if quest.isRotatingBonus {
                                    Text("轮换")
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(tertiary)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 0.5)
                                        .overlay(Capsule().strokeBorder(hairline, lineWidth: 0.6))
                                }
                            }
                            Text(quest.subtitle)
                                .font(.system(size: 10))
                                .foregroundStyle(tertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 10)
                        GeometryReader { geo in
                            Rectangle()
                                .fill(hairline)
                                .frame(height: 2.5)
                                .overlay(alignment: .leading) {
                                    Rectangle()
                                        .fill(quest.completedToday ? positive : ink.opacity(0.75))
                                        .frame(width: max(quest.progress > 0 ? 3 : 0, geo.size.width * quest.progress), height: 2.5)
                                }
                                .frame(maxHeight: .infinity)
                        }
                        .frame(width: 76, height: 12)
                        Text(TokenUsageFormatter.formatPercent01(quest.progress))
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(quest.completedToday ? positive : secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 48, alignment: .trailing)
                    }
                    .padding(.vertical, 8)
                    if idx < quests.count - 1 {
                        Rectangle().fill(hairline.opacity(0.7)).frame(height: 0.6)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(UsageVisualPalette.surface(dark: isDark).opacity(isDark ? 0.65 : 0.88), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(hairline, lineWidth: 0.8))
    }
}

// MARK: - Daily Achievement Multiplier Card (×N)

private struct DailyAchievementMultiplierCard: View {
    let card: DailyAchievementCard
    let numberStyle: TokenNumberStyle

    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let ink = UsageVisualPalette.inkPrimary(dark: isDark)
        let secondary = UsageVisualPalette.inkSecondary(dark: isDark)
        let tertiary = UsageVisualPalette.inkTertiary(dark: isDark)
        let hairline = UsageVisualPalette.hairline(dark: isDark)
        let accent = UsageVisualPalette.rarityColor(card.rarity, dark: isDark)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: card.iconSymbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(card.achievedToday ? accent : tertiary)
                Text(card.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("×\(card.totalTimesAchieved)")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(card.totalTimesAchieved > 0 ? (card.achievedToday ? accent : ink) : tertiary)
            }

            HStack(spacing: 6) {
                Text(card.targetLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(tertiary)
                    .lineLimit(1)
                Spacer()
                if card.currentStreakDays > 1 {
                    Text("连续 \(card.currentStreakDays) 天")
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(secondary)
                }
            }

            GeometryReader { geo in
                Rectangle()
                    .fill(hairline)
                    .frame(height: 2.5)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(card.achievedToday ? accent : ink.opacity(0.65))
                            .frame(width: max(card.progress > 0 ? 3 : 0, geo.size.width * card.progress), height: 2.5)
                    }
            }
            .frame(height: 2.5)

            HStack {
                Text(card.achievedToday ? "今日已达成" : "今日 \(TokenUsageFormatter.formatPercent01(card.progress))")
                    .font(.system(size: 9, weight: card.achievedToday ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(card.achievedToday ? accent : tertiary)
                Spacer()
                let cur = UsageVisualPalette.formatAchievementValue(card.todayValue, unitLabel: card.unitLabel, style: numberStyle)
                Text(cur)
                    .font(.system(size: 9))
                    .monospacedDigit()
                    .foregroundStyle(secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(UsageVisualPalette.surface(dark: isDark).opacity(card.achievedToday ? (isDark ? 0.85 : 1.0) : (isDark ? 0.45 : 0.65)), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(card.achievedToday ? accent.opacity(0.55) : hairline, lineWidth: card.achievedToday ? 1.0 : 0.7)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(card.title)，累计 \(card.totalTimesAchieved) 次，\(card.achievedToday ? "今日已达成" : "今日进度 \(TokenUsageFormatter.formatPercent01(card.progress))")")
    }
}

// MARK: - Lifetime Flagship Pedestal

private struct LegendaryPedestalView: View {
    let achievement: UsageAchievement
    let numberStyle: TokenNumberStyle
    let peakDay: String?
    let reduceMotion: Bool

    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let ink = UsageVisualPalette.inkPrimary(dark: isDark)
        let secondary = UsageVisualPalette.inkSecondary(dark: isDark)
        let tertiary = UsageVisualPalette.inkTertiary(dark: isDark)
        let hairline = UsageVisualPalette.hairline(dark: isDark)
        let medal = UsageVisualPalette.medalPalette(achievement.rarity, dark: isDark)

        VStack(spacing: 0) {
            Rectangle().fill(hairline).frame(height: 0.8)
            HStack(spacing: 28) {
                AchievementMedalView(
                    rarity: achievement.rarity,
                    symbol: achievement.iconSymbol,
                    isUnlocked: achievement.isUnlocked,
                    progress: achievement.progress,
                    size: 86
                )

                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Text("\(achievement.rarity.label) · \(achievement.category.label)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(medal.accent)
                            .tracking(0.6)
                        Spacer()
                        if achievement.isUnlocked, let date = achievement.unlockedAt {
                            Text("\(UsageVisualPalette.formatDateShort(date)) 达成")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(medal.accent)
                        } else {
                            Text(TokenUsageFormatter.formatPercent01(achievement.progress))
                                .font(.system(size: 15, weight: .light, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(ink)
                        }
                    }

                    Text(achievement.title)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(ink)

                    Text(achievement.flavorText)
                        .font(.system(size: 12))
                        .foregroundStyle(secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 6) {
                        GeometryReader { geo in
                            Rectangle()
                                .fill(hairline)
                                .frame(height: 3)
                                .overlay(alignment: .leading) {
                                    Rectangle()
                                        .fill(achievement.isUnlocked ? medal.accent : ink)
                                        .frame(width: max(achievement.progress > 0 ? 4 : 0, geo.size.width * achievement.progress), height: 3)
                                        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: achievement.progress)
                                }
                        }
                        .frame(height: 3)

                        HStack {
                            let cur = UsageVisualPalette.formatAchievementValue(achievement.currentValue, unitLabel: achievement.unitLabel, style: numberStyle)
                            let tgt = UsageVisualPalette.formatAchievementValue(achievement.targetValue, unitLabel: achievement.unitLabel, style: numberStyle)
                            Text("当前峰值 \(cur)  /  目标 \(tgt)")
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(secondary)
                            Spacer()
                            if achievement.isUnlocked {
                                if let peakDay {
                                    Text("纪录日 \(peakDay)")
                                        .font(.system(size: 11))
                                        .monospacedDigit()
                                        .foregroundStyle(tertiary)
                                }
                            } else {
                                let remain = max(0, achievement.targetValue - achievement.currentValue)
                                Text("还差 \(UsageVisualPalette.formatAchievementValue(remain, unitLabel: achievement.unitLabel, style: numberStyle))")
                                    .font(.system(size: 11, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(ink)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 24)
            Rectangle().fill(hairline).frame(height: 0.8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(achievement.rarity.label)勋章：\(achievement.title)，\(achievement.isUnlocked ? "已解锁" : "进度 \(TokenUsageFormatter.formatPercent01(achievement.progress))")")
    }
}

// MARK: - Frameless Gallery Cell & Popover

private struct GalleryMedalCell: View {
    let achievement: UsageAchievement
    let numberStyle: TokenNumberStyle
    let reduceMotion: Bool
    @Binding var isPopoverPresented: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let ink = UsageVisualPalette.inkPrimary(dark: isDark)
        let secondary = UsageVisualPalette.inkSecondary(dark: isDark)
        let tertiary = UsageVisualPalette.inkTertiary(dark: isDark)
        let accent = UsageVisualPalette.rarityColor(achievement.rarity, dark: isDark)

        Button {
            isPopoverPresented.toggle()
        } label: {
            VStack(spacing: 10) {
                AchievementMedalView(
                    rarity: achievement.rarity,
                    symbol: achievement.iconSymbol,
                    isUnlocked: achievement.isUnlocked,
                    progress: achievement.progress,
                    size: 64
                )
                .scaleEffect(isHovered && !reduceMotion ? 1.05 : 1.0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHovered)

                VStack(spacing: 3) {
                    Text(achievement.title)
                        .font(.system(size: 13, weight: achievement.isUnlocked ? .semibold : .regular))
                        .foregroundStyle(achievement.isUnlocked ? ink : secondary)
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        Text(achievement.rarity.label)
                            .foregroundStyle(achievement.isUnlocked ? accent : tertiary)
                        Text("·")
                            .foregroundStyle(tertiary)
                        if achievement.isUnlocked {
                            Text(achievement.unlockedAt.map(UsageVisualPalette.formatDateShort) ?? "已解锁")
                                .monospacedDigit()
                                .foregroundStyle(tertiary)
                        } else {
                            Text(TokenUsageFormatter.formatPercent01(achievement.progress))
                                .monospacedDigit()
                                .foregroundStyle(secondary)
                        }
                    }
                    .font(.system(size: 10, weight: .medium))
                }
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            AchievementPopoverContent(achievement: achievement, numberStyle: numberStyle)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(achievement.title)，\(achievement.rarity.label)，\(achievement.isUnlocked ? "已解锁" : "进度 \(TokenUsageFormatter.formatPercent01(achievement.progress))")")
        .accessibilityHint("点击查看勋章详情")
    }
}

private struct AchievementPopoverContent: View {
    let achievement: UsageAchievement
    let numberStyle: TokenNumberStyle

    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let ink = UsageVisualPalette.inkPrimary(dark: isDark)
        let secondary = UsageVisualPalette.inkSecondary(dark: isDark)
        let tertiary = UsageVisualPalette.inkTertiary(dark: isDark)
        let hairline = UsageVisualPalette.hairline(dark: isDark)
        let accent = UsageVisualPalette.rarityColor(achievement.rarity, dark: isDark)

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                AchievementMedalView(
                    rarity: achievement.rarity,
                    symbol: achievement.iconSymbol,
                    isUnlocked: achievement.isUnlocked,
                    progress: achievement.progress,
                    size: 46
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(achievement.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ink)
                    Text("\(achievement.rarity.label) · \(achievement.category.label)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(achievement.isUnlocked ? accent : tertiary)
                }
            }

            Text(achievement.flavorText)
                .font(.system(size: 12))
                .foregroundStyle(secondary)
                .fixedSize(horizontal: false, vertical: true)

            Rectangle().fill(hairline).frame(height: 0.8)

            VStack(alignment: .leading, spacing: 5) {
                let cur = UsageVisualPalette.formatAchievementValue(achievement.currentValue, unitLabel: achievement.unitLabel, style: numberStyle)
                let tgt = UsageVisualPalette.formatAchievementValue(achievement.targetValue, unitLabel: achievement.unitLabel, style: numberStyle)
                HStack {
                    Text("条件进度")
                        .font(.system(size: 11))
                        .foregroundStyle(tertiary)
                    Spacer()
                    Text("\(cur) / \(tgt)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(ink)
                }
                GeometryReader { geo in
                    Rectangle()
                        .fill(hairline)
                        .frame(height: 3)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(achievement.isUnlocked ? accent : ink)
                                .frame(width: max(achievement.progress > 0 ? 3 : 0, geo.size.width * achievement.progress), height: 3)
                        }
                }
                .frame(height: 3)
            }

            if achievement.isUnlocked, let date = achievement.unlockedAt {
                Text("达成时间：\(UsageVisualPalette.formatDateShort(date))")
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(tertiary)
            }
        }
        .padding(16)
        .frame(width: 264)
        .background(UsageVisualPalette.surface(dark: isDark))
    }
}

// MARK: - Hand-Drawn Vector Seal

struct AchievementMedalView: View {
    let rarity: AchievementRarity
    let symbol: String
    let isUnlocked: Bool
    let progress: Double
    let size: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let palette = UsageVisualPalette.medalPalette(rarity, dark: isDark)
        let ink = UsageVisualPalette.inkPrimary(dark: isDark)
        let tertiary = UsageVisualPalette.inkTertiary(dark: isDark)
        let tickCount: Int = {
            switch rarity {
            case .mythic: return 48
            case .legendary: return 36
            case .gold: return 24
            case .silver, .bronze: return 16
            }
        }()

        ZStack {
            Canvas { context, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                let radius = min(canvasSize.width, canvasSize.height) / 2 - 2

                if isUnlocked {
                    let outerWidth: CGFloat = rarity == .mythic ? max(2.0, size * 0.036) : rarity == .legendary ? max(1.6, size * 0.030) : max(1.1, size * 0.022)
                    let outerRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    context.stroke(Path(ellipseIn: outerRect), with: .color(palette.rim.opacity(0.95)), lineWidth: outerWidth)

                    // Secondary orbital ring reserved for Mythic tier
                    if rarity == .mythic {
                        let orbitR = radius * 0.915
                        let orbitRect = CGRect(x: center.x - orbitR, y: center.y - orbitR, width: orbitR * 2, height: orbitR * 2)
                        context.stroke(Path(ellipseIn: orbitRect), with: .color(palette.accent.opacity(0.60)), lineWidth: 0.7)
                    }

                    // Bezel micro-ticks
                    let tickOuter = radius * (rarity == .mythic ? 0.87 : 0.90)
                    let tickInner = radius * (rarity >= .legendary ? 0.79 : 0.83)
                    for i in 0..<tickCount {
                        let angle = (Double(i) / Double(tickCount)) * 2.0 * .pi - .pi / 2
                        let p1 = CGPoint(x: center.x + cos(angle) * tickInner, y: center.y + sin(angle) * tickInner)
                        let p2 = CGPoint(x: center.x + cos(angle) * tickOuter, y: center.y + sin(angle) * tickOuter)
                        var tick = Path()
                        tick.move(to: p1)
                        tick.addLine(to: p2)
                        let major = i % max(1, tickCount / 4) == 0
                        context.stroke(tick, with: .color(palette.rim.opacity(major ? 0.82 : 0.34)), lineWidth: major ? 1.1 : 0.6)
                    }

                    // Satin metallic face disc
                    let faceRadius = radius * 0.74
                    let faceRect = CGRect(x: center.x - faceRadius, y: center.y - faceRadius, width: faceRadius * 2, height: faceRadius * 2)
                    let facePath = Path(ellipseIn: faceRect)
                    context.fill(
                        facePath,
                        with: .linearGradient(
                            Gradient(colors: [palette.faceTop, palette.faceBottom]),
                            startPoint: CGPoint(x: faceRect.minX, y: faceRect.minY),
                            endPoint: CGPoint(x: faceRect.maxX, y: faceRect.maxY)
                        )
                    )

                    // Subtle diagonal specular sheen strictly on the medal face
                    context.drawLayer { layer in
                        layer.clip(to: facePath)
                        var sheen = Path()
                        sheen.move(to: CGPoint(x: faceRect.minX - faceRadius * 0.2, y: faceRect.midY))
                        sheen.addLine(to: CGPoint(x: faceRect.midX, y: faceRect.minY - faceRadius * 0.2))
                        sheen.addLine(to: CGPoint(x: faceRect.maxX * 0.92, y: faceRect.minY + faceRadius * 0.22))
                        sheen.addLine(to: CGPoint(x: faceRect.minX + faceRadius * 0.22, y: faceRect.maxY * 0.92))
                        sheen.closeSubpath()
                        layer.fill(sheen, with: .color(.white.opacity(rarity >= .legendary ? 0.12 : 0.16)))
                    }

                    // Inner engraving hairline ring
                    let innerRadius = faceRadius * 0.84
                    let innerRect = CGRect(x: center.x - innerRadius, y: center.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2)
                    context.stroke(Path(ellipseIn: innerRect), with: .color(palette.accent.opacity(0.55)), lineWidth: 0.75)
                } else {
                    let outerRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    context.stroke(
                        Path(ellipseIn: outerRect),
                        with: .color(tertiary.opacity(0.45)),
                        style: StrokeStyle(lineWidth: 1.0, dash: [3, 3.5])
                    )

                    let arcRadius = radius * 0.84
                    if progress > 0.001 {
                        var arc = Path()
                        arc.addArc(
                            center: center,
                            radius: arcRadius,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(-90 + 360 * min(1, max(0, progress))),
                            clockwise: false
                        )
                        context.stroke(arc, with: .color(ink.opacity(0.78)), style: StrokeStyle(lineWidth: max(1.6, size * 0.028), lineCap: .round))
                    }

                    let innerRadius = radius * 0.68
                    let innerRect = CGRect(x: center.x - innerRadius, y: center.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2)
                    context.stroke(Path(ellipseIn: innerRect), with: .color(tertiary.opacity(0.22)), lineWidth: 0.6)
                }
            }

            Image(systemName: symbol)
                .font(.system(size: size * 0.27, weight: isUnlocked ? .semibold : .light))
                .foregroundStyle(isUnlocked ? palette.ink : tertiary.opacity(0.72))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

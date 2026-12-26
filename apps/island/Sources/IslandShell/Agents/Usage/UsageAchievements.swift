import Foundation

/// Per-day summary passed into the achievement, daily-card, and quest engine.
/// Derived strictly from aggregated token counts and timestamps — zero personal content.
public struct DayAchievementSummary: Equatable, Sendable {
    public var day: String
    public var date: Date
    public var totalTokens: Int64
    public var inputTokens: Int64
    public var billableInputTokens: Int64
    public var outputTokens: Int64
    public var cacheReadTokens: Int64
    public var cacheWriteTokens: Int64
    public var reasoningTokens: Int64
    public var cacheHitRate: Double
    public var pricedUSD: Double
    public var cacheSavedUSD: Double
    public var distinctModelCount: Int
    public var distinctProviderCount: Int
    public var lateNightTokens: Int64     // 00:00-04:59 exact hours only
    public var earlyMorningTokens: Int64  // 05:00-08:59 exact hours only
    public var isWeekend: Bool

    public init(
        day: String,
        date: Date,
        totalTokens: Int64 = 0,
        inputTokens: Int64 = 0,
        billableInputTokens: Int64 = 0,
        outputTokens: Int64 = 0,
        cacheReadTokens: Int64 = 0,
        cacheWriteTokens: Int64 = 0,
        reasoningTokens: Int64 = 0,
        cacheHitRate: Double = 0,
        pricedUSD: Double = 0,
        cacheSavedUSD: Double = 0,
        distinctModelCount: Int = 0,
        distinctProviderCount: Int = 0,
        lateNightTokens: Int64 = 0,
        earlyMorningTokens: Int64 = 0,
        isWeekend: Bool = false
    ) {
        self.day = day
        self.date = date
        self.totalTokens = max(0, totalTokens)
        self.inputTokens = max(0, inputTokens)
        self.billableInputTokens = max(0, billableInputTokens)
        self.outputTokens = max(0, outputTokens)
        self.cacheReadTokens = max(0, cacheReadTokens)
        self.cacheWriteTokens = max(0, cacheWriteTokens)
        self.reasoningTokens = max(0, reasoningTokens)
        self.cacheHitRate = cacheHitRate.isFinite ? min(1, max(0, cacheHitRate)) : 0
        self.pricedUSD = pricedUSD.isFinite ? max(0, pricedUSD) : 0
        self.cacheSavedUSD = cacheSavedUSD.isFinite ? max(0, cacheSavedUSD) : 0
        self.distinctModelCount = max(0, distinctModelCount)
        self.distinctProviderCount = max(0, distinctProviderCount)
        self.lateNightTokens = max(0, lateNightTokens)
        self.earlyMorningTokens = max(0, earlyMorningTokens)
        self.isWeekend = isWeekend
    }
}

/// Inputs computed purely from aggregated usage counts (no prompts or personal identifiers).
public struct UsageAchievementMetrics: Equatable, Sendable {
    public var peakDayTokens: Int64
    public var peakDayUSD: Double
    public var peakDayOutputTokens: Int64
    public var peakDayCacheReadTokens: Int64
    public var peakDayModelCount: Int
    public var peakDayProviderCount: Int
    public var totalTokens: Int64
    public var totalOutputTokens: Int64
    public var totalReasoningTokens: Int64
    public var totalUSD: Double
    public var longestStreakDays: Int
    public var distinctModelCount: Int
    public var distinctProviderCount: Int
    public var cacheSavedUSD: Double
    public var cacheHitRate: Double
    public var billableInputTokens: Int64
    public var lateNightTokens: Int64
    public var earlyMorningTokens: Int64
    public var weekendTokens: Int64
    public var longestWeekendStreak: Int
    public var maxActiveDaysInMonth: Int
    public var daysOver100M: Int
    public var hasHighEfficiencyDay: Bool  // >=95% cache hit & >=1M tokens

    public init(
        peakDayTokens: Int64 = 0,
        peakDayUSD: Double = 0,
        peakDayOutputTokens: Int64 = 0,
        peakDayCacheReadTokens: Int64 = 0,
        peakDayModelCount: Int = 0,
        peakDayProviderCount: Int = 0,
        totalTokens: Int64 = 0,
        totalOutputTokens: Int64 = 0,
        totalReasoningTokens: Int64 = 0,
        totalUSD: Double = 0,
        longestStreakDays: Int = 0,
        distinctModelCount: Int = 0,
        distinctProviderCount: Int = 0,
        cacheSavedUSD: Double = 0,
        cacheHitRate: Double = 0,
        billableInputTokens: Int64 = 0,
        lateNightTokens: Int64 = 0,
        earlyMorningTokens: Int64 = 0,
        weekendTokens: Int64 = 0,
        longestWeekendStreak: Int = 0,
        maxActiveDaysInMonth: Int = 0,
        daysOver100M: Int = 0,
        hasHighEfficiencyDay: Bool = false
    ) {
        self.peakDayTokens = max(0, peakDayTokens)
        self.peakDayUSD = peakDayUSD.isFinite ? max(0, peakDayUSD) : 0
        self.peakDayOutputTokens = max(0, peakDayOutputTokens)
        self.peakDayCacheReadTokens = max(0, peakDayCacheReadTokens)
        self.peakDayModelCount = max(0, peakDayModelCount)
        self.peakDayProviderCount = max(0, peakDayProviderCount)
        self.totalTokens = max(0, totalTokens)
        self.totalOutputTokens = max(0, totalOutputTokens)
        self.totalReasoningTokens = max(0, totalReasoningTokens)
        self.totalUSD = totalUSD.isFinite ? max(0, totalUSD) : 0
        self.longestStreakDays = max(0, longestStreakDays)
        self.distinctModelCount = max(0, distinctModelCount)
        self.distinctProviderCount = max(0, distinctProviderCount)
        self.cacheSavedUSD = cacheSavedUSD.isFinite ? max(0, cacheSavedUSD) : 0
        self.cacheHitRate = cacheHitRate.isFinite ? min(1, max(0, cacheHitRate)) : 0
        self.billableInputTokens = max(0, billableInputTokens)
        self.lateNightTokens = max(0, lateNightTokens)
        self.earlyMorningTokens = max(0, earlyMorningTokens)
        self.weekendTokens = max(0, weekendTokens)
        self.longestWeekendStreak = max(0, longestWeekendStreak)
        self.maxActiveDaysInMonth = max(0, maxActiveDaysInMonth)
        self.daysOver100M = max(0, daysOver100M)
        self.hasHighEfficiencyDay = hasHighEfficiencyDay
    }
}

public struct UsageAchievementDefinition: Sendable {
    public let id: String
    public let title: String
    public let flavorText: String
    public let category: AchievementCategory
    public let rarity: AchievementRarity
    public let targetValue: Double
    public let unitLabel: String
    public let isFeatured: Bool
    public let iconSymbol: String
    public let metricValue: @Sendable (UsageAchievementMetrics) -> Double
    public let customUnlockCheck: (@Sendable (UsageAchievementMetrics) -> Bool)?

    public init(
        id: String,
        title: String,
        flavorText: String,
        category: AchievementCategory,
        rarity: AchievementRarity,
        targetValue: Double,
        unitLabel: String,
        isFeatured: Bool = false,
        iconSymbol: String,
        metricValue: @escaping @Sendable (UsageAchievementMetrics) -> Double,
        customUnlockCheck: (@Sendable (UsageAchievementMetrics) -> Bool)? = nil
    ) {
        self.id = id
        self.title = title
        self.flavorText = flavorText
        self.category = category
        self.rarity = rarity
        self.targetValue = targetValue
        self.unitLabel = unitLabel
        self.isFeatured = isFeatured
        self.iconSymbol = iconSymbol
        self.metricValue = metricValue
        self.customUnlockCheck = customUnlockCheck
    }
}

public struct DailyAchievementDefinition: Sendable {
    public let id: String
    public let title: String
    public let description: String
    public let rarity: AchievementRarity
    public let iconSymbol: String
    public let targetLabel: String
    public let targetValue: Double
    public let unitLabel: String
    public let valueForDay: @Sendable (DayAchievementSummary) -> Double
    public let checkDay: @Sendable (DayAchievementSummary) -> Bool
}

public struct UsageAchievementEvaluationResult: Sendable {
    public let achievements: [UsageAchievement]
    public let newlyUnlockedIDs: [String]
    public let todayNewlyUnlockedLifetime: [UsageAchievement]
    public let dailyAchievements: [DailyAchievementCard]
    public let dailyQuests: [DailyQuestItem]
    public let pendingAlerts: [UsageAchievementAlert]
}

/// Persisted achievement unlock & notification-baseline registry stored locally at 0600 permissions.
/// Holds only achievement IDs, date tags, and unlock ISO timestamps — zero usage text or identifiers.
public struct UsageAchievementStore: Sendable {
    public struct State: Codable, Equatable, Sendable {
        public var unlockedAtByID: [String: Date]
        public var baselineInitialized: Bool
        public var notifiedLifetimeIDs: Set<String>
        /// Format: "dailyID|YYYY-MM-DD" or "slam|YYYY-MM-DD", pruned to recent 14 days.
        public var notifiedDailyKeys: Set<String>

        public init(
            unlockedAtByID: [String: Date] = [:],
            baselineInitialized: Bool = false,
            notifiedLifetimeIDs: Set<String> = [],
            notifiedDailyKeys: Set<String> = []
        ) {
            self.unlockedAtByID = unlockedAtByID
            self.baselineInitialized = baselineInitialized
            self.notifiedLifetimeIDs = notifiedLifetimeIDs
            self.notifiedDailyKeys = notifiedDailyKeys
        }

        enum CodingKeys: String, CodingKey {
            case unlockedAtByID, baselineInitialized, notifiedLifetimeIDs, notifiedDailyKeys
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.unlockedAtByID = try c.decodeIfPresent([String: Date].self, forKey: .unlockedAtByID) ?? [:]
            self.baselineInitialized = try c.decodeIfPresent(Bool.self, forKey: .baselineInitialized) ?? false
            self.notifiedLifetimeIDs = try c.decodeIfPresent(Set<String>.self, forKey: .notifiedLifetimeIDs) ?? []
            self.notifiedDailyKeys = try c.decodeIfPresent(Set<String>.self, forKey: .notifiedDailyKeys) ?? []
        }
    }

    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            self.fileURL = home
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
                .appendingPathComponent("FeishuIsland", isDirectory: true)
                .appendingPathComponent("usage-achievements-v1.json", isDirectory: false)
        }
    }

    // MARK: - 68 Lifetime Achievements (Wide Ladder: Bronze -> Silver -> Gold -> Legendary -> Mythic)

    public static let definitions: [UsageAchievementDefinition] = [
        // 1. Daily Peak Ladder (9)
        .init(id: "daily_1m", title: "破冰百万", flavorText: "单日烧掉 100 万 Token，算力发动机正式点火。", category: .dailyPeak, rarity: .bronze, targetValue: 1_000_000, unitLabel: "Token", iconSymbol: "flame", metricValue: { Double($0.peakDayTokens) }),
        .init(id: "daily_10m", title: "千万俱乐部", flavorText: "一天 1000 万 Token，已经能写出一部小号百科。", category: .dailyPeak, rarity: .bronze, targetValue: 10_000_000, unitLabel: "Token", iconSymbol: "bolt", metricValue: { Double($0.peakDayTokens) }),
        .init(id: "daily_50m", title: "半亿脉冲", flavorText: "单日 5000 万 Token，思路比风扇转得还快。", category: .dailyPeak, rarity: .silver, targetValue: 50_000_000, unitLabel: "Token", iconSymbol: "waveform.path.ecg", metricValue: { Double($0.peakDayTokens) }),
        .init(id: "daily_100m", title: "破亿狂飙", flavorText: "单日跨过 1 亿 Token，今日机房 VIP 座位已留。", category: .dailyPeak, rarity: .silver, targetValue: 100_000_000, unitLabel: "Token", isFeatured: true, iconSymbol: "bolt.circle", metricValue: { Double($0.peakDayTokens) }),
        .init(id: "daily_500m", title: "五亿风暴", flavorText: "单日 5 亿 Token，离传说只剩最后一次加速。", category: .dailyPeak, rarity: .gold, targetValue: 500_000_000, unitLabel: "Token", isFeatured: true, iconSymbol: "hurricane", metricValue: { Double($0.peakDayTokens) }),
        .init(id: "daily_1b", title: "单日十亿神话", flavorText: "一天 10 亿 Token！终极成就达成，请允许云端起立鼓掌。", category: .dailyPeak, rarity: .legendary, targetValue: 1_000_000_000, unitLabel: "Token", isFeatured: true, iconSymbol: "crown.fill", metricValue: { Double($0.peakDayTokens) }),
        .init(id: "daily_2b", title: "二十亿纪元", flavorText: "单日 20 亿 Token，十亿只是你的起跑线。", category: .dailyPeak, rarity: .legendary, targetValue: 2_000_000_000, unitLabel: "Token", iconSymbol: "bolt.shield.fill", metricValue: { Double($0.peakDayTokens) }),
        .init(id: "daily_5b", title: "五十亿超新星", flavorText: "单日 50 亿 Token，一整座团队的周吞吐被你装进一天。", category: .dailyPeak, rarity: .mythic, targetValue: 5_000_000_000, unitLabel: "Token", iconSymbol: "star.leadinghalf.filled", metricValue: { Double($0.peakDayTokens) }),
        .init(id: "daily_10b", title: "百亿日冕", flavorText: "单日 100 亿 Token，神话之上的孤峰。", category: .dailyPeak, rarity: .mythic, targetValue: 10_000_000_000, unitLabel: "Token", isFeatured: true, iconSymbol: "sun.max.circle.fill", metricValue: { Double($0.peakDayTokens) }),

        // 2. Cumulative Milestones (8)
        .init(id: "total_100m", title: "累计破亿", flavorText: "细流汇成江河，累计已跨过 1 亿 Token。", category: .cumulative, rarity: .bronze, targetValue: 100_000_000, unitLabel: "Token", iconSymbol: "chart.line.uptrend.xyaxis", metricValue: { Double($0.totalTokens) }),
        .init(id: "total_1b", title: "十亿里程碑", flavorText: "累计 10 亿 Token，你和 AI 已经是老搭档了。", category: .cumulative, rarity: .silver, targetValue: 1_000_000_000, unitLabel: "Token", iconSymbol: "sparkles", metricValue: { Double($0.totalTokens) }),
        .init(id: "total_5b", title: "五十亿舰队", flavorText: "累计 50 亿 Token，知识密度正在指数级膨胀。", category: .cumulative, rarity: .silver, targetValue: 5_000_000_000, unitLabel: "Token", iconSymbol: "paperplane.fill", metricValue: { Double($0.totalTokens) }),
        .init(id: "total_10b", title: "百亿星海", flavorText: "累计 100 亿 Token，这段对话连起来能绕赤道好几圈。", category: .cumulative, rarity: .gold, targetValue: 10_000_000_000, unitLabel: "Token", isFeatured: true, iconSymbol: "globe.asia.australia.fill", metricValue: { Double($0.totalTokens) }),
        .init(id: "total_50b", title: "五百亿档案", flavorText: "累计 500 亿 Token，你的思路早已有自己的引力学。", category: .cumulative, rarity: .gold, targetValue: 50_000_000_000, unitLabel: "Token", iconSymbol: "books.vertical.fill", metricValue: { Double($0.totalTokens) }),
        .init(id: "total_100b", title: "千亿传奇", flavorText: "累计 1000 亿 Token，拥有一座只属于你的思想图书馆。", category: .cumulative, rarity: .legendary, targetValue: 100_000_000_000, unitLabel: "Token", isFeatured: true, iconSymbol: "building.columns.fill", metricValue: { Double($0.totalTokens) }),
        .init(id: "total_500b", title: "半万亿星门", flavorText: "累计 5000 亿 Token，跨入个人算力史诗时代。", category: .cumulative, rarity: .mythic, targetValue: 500_000_000_000, unitLabel: "Token", iconSymbol: "circle.hexagongrid.fill", metricValue: { Double($0.totalTokens) }),
        .init(id: "total_1t", title: "万亿终局", flavorText: "累计 1 万亿 Token，无需多言，请收下这座方尖碑。", category: .cumulative, rarity: .mythic, targetValue: 1_000_000_000_000, unitLabel: "Token", isFeatured: true, iconSymbol: "atom", metricValue: { Double($0.totalTokens) }),

        // 3. Streaks (8)
        .init(id: "streak_3", title: "三日不停", flavorText: "连续 3 天并肩推进，手感刚好。", category: .streak, rarity: .bronze, targetValue: 3, unitLabel: "天", iconSymbol: "calendar", metricValue: { Double($0.longestStreakDays) }),
        .init(id: "streak_7", title: "七日全勤", flavorText: "一整周每天都在输出，节拍稳如钟摆。", category: .streak, rarity: .bronze, targetValue: 7, unitLabel: "天", iconSymbol: "calendar.badge.checkmark", metricValue: { Double($0.longestStreakDays) }),
        .init(id: "streak_14", title: "双周恒心", flavorText: "连续 14 天不断线，习惯已经替你省下意志力。", category: .streak, rarity: .silver, targetValue: 14, unitLabel: "天", iconSymbol: "clock.arrow.circlepath", metricValue: { Double($0.longestStreakDays) }),
        .init(id: "streak_30", title: "月度铁人", flavorText: "连续 30 天打卡不中断，执行力拉满。", category: .streak, rarity: .silver, targetValue: 30, unitLabel: "天", isFeatured: true, iconSymbol: "trophy.fill", metricValue: { Double($0.longestStreakDays) }),
        .init(id: "streak_60", title: "双月远征", flavorText: "连续 60 天稳步前行，复利开始肉眼可见。", category: .streak, rarity: .gold, targetValue: 60, unitLabel: "天", iconSymbol: "figure.run", metricValue: { Double($0.longestStreakDays) }),
        .init(id: "streak_100", title: "百日筑基", flavorText: "连续 100 天和模型共事，自律已经写进肌肉记忆。", category: .streak, rarity: .gold, targetValue: 100, unitLabel: "天", iconSymbol: "rosette", metricValue: { Double($0.longestStreakDays) }),
        .init(id: "streak_180", title: "半年守望", flavorText: "180 天零断档，季节更替而节奏不减。", category: .streak, rarity: .legendary, targetValue: 180, unitLabel: "天", iconSymbol: "infinity", metricValue: { Double($0.longestStreakDays) }),
        .init(id: "streak_365", title: "周年长青", flavorText: "连续 365 天每一天都在思考与创造，真正的大师节奏。", category: .streak, rarity: .mythic, targetValue: 365, unitLabel: "天", iconSymbol: "crown", metricValue: { Double($0.longestStreakDays) }),

        // 4. Multi-Model & Provider Explorer (9)
        .init(id: "day_models_3", title: "同日三模", flavorText: "同一天调度 3 款模型各司其职。", category: .explorer, rarity: .silver, targetValue: 3, unitLabel: "个模型", iconSymbol: "square.grid.2x2", metricValue: { Double($0.peakDayModelCount) }),
        .init(id: "day_models_5", title: "同日五重奏", flavorText: "同一天并行驾驭 5 款模型，乐队指挥不过如此。", category: .explorer, rarity: .gold, targetValue: 5, unitLabel: "个模型", iconSymbol: "slider.horizontal.3", metricValue: { Double($0.peakDayModelCount) }),
        .init(id: "day_models_8", title: "同日八仙过海", flavorText: "一天之内调动 8 款模型，全能工作流实锤。", category: .explorer, rarity: .legendary, targetValue: 8, unitLabel: "个模型", iconSymbol: "network", metricValue: { Double($0.peakDayModelCount) }),
        .init(id: "models_3", title: "三家尝鲜", flavorText: "累计解锁 3 款不同模型，懂得搭配才更省心。", category: .explorer, rarity: .bronze, targetValue: 3, unitLabel: "个模型", iconSymbol: "square.stack.3d.up", metricValue: { Double($0.distinctModelCount) }),
        .init(id: "models_5", title: "五模调度", flavorText: "累计驾驭 5 款模型，活儿派给最拿手的一位。", category: .explorer, rarity: .bronze, targetValue: 5, unitLabel: "个模型", iconSymbol: "rectangle.3.group", metricValue: { Double($0.distinctModelCount) }),
        .init(id: "models_8", title: "全栈指挥官", flavorText: "累计 8 款模型尽在掌握，品鉴家实至名归。", category: .explorer, rarity: .silver, targetValue: 8, unitLabel: "个模型", iconSymbol: "cpu", metricValue: { Double($0.distinctModelCount) }),
        .init(id: "models_12", title: "十二星宿", flavorText: "累计体验 12 款模型，视野足够开阔。", category: .explorer, rarity: .gold, targetValue: 12, unitLabel: "个模型", iconSymbol: "sparkles.rectangle.stack", metricValue: { Double($0.distinctModelCount) }),
        .init(id: "models_20", title: "模型博物家", flavorText: "累计 20 款模型，亲手试过半壁江山。", category: .explorer, rarity: .legendary, targetValue: 20, unitLabel: "个模型", iconSymbol: "cpu.fill", metricValue: { Double($0.distinctModelCount) }),
        .init(id: "providers_5", title: "五厂通吃", flavorText: "横跨 5 家以上大模型厂商，不把鸡蛋放一个篮子。", category: .explorer, rarity: .gold, targetValue: 5, unitLabel: "家厂商", iconSymbol: "globe", metricValue: { Double($0.distinctProviderCount) }),

        // 5. Cache Master (11)
        .init(id: "cache_save_1", title: "省钱小能手", flavorText: "靠 Prompt Cache 省下第一笔 $1。", category: .cacheMaster, rarity: .bronze, targetValue: 1, unitLabel: "USD", iconSymbol: "leaf", metricValue: { $0.cacheSavedUSD }),
        .init(id: "cache_save_10", title: "缓存管家", flavorText: "缓存帮你省下 $10，够喝一杯好咖啡。", category: .cacheMaster, rarity: .bronze, targetValue: 10, unitLabel: "USD", iconSymbol: "dollarsign.circle", metricValue: { $0.cacheSavedUSD }),
        .init(id: "cache_save_100", title: "缓存省钱大师", flavorText: "累计省下 $100，上下文复用玩出了财务艺术。", category: .cacheMaster, rarity: .silver, targetValue: 100, unitLabel: "USD", iconSymbol: "banknote", metricValue: { $0.cacheSavedUSD }),
        .init(id: "cache_save_1k", title: "千刀精算", flavorText: "累计靠缓存省下 $1,000，这钱省得真痛快。", category: .cacheMaster, rarity: .gold, targetValue: 1_000, unitLabel: "USD", iconSymbol: "banknote.fill", metricValue: { $0.cacheSavedUSD }),
        .init(id: "cache_save_10k", title: "万刀护城河", flavorText: "累计省下 $10,000，缓存经济学天花板。", category: .cacheMaster, rarity: .legendary, targetValue: 10_000, unitLabel: "USD", iconSymbol: "shield.lefthalf.filled", metricValue: { $0.cacheSavedUSD }),
        .init(id: "cache_save_50k", title: "五万刀神话", flavorText: "累计靠缓存省下 $50,000，几乎抵得上一台工作站集群。", category: .cacheMaster, rarity: .mythic, targetValue: 50_000, unitLabel: "USD", iconSymbol: "diamond.circle.fill", metricValue: { $0.cacheSavedUSD }),
        .init(id: "cache_rate_70", title: "高命中狙击手", flavorText: "千万级输入中保持 ≥ 70% 缓存命中率。", category: .cacheMaster, rarity: .silver, targetValue: 70, unitLabel: "%", iconSymbol: "scope", metricValue: { $0.billableInputTokens >= 10_000_000 ? $0.cacheHitRate * 100 : min(69, $0.cacheHitRate * 100 * (Double($0.billableInputTokens) / 10_000_000)) }, customUnlockCheck: { $0.billableInputTokens >= 10_000_000 && $0.cacheHitRate >= 0.70 }),
        .init(id: "cache_rate_90", title: "九成黄金命中", flavorText: "千万级输入中保持 ≥ 90% 缓存命中率，教科书级上下文。", category: .cacheMaster, rarity: .legendary, targetValue: 90, unitLabel: "%", iconSymbol: "target", metricValue: { $0.billableInputTokens >= 10_000_000 ? $0.cacheHitRate * 100 : min(89, $0.cacheHitRate * 100 * (Double($0.billableInputTokens) / 10_000_000)) }, customUnlockCheck: { $0.billableInputTokens >= 10_000_000 && $0.cacheHitRate >= 0.90 }),
        .init(id: "cache_rate_95", title: "零冗余宗师", flavorText: "千万级输入中保持 ≥ 95% 缓存命中率，每一份上下文都榨干。", category: .cacheMaster, rarity: .mythic, targetValue: 95, unitLabel: "%", iconSymbol: "seal.fill", metricValue: { $0.billableInputTokens >= 10_000_000 ? $0.cacheHitRate * 100 : min(94, $0.cacheHitRate * 100 * (Double($0.billableInputTokens) / 10_000_000)) }, customUnlockCheck: { $0.billableInputTokens >= 10_000_000 && $0.cacheHitRate >= 0.95 }),
        .init(id: "day_cache_500m", title: "单日五亿缓存", flavorText: "一天之内从缓存命中 5 亿 Token，复用之王。", category: .cacheMaster, rarity: .gold, targetValue: 500_000_000, unitLabel: "Token", iconSymbol: "externaldrive.fill", metricValue: { Double($0.peakDayCacheReadTokens) }),
        .init(id: "day_cache_1b", title: "单日十亿缓存", flavorText: "单日缓存读取突破 10 亿 Token，闪电般的重复利用。", category: .cacheMaster, rarity: .legendary, targetValue: 1_000_000_000, unitLabel: "Token", iconSymbol: "bolt.horizontal.circle.fill", metricValue: { Double($0.peakDayCacheReadTokens) }),

        // 6. Schedule (7)
        .init(id: "night_owl", title: "凌晨守夜人", flavorText: "00:00–04:59 累计 100 万 Token，夜深人静灵感最吵。", category: .schedule, rarity: .bronze, targetValue: 1_000_000, unitLabel: "Token", iconSymbol: "moon.stars", metricValue: { Double($0.lateNightTokens) }),
        .init(id: "night_owl_10m", title: "子夜诗人", flavorText: "凌晨累计 1000 万 Token，记得偶尔早点睡。", category: .schedule, rarity: .silver, targetValue: 10_000_000, unitLabel: "Token", iconSymbol: "moon.stars.fill", metricValue: { Double($0.lateNightTokens) }),
        .init(id: "night_owl_100m", title: "银河不眠者", flavorText: "凌晨累计 1 亿 Token，月亮都认识你的提示词节奏。", category: .schedule, rarity: .gold, targetValue: 100_000_000, unitLabel: "Token", iconSymbol: "moon.circle.fill", metricValue: { Double($0.lateNightTokens) }),
        .init(id: "early_bird", title: "清晨第一缕", flavorText: "05:00–08:59 累计 100 万 Token，早起的人先抢占灵感。", category: .schedule, rarity: .silver, targetValue: 1_000_000, unitLabel: "Token", iconSymbol: "sunrise.fill", metricValue: { Double($0.earlyMorningTokens) }),
        .init(id: "weekend_warrior", title: "周末肝帝", flavorText: "周末累计 1000 万 Token，别人在补觉你在点技能树。", category: .schedule, rarity: .bronze, targetValue: 10_000_000, unitLabel: "Token", iconSymbol: "cup.and.saucer.fill", metricValue: { Double($0.weekendTokens) }),
        .init(id: "weekend_100m", title: "周末建筑师", flavorText: "周末累计 1 亿 Token，你的周末比工作日还高产。", category: .schedule, rarity: .silver, targetValue: 100_000_000, unitLabel: "Token", iconSymbol: "hammer.fill", metricValue: { Double($0.weekendTokens) }),
        .init(id: "month_full_28", title: "月度满勤", flavorText: "单个自然月内活跃 ≥ 28 天，稳如磐石。", category: .schedule, rarity: .legendary, targetValue: 28, unitLabel: "天", iconSymbol: "checkmark.seal.fill", metricValue: { Double($0.maxActiveDaysInMonth) }),

        // 7. Spending USD (8)
        .init(id: "spend_day_10", title: "日耗十刀", flavorText: "单日换算账单突破 $10，算力火力全开。", category: .spending, rarity: .bronze, targetValue: 10, unitLabel: "USD", iconSymbol: "creditcard", metricValue: { $0.peakDayUSD }),
        .init(id: "spend_day_100", title: "百刀日冲", flavorText: "单日换算账单突破 $100，高光时刻值得留档。", category: .spending, rarity: .gold, targetValue: 100, unitLabel: "USD", iconSymbol: "flame.fill", metricValue: { $0.peakDayUSD }),
        .init(id: "spend_day_500", title: "五百刀决战", flavorText: "单日换算价值突破 $500，这一天大概改变了一件事。", category: .spending, rarity: .legendary, targetValue: 500, unitLabel: "USD", iconSymbol: "star.circle.fill", metricValue: { $0.peakDayUSD }),
        .init(id: "spend_day_1000", title: "千刀核爆", flavorText: "单日换算价值突破 $1,000，小型研发部级别的吞吐。", category: .spending, rarity: .mythic, targetValue: 1_000, unitLabel: "USD", iconSymbol: "burst.fill", metricValue: { $0.peakDayUSD }),
        .init(id: "spend_total_100", title: "百刀常客", flavorText: "累计换算价值 $100，省下的时间早值回票价。", category: .spending, rarity: .bronze, targetValue: 100, unitLabel: "USD", iconSymbol: "seal", metricValue: { $0.totalUSD }),
        .init(id: "spend_total_1k", title: "千刀领主", flavorText: "累计换算价值 $1,000，真正把 AI 当主力生产力。", category: .spending, rarity: .silver, targetValue: 1_000, unitLabel: "USD", iconSymbol: "diamond", metricValue: { $0.totalUSD }),
        .init(id: "spend_total_10k", title: "万刀指挥官", flavorText: "累计换算价值 $10,000，一人成军。", category: .spending, rarity: .gold, targetValue: 10_000, unitLabel: "USD", iconSymbol: "diamond.fill", metricValue: { $0.totalUSD }),
        .init(id: "spend_total_100k", title: "十万刀传说", flavorText: "累计换算价值 $100,000，站在个人算力金字塔尖。", category: .spending, rarity: .mythic, targetValue: 100_000, unitLabel: "USD", iconSymbol: "laurel.leading", metricValue: { $0.totalUSD }),

        // 8. Output & Reasoning (6)
        .init(id: "out_total_10m", title: "千万输出", flavorText: "累计生成 1000 万输出 Token，足足几百本薄书。", category: .output, rarity: .bronze, targetValue: 10_000_000, unitLabel: "Token", iconSymbol: "text.alignleft", metricValue: { Double($0.totalOutputTokens) }),
        .init(id: "out_total_100m", title: "亿字工坊", flavorText: "累计生成 1 亿输出 Token，个人内容引擎成型。", category: .output, rarity: .silver, targetValue: 100_000_000, unitLabel: "Token", iconSymbol: "doc.text.fill", metricValue: { Double($0.totalOutputTokens) }),
        .init(id: "out_total_1b", title: "十亿笔耕", flavorText: "累计生成 10 亿输出 Token，产量堪比微型出版社。", category: .output, rarity: .legendary, targetValue: 1_000_000_000, unitLabel: "Token", iconSymbol: "books.vertical", metricValue: { Double($0.totalOutputTokens) }),
        .init(id: "out_day_5m", title: "日产五百万", flavorText: "单日输出突破 500 万 Token，灵感如泉涌。", category: .output, rarity: .silver, targetValue: 5_000_000, unitLabel: "Token", iconSymbol: "square.and.pencil", metricValue: { Double($0.peakDayOutputTokens) }),
        .init(id: "out_day_20m", title: "日产两千万", flavorText: "单日输出突破 2000 万 Token，高密度创作爆表。", category: .output, rarity: .gold, targetValue: 20_000_000, unitLabel: "Token", iconSymbol: "pencil.and.outline", metricValue: { Double($0.peakDayOutputTokens) }),
        .init(id: "reasoning_10m", title: "深度思考者", flavorText: "累计推理 Token 突破 1000 万，让模型先想透再动笔。", category: .output, rarity: .gold, targetValue: 10_000_000, unitLabel: "Token", iconSymbol: "brain.head.profile", metricValue: { Double($0.totalReasoningTokens) }),

        // 9. Hidden Easter Eggs (4)
        .init(id: "egg_clean_day", title: "极致复用日", flavorText: "彩蛋：单日 ≥ 100 万 Token 且缓存命中 ≥ 95%。", category: .easterEgg, rarity: .gold, targetValue: 1, unitLabel: "次", iconSymbol: "wand.and.stars", metricValue: { $0.hasHighEfficiencyDay ? 1 : 0 }, customUnlockCheck: { $0.hasHighEfficiencyDay }),
        .init(id: "egg_polyglot_day", title: "四方联军", flavorText: "彩蛋：同一天同时调动 ≥ 4 家厂商的模型协同。", category: .easterEgg, rarity: .gold, targetValue: 4, unitLabel: "家厂商", iconSymbol: "point.3.connected.trianglepath.dotted", metricValue: { Double($0.peakDayProviderCount) }),
        .init(id: "egg_weekend_streak_4", title: "四季周末", flavorText: "彩蛋：连续 4 个周末都在稳步推进事情。", category: .easterEgg, rarity: .silver, targetValue: 4, unitLabel: "周末", iconSymbol: "sun.and.horizon.fill", metricValue: { Double($0.longestWeekendStreak) }),
        .init(id: "egg_100m_7days", title: "七度破亿", flavorText: "彩蛋：历史上有 ≥ 7 天达成单日 1 亿 Token。", category: .easterEgg, rarity: .legendary, targetValue: 7, unitLabel: "天", iconSymbol: "sparkles.tv", metricValue: { Double($0.daysOver100M) })
    ]

    // MARK: - 10 Repeatable Daily Achievement Cards (with real ×N multiplier)

    public static let dailyDefinitions: [DailyAchievementDefinition] = [
        .init(id: "dc_10m", title: "今日破千万", description: "单日总消耗 ≥ 1000 万 Token", rarity: .bronze, iconSymbol: "bolt", targetLabel: "≥ 1000 万", targetValue: 10_000_000, unitLabel: "Token", valueForDay: { Double($0.totalTokens) }, checkDay: { $0.totalTokens >= 10_000_000 }),
        .init(id: "dc_100m", title: "今日破亿", description: "单日总消耗 ≥ 1 亿 Token", rarity: .silver, iconSymbol: "bolt.circle", targetLabel: "≥ 1 亿", targetValue: 100_000_000, unitLabel: "Token", valueForDay: { Double($0.totalTokens) }, checkDay: { $0.totalTokens >= 100_000_000 }),
        .init(id: "dc_500m", title: "今日五亿", description: "单日总消耗 ≥ 5 亿 Token", rarity: .gold, iconSymbol: "hurricane", targetLabel: "≥ 5 亿", targetValue: 500_000_000, unitLabel: "Token", valueForDay: { Double($0.totalTokens) }, checkDay: { $0.totalTokens >= 500_000_000 }),
        .init(id: "dc_1b", title: "今日十亿", description: "单日总消耗 ≥ 10 亿 Token", rarity: .legendary, iconSymbol: "crown.fill", targetLabel: "≥ 10 亿", targetValue: 1_000_000_000, unitLabel: "Token", valueForDay: { Double($0.totalTokens) }, checkDay: { $0.totalTokens >= 1_000_000_000 }),
        .init(id: "dc_cache_75", title: "缓存达人", description: "缓存命中 ≥ 75%（输入 ≥ 100 万）", rarity: .silver, iconSymbol: "leaf.fill", targetLabel: "≥ 75%", targetValue: 75, unitLabel: "%", valueForDay: { $0.billableInputTokens >= 1_000_000 ? $0.cacheHitRate * 100 : 0 }, checkDay: { $0.billableInputTokens >= 1_000_000 && $0.cacheHitRate >= 0.75 }),
        .init(id: "dc_models_3", title: "多模协同", description: "今日调用 ≥ 3 款不同模型", rarity: .bronze, iconSymbol: "square.grid.2x2", targetLabel: "≥ 3 模型", targetValue: 3, unitLabel: "个模型", valueForDay: { Double($0.distinctModelCount) }, checkDay: { $0.distinctModelCount >= 3 }),
        .init(id: "dc_out_1m", title: "输出爆棚", description: "单日输出 ≥ 100 万 Token", rarity: .silver, iconSymbol: "text.alignleft", targetLabel: "≥ 100 万", targetValue: 1_000_000, unitLabel: "Token", valueForDay: { Double($0.outputTokens) }, checkDay: { $0.outputTokens >= 1_000_000 }),
        .init(id: "dc_night", title: "守夜工匠", description: "00:00–04:59 活跃 ≥ 10 万 Token", rarity: .bronze, iconSymbol: "moon.stars", targetLabel: "≥ 10 万", targetValue: 100_000, unitLabel: "Token", valueForDay: { Double($0.lateNightTokens) }, checkDay: { $0.lateNightTokens >= 100_000 }),
        .init(id: "dc_morning", title: "晨间启动", description: "05:00–08:59 活跃 ≥ 10 万 Token", rarity: .bronze, iconSymbol: "sunrise", targetLabel: "≥ 10 万", targetValue: 100_000, unitLabel: "Token", valueForDay: { Double($0.earlyMorningTokens) }, checkDay: { $0.earlyMorningTokens >= 100_000 }),
        .init(id: "dc_spend_10", title: "日耗十刀", description: "单日换算价值 ≥ $10", rarity: .silver, iconSymbol: "creditcard", targetLabel: "≥ $10", targetValue: 10, unitLabel: "USD", valueForDay: { $0.pricedUSD }, checkDay: { $0.pricedUSD >= 10 }),
        .init(id: "dc_spend_100", title: "日耗百刀", description: "单日换算价值 ≥ $100", rarity: .gold, iconSymbol: "flame.fill", targetLabel: "≥ $100", targetValue: 100, unitLabel: "USD", valueForDay: { $0.pricedUSD }, checkDay: { $0.pricedUSD >= 100 })
    ]

    // MARK: - Persistence (0700 dir / 0600 file)

    public func loadState() -> State {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return State()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(State.self, from: data)) ?? State()
    }

    public func saveState(_ state: State) {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(state)
            try data.write(to: fileURL, options: [.atomic])
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            // Non-fatal: degrade silently if storage path is read-only.
        }
    }

    /// Marks delivered alert IDs as acknowledged so they never fire again.
    public func acknowledgeAlerts(ids: [String], now: Date = Date(), calendar: Calendar = .current) {
        guard !ids.isEmpty else { return }
        var state = loadState()
        for id in ids {
            if id.hasPrefix("lifetime|") {
                state.notifiedLifetimeIDs.insert(String(id.dropFirst("lifetime|".count)))
            } else if id.hasPrefix("daily|") {
                state.notifiedDailyKeys.insert(String(id.dropFirst("daily|".count)))
            } else if id.hasPrefix("slam|") {
                state.notifiedDailyKeys.insert(id)
            }
        }
        state.baselineInitialized = true
        pruneDailyKeys(&state.notifiedDailyKeys, now: now, calendar: calendar)
        saveState(state)
    }

    // MARK: - Evaluation (Backwards-compatible simple + full daily/quest/alert engine)

    public func evaluate(
        metrics: UsageAchievementMetrics,
        now: Date = Date(),
        persist: Bool = true
    ) -> (achievements: [UsageAchievement], newlyUnlockedIDs: [String]) {
        let full = evaluateFull(metrics: metrics, daySummaries: [], now: now, calendar: .current, persist: persist)
        return (full.achievements, full.newlyUnlockedIDs)
    }

    public func evaluateFull(
        metrics: UsageAchievementMetrics,
        daySummaries: [DayAchievementSummary],
        now: Date = Date(),
        calendar: Calendar = .current,
        persist: Bool = true
    ) -> UsageAchievementEvaluationResult {
        var state = persist ? loadState() : State()
        let wasBaselineInitialized = state.baselineInitialized
        let todayStr = TokenUsageFormatter.localDayString(for: now, calendar: calendar)
        let yesterdayDate = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(-86_400)
        let yesterdayStr = TokenUsageFormatter.localDayString(for: yesterdayDate, calendar: calendar)

        var newlyUnlockedIDs: [String] = []
        var didChange = false

        // 1. Lifetime Achievements
        let achievements: [UsageAchievement] = Self.definitions.map { def in
            let current = max(0, def.metricValue(metrics))
            let meetsCriteria = def.customUnlockCheck?(metrics) ?? (current >= def.targetValue)
            let previouslyUnlockedAt = state.unlockedAtByID[def.id]
            let isUnlocked = meetsCriteria || previouslyUnlockedAt != nil

            var unlockedAt = previouslyUnlockedAt
            if meetsCriteria && previouslyUnlockedAt == nil {
                unlockedAt = now
                state.unlockedAtByID[def.id] = now
                newlyUnlockedIDs.append(def.id)
                didChange = true
            }

            let rawProgress = def.targetValue > 0 ? current / def.targetValue : (isUnlocked ? 1 : 0)
            let clampedProgress = isUnlocked ? 1.0 : min(1.0, max(0.0, rawProgress.isFinite ? rawProgress : 0))

            return UsageAchievement(
                id: def.id,
                title: def.title,
                flavorText: def.flavorText,
                category: def.category,
                rarity: def.rarity,
                targetValue: def.targetValue,
                currentValue: current,
                unitLabel: def.unitLabel,
                progress: clampedProgress,
                isUnlocked: isUnlocked,
                unlockedAt: unlockedAt,
                isFeatured: def.isFeatured,
                iconSymbol: def.iconSymbol
            )
        }

        // 2. Daily Repeatable Achievement Cards (with true ×N multiplier & trailing streak)
        let sortedDays = daySummaries.sorted { $0.day < $1.day }
        let todaySummary = sortedDays.first { $0.day == todayStr } ?? DayAchievementSummary(day: todayStr, date: calendar.startOfDay(for: now))
        let yesterdaySummary = sortedDays.first { $0.day == yesterdayStr }

        let dailyCards: [DailyAchievementCard] = Self.dailyDefinitions.map { def in
            var count = 0
            var achievedDates: [Date] = []
            for d in sortedDays where def.checkDay(d) {
                count += 1
                achievedDates.append(calendar.startOfDay(for: d.date))
            }
            let streaks = computeDailyCardStreaks(dates: achievedDates, now: now, calendar: calendar)
            let achievedToday = def.checkDay(todaySummary)
            let todayVal = max(0, def.valueForDay(todaySummary))
            let prog = achievedToday ? 1.0 : (def.targetValue > 0 ? min(1.0, max(0.0, todayVal / def.targetValue)) : 0)

            return DailyAchievementCard(
                id: def.id,
                title: def.title,
                description: def.description,
                rarity: def.rarity,
                iconSymbol: def.iconSymbol,
                targetLabel: def.targetLabel,
                todayValue: todayVal,
                targetValue: def.targetValue,
                unitLabel: def.unitLabel,
                progress: prog,
                achievedToday: achievedToday,
                totalTimesAchieved: count,
                currentStreakDays: streaks.current,
                bestStreakDays: streaks.best
            )
        }

        // 3. Daily Quests (4 quests per day, including 1 date-rotating bonus quest)
        let quests = buildDailyQuests(today: todaySummary, yesterday: yesterdaySummary, now: now, calendar: calendar)
        let allQuestsDone = !quests.isEmpty && quests.allSatisfy(\.completedToday)

        // 4. Alert Events — STRICT silent baseline on first run so historical completions NEVER spam!
        var pendingAlerts: [UsageAchievementAlert] = []
        var todayNewlyUnlockedLifetime: [UsageAchievement] = []

        if !wasBaselineInitialized {
            // Silently seed all existing unlocked lifetime + achieved daily items today as already notified.
            for ach in achievements where ach.isUnlocked {
                state.notifiedLifetimeIDs.insert(ach.id)
            }
            for card in dailyCards where card.achievedToday {
                state.notifiedDailyKeys.insert("\(card.id)|\(todayStr)")
            }
            if allQuestsDone {
                state.notifiedDailyKeys.insert("slam|\(todayStr)")
            }
            state.baselineInitialized = true
            didChange = true
        } else {
            for ach in achievements where ach.isUnlocked && !state.notifiedLifetimeIDs.contains(ach.id) {
                todayNewlyUnlockedLifetime.append(ach)
                pendingAlerts.append(UsageAchievementAlert(
                    id: "lifetime|\(ach.id)",
                    kind: .lifetimeUnlocked,
                    title: ach.title,
                    subtitle: ach.flavorText,
                    rarity: ach.rarity,
                    multiplier: nil,
                    occurredAt: ach.unlockedAt ?? now
                ))
            }
            for card in dailyCards where card.achievedToday {
                let key = "\(card.id)|\(todayStr)"
                if !state.notifiedDailyKeys.contains(key) {
                    pendingAlerts.append(UsageAchievementAlert(
                        id: "daily|\(key)",
                        kind: .dailyAchieved,
                        title: card.title,
                        subtitle: card.description,
                        rarity: card.rarity,
                        multiplier: card.totalTimesAchieved,
                        occurredAt: now
                    ))
                }
            }
            let slamKey = "slam|\(todayStr)"
            if allQuestsDone && !state.notifiedDailyKeys.contains(slamKey) {
                pendingAlerts.append(UsageAchievementAlert(
                    id: slamKey,
                    kind: .dailyGrandSlam,
                    title: "每日任务 4/4 完成",
                    subtitle: "今天节奏拉满，稳稳拿下今日满贯。",
                    rarity: .gold,
                    multiplier: nil,
                    occurredAt: now
                ))
            }
        }

        if persist && didChange {
            pruneDailyKeys(&state.notifiedDailyKeys, now: now, calendar: calendar)
            saveState(state)
        }

        return UsageAchievementEvaluationResult(
            achievements: achievements,
            newlyUnlockedIDs: wasBaselineInitialized ? newlyUnlockedIDs : [],
            todayNewlyUnlockedLifetime: todayNewlyUnlockedLifetime,
            dailyAchievements: dailyCards,
            dailyQuests: quests,
            pendingAlerts: pendingAlerts
        )
    }

    private func buildDailyQuests(
        today: DayAchievementSummary,
        yesterday: DayAchievementSummary?,
        now: Date,
        calendar: Calendar
    ) -> [DailyQuestItem] {
        let startDone = today.totalTokens >= 1
        let yTokens = yesterday?.totalTokens ?? 0
        let paceTarget = yTokens > 0 ? max(100_000_000, Int64((Double(yTokens) * 1.1).rounded())) : 100_000_000
        let paceLabel = yTokens > 0 ? "达到昨日 1.1 倍节奏（\(TokenUsageFormatter.formatTokens(paceTarget, style: .chinese))）" : "今日消耗达到 1.00 亿 Token"
        let cacheReady = today.billableInputTokens >= 500_000
        let cacheDone = cacheReady && today.cacheHitRate >= 0.70

        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: now) ?? 0
        let bonusQuest: DailyQuestItem
        switch dayOfYear % 4 {
        case 0:
            bonusQuest = DailyQuestItem(
                id: "q_bonus_models",
                title: "双模搭档",
                subtitle: "轮换任务：今日调用 ≥ 2 款不同模型",
                iconSymbol: "square.grid.2x2",
                currentValue: Double(today.distinctModelCount),
                targetValue: 2,
                unitLabel: "个模型",
                completedToday: today.distinctModelCount >= 2,
                isRotatingBonus: true
            )
        case 1:
            bonusQuest = DailyQuestItem(
                id: "q_bonus_output",
                title: "输出加码",
                subtitle: "轮换任务：今日生成 ≥ 50 万输出 Token",
                iconSymbol: "text.alignleft",
                currentValue: Double(today.outputTokens),
                targetValue: 500_000,
                unitLabel: "Token",
                completedToday: today.outputTokens >= 500_000,
                isRotatingBonus: true
            )
        case 2:
            bonusQuest = DailyQuestItem(
                id: "q_bonus_providers",
                title: "跨厂协作",
                subtitle: "轮换任务：今日使用 ≥ 2 家厂商模型",
                iconSymbol: "globe",
                currentValue: Double(today.distinctProviderCount),
                targetValue: 2,
                unitLabel: "家厂商",
                completedToday: today.distinctProviderCount >= 2,
                isRotatingBonus: true
            )
        default:
            bonusQuest = DailyQuestItem(
                id: "q_bonus_cache_usd",
                title: "精打细算",
                subtitle: "轮换任务：今日靠缓存省下 ≥ $1",
                iconSymbol: "leaf.fill",
                currentValue: today.cacheSavedUSD,
                targetValue: 1.0,
                unitLabel: "USD",
                completedToday: today.cacheSavedUSD >= 1.0,
                isRotatingBonus: true
            )
        }

        return [
            DailyQuestItem(
                id: "q_start",
                title: "今日启动",
                subtitle: "产生今日第一笔 Token 消耗",
                iconSymbol: "play.circle",
                currentValue: Double(min(1, today.totalTokens)),
                targetValue: 1,
                unitLabel: "Token",
                completedToday: startDone
            ),
            DailyQuestItem(
                id: "q_pace",
                title: "保持节奏",
                subtitle: paceLabel,
                iconSymbol: "speedometer",
                currentValue: Double(today.totalTokens),
                targetValue: Double(paceTarget),
                unitLabel: "Token",
                completedToday: today.totalTokens >= paceTarget
            ),
            DailyQuestItem(
                id: "q_cache",
                title: "高效复用",
                subtitle: "缓存命中率 ≥ 70%（输入 ≥ 50 万）",
                iconSymbol: "scope",
                currentValue: cacheReady ? today.cacheHitRate * 100 : 0,
                targetValue: 70,
                unitLabel: "%",
                completedToday: cacheDone
            ),
            bonusQuest
        ]
    }

    private func computeDailyCardStreaks(dates: [Date], now: Date, calendar: Calendar) -> (current: Int, best: Int) {
        let unique = Set(dates.map { calendar.startOfDay(for: $0) }).sorted()
        guard !unique.isEmpty else { return (0, 0) }
        var best = 1
        var run = 1
        for i in 1..<unique.count {
            let diff = calendar.dateComponents([.day], from: unique[i - 1], to: unique[i]).day ?? 0
            if diff == 1 {
                run += 1
                best = max(best, run)
            } else if diff > 1 {
                run = 1
            }
        }
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today.addingTimeInterval(-86_400)
        guard let last = unique.last, last == today || last == yesterday else { return (0, best) }
        var current = 1
        var idx = unique.count - 1
        while idx > 0 {
            let diff = calendar.dateComponents([.day], from: unique[idx - 1], to: unique[idx]).day ?? 0
            if diff == 1 {
                current += 1
                idx -= 1
            } else {
                break
            }
        }
        return (current, best)
    }

    private func pruneDailyKeys(_ keys: inout Set<String>, now: Date, calendar: Calendar) {
        let cutoff = calendar.date(byAdding: .day, value: -14, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(-14 * 86_400)
        let cutoffStr = TokenUsageFormatter.localDayString(for: cutoff, calendar: calendar)
        keys = keys.filter { key in
            guard let dayPart = key.split(separator: "|").last, dayPart.count == 10 else { return false }
            return String(dayPart) >= cutoffStr
        }
    }
}

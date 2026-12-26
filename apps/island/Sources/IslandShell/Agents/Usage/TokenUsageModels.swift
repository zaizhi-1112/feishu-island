import Foundation

// MARK: - Provider & Data Source Identity

public enum TokenProvider: String, Codable, CaseIterable, Hashable, Sendable {
    case openai
    case anthropic
    case google
    case deepseek
    case cursor
    case workbuddy
    case qwen
    case moonshot
    case zhipu
    case xai
    case other

    public var displayName: String {
        switch self {
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic"
        case .google: return "Google"
        case .deepseek: return "DeepSeek"
        case .cursor: return "Cursor"
        case .workbuddy: return "WorkBuddy"
        case .qwen: return "Qwen"
        case .moonshot: return "Moonshot"
        case .zhipu: return "Zhipu"
        case .xai: return "xAI"
        case .other: return "其他"
        }
    }

    public static func infer(providerHint: String?, model: String) -> TokenProvider {
        let hint = (providerHint ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let m = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let combined = hint.isEmpty ? m : "\(hint) \(m)"

        if hint.contains("cursor") || m.hasPrefix("cursor-") { return .cursor }
        if hint.contains("workbuddy") || hint.contains("buddy") { return .workbuddy }
        if combined.contains("anthropic") || combined.contains("claude") { return .anthropic }
        if combined.contains("openai") || combined.contains("codex") || m.hasPrefix("gpt-") || m.hasPrefix("o1") || m.hasPrefix("o3") || m.hasPrefix("o4") || m.contains("chatgpt") { return .openai }
        if combined.contains("google") || combined.contains("gemini") || combined.contains("vertex") { return .google }
        if combined.contains("deepseek") { return .deepseek }
        if combined.contains("qwen") || combined.contains("alibaba") || combined.contains("dashscope") || combined.contains("tongyi") { return .qwen }
        if combined.contains("moonshot") || combined.contains("kimi") { return .moonshot }
        if combined.contains("zhipu") || combined.contains("glm") || combined.contains("bigmodel") { return .zhipu }
        if combined.contains("xai") || combined.contains("grok") { return .xai }
        return .other
    }
}

public enum TokenDataSourceID: String, Codable, CaseIterable, Hashable, Sendable {
    case tokenAtlas
    case vibeUsage
    case codexBar
    case codexLocal
    case claudeLocal
    case geminiLocal
    case workbuddyLocal
    case dshLocal
    case islandQuota
    case synthetic

    public var displayName: String {
        switch self {
        case .tokenAtlas: return "TokenAtlas"
        case .vibeUsage: return "Vibe Usage"
        case .codexBar: return "CodexBar"
        case .codexLocal: return "Codex 本地日志"
        case .claudeLocal: return "Claude 本地日志"
        case .geminiLocal: return "Gemini 本地日志"
        case .workbuddyLocal: return "WorkBuddy 本地"
        case .dshLocal: return "DSH 本地日志"
        case .islandQuota: return "工作岛额度缓存"
        case .synthetic: return "合成演示数据"
        }
    }
}

public enum UsageSourceHealth: String, Codable, Sendable {
    case active
    case empty
    case missing
    case stale
    case error

    public var label: String {
        switch self {
        case .active: return "已读取"
        case .empty: return "暂无记录"
        case .missing: return "未安装"
        case .stale: return "数据偏旧"
        case .error: return "读取异常"
        }
    }
}

public struct UsageSourceStatus: Codable, Equatable, Identifiable, Sendable {
    public var id: TokenDataSourceID
    public var name: String
    public var health: UsageSourceHealth
    public var recordCount: Int
    public var dedupedOutCount: Int
    public var totalTokens: Int64
    public var lastUpdated: Date?
    public var statusText: String
    public var nextStepHint: String?

    public init(
        id: TokenDataSourceID,
        name: String? = nil,
        health: UsageSourceHealth,
        recordCount: Int = 0,
        dedupedOutCount: Int = 0,
        totalTokens: Int64 = 0,
        lastUpdated: Date? = nil,
        statusText: String? = nil,
        nextStepHint: String? = nil
    ) {
        self.id = id
        self.name = name ?? id.displayName
        self.health = health
        self.recordCount = max(0, recordCount)
        self.dedupedOutCount = max(0, dedupedOutCount)
        self.totalTokens = max(0, totalTokens)
        self.lastUpdated = lastUpdated
        self.statusText = statusText ?? health.label
        self.nextStepHint = nextStepHint
    }
}

// MARK: - Canonical Token Breakdown & Cost

/// Normalized token counts without double-counting:
/// - `input`: non-cached prompt tokens
/// - `output`: completion tokens (including reasoning tokens when billed at output rate)
/// - `cacheRead`: prompt tokens served from cache
/// - `cacheWrite`: prompt tokens written to cache
/// - `reasoning`: informational subset of `output`, excluded from `total`
public struct TokenBreakdown: Codable, Equatable, Hashable, Sendable {
    public var input: Int64
    public var output: Int64
    public var cacheRead: Int64
    public var cacheWrite: Int64
    public var reasoning: Int64

    public init(
        input: Int64 = 0,
        output: Int64 = 0,
        cacheRead: Int64 = 0,
        cacheWrite: Int64 = 0,
        reasoning: Int64 = 0
    ) {
        self.input = max(0, input)
        self.output = max(0, output)
        self.cacheRead = max(0, cacheRead)
        self.cacheWrite = max(0, cacheWrite)
        self.reasoning = max(0, reasoning)
    }

    public static let zero = TokenBreakdown()

    public var cacheTotal: Int64 { cacheRead + cacheWrite }
    public var billableInputTotal: Int64 { input + cacheRead + cacheWrite }
    public var total: Int64 { input + output + cacheRead + cacheWrite }

    public var cacheHitRate: Double {
        let denom = billableInputTotal
        guard denom > 0 else { return 0 }
        return min(1, max(0, Double(cacheRead) / Double(denom)))
    }

    public var isZero: Bool { total == 0 }

    public static func + (lhs: TokenBreakdown, rhs: TokenBreakdown) -> TokenBreakdown {
        TokenBreakdown(
            input: lhs.input + rhs.input,
            output: lhs.output + rhs.output,
            cacheRead: lhs.cacheRead + rhs.cacheRead,
            cacheWrite: lhs.cacheWrite + rhs.cacheWrite,
            reasoning: lhs.reasoning + rhs.reasoning
        )
    }

    public static func += (lhs: inout TokenBreakdown, rhs: TokenBreakdown) {
        lhs = lhs + rhs
    }
}

/// Cost rollup that keeps unpriced models explicit rather than treating them as $0.
public struct TokenCostSummary: Codable, Equatable, Sendable {
    public var pricedUSD: Double
    public var unpricedModelCount: Int
    public var unpricedModels: [String]
    public var unpricedTokens: Int64
    public var cacheSavedUSD: Double

    public init(
        pricedUSD: Double = 0,
        unpricedModelCount: Int = 0,
        unpricedModels: [String] = [],
        unpricedTokens: Int64 = 0,
        cacheSavedUSD: Double = 0
    ) {
        self.pricedUSD = pricedUSD.isFinite ? max(0, pricedUSD) : 0
        self.unpricedModelCount = max(0, unpricedModelCount)
        self.unpricedModels = unpricedModels
        self.unpricedTokens = max(0, unpricedTokens)
        self.cacheSavedUSD = cacheSavedUSD.isFinite ? max(0, cacheSavedUSD) : 0
    }

    public static let zero = TokenCostSummary()

    public var hasUnpricedModels: Bool { unpricedModelCount > 0 }
    public var isFullyPriced: Bool { unpricedModelCount == 0 }

    /// Returns nil when every observed model in scope lacks pricing data.
    public var knownUSD: Double? {
        if pricedUSD == 0 && unpricedModelCount > 0 { return nil }
        return pricedUSD
    }

    public var displayText: String {
        if unpricedModelCount > 0 && pricedUSD == 0 {
            return "未定价（\(unpricedModelCount) 个模型）"
        }
        let base = TokenUsageFormatter.formatUSD(pricedUSD)
        if unpricedModelCount > 0 {
            return "\(base)（另含 \(unpricedModelCount) 个未定价）"
        }
        return base
    }

    public var shortDisplayText: String {
        if unpricedModelCount > 0 && pricedUSD == 0 {
            return "未定价"
        }
        let base = TokenUsageFormatter.formatUSD(pricedUSD)
        return unpricedModelCount > 0 ? "\(base)*" : base
    }
}

/// Pricing per 1 million tokens in USD.
public struct ModelTokenPrice: Codable, Equatable, Sendable {
    public var canonicalModel: String
    public var provider: TokenProvider
    public var inputPerMillion: Double
    public var outputPerMillion: Double
    public var cacheReadPerMillion: Double
    public var cacheWritePerMillion: Double
    public var effectiveNote: String

    public init(
        canonicalModel: String,
        provider: TokenProvider,
        inputPerMillion: Double,
        outputPerMillion: Double,
        cacheReadPerMillion: Double,
        cacheWritePerMillion: Double,
        effectiveNote: String = ""
    ) {
        self.canonicalModel = canonicalModel
        self.provider = provider
        self.inputPerMillion = max(0, inputPerMillion)
        self.outputPerMillion = max(0, outputPerMillion)
        self.cacheReadPerMillion = max(0, cacheReadPerMillion)
        self.cacheWritePerMillion = max(0, cacheWritePerMillion)
        self.effectiveNote = effectiveNote
    }

    public func costUSD(for tokens: TokenBreakdown) -> Double {
        let input = Double(tokens.input) * inputPerMillion
        let output = Double(tokens.output) * outputPerMillion
        let cacheRead = Double(tokens.cacheRead) * cacheReadPerMillion
        let cacheWrite = Double(tokens.cacheWrite) * cacheWritePerMillion
        return (input + output + cacheRead + cacheWrite) / 1_000_000.0
    }

    public func cacheSavingsUSD(for tokens: TokenBreakdown) -> Double {
        let delta = inputPerMillion - cacheReadPerMillion
        guard delta > 0, tokens.cacheRead > 0 else { return 0 }
        return Double(tokens.cacheRead) * delta / 1_000_000.0
    }
}

public struct ModelCostEvaluation: Codable, Equatable, Sendable {
    public var isPriced: Bool
    public var costUSD: Double?
    public var cacheSavedUSD: Double
    public var matchedPriceKey: String?
    public var usedReportedFallback: Bool

    public init(
        isPriced: Bool,
        costUSD: Double?,
        cacheSavedUSD: Double = 0,
        matchedPriceKey: String? = nil,
        usedReportedFallback: Bool = false
    ) {
        self.isPriced = isPriced
        self.costUSD = isPriced ? costUSD : nil
        self.cacheSavedUSD = max(0, cacheSavedUSD)
        self.matchedPriceKey = matchedPriceKey
        self.usedReportedFallback = usedReportedFallback
    }

    public static let unpriced = ModelCostEvaluation(isPriced: false, costUSD: nil)
}

// MARK: - Normalized Record (No Prompts / No Keys / No Personal Content)

public struct TokenUsageRecord: Codable, Equatable, Sendable {
    public var dedupKey: String
    public var timestamp: Date
    public var localDay: String
    public var hourOfDay: Int
    public var isWeekend: Bool
    public var provider: TokenProvider
    public var providerLabel: String
    public var model: String
    public var rawModel: String
    public var source: TokenDataSourceID
    public var tokens: TokenBreakdown
    public var reportedCostUSD: Double?
    public var hasExactHour: Bool
    /// Optional non-sensitive opaque session hash used strictly for cross-source deduplication.
    public var sessionKey: String?

    public init(
        dedupKey: String,
        timestamp: Date,
        localDay: String,
        hourOfDay: Int = 12,
        isWeekend: Bool = false,
        provider: TokenProvider,
        providerLabel: String? = nil,
        model: String,
        rawModel: String? = nil,
        source: TokenDataSourceID,
        tokens: TokenBreakdown,
        reportedCostUSD: Double? = nil,
        hasExactHour: Bool = false,
        sessionKey: String? = nil
    ) {
        self.dedupKey = dedupKey
        self.timestamp = timestamp
        self.localDay = localDay
        self.hourOfDay = min(23, max(0, hourOfDay))
        self.isWeekend = isWeekend
        self.provider = provider
        self.providerLabel = providerLabel ?? provider.displayName
        self.model = model
        self.rawModel = rawModel ?? model
        self.source = source
        self.tokens = tokens
        if let cost = reportedCostUSD, cost.isFinite, cost >= 0 {
            self.reportedCostUSD = cost
        } else {
            self.reportedCostUSD = nil
        }
        self.hasExactHour = hasExactHour
        self.sessionKey = sessionKey
    }
}

// MARK: - Comparison Periods & Deltas

public enum UsageComparisonKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case todayVsYesterday
    case thisWeekVsLastWeek
    case thisMonthVsLastMonth
    case custom

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .todayVsYesterday: return "今日"
        case .thisWeekVsLastWeek: return "本周"
        case .thisMonthVsLastMonth: return "本月"
        case .custom: return "自定义"
        }
    }

    public var title: String {
        switch self {
        case .todayVsYesterday: return "今日 vs 昨日"
        case .thisWeekVsLastWeek: return "本周 vs 上周"
        case .thisMonthVsLastMonth: return "本月 vs 上月"
        case .custom: return "自定义周期"
        }
    }
}

public enum UsageComparisonPeriod: Codable, Equatable, Hashable, Sendable {
    case todayVsYesterday
    case thisWeekVsLastWeek
    case thisMonthVsLastMonth
    case custom(currentStart: Date, currentEnd: Date, previousStart: Date, previousEnd: Date)

    public var kind: UsageComparisonKind {
        switch self {
        case .todayVsYesterday: return .todayVsYesterday
        case .thisWeekVsLastWeek: return .thisWeekVsLastWeek
        case .thisMonthVsLastMonth: return .thisMonthVsLastMonth
        case .custom: return .custom
        }
    }

    public var title: String { kind.title }

    /// Creates a custom comparison comparing `[start, end]` (inclusive local days)
    /// against the immediately preceding window of the same day count.
    public static func customRollingPrevious(start: Date, end: Date, calendar: Calendar = .current) -> UsageComparisonPeriod {
        let dayA = calendar.startOfDay(for: min(start, end))
        let dayB = calendar.startOfDay(for: max(start, end))
        let endExclusive = calendar.date(byAdding: .day, value: 1, to: dayB) ?? dayB.addingTimeInterval(86_400)
        let days = max(1, calendar.dateComponents([.day], from: dayA, to: endExclusive).day ?? 1)
        let prevEnd = dayA
        let prevStart = calendar.date(byAdding: .day, value: -days, to: dayA) ?? dayA.addingTimeInterval(-Double(days) * 86_400)
        return .custom(currentStart: dayA, currentEnd: endExclusive, previousStart: prevStart, previousEnd: prevEnd)
    }

    public func resolvedRanges(now: Date = Date(), calendar: Calendar = .current) -> (current: UsageDateRange, previous: UsageDateRange) {
        switch self {
        case .todayVsYesterday:
            let todayStart = calendar.startOfDay(for: now)
            let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86_400)
            let yesterdayStart = calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart.addingTimeInterval(-86_400)
            return (
                UsageDateRange(start: todayStart, end: tomorrowStart, label: "今日", calendar: calendar),
                UsageDateRange(start: yesterdayStart, end: todayStart, label: "昨日", calendar: calendar)
            )
        case .thisWeekVsLastWeek:
            var mondayCal = calendar
            mondayCal.firstWeekday = 2
            let todayStart = mondayCal.startOfDay(for: now)
            let weekday = mondayCal.component(.weekday, from: todayStart)
            let daysSinceMonday = (weekday + 5) % 7
            let thisWeekStart = mondayCal.date(byAdding: .day, value: -daysSinceMonday, to: todayStart) ?? todayStart
            let tomorrowStart = mondayCal.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86_400)
            let lastWeekStart = mondayCal.date(byAdding: .day, value: -7, to: thisWeekStart) ?? thisWeekStart.addingTimeInterval(-7 * 86_400)
            return (
                UsageDateRange(start: thisWeekStart, end: tomorrowStart, label: "本周", calendar: mondayCal),
                UsageDateRange(start: lastWeekStart, end: thisWeekStart, label: "上周", calendar: mondayCal)
            )
        case .thisMonthVsLastMonth:
            let comps = calendar.dateComponents([.year, .month], from: now)
            let thisMonthStart = calendar.date(from: comps) ?? calendar.startOfDay(for: now)
            let todayStart = calendar.startOfDay(for: now)
            let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86_400)
            let lastMonthStart = calendar.date(byAdding: .month, value: -1, to: thisMonthStart) ?? thisMonthStart.addingTimeInterval(-30 * 86_400)
            return (
                UsageDateRange(start: thisMonthStart, end: tomorrowStart, label: "本月", calendar: calendar),
                UsageDateRange(start: lastMonthStart, end: thisMonthStart, label: "上月", calendar: calendar)
            )
        case let .custom(cStart, cEnd, pStart, pEnd):
            let currentLo = min(cStart, cEnd)
            let currentHi = max(cStart, cEnd)
            let prevLo = min(pStart, pEnd)
            let prevHi = max(pStart, pEnd)
            return (
                UsageDateRange(start: currentLo, end: currentHi, label: "当前周期", calendar: calendar),
                UsageDateRange(start: prevLo, end: prevHi, label: "对比周期", calendar: calendar)
            )
        }
    }
}

/// Half-open date range `[start, end)`.
public struct UsageDateRange: Codable, Equatable, Hashable, Sendable {
    public var start: Date
    public var end: Date
    public var dayCount: Int
    public var label: String

    public init(start: Date, end: Date, label: String, calendar: Calendar = .current) {
        let lo = min(start, end)
        let hi = max(start, end)
        self.start = lo
        self.end = hi
        self.label = label
        let startDay = calendar.startOfDay(for: lo)
        let rawDays = calendar.dateComponents([.day], from: startDay, to: hi).day ?? 1
        self.dayCount = max(1, rawDays)
    }

    public func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }

    public var inclusiveEndDisplay: Date {
        let candidate = end.addingTimeInterval(-1)
        return candidate >= start ? candidate : start
    }

    public var formattedSpan: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/MM/dd"
        let s = f.string(from: start)
        let e = f.string(from: inclusiveEndDisplay)
        return s == e ? s : "\(s) – \(e)"
    }
}

public enum UsageTrend: String, Codable, Sendable {
    case up
    case down
    case flat
    case newStart
}

public struct UsageDelta: Codable, Equatable, Sendable {
    public var current: Double
    public var previous: Double
    public var diff: Double
    /// Nil when `previous == 0` so callers never show Infinity or NaN.
    public var percentChange: Double?
    public var isNewBaseline: Bool
    public var trend: UsageTrend

    public init(current: Double, previous: Double) {
        let safeCurrent = current.isFinite ? max(0, current) : 0
        let safePrevious = previous.isFinite ? max(0, previous) : 0
        self.current = safeCurrent
        self.previous = safePrevious
        self.diff = safeCurrent - safePrevious
        if safePrevious == 0 {
            self.percentChange = nil
            self.isNewBaseline = safeCurrent > 0
            self.trend = safeCurrent > 0 ? .newStart : .flat
        } else {
            let pct = ((safeCurrent - safePrevious) / safePrevious) * 100.0
            self.percentChange = pct.isFinite ? pct : nil
            self.isNewBaseline = false
            if abs(safeCurrent - safePrevious) < 1e-9 {
                self.trend = .flat
            } else {
                self.trend = safeCurrent > safePrevious ? .up : .down
            }
        }
    }

    public var formattedPercent: String {
        if isNewBaseline { return "新开始" }
        guard let pct = percentChange else { return "—" }
        if abs(pct) < 0.05 { return "0.0%" }
        let sign = pct > 0 ? "+" : ""
        if abs(pct) >= 1000 {
            return "\(sign)\(Int(pct.rounded()))%"
        }
        return String(format: "%@%.1f%%", sign, pct)
    }

    public var formattedTokenDiff: String {
        formattedTokenDiff(style: .international)
    }

    public func formattedTokenDiff(style: TokenNumberStyle) -> String {
        let absVal = Int64(abs(diff).rounded())
        if absVal == 0 { return "持平" }
        let sign = diff > 0 ? "+" : "-"
        return "\(sign)\(TokenUsageFormatter.formatTokens(absVal, style: style))"
    }
}

// MARK: - Leaderboard & Daily Series

public enum UsageLeaderboardSort: String, Codable, CaseIterable, Identifiable, Sendable {
    case tokens
    case cost
    case cacheSavings
    case dailyAverage

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .tokens: return "按 Token"
        case .cost: return "按费用"
        case .cacheSavings: return "按缓存省费"
        case .dailyAverage: return "按日均"
        }
    }
}

public struct ModelUsageRankItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var rank: Int
    public var provider: TokenProvider
    public var providerName: String
    public var model: String
    public var displayName: String
    public var tokens: TokenBreakdown
    public var tokenShare: Double
    public var dailyAverageTokens: Double
    public var costUSD: Double?
    public var isPriced: Bool
    public var costShare: Double?
    public var cacheSavedUSD: Double
    public var sources: [TokenDataSourceID]
    public var activeDays: Int

    public init(
        id: String,
        rank: Int,
        provider: TokenProvider,
        providerName: String,
        model: String,
        displayName: String,
        tokens: TokenBreakdown,
        tokenShare: Double,
        dailyAverageTokens: Double,
        costUSD: Double?,
        isPriced: Bool,
        costShare: Double?,
        cacheSavedUSD: Double,
        sources: [TokenDataSourceID],
        activeDays: Int
    ) {
        self.id = id
        self.rank = rank
        self.provider = provider
        self.providerName = providerName
        self.model = model
        self.displayName = displayName
        self.tokens = tokens
        self.tokenShare = min(1, max(0, tokenShare))
        self.dailyAverageTokens = max(0, dailyAverageTokens)
        self.isPriced = isPriced
        self.costUSD = isPriced ? costUSD : nil
        self.costShare = isPriced ? costShare.map { min(1, max(0, $0)) } : nil
        self.cacheSavedUSD = max(0, cacheSavedUSD)
        self.sources = sources
        self.activeDays = max(0, activeDays)
    }

    public var formattedCost: String {
        guard isPriced, let costUSD else { return "未定价" }
        return TokenUsageFormatter.formatUSD(costUSD)
    }
}

public struct DailyUsageBucket: Codable, Equatable, Identifiable, Sendable {
    public var id: String { day }
    public var day: String
    public var date: Date
    public var tokens: TokenBreakdown
    public var cost: TokenCostSummary
    public var byProvider: [String: Int64]
    public var byModel: [String: Int64]
    public var isWeekend: Bool
    public var lateNightTokens: Int64

    public init(
        day: String,
        date: Date,
        tokens: TokenBreakdown,
        cost: TokenCostSummary,
        byProvider: [String: Int64] = [:],
        byModel: [String: Int64] = [:],
        isWeekend: Bool = false,
        lateNightTokens: Int64 = 0
    ) {
        self.day = day
        self.date = date
        self.tokens = tokens
        self.cost = cost
        self.byProvider = byProvider
        self.byModel = byModel
        self.isWeekend = isWeekend
        self.lateNightTokens = max(0, lateNightTokens)
    }
}

// MARK: - Achievements

public enum AchievementRarity: String, Codable, CaseIterable, Comparable, Sendable {
    case bronze
    case silver
    case gold
    case legendary
    case mythic

    public var label: String {
        switch self {
        case .bronze: return "铜"
        case .silver: return "银"
        case .gold: return "金"
        case .legendary: return "传说"
        case .mythic: return "神话"
        }
    }

    private var sortOrder: Int {
        switch self {
        case .bronze: return 0
        case .silver: return 1
        case .gold: return 2
        case .legendary: return 3
        case .mythic: return 4
        }
    }

    public static func < (lhs: AchievementRarity, rhs: AchievementRarity) -> Bool {
        lhs.sortOrder < rhs.sortOrder
    }
}

public enum AchievementCategory: String, Codable, CaseIterable, Sendable {
    case dailyPeak
    case cumulative
    case streak
    case explorer
    case cacheMaster
    case schedule
    case spending
    case output
    case easterEgg

    public var label: String {
        switch self {
        case .dailyPeak: return "单日冲刺"
        case .cumulative: return "累计里程碑"
        case .streak: return "连续打卡"
        case .explorer: return "多模型探索"
        case .cacheMaster: return "缓存大师"
        case .schedule: return "作息印记"
        case .spending: return "算力账单"
        case .output: return "输出与思考"
        case .easterEgg: return "隐藏彩蛋"
        }
    }
}

public struct UsageAchievement: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var flavorText: String
    public var category: AchievementCategory
    public var rarity: AchievementRarity
    public var targetValue: Double
    public var currentValue: Double
    public var unitLabel: String
    public var progress: Double
    public var isUnlocked: Bool
    public var unlockedAt: Date?
    public var isFeatured: Bool
    public var iconSymbol: String

    public init(
        id: String,
        title: String,
        flavorText: String,
        category: AchievementCategory,
        rarity: AchievementRarity,
        targetValue: Double,
        currentValue: Double,
        unitLabel: String,
        progress: Double? = nil,
        isUnlocked: Bool,
        unlockedAt: Date? = nil,
        isFeatured: Bool = false,
        iconSymbol: String = "seal"
    ) {
        self.id = id
        self.title = title
        self.flavorText = flavorText
        self.category = category
        self.rarity = rarity
        self.targetValue = max(0, targetValue)
        self.currentValue = max(0, currentValue)
        self.unitLabel = unitLabel
        if let progress {
            self.progress = min(1, max(0, progress.isFinite ? progress : 0))
        } else if isUnlocked {
            self.progress = 1
        } else if targetValue > 0 {
            self.progress = min(1, max(0, currentValue / targetValue))
        } else {
            self.progress = 0
        }
        self.isUnlocked = isUnlocked
        self.unlockedAt = unlockedAt
        self.isFeatured = isFeatured
        self.iconSymbol = iconSymbol
    }
}

// MARK: - Daily Repeatable Achievements, Quests & Alert Events

public struct DailyAchievementCard: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var description: String
    public var rarity: AchievementRarity
    public var iconSymbol: String
    public var targetLabel: String
    public var todayValue: Double
    public var targetValue: Double
    public var unitLabel: String
    public var progress: Double
    public var achievedToday: Bool
    /// Real count of historical days achieving this daily badge (shown as ×N).
    public var totalTimesAchieved: Int
    public var currentStreakDays: Int
    public var bestStreakDays: Int

    public init(
        id: String,
        title: String,
        description: String,
        rarity: AchievementRarity,
        iconSymbol: String,
        targetLabel: String,
        todayValue: Double,
        targetValue: Double,
        unitLabel: String,
        progress: Double? = nil,
        achievedToday: Bool,
        totalTimesAchieved: Int,
        currentStreakDays: Int = 0,
        bestStreakDays: Int = 0
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.rarity = rarity
        self.iconSymbol = iconSymbol
        self.targetLabel = targetLabel
        self.todayValue = max(0, todayValue)
        self.targetValue = max(0, targetValue)
        self.unitLabel = unitLabel
        if let progress {
            self.progress = min(1, max(0, progress.isFinite ? progress : 0))
        } else if achievedToday {
            self.progress = 1
        } else if targetValue > 0 {
            self.progress = min(1, max(0, todayValue / targetValue))
        } else {
            self.progress = 0
        }
        self.achievedToday = achievedToday
        self.totalTimesAchieved = max(0, totalTimesAchieved)
        self.currentStreakDays = max(0, currentStreakDays)
        self.bestStreakDays = max(0, bestStreakDays)
    }
}

public struct DailyQuestItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var iconSymbol: String
    public var currentValue: Double
    public var targetValue: Double
    public var unitLabel: String
    public var progress: Double
    public var completedToday: Bool
    public var isRotatingBonus: Bool

    public init(
        id: String,
        title: String,
        subtitle: String,
        iconSymbol: String,
        currentValue: Double,
        targetValue: Double,
        unitLabel: String,
        progress: Double? = nil,
        completedToday: Bool,
        isRotatingBonus: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.iconSymbol = iconSymbol
        self.currentValue = max(0, currentValue)
        self.targetValue = max(0, targetValue)
        self.unitLabel = unitLabel
        if let progress {
            self.progress = min(1, max(0, progress.isFinite ? progress : 0))
        } else if completedToday {
            self.progress = 1
        } else if targetValue > 0 {
            self.progress = min(1, max(0, currentValue / targetValue))
        } else {
            self.progress = 0
        }
        self.completedToday = completedToday
        self.isRotatingBonus = isRotatingBonus
    }
}

public enum UsageAchievementAlertKind: String, Codable, Sendable {
    case lifetimeUnlocked
    case dailyAchieved
    case dailyGrandSlam
}

public struct UsageAchievementAlert: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: UsageAchievementAlertKind
    public var title: String
    public var subtitle: String
    public var rarity: AchievementRarity
    public var multiplier: Int?
    public var occurredAt: Date
    public var bannerText: String

    public init(
        id: String,
        kind: UsageAchievementAlertKind,
        title: String,
        subtitle: String,
        rarity: AchievementRarity,
        multiplier: Int? = nil,
        occurredAt: Date = Date(),
        bannerText: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.rarity = rarity
        self.multiplier = multiplier
        self.occurredAt = occurredAt
        if let bannerText {
            self.bannerText = bannerText
        } else {
            switch kind {
            case .lifetimeUnlocked:
                self.bannerText = "成就达成 · \(title)"
            case .dailyAchieved:
                if let m = multiplier, m > 0 {
                    self.bannerText = "成就达成 · \(title) ×\(m)"
                } else {
                    self.bannerText = "今日达成 · \(title)"
                }
            case .dailyGrandSlam:
                self.bannerText = "今日满贯 · \(title)"
            }
        }
    }

    public static func makeSample(now: Date = Date()) -> UsageAchievementAlert {
        UsageAchievementAlert(
            id: "sample|\(Int(now.timeIntervalSince1970))",
            kind: .dailyAchieved,
            title: "今日破亿",
            subtitle: "单日累计达 1 亿 Token（示例弹幕）",
            rarity: .gold,
            multiplier: 24,
            occurredAt: now
        )
    }
}

// MARK: - Share Poster

public enum UsagePosterTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case obsidian
    case minimalLight
    case edition

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .obsidian: return "曜石黑"
        case .minimalLight: return "宣纸白"
        case .edition: return "赤金纪念"
        }
    }
}

public struct UsagePosterOptions: Codable, Equatable, Sendable {
    public var showUSD: Bool
    public var showBadges: Bool
    public var customSubtitle: String?

    public init(
        showUSD: Bool = true,
        showBadges: Bool = true,
        customSubtitle: String? = nil
    ) {
        self.showUSD = showUSD
        self.showBadges = showBadges
        let trimmed = customSubtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customSubtitle = (trimmed?.isEmpty == false) ? trimmed : nil
    }
}

public enum TokenNumberStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case chinese
    case international

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .chinese: return "万/亿"
        case .international: return "K/M/B"
        }
    }
}

/// Strictly aggregate, privacy-safe payload passed into UsagePosterRenderer.
/// Must never hold prompts, chat text, file paths, emails, API keys, or session IDs.
public struct UsagePosterPayload: Codable, Equatable, Sendable {
    public var title: String
    public var periodLabel: String
    public var comparisonLabel: String
    public var dateRangeText: String
    public var generatedAt: Date
    public var totalTokens: TokenBreakdown
    public var tokenDelta: UsageDelta
    public var cost: TokenCostSummary
    public var numberStyle: TokenNumberStyle
    public var topModels: [ModelUsageRankItem]
    public var dailySeries: [DailyUsageBucket]
    public var unlockedBadges: [UsageAchievement]
    public var unlockedAchievementCount: Int
    public var totalAchievementCount: Int
    public var peakDayTokens: Int64
    public var currentStreakDays: Int
    public var isSyntheticPreview: Bool

    public init(
        title: String = "一切在岛 · Token 算力手账",
        periodLabel: String,
        comparisonLabel: String,
        dateRangeText: String,
        generatedAt: Date = Date(),
        totalTokens: TokenBreakdown,
        tokenDelta: UsageDelta,
        cost: TokenCostSummary,
        numberStyle: TokenNumberStyle = .chinese,
        topModels: [ModelUsageRankItem],
        dailySeries: [DailyUsageBucket],
        unlockedBadges: [UsageAchievement],
        unlockedAchievementCount: Int,
        totalAchievementCount: Int,
        peakDayTokens: Int64,
        currentStreakDays: Int,
        isSyntheticPreview: Bool = false
    ) {
        self.title = title
        self.periodLabel = periodLabel
        self.comparisonLabel = comparisonLabel
        self.dateRangeText = dateRangeText
        self.generatedAt = generatedAt
        self.totalTokens = totalTokens
        self.tokenDelta = tokenDelta
        self.cost = cost
        self.numberStyle = numberStyle
        self.topModels = topModels
        self.dailySeries = dailySeries
        self.unlockedBadges = unlockedBadges
        self.unlockedAchievementCount = max(0, unlockedAchievementCount)
        self.totalAchievementCount = max(0, totalAchievementCount)
        self.peakDayTokens = max(0, peakDayTokens)
        self.currentStreakDays = max(0, currentStreakDays)
        self.isSyntheticPreview = isSyntheticPreview
    }
}

// MARK: - Complete Snapshot & Provider Protocol

public struct TokenUsageSnapshot: Codable, Equatable, Sendable {
    public var generatedAt: Date
    public var comparisonPeriod: UsageComparisonPeriod
    public var currentRange: UsageDateRange
    public var previousRange: UsageDateRange
    public var currentTokens: TokenBreakdown
    public var previousTokens: TokenBreakdown
    public var tokenDelta: UsageDelta
    public var currentCost: TokenCostSummary
    public var previousCost: TokenCostSummary
    public var costDelta: UsageDelta
    public var leaderboard: [ModelUsageRankItem]
    public var currentDaily: [DailyUsageBucket]
    public var previousDaily: [DailyUsageBucket]
    public var allTimeTokens: TokenBreakdown
    public var allTimeCost: TokenCostSummary
    public var peakDayTokens: Int64
    public var peakDay: String?
    public var currentStreakDays: Int
    public var longestStreakDays: Int
    public var distinctModelCount: Int
    public var achievements: [UsageAchievement]
    public var newlyUnlockedAchievementIDs: [String]
    public var sources: [UsageSourceStatus]
    public var dedupRemovedCount: Int
    public var isSyntheticPreview: Bool
    public var dailyAchievements: [DailyAchievementCard]
    public var dailyQuests: [DailyQuestItem]
    public var pendingAlerts: [UsageAchievementAlert]
    public var todayNewlyUnlockedLifetime: [UsageAchievement]

    public init(
        generatedAt: Date = Date(),
        comparisonPeriod: UsageComparisonPeriod,
        currentRange: UsageDateRange,
        previousRange: UsageDateRange,
        currentTokens: TokenBreakdown,
        previousTokens: TokenBreakdown,
        currentCost: TokenCostSummary,
        previousCost: TokenCostSummary,
        leaderboard: [ModelUsageRankItem],
        currentDaily: [DailyUsageBucket],
        previousDaily: [DailyUsageBucket],
        allTimeTokens: TokenBreakdown,
        allTimeCost: TokenCostSummary,
        peakDayTokens: Int64,
        peakDay: String?,
        currentStreakDays: Int,
        longestStreakDays: Int,
        distinctModelCount: Int,
        achievements: [UsageAchievement],
        newlyUnlockedAchievementIDs: [String] = [],
        sources: [UsageSourceStatus],
        dedupRemovedCount: Int = 0,
        isSyntheticPreview: Bool = false,
        dailyAchievements: [DailyAchievementCard] = [],
        dailyQuests: [DailyQuestItem] = [],
        pendingAlerts: [UsageAchievementAlert] = [],
        todayNewlyUnlockedLifetime: [UsageAchievement] = []
    ) {
        self.generatedAt = generatedAt
        self.comparisonPeriod = comparisonPeriod
        self.currentRange = currentRange
        self.previousRange = previousRange
        self.currentTokens = currentTokens
        self.previousTokens = previousTokens
        self.tokenDelta = UsageDelta(current: Double(currentTokens.total), previous: Double(previousTokens.total))
        self.currentCost = currentCost
        self.previousCost = previousCost
        self.costDelta = UsageDelta(current: currentCost.pricedUSD, previous: previousCost.pricedUSD)
        self.leaderboard = leaderboard
        self.currentDaily = currentDaily
        self.previousDaily = previousDaily
        self.allTimeTokens = allTimeTokens
        self.allTimeCost = allTimeCost
        self.peakDayTokens = max(0, peakDayTokens)
        self.peakDay = peakDay
        self.currentStreakDays = max(0, currentStreakDays)
        self.longestStreakDays = max(0, longestStreakDays)
        self.distinctModelCount = max(0, distinctModelCount)
        self.achievements = achievements
        self.newlyUnlockedAchievementIDs = newlyUnlockedAchievementIDs
        self.sources = sources
        self.dedupRemovedCount = max(0, dedupRemovedCount)
        self.isSyntheticPreview = isSyntheticPreview
        self.dailyAchievements = dailyAchievements
        self.dailyQuests = dailyQuests
        self.pendingAlerts = pendingAlerts
        self.todayNewlyUnlockedLifetime = todayNewlyUnlockedLifetime
    }

    public var completedDailyQuestCount: Int {
        dailyQuests.filter(\.completedToday).count
    }

    public var allDailyQuestsCompletedToday: Bool {
        !dailyQuests.isEmpty && dailyQuests.allSatisfy(\.completedToday)
    }

    public var achievedDailyCardCountToday: Int {
        dailyAchievements.filter(\.achievedToday).count
    }

    public func sortedLeaderboard(by sort: UsageLeaderboardSort) -> [ModelUsageRankItem] {
        let sorted = leaderboard.sorted { lhs, rhs in
            switch sort {
            case .tokens:
                if lhs.tokens.total != rhs.tokens.total { return lhs.tokens.total > rhs.tokens.total }
                return lhs.model < rhs.model
            case .cost:
                if lhs.isPriced != rhs.isPriced { return lhs.isPriced && !rhs.isPriced }
                let lc = lhs.costUSD ?? -1
                let rc = rhs.costUSD ?? -1
                if abs(lc - rc) > 1e-9 { return lc > rc }
                return lhs.tokens.total > rhs.tokens.total
            case .cacheSavings:
                if abs(lhs.cacheSavedUSD - rhs.cacheSavedUSD) > 1e-9 { return lhs.cacheSavedUSD > rhs.cacheSavedUSD }
                return lhs.tokens.total > rhs.tokens.total
            case .dailyAverage:
                if abs(lhs.dailyAverageTokens - rhs.dailyAverageTokens) > 1e-6 { return lhs.dailyAverageTokens > rhs.dailyAverageTokens }
                return lhs.tokens.total > rhs.tokens.total
            }
        }
        return sorted.enumerated().map { idx, item in
            var copy = item
            copy.rank = idx + 1
            return copy
        }
    }

    public var unlockedAchievements: [UsageAchievement] {
        achievements.filter(\.isUnlocked)
    }

    public var newlyUnlockedAchievements: [UsageAchievement] {
        let ids = Set(newlyUnlockedAchievementIDs)
        return achievements.filter { ids.contains($0.id) }
    }

    public var nextClosestAchievement: UsageAchievement? {
        achievements
            .filter { !$0.isUnlocked }
            .sorted { lhs, rhs in
                if abs(lhs.progress - rhs.progress) > 1e-6 { return lhs.progress > rhs.progress }
                return lhs.rarity < rhs.rarity
            }
            .first
    }

    public func posterPayload(
        theme: UsagePosterTheme = .obsidian,
        numberStyle: TokenNumberStyle = .chinese,
        maxModels: Int = 5,
        maxBadges: Int = 6
    ) -> UsagePosterPayload {
        let _ = theme
        let badges = unlockedAchievements.sorted { lhs, rhs in
            if lhs.rarity != rhs.rarity { return lhs.rarity > rhs.rarity }
            return (lhs.unlockedAt ?? .distantPast) > (rhs.unlockedAt ?? .distantPast)
        }
        return UsagePosterPayload(
            periodLabel: currentRange.label,
            comparisonLabel: comparisonPeriod.title,
            dateRangeText: currentRange.formattedSpan,
            generatedAt: generatedAt,
            totalTokens: currentTokens,
            tokenDelta: tokenDelta,
            cost: currentCost,
            numberStyle: numberStyle,
            topModels: Array(sortedLeaderboard(by: .tokens).prefix(max(1, maxModels))),
            dailySeries: currentDaily,
            unlockedBadges: Array(badges.prefix(max(0, maxBadges))),
            unlockedAchievementCount: unlockedAchievements.count,
            totalAchievementCount: achievements.count,
            peakDayTokens: peakDayTokens,
            currentStreakDays: currentStreakDays,
            isSyntheticPreview: isSyntheticPreview
        )
    }

    public static func empty(period: UsageComparisonPeriod = .todayVsYesterday, now: Date = Date(), calendar: Calendar = .current) -> TokenUsageSnapshot {
        let ranges = period.resolvedRanges(now: now, calendar: calendar)
        return TokenUsageSnapshot(
            generatedAt: now,
            comparisonPeriod: period,
            currentRange: ranges.current,
            previousRange: ranges.previous,
            currentTokens: .zero,
            previousTokens: .zero,
            currentCost: .zero,
            previousCost: .zero,
            leaderboard: [],
            currentDaily: [],
            previousDaily: [],
            allTimeTokens: .zero,
            allTimeCost: .zero,
            peakDayTokens: 0,
            peakDay: nil,
            currentStreakDays: 0,
            longestStreakDays: 0,
            distinctModelCount: 0,
            achievements: [],
            newlyUnlockedAchievementIDs: [],
            sources: [],
            dedupRemovedCount: 0,
            isSyntheticPreview: false
        )
    }
}

public protocol TokenUsageProviding: Sendable {
    func loadSnapshot(period: UsageComparisonPeriod, now: Date) async -> TokenUsageSnapshot
}

// MARK: - Formatting Utilities

public enum TokenUsageFormatter {
    public static func formatTokens(_ count: Int64, style: TokenNumberStyle = .chinese) -> String {
        let clamped = max(0, count)
        let value = Double(clamped)
        switch style {
        case .chinese:
            if clamped >= 100_000_000 {
                let yi = value / 100_000_000.0
                return yi >= 100 ? String(format: "%.0f 亿", yi) : String(format: "%.2f 亿", yi)
            } else if clamped >= 10_000 {
                let wan = value / 10_000.0
                return wan >= 100 ? String(format: "%.0f 万", wan) : String(format: "%.1f 万", wan)
            } else {
                return "\(clamped)"
            }
        case .international:
            if clamped >= 1_000_000_000 {
                return String(format: "%.2fB", value / 1_000_000_000.0)
            } else if clamped >= 1_000_000 {
                let m = value / 1_000_000.0
                return m >= 100 ? String(format: "%.1fM", m) : String(format: "%.2fM", m)
            } else if clamped >= 1_000 {
                return String(format: "%.1fK", value / 1_000.0)
            } else {
                return "\(clamped)"
            }
        }
    }

    public static func formatUSD(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        let safe = max(0, value)
        if safe == 0 { return "$0.00" }
        if safe < 0.01 { return "<$0.01" }
        if safe >= 1000 {
            let f = NumberFormatter()
            f.locale = Locale(identifier: "en_US")
            f.numberStyle = .decimal
            f.usesGroupingSeparator = true
            f.groupingSeparator = ","
            f.decimalSeparator = "."
            f.minimumFractionDigits = 2
            f.maximumFractionDigits = 2
            return "$" + (f.string(from: NSNumber(value: safe)) ?? String(format: "%.2f", safe))
        }
        return String(format: "$%.2f", safe)
    }

    public static func formatPercent01(_ ratio: Double) -> String {
        guard ratio.isFinite else { return "0%" }
        let pct = min(100, max(0, ratio * 100.0))
        return pct < 1 && pct > 0 ? "<1%" : String(format: "%.1f%%", pct)
    }

    public static func localDayString(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }
}

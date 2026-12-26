import Foundation
import SQLite3

/// Pure aggregation + incremental read-only local reader engine for AI token usage.
/// Privacy invariant: reads ONLY token counts, timestamps, provider, model name,
/// and opaque hashed dedup keys. Never reads, stores, or logs prompts, chat text,
/// API keys, cookies, project paths, or account emails.
public actor TokenUsageAggregator: TokenUsageProviding {
    public static let shared = TokenUsageAggregator()

    public static let defaultPriorityOrder: [TokenDataSourceID] = [
        .tokenAtlas,
        .vibeUsage,
        .codexLocal,
        .claudeLocal,
        .geminiLocal,
        .codexBar,
        .workbuddyLocal,
        .dshLocal,
        .islandQuota,
        .synthetic
    ]

    public struct FileCacheSignature: Equatable, Sendable {
        public let modificationDate: Date?
        public let sizeBytes: Int64
    }

    private struct CachedSourceResult: Sendable {
        var signature: [String: FileCacheSignature]
        var records: [TokenUsageRecord]
        var status: UsageSourceStatus
    }

    private struct CachedJSONLFile: Sendable {
        var signature: FileCacheSignature
        var records: [TokenUsageRecord]
    }

    private let homeDirectory: URL
    private let achievementStore: UsageAchievementStore
    private var sourceCache: [TokenDataSourceID: CachedSourceResult] = [:]
    private var jsonlFileCache: [String: CachedJSONLFile] = [:]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        achievementStore: UsageAchievementStore = UsageAchievementStore()
    ) {
        self.homeDirectory = homeDirectory
        self.achievementStore = achievementStore
    }

    public func clearCache() {
        sourceCache.removeAll()
        jsonlFileCache.removeAll()
    }

    public func acknowledgeAlerts(ids: [String], now: Date = Date()) async {
        achievementStore.acknowledgeAlerts(ids: ids, now: now, calendar: .current)
    }

    public func loadSnapshot(period: UsageComparisonPeriod, now: Date = Date()) async -> TokenUsageSnapshot {
        let tokenAtlas = readTokenAtlasCached(now: now)
        let vibeUsage = readVibeUsageCached(now: now)
        let codexBar = readCodexBarStatus()

        let tokenAtlasFresh = tokenAtlas.status.lastUpdated.map { now.timeIntervalSince($0) < 900 } ?? false
        let tokenAtlasLatestDay = tokenAtlas.records.map(\.localDay).max()
        let vibeLatestClaudeDay = vibeUsage.records
            .filter { $0.provider == .anthropic }
            .map(\.localDay)
            .max()

        let codexLocal = readCodexLocalCached(
            now: now,
            tokenAtlasIsFresh: tokenAtlasFresh,
            tokenAtlasLatestDay: tokenAtlasLatestDay
        )
        let claudeFallbackFloor = [vibeLatestClaudeDay, tokenAtlasLatestDay].compactMap { $0 }.max()
        let claudeLocal = readClaudeLocalCached(now: now, floorDay: claudeFallbackFloor)
        let dshLocal = readDshLocalCached(now: now)
        let workbuddyStatus = readWorkBuddyStatus()
        let geminiStatus = readGeminiStatus()

        let allRecords = tokenAtlas.records + vibeUsage.records + codexLocal.records + claudeLocal.records + dshLocal.records
        let statuses: [UsageSourceStatus] = [
            tokenAtlas.status,
            vibeUsage.status,
            codexBar,
            codexLocal.status,
            claudeLocal.status,
            dshLocal.status,
            geminiStatus,
            workbuddyStatus
        ]

        let deduped = Self.deduplicateSmart(records: allRecords)
        let finalizedStatuses = statuses.map { status -> UsageSourceStatus in
            var copy = status
            let removed = deduped.removedBySource[status.id] ?? 0
            copy.dedupedOutCount = removed
            let keptCount = deduped.records.reduce(0) { $0 + ($1.source == status.id ? 1 : 0) }
            let keptTokens = deduped.records.reduce(Int64(0)) { $0 + ($1.source == status.id ? $1.tokens.total : 0) }
            if keptCount > 0 || status.recordCount > 0 {
                copy.totalTokens = keptTokens > 0 ? keptTokens : status.totalTokens
            }
            if removed > 0 && (status.health == .active || status.health == .stale) {
                copy.statusText = "\(copy.statusText) · 去重 \(removed)"
            }
            return copy
        }

        return Self.buildSnapshot(
            records: deduped.records,
            sources: finalizedStatuses,
            dedupRemovedCount: deduped.removedCount,
            period: period,
            now: now,
            calendar: .current,
            achievementStore: achievementStore,
            persistAchievements: true,
            isSyntheticPreview: false
        )
    }

    // MARK: - Deduplication (Zero Double-Counting)

    public struct DeduplicationResult: Sendable {
        public let records: [TokenUsageRecord]
        public let removedCount: Int
        public let removedBySource: [TokenDataSourceID: Int]
    }

    /// Fixed-priority deduplication across explicit source ordering (useful for deterministic unit tests).
    public static func deduplicate(
        records: [TokenUsageRecord],
        priorityOrder: [TokenDataSourceID] = defaultPriorityOrder
    ) -> DeduplicationResult {
        var rankBySource: [TokenDataSourceID: Int] = [:]
        for (idx, src) in priorityOrder.enumerated() {
            rankBySource[src] = idx
        }
        return deduplicateCore(records: records) { src, _, _ in
            rankBySource[src] ?? priorityOrder.count
        }
    }

    /// Smart per-model-family deduplication:
    /// - Claude & DeepSeek/Step: Vibe Usage > Local JSONL > TokenAtlas (preserves cacheWrite 5m/1h & reasoning)
    /// - OpenAI/Codex: TokenAtlas > Codex Local > Vibe Usage > CodexBar (covers archived .zst + live)
    /// - Gemini/Antigravity: TokenAtlas > Vibe Usage > Gemini Local (TokenAtlas is live)
    /// - Others (MiniMax/GLM/MiMo): TokenAtlas > Vibe Usage > Local
    public static func deduplicateSmart(records: [TokenUsageRecord]) -> DeduplicationResult {
        deduplicateCore(records: records) { src, provider, normModel in
            if provider == .anthropic {
                switch src {
                case .vibeUsage: return 0
                case .claudeLocal, .dshLocal: return 1
                case .tokenAtlas: return 2
                case .codexBar: return 3
                case .synthetic: return 9
                default: return 5
                }
            } else if provider == .deepseek || normModel.hasPrefix("step-") {
                // TokenAtlas reads DSH session_projcache with exact cacheRead splits;
                // dshLocal (.dshw-usage.json) only has unsplit totals and must stay fallback.
                switch src {
                case .vibeUsage: return 0
                case .tokenAtlas: return 1
                case .dshLocal, .claudeLocal: return 2
                case .codexBar: return 3
                case .synthetic: return 9
                default: return 5
                }
            } else if provider == .openai || normModel.hasPrefix("codex") {
                switch src {
                case .tokenAtlas: return 0
                case .codexLocal: return 1
                case .vibeUsage: return 2
                case .codexBar: return 3
                case .synthetic: return 9
                default: return 5
                }
            } else if provider == .google || normModel.hasPrefix("gemini-") {
                switch src {
                case .tokenAtlas: return 0
                case .vibeUsage: return 1
                case .geminiLocal: return 2
                case .synthetic: return 9
                default: return 5
                }
            } else {
                switch src {
                case .tokenAtlas: return 0
                case .vibeUsage: return 1
                case .dshLocal, .claudeLocal, .codexLocal, .workbuddyLocal: return 2
                case .synthetic: return 9
                default: return 5
                }
            }
        }
    }

    private static func deduplicateCore(
        records: [TokenUsageRecord],
        rankProvider: (TokenDataSourceID, TokenProvider, String) -> Int
    ) -> DeduplicationResult {
        guard !records.isEmpty else {
            return DeduplicationResult(records: [], removedCount: 0, removedBySource: [:])
        }

        // Step 1: exact dedupKey collapse
        var byKey: [String: TokenUsageRecord] = [:]
        var removedCount = 0
        var removedBySource: [TokenDataSourceID: Int] = [:]

        for rec in records {
            let normModel = TokenPricing.normalizeModel(rec.model)
            if let existing = byKey[rec.dedupKey] {
                removedCount += 1
                let existingNorm = TokenPricing.normalizeModel(existing.model)
                let er = rankProvider(existing.source, existing.provider, existingNorm)
                let rr = rankProvider(rec.source, rec.provider, normModel)
                let existingWins = er != rr ? er < rr : existing.tokens.total >= rec.tokens.total
                if existingWins {
                    removedBySource[rec.source, default: 0] += 1
                } else {
                    removedBySource[existing.source, default: 0] += 1
                    byKey[rec.dedupKey] = rec
                }
            } else {
                byKey[rec.dedupKey] = rec
            }
        }

        // Step 2: per (localDay, provider, normalizedModel) choose a single winning source so summaries & logs never stack.
        struct SliceKey: Hashable {
            let day: String
            let provider: TokenProvider
            let model: String
        }
        var winningSourceBySlice: [SliceKey: TokenDataSourceID] = [:]
        for rec in byKey.values {
            let normModel = TokenPricing.normalizeModel(rec.model)
            let key = SliceKey(day: rec.localDay, provider: rec.provider, model: normModel)
            if let existingSource = winningSourceBySlice[key] {
                if rankProvider(rec.source, rec.provider, normModel) < rankProvider(existingSource, rec.provider, normModel) {
                    winningSourceBySlice[key] = rec.source
                }
            } else {
                winningSourceBySlice[key] = rec.source
            }
        }

        var kept: [TokenUsageRecord] = []
        kept.reserveCapacity(byKey.count)
        for rec in byKey.values {
            let normModel = TokenPricing.normalizeModel(rec.model)
            let key = SliceKey(day: rec.localDay, provider: rec.provider, model: normModel)
            if winningSourceBySlice[key] == rec.source {
                kept.append(rec)
            } else {
                removedCount += 1
                removedBySource[rec.source, default: 0] += 1
            }
        }

        kept.sort { lhs, rhs in
            if lhs.timestamp != rhs.timestamp { return lhs.timestamp < rhs.timestamp }
            return lhs.dedupKey < rhs.dedupKey
        }
        return DeduplicationResult(records: kept, removedCount: removedCount, removedBySource: removedBySource)
    }

    // MARK: - Pure Snapshot Builder

    public static func buildSnapshot(
        records: [TokenUsageRecord],
        sources: [UsageSourceStatus],
        dedupRemovedCount: Int = 0,
        period: UsageComparisonPeriod,
        now: Date = Date(),
        calendar: Calendar = .current,
        achievementStore: UsageAchievementStore? = nil,
        persistAchievements: Bool = false,
        isSyntheticPreview: Bool = false
    ) -> TokenUsageSnapshot {
        let ranges = period.resolvedRanges(now: now, calendar: calendar)
        let currentRange = ranges.current
        let previousRange = ranges.previous

        let currentRecords = records.filter { currentRange.contains($0.timestamp) }
        let previousRecords = records.filter { previousRange.contains($0.timestamp) }

        let currentTokens = sumTokens(currentRecords)
        let previousTokens = sumTokens(previousRecords)
        let currentCost = TokenPricing.summarize(records: currentRecords)
        let previousCost = TokenPricing.summarize(records: previousRecords)

        let allTimeTokens = sumTokens(records)
        let allTimeCost = TokenPricing.summarize(records: records)

        let currentDaily = buildDailyBuckets(records: currentRecords, range: currentRange, calendar: calendar)
        let previousDaily = buildDailyBuckets(records: previousRecords, range: previousRange, calendar: calendar)

        let leaderboard = buildLeaderboard(
            records: currentRecords,
            rangeDayCount: currentRange.dayCount,
            totalTokensInScope: currentTokens.total,
            totalPricedUSDInScope: currentCost.pricedUSD
        )

        let groupedAll = Dictionary(grouping: records, by: \.localDay)
        var daySummaries: [DayAchievementSummary] = []
        daySummaries.reserveCapacity(groupedAll.count)

        var peakDayTokens: Int64 = 0
        var peakDay: String? = nil
        var peakDayUSD: Double = 0
        var peakDayOutputTokens: Int64 = 0
        var peakDayCacheReadTokens: Int64 = 0
        var peakDayModelCount = 0
        var peakDayProviderCount = 0
        var lateNightTokens: Int64 = 0
        var earlyMorningTokens: Int64 = 0
        var weekendTokens: Int64 = 0
        var daysOver100M = 0
        var hasHighEfficiencyDay = false
        var activeDaysPerMonth: [String: Int] = [:]
        var activeWeekendSaturdays = Set<Date>()

        for dayKey in groupedAll.keys.sorted() {
            guard let dayRecs = groupedAll[dayKey], let first = dayRecs.first else { continue }
            let dayStart = calendar.startOfDay(for: first.timestamp)
            let isWeekend = isWeekendDay(dayStart, calendar: calendar) || dayRecs.contains(where: \.isWeekend)
            var tok = TokenBreakdown.zero
            var dLate: Int64 = 0
            var dEarly: Int64 = 0
            var dModels = Set<String>()
            var dProviders = Set<String>()

            for r in dayRecs {
                tok += r.tokens
                if r.hasExactHour {
                    if (0...4).contains(r.hourOfDay) { dLate += r.tokens.total }
                    if (5...8).contains(r.hourOfDay) { dEarly += r.tokens.total }
                }
                let norm = TokenPricing.normalizeModel(r.model)
                if r.tokens.total > 0 && !TokenPricing.isIgnoredSyntheticModel(r.model) && norm != "unknown" {
                    dModels.insert(norm)
                    let provLabel = r.providerLabel.isEmpty ? TokenPricing.inferProvider(for: r.model, fallback: r.provider).label : r.providerLabel
                    dProviders.insert(provLabel)
                }
            }
            let dCost = TokenPricing.summarize(records: dayRecs)
            let summary = DayAchievementSummary(
                day: dayKey,
                date: dayStart,
                totalTokens: tok.total,
                inputTokens: tok.input,
                billableInputTokens: tok.billableInputTotal,
                outputTokens: tok.output,
                cacheReadTokens: tok.cacheRead,
                cacheWriteTokens: tok.cacheWrite,
                reasoningTokens: tok.reasoning,
                cacheHitRate: tok.cacheHitRate,
                pricedUSD: dCost.pricedUSD,
                cacheSavedUSD: dCost.cacheSavedUSD,
                distinctModelCount: dModels.count,
                distinctProviderCount: dProviders.count,
                lateNightTokens: dLate,
                earlyMorningTokens: dEarly,
                isWeekend: isWeekend
            )
            daySummaries.append(summary)

            if tok.total > peakDayTokens {
                peakDayTokens = tok.total
                peakDay = dayKey
            }
            if dCost.pricedUSD > peakDayUSD { peakDayUSD = dCost.pricedUSD }
            if tok.output > peakDayOutputTokens { peakDayOutputTokens = tok.output }
            if tok.cacheRead > peakDayCacheReadTokens { peakDayCacheReadTokens = tok.cacheRead }
            if dModels.count > peakDayModelCount { peakDayModelCount = dModels.count }
            if dProviders.count > peakDayProviderCount { peakDayProviderCount = dProviders.count }
            lateNightTokens += dLate
            earlyMorningTokens += dEarly
            if isWeekend && tok.total > 0 {
                weekendTokens += tok.total
                let weekday = calendar.component(.weekday, from: dayStart)
                let weekendSaturday: Date?
                if weekday == 7 {
                    weekendSaturday = dayStart
                } else if weekday == 1 {
                    weekendSaturday = calendar.date(byAdding: .day, value: -1, to: dayStart)
                } else {
                    weekendSaturday = nil
                }
                if let weekendSaturday {
                    activeWeekendSaturdays.insert(calendar.startOfDay(for: weekendSaturday))
                }
            }
            if tok.total >= 100_000_000 { daysOver100M += 1 }
            if tok.total >= 1_000_000 && tok.billableInputTotal > 0 && tok.cacheHitRate >= 0.95 {
                hasHighEfficiencyDay = true
            }
            if tok.total > 0 && dayKey.count >= 7 {
                let ym = String(dayKey.prefix(7))
                activeDaysPerMonth[ym, default: 0] += 1
            }
        }

        let activeDays = daySummaries.filter { $0.totalTokens > 0 }.map(\.date).sorted()
        let streaks = computeStreaks(activeDates: activeDays, now: now, calendar: calendar)
        let longestWeekendStreak = computeLongestWeekendStreak(saturdays: activeWeekendSaturdays, calendar: calendar)
        let maxActiveDaysInMonth = activeDaysPerMonth.values.max() ?? 0

        var distinctModels = Set<String>()
        var distinctProviders = Set<String>()
        for r in records where r.tokens.total > 0 && !TokenPricing.isIgnoredSyntheticModel(r.model) {
            let norm = TokenPricing.normalizeModel(r.model)
            guard norm != "unknown" else { continue }
            distinctModels.insert(norm)
            let provLabel = r.providerLabel.isEmpty ? TokenPricing.inferProvider(for: r.model, fallback: r.provider).label : r.providerLabel
            distinctProviders.insert(provLabel)
        }

        let metrics = UsageAchievementMetrics(
            peakDayTokens: peakDayTokens,
            peakDayUSD: peakDayUSD,
            peakDayOutputTokens: peakDayOutputTokens,
            peakDayCacheReadTokens: peakDayCacheReadTokens,
            peakDayModelCount: peakDayModelCount,
            peakDayProviderCount: peakDayProviderCount,
            totalTokens: allTimeTokens.total,
            totalOutputTokens: allTimeTokens.output,
            totalReasoningTokens: allTimeTokens.reasoning,
            totalUSD: allTimeCost.pricedUSD,
            longestStreakDays: streaks.longest,
            distinctModelCount: distinctModels.count,
            distinctProviderCount: distinctProviders.count,
            cacheSavedUSD: allTimeCost.cacheSavedUSD,
            cacheHitRate: allTimeTokens.cacheHitRate,
            billableInputTokens: allTimeTokens.billableInputTotal,
            lateNightTokens: lateNightTokens,
            earlyMorningTokens: earlyMorningTokens,
            weekendTokens: weekendTokens,
            longestWeekendStreak: longestWeekendStreak,
            maxActiveDaysInMonth: maxActiveDaysInMonth,
            daysOver100M: daysOver100M,
            hasHighEfficiencyDay: hasHighEfficiencyDay
        )

        let evalStore = achievementStore ?? UsageAchievementStore()
        let achResult = evalStore.evaluateFull(
            metrics: metrics,
            daySummaries: daySummaries,
            now: now,
            calendar: calendar,
            persist: persistAchievements
        )

        return TokenUsageSnapshot(
            generatedAt: now,
            comparisonPeriod: period,
            currentRange: currentRange,
            previousRange: previousRange,
            currentTokens: currentTokens,
            previousTokens: previousTokens,
            currentCost: currentCost,
            previousCost: previousCost,
            leaderboard: leaderboard,
            currentDaily: currentDaily,
            previousDaily: previousDaily,
            allTimeTokens: allTimeTokens,
            allTimeCost: allTimeCost,
            peakDayTokens: peakDayTokens,
            peakDay: peakDay,
            currentStreakDays: streaks.current,
            longestStreakDays: streaks.longest,
            distinctModelCount: distinctModels.count,
            achievements: achResult.achievements,
            newlyUnlockedAchievementIDs: achResult.newlyUnlockedIDs,
            sources: sources,
            dedupRemovedCount: dedupRemovedCount,
            isSyntheticPreview: isSyntheticPreview,
            dailyAchievements: achResult.dailyAchievements,
            dailyQuests: achResult.dailyQuests,
            pendingAlerts: achResult.pendingAlerts,
            todayNewlyUnlockedLifetime: achResult.todayNewlyUnlockedLifetime
        )
    }

    private static func computeLongestWeekendStreak(saturdays: Set<Date>, calendar: Calendar) -> Int {
        guard !saturdays.isEmpty else { return 0 }
        let sorted = saturdays.sorted()
        var best = 1
        var run = 1
        for i in 1..<sorted.count {
            let days = calendar.dateComponents([.day], from: sorted[i - 1], to: sorted[i]).day ?? 0
            if days == 7 {
                run += 1
                best = max(best, run)
            } else if days > 7 {
                run = 1
            }
        }
        return best
    }

    private static func sumTokens(_ records: [TokenUsageRecord]) -> TokenBreakdown {
        var total = TokenBreakdown.zero
        for r in records { total += r.tokens }
        return total
    }

    private static func buildLeaderboard(
        records: [TokenUsageRecord],
        rangeDayCount: Int,
        totalTokensInScope: Int64,
        totalPricedUSDInScope: Double
    ) -> [ModelUsageRankItem] {
        struct ModelBucket {
            var provider: TokenProvider
            var providerName: String
            var model: String
            var tokens: TokenBreakdown = .zero
            var pricedUSD: Double = 0
            var hasAnyPriced: Bool = false
            var hasAnyUnpriced: Bool = false
            var cacheSavedUSD: Double = 0
            var sources: Set<TokenDataSourceID> = []
            var days: Set<String> = []
        }

        var buckets: [String: ModelBucket] = [:]
        for r in records {
            let normModel = TokenPricing.normalizeModel(r.model)
            let inferred = TokenPricing.inferProvider(for: r.model, fallback: r.provider)
            let label = r.providerLabel.isEmpty ? inferred.label : r.providerLabel
            let key = "\(inferred.provider.rawValue)|\(label)|\(normModel)"
            var b = buckets[key] ?? ModelBucket(provider: inferred.provider, providerName: label, model: normModel)
            b.tokens += r.tokens
            let eval = TokenPricing.evaluate(model: normModel, provider: inferred.provider, tokens: r.tokens, reportedCostUSD: r.reportedCostUSD)
            if eval.isPriced, let cost = eval.costUSD {
                b.hasAnyPriced = true
                b.pricedUSD += cost
                b.cacheSavedUSD += eval.cacheSavedUSD
            } else {
                b.hasAnyUnpriced = true
            }
            b.sources.insert(r.source)
            if r.tokens.total > 0 { b.days.insert(r.localDay) }
            buckets[key] = b
        }

        let safeDays = Double(max(1, rangeDayCount))
        let rows: [ModelUsageRankItem] = buckets.map { key, b in
            let isPriced = b.hasAnyPriced && !b.hasAnyUnpriced
            let tokenShare = totalTokensInScope > 0 ? Double(b.tokens.total) / Double(totalTokensInScope) : 0
            let costShare: Double? = (isPriced && totalPricedUSDInScope > 0) ? (b.pricedUSD / totalPricedUSDInScope) : nil
            return ModelUsageRankItem(
                id: key,
                rank: 0,
                provider: b.provider,
                providerName: b.providerName,
                model: b.model,
                displayName: TokenPricing.displayName(for: b.model),
                tokens: b.tokens,
                tokenShare: tokenShare,
                dailyAverageTokens: Double(b.tokens.total) / safeDays,
                costUSD: isPriced ? b.pricedUSD : nil,
                isPriced: isPriced,
                costShare: costShare,
                cacheSavedUSD: b.cacheSavedUSD,
                sources: b.sources.sorted { $0.rawValue < $1.rawValue },
                activeDays: b.days.count
            )
        }

        return rows
            .sorted { lhs, rhs in
                if lhs.tokens.total != rhs.tokens.total { return lhs.tokens.total > rhs.tokens.total }
                return lhs.model < rhs.model
            }
            .enumerated()
            .map { idx, row in
                var copy = row
                copy.rank = idx + 1
                return copy
            }
    }

    private static func buildDailyBuckets(records: [TokenUsageRecord], range: UsageDateRange, calendar: Calendar) -> [DailyUsageBucket] {
        let grouped = Dictionary(grouping: records, by: \.localDay)
        var cursor = calendar.startOfDay(for: range.start)
        let endDay = calendar.startOfDay(for: range.inclusiveEndDisplay)
        var output: [DailyUsageBucket] = []
        var guardCount = 0

        while cursor <= endDay && guardCount < 400 {
            let dayStr = TokenUsageFormatter.localDayString(for: cursor, calendar: calendar)
            let dayRecs = grouped[dayStr] ?? []
            let weekday = calendar.component(.weekday, from: cursor)
            let isWeekend = (weekday == 1 || weekday == 7)
            output.append(makeDailyBucket(day: dayStr, date: cursor, isWeekend: isWeekend, records: dayRecs))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
            guardCount += 1
        }
        return output
    }

    private static func buildAllDailyBuckets(records: [TokenUsageRecord], calendar: Calendar) -> [DailyUsageBucket] {
        let grouped = Dictionary(grouping: records, by: \.localDay)
        return grouped.keys.sorted().compactMap { dayStr in
            guard let dayRecs = grouped[dayStr], let first = dayRecs.first else { return nil }
            let dayStart = calendar.startOfDay(for: first.timestamp)
            let weekday = calendar.component(.weekday, from: dayStart)
            let isWeekend = (weekday == 1 || weekday == 7) || dayRecs.contains(where: \.isWeekend)
            return makeDailyBucket(day: dayStr, date: dayStart, isWeekend: isWeekend, records: dayRecs)
        }
    }

    private static func makeDailyBucket(day: String, date: Date, isWeekend: Bool, records: [TokenUsageRecord]) -> DailyUsageBucket {
        var tokens = TokenBreakdown.zero
        var byProvider: [String: Int64] = [:]
        var byModel: [String: Int64] = [:]
        var lateNight: Int64 = 0

        for r in records {
            tokens += r.tokens
            byProvider[r.provider.rawValue, default: 0] += r.tokens.total
            byModel[TokenPricing.normalizeModel(r.model), default: 0] += r.tokens.total
            if r.hasExactHour && (0...4).contains(r.hourOfDay) {
                lateNight += r.tokens.total
            }
        }
        return DailyUsageBucket(
            day: day,
            date: date,
            tokens: tokens,
            cost: TokenPricing.summarize(records: records),
            byProvider: byProvider,
            byModel: byModel,
            isWeekend: isWeekend,
            lateNightTokens: lateNight
        )
    }

    private static func computeStreaks(activeDates: [Date], now: Date, calendar: Calendar) -> (current: Int, longest: Int) {
        let uniqueDays = Set(activeDates.map { calendar.startOfDay(for: $0) }).sorted()
        guard !uniqueDays.isEmpty else { return (0, 0) }

        var longest = 1
        var run = 1
        for i in 1..<uniqueDays.count {
            let diff = calendar.dateComponents([.day], from: uniqueDays[i - 1], to: uniqueDays[i]).day ?? 0
            if diff == 1 {
                run += 1
                longest = max(longest, run)
            } else if diff > 1 {
                run = 1
            }
        }

        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today.addingTimeInterval(-86_400)
        guard let last = uniqueDays.last, last == today || last == yesterday else {
            return (0, longest)
        }
        var current = 1
        var idx = uniqueDays.count - 1
        while idx > 0 {
            let diff = calendar.dateComponents([.day], from: uniqueDays[idx - 1], to: uniqueDays[idx]).day ?? 0
            if diff == 1 {
                current += 1
                idx -= 1
            } else {
                break
            }
        }
        return (current, longest)
    }

    // MARK: - Source 1: TokenAtlas (summary.json)

    private func readTokenAtlasCached(now: Date) -> CachedSourceResult {
        let dir = homeDirectory.appendingPathComponent("Library/Application Support/org.example.TokenAtlas", isDirectory: true)
        let summaryURL = dir.appendingPathComponent("summary.json", isDirectory: false)
        let cursorCacheURL = dir.appendingPathComponent("cursor-local-cache.json", isDirectory: false)

        guard let summarySig = signature(for: summaryURL) else {
            return CachedSourceResult(
                signature: [:],
                records: [],
                status: UsageSourceStatus(
                    id: .tokenAtlas,
                    health: .missing,
                    nextStepHint: "未检测到 TokenAtlas（Agent用量），可从本机安装以获得 Codex/Antigravity 全量汇总。"
                )
            )
        }

        var sigMap: [String: FileCacheSignature] = ["summary": summarySig]
        if let cursorSig = signature(for: cursorCacheURL) {
            sigMap["cursor"] = cursorSig
        }
        if let cached = sourceCache[.tokenAtlas], cached.signature == sigMap {
            return cached
        }

        let parsed = Self.parseTokenAtlasSummary(at: summaryURL, cursorCacheURL: cursorCacheURL, now: now)
        let result = CachedSourceResult(signature: sigMap, records: parsed.records, status: parsed.status)
        sourceCache[.tokenAtlas] = result
        return result
    }

    public static func parseTokenAtlasSummary(
        at summaryURL: URL,
        cursorCacheURL: URL? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> (records: [TokenUsageRecord], status: UsageSourceStatus) {
        guard let data = try? Data(contentsOf: summaryURL),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return (
                [],
                UsageSourceStatus(
                    id: .tokenAtlas,
                    health: .error,
                    statusText: "摘要解析失败",
                    nextStepHint: "请打开「Agent用量」刷新一次，确认 summary.json 写入完成后再重试。"
                )
            )
        }

        let updatedEpoch = (root["updated"] as? NSNumber)?.doubleValue
        let lastUpdated = updatedEpoch.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
        let daysDict = root["days"] as? [String: Any] ?? [:]
        let modelsDict = root["models"] as? [String: Any] ?? [:]
        let extraDays = root["extraDays"] as? [String: [String: [String: Any]]] ?? [:]
        let tokenParts = root["tokenParts"] as? [String: [String: [Any]]] ?? [:]

        var records: [TokenUsageRecord] = []

        // 1. Primary slots: models[day] = [{codexModel: total}, {antiModel: total}]
        let modelDays = Set(daysDict.keys).union(modelsDict.keys)
        for day in modelDays.sorted() {
            guard let dayDate = parseLocalDay(day, calendar: calendar) else { continue }
            let midDay = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: dayDate) ?? dayDate
            let isWeekend = isWeekendDay(dayDate, calendar: calendar)
            let daySlots = modelsDict[day] as? [Any] ?? []
            let dayTotals = daysDict[day] as? [Any] ?? []
            let dayParts = tokenParts[day] ?? [:]

            let slotConfigs: [(slotIndex: Int, partKey: String, fallbackProvider: TokenProvider, fallbackModel: String)] = [
                (0, "codex", .openai, "gpt-unknown"),
                (1, "anti", .google, "gemini-unknown")
            ]

            for cfg in slotConfigs {
                var modelTotals: [String: Int64] = [:]
                var rawByNorm: [String: String] = [:]
                if cfg.slotIndex < daySlots.count, let map = daySlots[cfg.slotIndex] as? [String: Any] {
                    for (modelName, val) in map {
                        let total = asInt64(val)
                        if total > 0 && !TokenPricing.isIgnoredSyntheticModel(modelName) {
                            let norm = TokenPricing.normalizeModel(modelName)
                            modelTotals[norm, default: 0] += total
                            if rawByNorm[norm] == nil || modelName == norm {
                                rawByNorm[norm] = modelName
                            }
                        }
                    }
                }
                if modelTotals.isEmpty, cfg.slotIndex < dayTotals.count {
                    let slotTotal = asInt64(dayTotals[cfg.slotIndex])
                    if slotTotal > 0 {
                        modelTotals[cfg.fallbackModel] = slotTotal
                        rawByNorm[cfg.fallbackModel] = cfg.fallbackModel
                    }
                }
                guard !modelTotals.isEmpty else { continue }

                let parts = parseThreePartArray(dayParts[cfg.partKey])
                let allocated = allocateParts(modelTotals: modelTotals, parts: parts)
                for (normModel, breakdown) in allocated.sorted(by: { $0.key < $1.key }) {
                    let rawName = rawByNorm[normModel] ?? normModel
                    let inferred = TokenPricing.inferProvider(for: normModel, fallback: cfg.fallbackProvider)
                    records.append(TokenUsageRecord(
                        dedupKey: "ta|\(cfg.partKey)|\(day)|\(normModel)",
                        timestamp: midDay,
                        localDay: day,
                        hourOfDay: 12,
                        isWeekend: isWeekend,
                        provider: inferred.provider,
                        providerLabel: inferred.label,
                        model: normModel,
                        rawModel: rawName,
                        source: .tokenAtlas,
                        tokens: breakdown,
                        hasExactHour: false
                    ))
                }
            }
        }

        // 2. extraDays[providerKey][day][model] = total (classify provider strictly by model name!)
        for (providerKey, dayMap) in extraDays.sorted(by: { $0.key < $1.key }) {
            for (day, modelMap) in dayMap.sorted(by: { $0.key < $1.key }) {
                guard let dayDate = parseLocalDay(day, calendar: calendar) else { continue }
                let midDay = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: dayDate) ?? dayDate
                let isWeekend = isWeekendDay(dayDate, calendar: calendar)
                var modelTotals: [String: Int64] = [:]
                var rawByNorm: [String: String] = [:]
                for (modelName, val) in modelMap {
                    let total = asInt64(val)
                    if total > 0 && !TokenPricing.isIgnoredSyntheticModel(modelName) {
                        let norm = TokenPricing.normalizeModel(modelName)
                        modelTotals[norm, default: 0] += total
                        if rawByNorm[norm] == nil || modelName == norm {
                            rawByNorm[norm] = modelName
                        }
                    }
                }
                guard !modelTotals.isEmpty else { continue }

                let parts = parseThreePartArray(tokenParts[day]?[providerKey])
                let allocated = allocateParts(modelTotals: modelTotals, parts: parts)
                for (normModel, breakdown) in allocated.sorted(by: { $0.key < $1.key }) {
                    let rawName = rawByNorm[normModel] ?? normModel
                    let inferred = TokenPricing.inferProvider(for: normModel, fallback: TokenProvider.infer(providerHint: providerKey, model: normModel))
                    records.append(TokenUsageRecord(
                        dedupKey: "ta|\(providerKey)|\(day)|\(normModel)",
                        timestamp: midDay,
                        localDay: day,
                        hourOfDay: 12,
                        isWeekend: isWeekend,
                        provider: inferred.provider,
                        providerLabel: inferred.label,
                        model: normModel,
                        rawModel: rawName,
                        source: .tokenAtlas,
                        tokens: breakdown,
                        hasExactHour: false
                    ))
                }
            }
        }

        var cursorNote: String? = nil
        if let cursorCacheURL,
           let cData = try? Data(contentsOf: cursorCacheURL),
           let cRoot = (try? JSONSerialization.jsonObject(with: cData)) as? [String: Any],
           let metrics = cRoot["metrics"] as? [String: Any],
           let rows = metrics["cursorAssistantRows"] as? NSNumber,
           rows.intValue > 0 {
            cursorNote = "另见 Cursor 无 Token 行数 \(rows.intValue)"
        }

        let totalTokens = records.reduce(Int64(0)) { $0 + $1.tokens.total }
        let isStale = lastUpdated.map { now.timeIntervalSince($0) > 86_400 } ?? false
        let baseStatus = records.isEmpty ? "暂无记录" : (isStale ? "数据偏旧" : "实时汇总")
        let statusText = [baseStatus, cursorNote].compactMap { $0 }.joined(separator: " · ")

        return (
            records,
            UsageSourceStatus(
                id: .tokenAtlas,
                health: records.isEmpty ? .empty : (isStale ? .stale : .active),
                recordCount: records.count,
                totalTokens: totalTokens,
                lastUpdated: lastUpdated,
                statusText: statusText,
                nextStepHint: isStale ? "超过 24 小时未更新，可打开「Agent用量」重新扫描。" : nil
            )
        )
    }

    // MARK: - Source 2: Vibe Usage (cache/parser-index-v2.sqlite, READONLY)

    private func readVibeUsageCached(now: Date) -> CachedSourceResult {
        let dbURL = homeDirectory.appendingPathComponent(".vibe-usage/cache/parser-index-v2.sqlite", isDirectory: false)
        let walURL = homeDirectory.appendingPathComponent(".vibe-usage/cache/parser-index-v2.sqlite-wal", isDirectory: false)

        guard let dbSig = signature(for: dbURL) else {
            return CachedSourceResult(
                signature: [:],
                records: [],
                status: UsageSourceStatus(
                    id: .vibeUsage,
                    health: .missing,
                    nextStepHint: "未检测到 Vibe Usage 本地索引，不影响 TokenAtlas 与本地日志统计。"
                )
            )
        }

        var sigMap: [String: FileCacheSignature] = ["db": dbSig]
        if let walSig = signature(for: walURL) {
            sigMap["wal"] = walSig
        }
        if let cached = sourceCache[.vibeUsage], cached.signature == sigMap {
            return cached
        }

        let parsed = Self.parseVibeUsageSQLite(at: dbURL, modifiedAt: dbSig.modificationDate, now: now)
        let result = CachedSourceResult(signature: sigMap, records: parsed.records, status: parsed.status)
        sourceCache[.vibeUsage] = result
        return result
    }

    public static func parseVibeUsageSQLite(
        at dbURL: URL,
        modifiedAt: Date? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> (records: [TokenUsageRecord], status: UsageSourceStatus) {
        guard let db = openSQLiteReadOnly(at: dbURL) else {
            return (
                [],
                UsageSourceStatus(
                    id: .vibeUsage,
                    health: .error,
                    statusText: "数据库只读打开失败",
                    nextStepHint: "确认 ~/.vibe-usage/cache/parser-index-v2.sqlite 可读且未被异常损坏。"
                )
            )
        }
        defer { sqlite3_close(db) }

        var records: [TokenUsageRecord] = []
        var latestUpdatedAt: Date? = modifiedAt

        // 1. source_snapshots: pick MAX(algo_version) per source (claude-code, dsh, etc.)
        let snapSQL = """
            SELECT s.source, s.payload, s.updated_at
            FROM source_snapshots s
            INNER JOIN (
                SELECT source, MAX(algo_version) AS max_ver
                FROM source_snapshots
                GROUP BY source
            ) m ON s.source = m.source AND s.algo_version = m.max_ver
            """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, snapSQL, -1, &stmt, nil) == SQLITE_OK, let stmt {
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let sourceCStr = sqlite3_column_text(stmt, 0),
                      let payloadCStr = sqlite3_column_text(stmt, 1) else { continue }
                let sourceName = String(cString: sourceCStr)
                let payloadStr = String(cString: payloadCStr)
                let colType = sqlite3_column_type(stmt, 2)
                switch colType {
                case SQLITE_TEXT:
                    if let tsText = sqlite3_column_text(stmt, 2) {
                        let str = String(cString: tsText)
                        if let d = parseISO8601(str) {
                            latestUpdatedAt = max(latestUpdatedAt ?? d, d)
                        } else if let num = Double(str), num > 1_000_000_000 {
                            let d = Date(timeIntervalSince1970: num > 10_000_000_000 ? num / 1000 : num)
                            latestUpdatedAt = max(latestUpdatedAt ?? d, d)
                        }
                    }
                case SQLITE_INTEGER, SQLITE_FLOAT:
                    let tsVal = sqlite3_column_double(stmt, 2)
                    if tsVal > 1_000_000_000 {
                        let d = Date(timeIntervalSince1970: tsVal > 10_000_000_000 ? tsVal / 1000 : tsVal)
                        latestUpdatedAt = max(latestUpdatedAt ?? d, d)
                    }
                default:
                    break
                }
                guard let data = payloadStr.data(using: .utf8),
                      let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let buckets = obj["buckets"] as? [[String: Any]] else { continue }

                for bucket in buckets {
                    guard let modelRaw = bucket["model"] as? String,
                          !TokenPricing.isIgnoredSyntheticModel(modelRaw),
                          let startStr = bucket["bucketStart"] as? String,
                          let bucketDate = parseISO8601(startStr) else { continue }

                    // Recompute strictly from parts — Vibe Usage claude-code totalTokens omits cachedInputTokens!
                    let input = asInt64(bucket["inputTokens"])
                    let output = asInt64(bucket["outputTokens"])
                    let cacheRead = asInt64(bucket["cachedInputTokens"])
                    let cacheWrite5m = asInt64(bucket["cacheCreation5mTokens"])
                    let cacheWrite1h = asInt64(bucket["cacheCreation1hTokens"])
                    let reasoning = asInt64(bucket["reasoningOutputTokens"])
                    let breakdown = TokenBreakdown(
                        input: input,
                        output: output,
                        cacheRead: cacheRead,
                        cacheWrite: cacheWrite5m + cacheWrite1h,
                        reasoning: reasoning
                    )
                    guard !breakdown.isZero else { continue }

                    let localDay = TokenUsageFormatter.localDayString(for: bucketDate, calendar: calendar)
                    let dayStart = calendar.startOfDay(for: bucketDate)
                    let midDay = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: dayStart) ?? dayStart
                    let isWeekend = isWeekendDay(dayStart, calendar: calendar)
                    let normModel = TokenPricing.normalizeModel(modelRaw)
                    let inferred = TokenPricing.inferProvider(for: modelRaw)

                    records.append(TokenUsageRecord(
                        dedupKey: "vu|\(sourceName)|\(localDay)|\(normModel)|\(Int(bucketDate.timeIntervalSince1970))",
                        timestamp: midDay,
                        localDay: localDay,
                        hourOfDay: 12,
                        isWeekend: isWeekend,
                        provider: inferred.provider,
                        providerLabel: inferred.label,
                        model: normModel,
                        rawModel: modelRaw,
                        source: .vibeUsage,
                        tokens: breakdown,
                        hasExactHour: false
                    ))
                }
            }
        }

        // 2. file_entries: antigravity MAX(algo_version), dedup by responseId
        let entrySQL = """
            SELECT f.source, f.payload
            FROM file_entries f
            INNER JOIN (
                SELECT source, MAX(algo_version) AS max_ver
                FROM file_entries
                GROUP BY source
            ) m ON f.source = m.source AND f.algo_version = m.max_ver
            """
        var entryStmt: OpaquePointer?
        var seenResponseIDs = Set<String>()
        if sqlite3_prepare_v2(db, entrySQL, -1, &entryStmt, nil) == SQLITE_OK, let entryStmt {
            defer { sqlite3_finalize(entryStmt) }
            while sqlite3_step(entryStmt) == SQLITE_ROW {
                guard let sourceCStr = sqlite3_column_text(entryStmt, 0),
                      let payloadCStr = sqlite3_column_text(entryStmt, 1) else { continue }
                let sourceName = String(cString: sourceCStr)
                guard let data = String(cString: payloadCStr).data(using: .utf8),
                      let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let recs = obj["records"] as? [[String: Any]] else { continue }

                for item in recs {
                    if let rid = item["responseId"] as? String, !rid.isEmpty {
                        if !seenResponseIDs.insert(rid).inserted { continue }
                    }
                    guard let modelRaw = item["model"] as? String,
                          !TokenPricing.isIgnoredSyntheticModel(modelRaw) else { continue }
                    let tsMs = (item["tsMs"] as? NSNumber)?.doubleValue ?? 0
                    guard tsMs > 1_000_000_000 else { continue }
                    let date = Date(timeIntervalSince1970: tsMs > 10_000_000_000 ? tsMs / 1000 : tsMs)

                    let breakdown = TokenBreakdown(
                        input: asInt64(item["inputTokens"]),
                        output: asInt64(item["outputTokens"]),
                        cacheRead: asInt64(item["cachedInputTokens"]),
                        cacheWrite: asInt64(item["cacheCreation5mTokens"]) + asInt64(item["cacheCreation1hTokens"]),
                        reasoning: asInt64(item["reasoningOutputTokens"])
                    )
                    guard !breakdown.isZero else { continue }

                    let localDay = TokenUsageFormatter.localDayString(for: date, calendar: calendar)
                    let hour = calendar.component(.hour, from: date)
                    let isWeekend = isWeekendDay(date, calendar: calendar)
                    let normModel = TokenPricing.normalizeModel(modelRaw)
                    let inferred = TokenPricing.inferProvider(for: modelRaw, fallback: .google)
                    let ridKey = (item["responseId"] as? String) ?? "\(Int64(tsMs))"

                    records.append(TokenUsageRecord(
                        dedupKey: "vu-rec|\(sourceName)|\(ridKey)",
                        timestamp: date,
                        localDay: localDay,
                        hourOfDay: hour,
                        isWeekend: isWeekend,
                        provider: inferred.provider,
                        providerLabel: inferred.label,
                        model: normModel,
                        rawModel: modelRaw,
                        source: .vibeUsage,
                        tokens: breakdown,
                        hasExactHour: true
                    ))
                }
            }
        }

        let totalTokens = records.reduce(Int64(0)) { $0 + $1.tokens.total }
        let isStale = latestUpdatedAt.map { now.timeIntervalSince($0) > 48 * 3600 } ?? false
        let staleLabel: String
        if isStale, let dt = latestUpdatedAt {
            staleLabel = "历史记录（至 \(TokenUsageFormatter.localDayString(for: dt, calendar: calendar))）"
        } else {
            staleLabel = records.isEmpty ? "暂无记录" : "精确分项已读取"
        }

        return (
            records,
            UsageSourceStatus(
                id: .vibeUsage,
                health: records.isEmpty ? .empty : (isStale ? .stale : .active),
                recordCount: records.count,
                totalTokens: totalTokens,
                lastUpdated: latestUpdatedAt,
                statusText: staleLabel,
                nextStepHint: isStale ? "Vibe Usage 超过 48 小时未更新，已保留历史精确缓存写入拆分；新数据由 TokenAtlas 与本地日志补齐。" : nil
            )
        )
    }

    // MARK: - Source 3: CodexBar (Graceful check, no TCC bypass)

    private func readCodexBarStatus() -> UsageSourceStatus {
        let appExists = FileManager.default.fileExists(atPath: "/Applications/CodexBar.app")
        let configExists = FileManager.default.fileExists(atPath: homeDirectory.appendingPathComponent(".codexbar/config.json").path)
        if !appExists {
            return UsageSourceStatus(
                id: .codexBar,
                health: .missing,
                statusText: configExists ? "仅配置（未装 App）" : "未安装",
                nextStepHint: "未安装 CodexBar.app，不影响其他数据源；如需补充额度窗口可自行安装。"
            )
        }
        return UsageSourceStatus(
            id: .codexBar,
            health: .empty,
            statusText: "未发现可读取 Token 缓存",
            nextStepHint: "CodexBar 仅提供实时额度窗口，Token 历史已由 TokenAtlas 与本地日志统计。"
        )
    }

    // MARK: - Source 4: Codex Local JSONL (~/.codex/sessions)

    private func readCodexLocalCached(
        now: Date,
        tokenAtlasIsFresh: Bool,
        tokenAtlasLatestDay: String?
    ) -> CachedSourceResult {
        let sessionsDir = homeDirectory.appendingPathComponent(".codex/sessions", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: sessionsDir.path) else {
            return CachedSourceResult(
                signature: [:],
                records: [],
                status: UsageSourceStatus(
                    id: .codexLocal,
                    health: .missing,
                    nextStepHint: "运行 Codex 后会自动生成本地会话用量日志。"
                )
            )
        }

        // Skip heavy full scan when TokenAtlas summary is fresh (<= 15 min) — only parse files modified today.
        let floorDate: Date?
        if tokenAtlasIsFresh {
            floorDate = Calendar.current.startOfDay(for: now)
        } else if let latestDay = tokenAtlasLatestDay, let d = Self.parseLocalDay(latestDay, calendar: .current) {
            floorDate = d.addingTimeInterval(-86_400)
        } else {
            floorDate = nil
        }

        var collected: [TokenUsageRecord] = []
        var scannedCount = 0
        var seenCacheKeys = Set<String>()
        let enumerator = fm.enumerator(
            at: sessionsDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        )

        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "jsonl",
                  let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
                  vals.isRegularFile == true else { continue }
            if let floorDate, let mod = vals.contentModificationDate, mod < floorDate {
                continue
            }
            let sig = FileCacheSignature(modificationDate: vals.contentModificationDate, sizeBytes: Int64(vals.fileSize ?? 0))
            let cacheKey = "codex|\(url.path)"
            seenCacheKeys.insert(cacheKey)
            scannedCount += 1
            if let hit = jsonlFileCache[cacheKey], hit.signature == sig {
                collected.append(contentsOf: hit.records)
            } else {
                let parsed = Self.parseCodexSessionJSONL(at: url)
                jsonlFileCache[cacheKey] = CachedJSONLFile(signature: sig, records: parsed)
                collected.append(contentsOf: parsed)
            }
        }
        jsonlFileCache = jsonlFileCache.filter { !$0.key.hasPrefix("codex|") || seenCacheKeys.contains($0.key) }

        let totalTokens = collected.reduce(Int64(0)) { $0 + $1.tokens.total }
        let note = tokenAtlasIsFresh ? "增量补缺（主源由 TokenAtlas 实时汇总）" : (collected.isEmpty ? "暂无新记录" : "已读取 \(scannedCount) 个会话文件")
        return CachedSourceResult(
            signature: [:],
            records: collected,
            status: UsageSourceStatus(
                id: .codexLocal,
                health: collected.isEmpty ? .empty : .active,
                recordCount: collected.count,
                totalTokens: totalTokens,
                lastUpdated: now,
                statusText: note
            )
        )
    }

    /// Streams a JSONL file in fixed-size chunks inside autoreleasepools so large active logs
    /// never allocate full-file Strings or spike memory. Single lines larger than `maxLineBytes`
    /// (e.g., inline media payloads) are discarded cleanly until the next newline.
    private static func forEachJSONLLine(
        at url: URL,
        chunkBytes: Int = 128 * 1024,
        maxLineBytes: Int = 8 * 1024 * 1024,
        _ body: (Data) -> Void
    ) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        var carry = Data()
        var skippingOversized = false

        while true {
            var eof = false
            autoreleasepool {
                guard let chunk = try? handle.read(upToCount: chunkBytes), !chunk.isEmpty else {
                    eof = true
                    return
                }
                var cursor = chunk.startIndex
                while cursor < chunk.endIndex {
                    if let nl = chunk[cursor...].firstIndex(of: 0x0A) {
                        if skippingOversized {
                            skippingOversized = false
                            carry.removeAll(keepingCapacity: true)
                        } else {
                            if carry.isEmpty {
                                let slice = chunk[cursor..<nl]
                                if !slice.isEmpty { body(Data(slice)) }
                            } else {
                                if carry.count + chunk.distance(from: cursor, to: nl) <= maxLineBytes {
                                    carry.append(chunk[cursor..<nl])
                                    if !carry.isEmpty { body(carry) }
                                }
                                carry.removeAll(keepingCapacity: true)
                            }
                        }
                        cursor = chunk.index(after: nl)
                    } else {
                        let tail = chunk[cursor...]
                        if !skippingOversized {
                            if carry.count + tail.count > maxLineBytes {
                                skippingOversized = true
                                carry.removeAll(keepingCapacity: false)
                            } else {
                                carry.append(tail)
                            }
                        }
                        cursor = chunk.endIndex
                    }
                }
            }
            if eof { break }
        }
        if !skippingOversized && !carry.isEmpty {
            autoreleasepool { body(carry) }
        }
    }

    private static let turnContextMarker = Data("\"turn_context\"".utf8)
    private static let tokenCountMarker = Data("\"token_count\"".utf8)
    private static let usageMarker = Data("\"usage\"".utf8)
    private static let modelMarker = Data("\"model\"".utf8)

    /// Reads ONLY token counts, timestamp, and model from Codex JSONL. Never reads prompts or message content.
    public static func parseCodexSessionJSONL(at url: URL, calendar: Calendar = .current) -> [TokenUsageRecord] {
        let fileTag = String(url.lastPathComponent.hashValue & 0xFFFF_FFFF)
        var currentModel = "codex-unknown"
        var records: [TokenUsageRecord] = []
        var lineIdx = 0

        forEachJSONLLine(at: url) { lineData in
            lineIdx += 1
            // Fast raw-byte guard avoids JSON decoding irrelevant message lines!
            if lineData.range(of: turnContextMarker) == nil && lineData.range(of: tokenCountMarker) == nil {
                return
            }
            guard let obj = (try? JSONSerialization.jsonObject(with: lineData)) as? [String: Any],
                  let type = obj["type"] as? String else { return }

            if type == "turn_context",
               let payload = obj["payload"] as? [String: Any],
               let model = payload["model"] as? String,
               !model.isEmpty {
                currentModel = model
                return
            }
            if type == "event_msg",
               let payload = obj["payload"] as? [String: Any],
               payload["type"] as? String == "token_count",
               let info = payload["info"] as? [String: Any],
               let last = info["last_token_usage"] as? [String: Any] {
                if TokenPricing.isIgnoredSyntheticModel(currentModel) { return }
                guard let tsStr = obj["timestamp"] as? String,
                      let date = parseISO8601(tsStr) else { return }

                // Critical Codex invariant: `input_tokens` INCLUDES `cached_input_tokens` and `cache_write_input_tokens`.
                let inputTotal = asInt64(last["input_tokens"])
                let cacheRead = asInt64(last["cached_input_tokens"])
                let cacheWrite = asInt64(last["cache_write_input_tokens"])
                let freshInput = max(0, inputTotal - cacheRead - cacheWrite)
                let outputRaw = asInt64(last["output_tokens"])
                let reasoning = asInt64(last["reasoning_output_tokens"])
                let includesReasoning = (info["last_usage_includes_reasoning"] as? Bool) ?? true
                let effectiveOutput = includesReasoning ? outputRaw : (outputRaw + reasoning)

                let breakdown = TokenBreakdown(
                    input: freshInput,
                    output: effectiveOutput,
                    cacheRead: cacheRead,
                    cacheWrite: cacheWrite,
                    reasoning: reasoning
                )
                guard !breakdown.isZero else { return }

                let localDay = TokenUsageFormatter.localDayString(for: date, calendar: calendar)
                let hour = calendar.component(.hour, from: date)
                let isWeekend = isWeekendDay(date, calendar: calendar)
                let normModel = TokenPricing.normalizeModel(currentModel)
                let inferred = TokenPricing.inferProvider(for: currentModel, fallback: .openai)

                records.append(TokenUsageRecord(
                    dedupKey: "codex|\(fileTag)|\(lineIdx)|\(normModel)",
                    timestamp: date,
                    localDay: localDay,
                    hourOfDay: hour,
                    isWeekend: isWeekend,
                    provider: inferred.provider,
                    providerLabel: inferred.label,
                    model: normModel,
                    rawModel: currentModel,
                    source: .codexLocal,
                    tokens: breakdown,
                    hasExactHour: true
                ))
            }
        }
        return records
    }

    // MARK: - Source 5: Claude Local JSONL (~/.claude/projects)

    private func readClaudeLocalCached(now: Date, floorDay: String?) -> CachedSourceResult {
        let projectsDir = homeDirectory.appendingPathComponent(".claude/projects", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: projectsDir.path) else {
            return CachedSourceResult(
                signature: [:],
                records: [],
                status: UsageSourceStatus(
                    id: .claudeLocal,
                    health: .missing,
                    nextStepHint: "运行 Claude Code 后会自动生成本地统计日志。"
                )
            )
        }

        let floorDate = floorDay.flatMap { Self.parseLocalDay($0, calendar: .current) }
        var collected: [TokenUsageRecord] = []
        var scannedCount = 0
        var seenCacheKeys = Set<String>()
        let enumerator = fm.enumerator(
            at: projectsDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        )

        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "jsonl",
                  let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
                  vals.isRegularFile == true else { continue }
            if let floorDate, let mod = vals.contentModificationDate, mod < floorDate {
                continue
            }
            let sig = FileCacheSignature(modificationDate: vals.contentModificationDate, sizeBytes: Int64(vals.fileSize ?? 0))
            let cacheKey = "claude|\(url.path)"
            seenCacheKeys.insert(cacheKey)
            scannedCount += 1
            if let hit = jsonlFileCache[cacheKey], hit.signature == sig {
                collected.append(contentsOf: hit.records)
            } else {
                let parsed = Self.parseClaudeProjectJSONL(at: url)
                jsonlFileCache[cacheKey] = CachedJSONLFile(signature: sig, records: parsed)
                collected.append(contentsOf: parsed)
            }
        }
        jsonlFileCache = jsonlFileCache.filter { !$0.key.hasPrefix("claude|") || seenCacheKeys.contains($0.key) }

        let totalTokens = collected.reduce(Int64(0)) { $0 + $1.tokens.total }
        return CachedSourceResult(
            signature: [:],
            records: collected,
            status: UsageSourceStatus(
                id: .claudeLocal,
                health: collected.isEmpty ? .empty : .active,
                recordCount: collected.count,
                totalTokens: totalTokens,
                lastUpdated: now,
                statusText: collected.isEmpty ? "无增量新日志" : "增量补缺（\(scannedCount) 个文件）"
            )
        )
    }

    /// Reads ONLY timestamp, requestId/uuid, model, and numeric usage from Claude JSONL. Never reads text.
    public static func parseClaudeProjectJSONL(at url: URL, calendar: Calendar = .current) -> [TokenUsageRecord] {
        var byRequest: [String: TokenUsageRecord] = [:]
        var fallbackIdx = 0

        forEachJSONLLine(at: url) { lineData in
            if lineData.range(of: usageMarker) == nil || lineData.range(of: modelMarker) == nil {
                return
            }
            guard let obj = (try? JSONSerialization.jsonObject(with: lineData)) as? [String: Any],
                  let msg = obj["message"] as? [String: Any],
                  let modelRaw = msg["model"] as? String,
                  !TokenPricing.isIgnoredSyntheticModel(modelRaw),
                  let usage = msg["usage"] as? [String: Any] else { return }

            let input = asInt64(usage["input_tokens"])
            let output = asInt64(usage["output_tokens"])
            let cacheRead = asInt64(usage["cache_read_input_tokens"])
            var cacheWrite = asInt64(usage["cache_creation_input_tokens"])
            if cacheWrite == 0, let cc = usage["cache_creation"] as? [String: Any] {
                cacheWrite = asInt64(cc["ephemeral_5m_input_tokens"]) + asInt64(cc["ephemeral_1h_input_tokens"])
            }
            let breakdown = TokenBreakdown(input: input, output: output, cacheRead: cacheRead, cacheWrite: cacheWrite)
            guard !breakdown.isZero else { return }

            guard let tsStr = obj["timestamp"] as? String,
                  let date = parseISO8601(tsStr) else { return }
            let localDay = TokenUsageFormatter.localDayString(for: date, calendar: calendar)
            let hour = calendar.component(.hour, from: date)
            let isWeekend = isWeekendDay(date, calendar: calendar)
            let normModel = TokenPricing.normalizeModel(modelRaw)
            let inferred = TokenPricing.inferProvider(for: modelRaw, fallback: .anthropic)

            let dedupID: String
            if let reqID = obj["requestId"] as? String, !reqID.isEmpty {
                dedupID = "claude-req|\(reqID)"
            } else if let uuid = obj["uuid"] as? String, !uuid.isEmpty {
                dedupID = "claude-uuid|\(uuid)"
            } else {
                fallbackIdx += 1
                dedupID = "claude-line|\(url.lastPathComponent.hashValue)|\(fallbackIdx)"
            }

            let record = TokenUsageRecord(
                dedupKey: dedupID,
                timestamp: date,
                localDay: localDay,
                hourOfDay: hour,
                isWeekend: isWeekend,
                provider: inferred.provider,
                providerLabel: inferred.label,
                model: normModel,
                rawModel: modelRaw,
                source: .claudeLocal,
                tokens: breakdown,
                hasExactHour: true
            )
            // Keep the latest/largest streaming update for the same requestId.
            if let existing = byRequest[dedupID], existing.tokens.total >= record.tokens.total {
                return
            }
            byRequest[dedupID] = record
        }
        return Array(byRequest.values)
    }

    // MARK: - Source 6: DSH Local (~/.dsh/.dshw-usage.json)

    private func readDshLocalCached(now: Date) -> CachedSourceResult {
        let usageURL = homeDirectory.appendingPathComponent(".dsh/.dshw-usage.json", isDirectory: false)
        guard let sig = signature(for: usageURL) else {
            return CachedSourceResult(
                signature: [:],
                records: [],
                status: UsageSourceStatus(id: .dshLocal, health: .missing, statusText: "未检测到")
            )
        }
        if let cached = sourceCache[.dshLocal], cached.signature["usage"] == sig {
            return cached
        }
        let parsed = Self.parseDshUsage(at: usageURL, modifiedAt: sig.modificationDate)
        let result = CachedSourceResult(signature: ["usage": sig], records: parsed.records, status: parsed.status)
        sourceCache[.dshLocal] = result
        return result
    }

    public static func parseDshUsage(
        at url: URL,
        modifiedAt: Date? = nil,
        calendar: Calendar = .current
    ) -> (records: [TokenUsageRecord], status: UsageSourceStatus) {
        guard let data = try? Data(contentsOf: url),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return ([], UsageSourceStatus(id: .dshLocal, health: .error, statusText: "解析失败", nextStepHint: "检查 ~/.dsh/.dshw-usage.json 格式是否完整。"))
        }
        let events = root["events"] as? [[String: Any]] ?? []
        var records: [TokenUsageRecord] = []

        for (idx, ev) in events.enumerated() {
            guard let modelRaw = ev["model"] as? String,
                  !TokenPricing.isIgnoredSyntheticModel(modelRaw) else { continue }
            let dayStr = (ev["day"] as? String) ?? ""
            let tsVal = (ev["ts"] as? NSNumber)?.doubleValue ?? 0
            let date: Date
            if tsVal > 1_000_000_000 {
                date = Date(timeIntervalSince1970: tsVal > 10_000_000_000 ? tsVal / 1000 : tsVal)
            } else if let d = parseLocalDay(dayStr, calendar: calendar) {
                date = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: d) ?? d
            } else {
                continue
            }
            let localDay = dayStr.isEmpty ? TokenUsageFormatter.localDayString(for: date, calendar: calendar) : dayStr
            let reportedCost = (ev["cost"] as? NSNumber)?.doubleValue

            let breakdown: TokenBreakdown
            if let tokObj = ev["tokens"] as? [String: Any] {
                breakdown = TokenBreakdown(
                    input: asInt64(tokObj["input"] ?? tokObj["inputTokens"]),
                    output: asInt64(tokObj["output"] ?? tokObj["outputTokens"]),
                    cacheRead: asInt64(tokObj["cacheRead"] ?? tokObj["cachedInputTokens"]),
                    cacheWrite: asInt64(tokObj["cacheWrite"] ?? tokObj["cacheCreationTokens"])
                )
            } else {
                let singleTotal = asInt64(ev["tokens"])
                breakdown = TokenBreakdown(input: singleTotal)
            }
            guard !breakdown.isZero else { continue }

            let normModel = TokenPricing.normalizeModel(modelRaw)
            let inferred = TokenPricing.inferProvider(for: modelRaw, fallback: .deepseek)
            records.append(TokenUsageRecord(
                dedupKey: "dsh|\(localDay)|\(normModel)|\(idx)",
                timestamp: date,
                localDay: localDay,
                hourOfDay: calendar.component(.hour, from: date),
                isWeekend: isWeekendDay(date, calendar: calendar),
                provider: inferred.provider,
                providerLabel: inferred.label,
                model: normModel,
                rawModel: modelRaw,
                source: .dshLocal,
                tokens: breakdown,
                reportedCostUSD: reportedCost,
                hasExactHour: tsVal > 1_000_000_000
            ))
        }

        let total = records.reduce(Int64(0)) { $0 + $1.tokens.total }
        return (
            records,
            UsageSourceStatus(
                id: .dshLocal,
                health: records.isEmpty ? .empty : .active,
                recordCount: records.count,
                totalTokens: total,
                lastUpdated: modifiedAt,
                statusText: records.isEmpty ? "暂无事件" : "已读取（补缺）"
            )
        )
    }

    // MARK: - Sources 7 & 8: Status-only (Context/Quota tools without cumulative Token logs)

    private func readGeminiStatus() -> UsageSourceStatus {
        let dir = homeDirectory.appendingPathComponent(".gemini/antigravity", isDirectory: true)
        guard FileManager.default.fileExists(atPath: dir.path) else {
            return UsageSourceStatus(id: .geminiLocal, health: .missing, statusText: "未检测到")
        }
        return UsageSourceStatus(
            id: .geminiLocal,
            health: .empty,
            statusText: "实时额度专用（历史见 TokenAtlas）",
            nextStepHint: "Gemini/Antigravity Token 历史已由 TokenAtlas 与 Vibe Usage 汇总，避免重复计算。"
        )
    }

    private func readWorkBuddyStatus() -> UsageSourceStatus {
        let db = homeDirectory.appendingPathComponent(".workbuddy/workbuddy.db", isDirectory: false)
        guard FileManager.default.fileExists(atPath: db.path) else {
            return UsageSourceStatus(id: .workbuddyLocal, health: .missing, statusText: "未检测到")
        }
        return UsageSourceStatus(
            id: .workbuddyLocal,
            health: .empty,
            statusText: "仅记录积分与上下文占比",
            nextStepHint: "WorkBuddy 本地库不含累计 Token 数，积分余额已在 Agent 额度页展示。"
        )
    }

    // MARK: - Helpers

    private func signature(for url: URL) -> FileCacheSignature? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let mod = attrs[.modificationDate] as? Date
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        return FileCacheSignature(modificationDate: mod, sizeBytes: size)
    }

    nonisolated static func openSQLiteReadOnly(at url: URL) -> OpaquePointer? {
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        guard rc == SQLITE_OK, let handle = db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        sqlite3_busy_timeout(handle, 1_500)
        return handle
    }

    private static func parseThreePartArray(_ raw: Any?) -> (fresh: Int64, cacheRead: Int64, output: Int64)? {
        guard let arr = raw as? [Any], arr.count >= 3 else { return nil }
        return (asInt64(arr[0]), asInt64(arr[1]), asInt64(arr[2]))
    }

    /// Proportionally splits `[fresh, cacheRead, output]` across models inside one day/provider bucket,
    /// preserving exact per-model total tokens and giving rounding remainders to the largest model.
    private static func allocateParts(
        modelTotals: [String: Int64],
        parts: (fresh: Int64, cacheRead: Int64, output: Int64)?
    ) -> [String: TokenBreakdown] {
        let sortedModels = modelTotals.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key < rhs.key
        }
        let grandTotal = sortedModels.reduce(Int64(0)) { $0 + max(0, $1.value) }
        guard grandTotal > 0 else { return [:] }

        guard let parts, (parts.fresh + parts.cacheRead + parts.output) > 0 else {
            var out: [String: TokenBreakdown] = [:]
            for (model, total) in sortedModels {
                out[model] = TokenBreakdown(input: total)
            }
            return out
        }

        let partsSum = parts.fresh + parts.cacheRead + parts.output
        // Normalize pooled parts so totalFresh + totalCache + totalOut == grandTotal ALWAYS.
        let totalFresh: Int64
        let totalCache: Int64
        let totalOut: Int64
        if partsSum > grandTotal {
            let scale = Double(grandTotal) / Double(partsSum)
            let clampedCache = min(grandTotal, max(0, Int64((Double(parts.cacheRead) * scale).rounded())))
            let clampedOut = min(grandTotal - clampedCache, max(0, Int64((Double(parts.output) * scale).rounded())))
            totalCache = clampedCache
            totalOut = clampedOut
            totalFresh = grandTotal - clampedCache - clampedOut
        } else {
            // If TokenAtlas days[slot] exceeds sum(tokenParts), keep the uncategorized delta as fresh input.
            totalFresh = parts.fresh + (grandTotal - partsSum)
            totalCache = parts.cacheRead
            totalOut = parts.output
        }

        var remFresh = totalFresh
        var remCache = totalCache
        var remOut = totalOut
        var result: [String: TokenBreakdown] = [:]

        for (idx, pair) in sortedModels.enumerated() {
            let model = pair.key
            let targetTotal = max(0, pair.value)
            if idx == sortedModels.count - 1 {
                // Loop invariant guarantees remFresh + remCache + remOut == targetTotal.
                result[model] = TokenBreakdown(
                    input: max(0, remFresh),
                    output: max(0, remOut),
                    cacheRead: max(0, remCache)
                )
            } else {
                let w = Double(targetTotal) / Double(grandTotal)
                var c = min(remCache, max(0, Int64((Double(totalCache) * w).rounded())))
                var o = min(remOut, max(0, Int64((Double(totalOut) * w).rounded())))
                if c + o > targetTotal {
                    let overflow = c + o - targetTotal
                    let trimO = min(o, overflow)
                    o -= trimO
                    c -= (overflow - trimO)
                }
                let neededFresh = targetTotal - c - o
                var f = min(remFresh, neededFresh)
                var shortfall = neededFresh - f
                if shortfall > 0 {
                    let extraC = min(remCache - c, shortfall)
                    c += extraC
                    shortfall -= extraC
                }
                if shortfall > 0 {
                    let extraO = min(remOut - o, shortfall)
                    o += extraO
                    shortfall -= extraO
                }
                if shortfall > 0 {
                    f += shortfall
                }
                remFresh = max(0, remFresh - f)
                remCache = max(0, remCache - c)
                remOut = max(0, remOut - o)
                result[model] = TokenBreakdown(input: f, output: o, cacheRead: c)
            }
        }
        return result
    }

    private static func asInt64(_ raw: Any?) -> Int64 {
        guard let raw else { return 0 }
        if let n = raw as? NSNumber {
            let d = n.doubleValue
            return d.isFinite && d > 0 ? Int64(d.rounded()) : 0
        }
        if let s = raw as? String, let v = Int64(s) {
            return max(0, v)
        }
        return 0
    }

    private static func parseLocalDay(_ str: String, calendar: Calendar) -> Date? {
        let parts = str.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func parseISO8601(_ str: String) -> Date? {
        if let d = isoFractional.date(from: str) { return d }
        return isoPlain.date(from: str)
    }

    private static func isWeekendDay(_ date: Date, calendar: Calendar) -> Bool {
        let w = calendar.component(.weekday, from: date)
        return w == 1 || w == 7
    }

    // MARK: - Synthetic Preview Data (Zero Personal Data)

    public static func makeSyntheticPreview(
        period: UsageComparisonPeriod = .thisWeekVsLastWeek,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TokenUsageSnapshot {
        var recs: [TokenUsageRecord] = []
        let today = calendar.startOfDay(for: now)

        let modelMix: [(TokenProvider, String, String, Int64, Int64, Int64, Int64)] = [
            (.openai, "OpenAI", "gpt-6.3-astra", 2_450_000, 480_000, 48_600_000, 0),
            (.anthropic, "Anthropic", "claude-opus-5-5", 1_120_000, 290_000, 22_800_000, 620_000),
            (.google, "Google", "gemini-4-helium", 1_640_000, 310_000, 14_100_000, 0),
            (.deepseek, "DeepSeek", "deepseek-v4-flash", 1_980_000, 520_000, 18_900_000, 0),
            (.anthropic, "Anthropic", "claude-sonnet-4-6", 810_000, 220_000, 9_400_000, 340_000),
            (.openai, "OpenAI", "codex-auto-review", 920_000, 185_000, 6_400_000, 0)
        ]

        for dayOffset in 0..<21 {
            guard let date = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { continue }
            let dayStr = TokenUsageFormatter.localDayString(for: date, calendar: calendar)
            let isWeekend = isWeekendDay(date, calendar: calendar)
            let scale: Double = dayOffset == 0 ? 1.42 : (dayOffset == 3 ? 2.10 : (0.72 + Double((dayOffset * 17) % 9) * 0.08))

            for (idx, m) in modelMix.enumerated() {
                if dayOffset > 10 && idx == 5 { continue }
                let factor = scale * (dayOffset < 7 ? 1.24 : 0.85)
                let tokens = TokenBreakdown(
                    input: Int64(Double(m.3) * factor),
                    output: Int64(Double(m.4) * factor),
                    cacheRead: Int64(Double(m.5) * factor),
                    cacheWrite: Int64(Double(m.6) * factor)
                )
                let hour = (idx == 0 && dayOffset % 2 == 0) ? 2 : 14
                recs.append(TokenUsageRecord(
                    dedupKey: "syn|\(dayStr)|\(m.2)|\(idx)",
                    timestamp: calendar.date(bySettingHour: hour, minute: 30, second: 0, of: date) ?? date,
                    localDay: dayStr,
                    hourOfDay: hour,
                    isWeekend: isWeekend,
                    provider: m.0,
                    providerLabel: m.1,
                    model: m.2,
                    source: .synthetic,
                    tokens: tokens,
                    hasExactHour: true
                ))
            }
        }

        let sources: [UsageSourceStatus] = [
            UsageSourceStatus(id: .tokenAtlas, health: .active, recordCount: 64, dedupedOutCount: 12, totalTokens: 610_000_000, lastUpdated: now, statusText: "演示汇总"),
            UsageSourceStatus(id: .vibeUsage, health: .stale, recordCount: 28, dedupedOutCount: 18, totalTokens: 215_000_000, lastUpdated: now.addingTimeInterval(-3 * 86_400), statusText: "历史分项（演示）"),
            UsageSourceStatus(id: .codexBar, health: .missing, statusText: "未安装", nextStepHint: "不影响其他数据源统计。"),
            UsageSourceStatus(id: .codexLocal, health: .active, recordCount: 41, dedupedOutCount: 0, totalTokens: 320_000_000, lastUpdated: now, statusText: "增量补缺")
        ]

        return buildSnapshot(
            records: recs,
            sources: sources,
            dedupRemovedCount: 30,
            period: period,
            now: now,
            calendar: calendar,
            achievementStore: UsageAchievementStore(fileURL: URL(fileURLWithPath: "/dev/null")),
            persistAchievements: false,
            isSyntheticPreview: true
        )
    }
}

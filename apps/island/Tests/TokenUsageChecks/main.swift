import AppKit
import Foundation
import SQLite3
#if canImport(IslandShell)
@testable import IslandShell
#endif

// Pure synthetic test suite for TokenUsageCore (zero real user data touched).
// Can be compiled directly with:
//   swiftc Sources/IslandShell/Agents/Usage/*.swift Tests/TokenUsageChecks/main.swift -lsqlite3 -o .build/token-usage-checks

var passed = 0
var failed = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if condition() {
        passed += 1
    } else {
        failed += 1
        print("FAIL [line \(line)]: \(message)")
    }
}

func expectClose(_ actual: Double, _ expected: Double, tol: Double = 1e-6, _ message: String, line: Int = #line) {
    if abs(actual - expected) <= tol {
        passed += 1
    } else {
        failed += 1
        print("FAIL [line \(line)]: \(message) — actual=\(actual), expected=\(expected)")
    }
}

var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("TokenUsageChecks-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
defer {
    var trashed: NSURL?
    try? FileManager.default.trashItem(at: tempDir, resultingItemURL: &trashed)
}

// MARK: 1. Comparison Deltas & Date Ranges
do {
    let dZeroNew = UsageDelta(current: 1_500_000, previous: 0)
    expect(dZeroNew.percentChange == nil, "0 baseline must return nil percent")
    expect(dZeroNew.isNewBaseline, "0 baseline with positive current is new baseline")
    expect(dZeroNew.trend == .newStart, "0 baseline trend is newStart")
    expect(dZeroNew.formattedPercent == "新开始", "0 baseline label")

    let dBothZero = UsageDelta(current: 0, previous: 0)
    expect(dBothZero.percentChange == nil && dBothZero.trend == .flat && dBothZero.formattedPercent == "—", "0 vs 0 delta")

    let dUp = UsageDelta(current: 150, previous: 100)
    expectClose(dUp.percentChange ?? -1, 50.0, "positive delta %")
    expect(dUp.formattedPercent == "+50.0%", "positive delta text")

    let dDown = UsageDelta(current: 75, previous: 100)
    expectClose(dDown.percentChange ?? 1, -25.0, "negative delta %")
    expect(dDown.trend == .down && dDown.formattedPercent == "-25.0%", "negative delta text")

    // Cross-year month boundary: 2026-01-05 vs December 2025
    let jan5 = makeDate(2026, 1, 5, 14)
    let monthRanges = UsageComparisonPeriod.thisMonthVsLastMonth.resolvedRanges(now: jan5, calendar: cal)
    expect(TokenUsageFormatter.localDayString(for: monthRanges.current.start, calendar: cal) == "2026-01-01", "current month start")
    expect(TokenUsageFormatter.localDayString(for: monthRanges.previous.start, calendar: cal) == "2025-12-01", "prev month cross-year start")
    expect(monthRanges.previous.dayCount == 31, "December has 31 days")

    // Monday-based week range: Sunday 2026-12-20 belongs to week starting Monday 2026-12-14
    let sun = makeDate(2026, 12, 20, 10)
    let weekRanges = UsageComparisonPeriod.thisWeekVsLastWeek.resolvedRanges(now: sun, calendar: cal)
    expect(TokenUsageFormatter.localDayString(for: weekRanges.current.start, calendar: cal) == "2026-12-14", "week starts Monday")
    expect(TokenUsageFormatter.localDayString(for: weekRanges.previous.start, calendar: cal) == "2026-12-07", "prev week starts prev Monday")
    expect(weekRanges.current.dayCount == 7 && weekRanges.previous.dayCount == 7, "7 day weeks")

    // Custom rolling range
    let custom = UsageComparisonPeriod.customRollingPrevious(start: makeDate(2026, 12, 10), end: makeDate(2026, 12, 12), calendar: cal)
    let cr = custom.resolvedRanges(now: sun, calendar: cal)
    expect(cr.current.dayCount == 3 && cr.previous.dayCount == 3, "custom 3-day rolling")
    expect(TokenUsageFormatter.localDayString(for: cr.previous.start, calendar: cal) == "2026-12-07", "custom prev start")
    expect(TokenUsageFormatter.localDayString(for: cr.previous.inclusiveEndDisplay, calendar: cal) == "2026-12-09", "custom prev end")
}

// MARK: 2. Pricing, Cache Math, Normalization & Unpriced Explicitness
do {
    let opusTokens = TokenBreakdown(input: 1_000_000, output: 100_000, cacheRead: 2_000_000, cacheWrite: 500_000)
    let opusEval = TokenPricing.evaluate(model: "anthropic/claude-opus-5.5", provider: .anthropic, tokens: opusTokens)
    // $4*1 + $20*0.1 + $0.20*2 + $5*0.5 = 4 + 2 + 0.4 + 2.5 = $8.90
    expect(opusEval.isPriced, "claude-opus-5-5 priced")
    expectClose(opusEval.costUSD ?? -1, 8.90, "claude-opus-5-5 exact USD")
    // savings: (4.00 - 0.20) * 2 = $7.60
    expectClose(opusEval.cacheSavedUSD, 7.60, "claude-opus-5-5 cache savings")

    let astraEval = TokenPricing.evaluate(model: "openai/gpt-6.3-astra", provider: .openai, tokens: TokenBreakdown(input: 500_000, output: 100_000, cacheRead: 1_000_000))
    // $8*0.5 + $40*0.1 + $0.40*1 = 4 + 4 + 0.4 = $8.40
    expect(astraEval.isPriced, "gpt-6.3-astra priced")
    expectClose(astraEval.costUSD ?? -1, 8.40, "gpt-6.3-astra exact USD")

    // Unverified cacheRead models must NOT invent fake savings
    let neonEval = TokenPricing.evaluate(model: "Gemini 4 Neon (High)", provider: .google, tokens: TokenBreakdown(input: 100_000, output: 100_000, cacheRead: 1_000_000))
    expect(neonEval.isPriced, "gemini-4-neon normalized & priced")
    expectClose(neonEval.cacheSavedUSD, 0.0, "gemini-4-neon unverified cacheRead yields 0 fake savings")

    // Normalization preserves tiers & strips snapshots
    expect(TokenPricing.normalizeModel("deepseek-v4-flash-0731") == "deepseek-v4-flash", "deepseek snapshot normalized")
    expect(TokenPricing.normalizeModel("deepseek-v4.1-flash-expires-on-0910") == "deepseek-v4.1-flash", "deepseek expires normalized")
    expect(TokenPricing.normalizeModel("gemini-4-hydrogen-tiered-high") == "gemini-4-hydrogen", "gemini tiered-high normalized")
    expect(TokenPricing.normalizeModel("gpt-5.4-2026-03-01") == "gpt-5.4", "ISO date suffix stripped")
    expect(TokenPricing.normalizeModel("claude-haiku-4-5-20251001") == "claude-haiku-4-5", "YYYYMMDD suffix stripped")
    expect(TokenPricing.normalizeModel("GLM-5.3-FlashX") == "glm-5.3-flashx", "glm flashx tier preserved")

    // Provider classification ignores mixed bucket name
    expect(TokenPricing.inferProvider(for: "MiniMax-M4").label == "MiniMax", "MiniMax label")
    expect(TokenPricing.inferProvider(for: "step-5-preview").label == "StepFun", "StepFun label")
    expect(TokenPricing.inferProvider(for: "mimo-v2.5-pro").label == "Xiaomi", "Xiaomi label")
    expect(TokenPricing.inferProvider(for: "deepseek-v4-pro").provider == .deepseek, "DeepSeek provider")

    // Unpriced models NEVER disguised as $0 (including gateway-prefixed variants)
    for unpricedName in ["codex-auto-review", "qwen3.8-flash-next:mlx", "MiniMax-M78", "glm-5", "unknown", "totally-mystery-llm-99", "xai/grok-4.7-fast", "openrouter/cursor-grok-beta"] {
        let ev = TokenPricing.evaluate(model: unpricedName, tokens: TokenBreakdown(input: 500_000), reportedCostUSD: 1.5)
        if unpricedName.contains("grok-4.7") || unpricedName.contains("cursor-grok") {
            expect(!ev.isPriced && ev.costUSD == nil, "\(unpricedName) must remain unpriced even with gateway prefix & reported cost")
        }
        let ev0 = TokenPricing.evaluate(model: unpricedName, tokens: TokenBreakdown(input: 500_000), reportedCostUSD: 0.0)
        expect(!ev0.isPriced && ev0.costUSD == nil, "\(unpricedName) must remain unpriced even with reported $0")
    }

    let mixedRecords = [
        TokenUsageRecord(dedupKey: "r1", timestamp: makeDate(2026, 12, 19), localDay: "2026-12-19", provider: .openai, model: "gpt-6.3-astra", source: .tokenAtlas, tokens: TokenBreakdown(input: 1_000_000)),
        TokenUsageRecord(dedupKey: "r2", timestamp: makeDate(2026, 12, 19), localDay: "2026-12-19", provider: .openai, model: "codex-auto-review", source: .tokenAtlas, tokens: TokenBreakdown(input: 500_000))
    ]
    let sum = TokenPricing.summarize(records: mixedRecords)
    expectClose(sum.pricedUSD, 8.00, "mixed pricedUSD")
    expect(sum.unpricedModelCount == 1 && sum.unpricedTokens == 500_000, "mixed unpriced count & tokens")
    expect(sum.displayText.contains("另含 1 个未定价"), "mixed display text warns about unpriced model")
}

// MARK: 3. Multi-Source Parsers (TokenAtlas, Vibe Usage SQLite RO, Codex JSONL, Claude JSONL)
do {
    // 3A. TokenAtlas summary.json with mixed extraDays.claude
    let taURL = tempDir.appendingPathComponent("summary.json")
    let taJSON: [String: Any] = [
        "updated": makeDate(2026, 12, 20, 2).timeIntervalSince1970,
        "days": ["2026-12-19": [1000, 500]],
        "models": ["2026-12-19": [["gpt-6.3-astra": 700, "codex-auto-review": 300], ["gemini-4-helium": 500]]],
        "extraDays": [
            "claude": [
                "2026-12-19": ["deepseek-v4-pro": 400, "claude-opus-5-5": 600]
            ]
        ],
        "tokenParts": [
            "2026-12-19": [
                "codex": [100, 800, 100],
                "anti": [200, 200, 100],
                "claude": [100, 800, 100]
            ]
        ]
    ]
    try JSONSerialization.data(withJSONObject: taJSON).write(to: taURL)
    let taParsed = TokenUsageAggregator.parseTokenAtlasSummary(at: taURL, calendar: cal)
    let codexSum = taParsed.records.filter { $0.model == "gpt-6.3-astra" || $0.model == "codex-auto-review" }.reduce(Int64(0)) { $0 + $1.tokens.total }
    expect(codexSum == 1000, "TokenAtlas codex proportional sum conserved (got \(codexSum))")
    let deepseekRec = taParsed.records.first { $0.model == "deepseek-v4-pro" }
    expect(deepseekRec?.provider == .deepseek, "TokenAtlas extraDays.claude deepseek attributed to DeepSeek")

    // 3A-bis. TokenAtlas partsSum > grandTotal conservation (2 models, 1 model, skewed parts)
    let taOverURL = tempDir.appendingPathComponent("summary-over.json")
    let taOverJSON: [String: Any] = [
        "updated": makeDate(2026, 12, 20, 2).timeIntervalSince1970,
        "days": ["2026-12-19": [200, 100], "2026-12-18": [200, 0]],
        "models": [
            "2026-12-19": [["gpt-6.3-astra": 100, "gpt-6.2-sol": 100], ["gemini-4-helium": 100]],
            "2026-12-18": [["gpt-6.3-astra": 100, "gpt-6.2-sol": 100], [:] as [String: Int]]
        ],
        "tokenParts": [
            "2026-12-19": ["codex": [100, 150, 50], "anti": [100, 150, 50]],
            "2026-12-18": ["codex": [0, 299, 1]]
        ]
    ]
    try JSONSerialization.data(withJSONObject: taOverJSON).write(to: taOverURL)
    let taOverParsed = TokenUsageAggregator.parseTokenAtlasSummary(at: taOverURL, calendar: cal)
    let overCodex19 = taOverParsed.records.filter { $0.localDay == "2026-12-19" && $0.provider == .openai }
    expect(overCodex19.reduce(Int64(0)) { $0 + $1.tokens.total } == 200, "TokenAtlas partsSum>grandTotal (2 models) conserves 200")
    expect(overCodex19.allSatisfy { $0.tokens.total == 100 }, "TokenAtlas partsSum>grandTotal gives each model exactly 100")
    let overAnti19 = taOverParsed.records.filter { $0.localDay == "2026-12-19" && $0.provider == .google }
    expect(overAnti19.reduce(Int64(0)) { $0 + $1.tokens.total } == 100, "TokenAtlas partsSum>grandTotal (1 model) conserves 100")
    let overCodex18 = taOverParsed.records.filter { $0.localDay == "2026-12-18" && $0.provider == .openai }
    expect(overCodex18.reduce(Int64(0)) { $0 + $1.tokens.total } == 200 && overCodex18.allSatisfy { $0.tokens.total == 100 }, "TokenAtlas skewed parts conserves 100 per model")

    // 3B. Vibe Usage SQLite READONLY: MAX(algo_version), ignores buggy totalTokens, dedups responseId
    let vuURL = tempDir.appendingPathComponent("parser-index-v2.sqlite")
    var db: OpaquePointer?
    expect(sqlite3_open(vuURL.path, &db) == SQLITE_OK, "create synthetic vu sqlite")
    if let db {
        let schema = """
            CREATE TABLE source_snapshots (source TEXT, algo_version INT, manifest TEXT, payload TEXT, updated_at TEXT);
            CREATE TABLE file_entries (source TEXT, algo_version INT, entry_key TEXT, sig TEXT, payload TEXT, updated_at TEXT);
            """
        sqlite3_exec(db, schema, nil, nil, nil)
        let oldPayload = "{\"buckets\":[{\"model\":\"claude-opus-5-5\",\"bucketStart\":\"2026-11-20T16:00:00.000Z\",\"inputTokens\":1,\"outputTokens\":1,\"cachedInputTokens\":1,\"cacheCreation5mTokens\":0,\"cacheCreation1hTokens\":0,\"totalTokens\":2}]}"
        let newPayload = "{\"buckets\":[{\"model\":\"claude-opus-5-5\",\"project\":\"SECRET_PROJECT_PATH\",\"bucketStart\":\"2026-11-20T16:00:00.000Z\",\"inputTokens\":100,\"outputTokens\":200,\"cachedInputTokens\":5000,\"cacheCreation5mTokens\":300,\"cacheCreation1hTokens\":400,\"reasoningOutputTokens\":50,\"totalTokens\":1000}]}"
        let antPayload = "{\"records\":[{\"responseId\":\"resp-1\",\"model\":\"Gemini 4 Neon (High)\",\"tsMs\":\(Int64(makeDate(2026, 12, 18, 2, 15).timeIntervalSince1970 * 1000)),\"inputTokens\":100,\"outputTokens\":50,\"cachedInputTokens\":200,\"cacheCreation5mTokens\":0,\"reasoningOutputTokens\":25},{\"responseId\":\"resp-1\",\"model\":\"Gemini 4 Neon (High)\",\"tsMs\":\(Int64(makeDate(2026, 12, 18, 2, 15).timeIntervalSince1970 * 1000)),\"inputTokens\":100,\"outputTokens\":50,\"cachedInputTokens\":200,\"cacheCreation5mTokens\":0,\"reasoningOutputTokens\":25}]}"
        func execInsert(_ sql: String, _ text: String) {
            var stmt: OpaquePointer?
            sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
            sqlite3_bind_text(stmt, 1, (text as NSString).utf8String, -1, nil)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
        execInsert("INSERT INTO source_snapshots VALUES ('claude-code', 1, '{}', ?, '2026-11-21T00:00:00Z')", oldPayload)
        execInsert("INSERT INTO source_snapshots VALUES ('claude-code', 2, '{}', ?, '2026-11-22T00:00:00Z')", newPayload)
        execInsert("INSERT INTO file_entries VALUES ('antigravity', 1, 'k1', 's1', ?, '2026-12-18T00:00:00Z')", antPayload)
        sqlite3_close(db)
    }
    let vuParsed = TokenUsageAggregator.parseVibeUsageSQLite(at: vuURL, calendar: cal)
    let claudeBucket = vuParsed.records.first { $0.provider == .anthropic }
    expect(claudeBucket?.tokens.total == 6000, "Vibe Usage picks max algo_version and recomputes total including cacheRead (100+200+5000+300+400=6000)")
    expect(claudeBucket?.localDay == "2026-11-21", "UTC 2026-11-20T16:00Z maps to CST 2026-11-21")
    expect(claudeBucket?.hasExactHour == false, "daily bucket must NOT falsely credit midnight Night Owl")
    let antiRecs = vuParsed.records.filter { $0.provider == .google }
    expect(antiRecs.count == 1 && antiRecs.first?.hasExactHour == true, "file_entries deduplicated by responseId and preserves exact hour")
    let encodedVU = String(data: try JSONEncoder().encode(vuParsed.records), encoding: .utf8) ?? ""
    expect(!encodedVU.contains("SECRET_PROJECT_PATH"), "project path never leaks into records")

    // 3B-bis. Vibe Usage SQLite INTEGER epoch ms updated_at (without modifiedAt fallback)
    let vuIntURL = tempDir.appendingPathComponent("parser-index-int-ts.sqlite")
    var dbInt: OpaquePointer?
    expect(sqlite3_open(vuIntURL.path, &dbInt) == SQLITE_OK, "create synthetic vu int-ts sqlite")
    if let dbInt {
        sqlite3_exec(dbInt, "CREATE TABLE source_snapshots (source TEXT, algo_version INT, manifest TEXT, payload TEXT, updated_at INT); CREATE TABLE file_entries (source TEXT, algo_version INT, entry_key TEXT, sig TEXT, payload TEXT, updated_at INT);", nil, nil, nil)
        let p = "{\"buckets\":[{\"model\":\"claude-opus-5-5\",\"bucketStart\":\"2026-12-10T00:00:00.000Z\",\"inputTokens\":10,\"outputTokens\":20,\"cachedInputTokens\":0,\"cacheCreation5mTokens\":0,\"cacheCreation1hTokens\":0}]}"
        var s: OpaquePointer?
        sqlite3_prepare_v2(dbInt, "INSERT INTO source_snapshots VALUES ('claude-code', 2, '{}', ?, 1765324800000)", -1, &s, nil)
        sqlite3_bind_text(s, 1, (p as NSString).utf8String, -1, nil)
        sqlite3_step(s)
        sqlite3_finalize(s)
        sqlite3_close(dbInt)
    }
    let vuIntParsed = TokenUsageAggregator.parseVibeUsageSQLite(at: vuIntURL, modifiedAt: nil, calendar: cal)
    expect(vuIntParsed.status.lastUpdated == Date(timeIntervalSince1970: 1_765_324_800), "SQLite INTEGER epoch ms updated_at parsed correctly")

    // 3C. Codex JSONL: input_tokens includes cached_input_tokens + prompt text ignored + malformed timestamps skipped + >128KB chunk streaming
    let codexURL = tempDir.appendingPathComponent("codex-test.jsonl")
    let paddingLine = "{\"type\":\"message\",\"payload\":{\"text\":\"" + String(repeating: "X", count: 70_000) + "\"}}"
    let codexLines = [
        "{\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-6.3-astra\"}}",
        "{\"type\":\"message\",\"payload\":{\"text\":\"SECRET_PROMPT_DO_NOT_LEAK_XYZ\"}}",
        paddingLine,
        paddingLine,
        "{\"type\":\"event_msg\",\"timestamp\":\"not-a-timestamp\",\"payload\":{\"type\":\"token_count\",\"info\":{\"last_token_usage\":{\"input_tokens\":999,\"output_tokens\":999}}}}",
        "{\"type\":\"event_msg\",\"timestamp\":\"2026-12-19T18:00:00.000Z\",\"payload\":{\"type\":\"token_count\",\"info\":{\"last_token_usage\":{\"input_tokens\":1000,\"cached_input_tokens\":800,\"cache_write_input_tokens\":50,\"output_tokens\":200,\"reasoning_output_tokens\":60},\"last_usage_includes_reasoning\":true}}}",
        "{\"type\":\"event_msg\",\"timestamp\":\"2026-12-19T18:05:00.000Z\",\"payload\":{\"type\":\"token_count\",\"info\":{\"last_token_usage\":{\"input_tokens\":500,\"cached_input_tokens\":400,\"cache_write_input_tokens\":0,\"output_tokens\":100,\"reasoning_output_tokens\":40},\"last_usage_includes_reasoning\":false}}}"
    ].joined(separator: "\n")
    try codexLines.write(to: codexURL, atomically: true, encoding: .utf8)
    let codexRecs = TokenUsageAggregator.parseCodexSessionJSONL(at: codexURL, calendar: cal)
    expect(codexRecs.count == 2, "parsed 2 valid codex token_count events across multi-chunk JSONL and skipped malformed timestamp")
    expect(codexRecs[0].tokens.input == 150 && codexRecs[0].tokens.cacheRead == 800 && codexRecs[0].tokens.cacheWrite == 50 && codexRecs[0].tokens.output == 200, "codex subtracts cached & cache_write from input_tokens")
    expect(codexRecs[0].tokens.total == 1200, "codex total preserves no double-count")
    expect(codexRecs[1].tokens.output == 140, "codex adds reasoning when last_usage_includes_reasoning == false")
    let codexEncoded = String(data: try JSONEncoder().encode(codexRecs), encoding: .utf8) ?? ""
    expect(!codexEncoded.contains("SECRET_PROMPT_DO_NOT_LEAK_XYZ"), "prompt text never enters records")

    // 3D. Claude JSONL: skips <synthetic>, skips missing timestamp, dedups streaming requestId
    let claudeURL = tempDir.appendingPathComponent("claude-test.jsonl")
    let claudeLines = [
        "{\"timestamp\":\"2026-12-19T10:00:00Z\",\"requestId\":\"req-1\",\"message\":{\"model\":\"<synthetic>\",\"usage\":{\"input_tokens\":999,\"output_tokens\":1}}}",
        "{\"requestId\":\"req-bad-ts\",\"message\":{\"model\":\"claude-opus-5-5\",\"usage\":{\"input_tokens\":500,\"output_tokens\":500}}}",
        "{\"timestamp\":\"2026-12-19T10:01:00Z\",\"requestId\":\"req-2\",\"message\":{\"model\":\"claude-opus-5-5\",\"usage\":{\"input_tokens\":50,\"output_tokens\":10,\"cache_read_input_tokens\":100,\"cache_creation_input_tokens\":20}}}",
        "{\"timestamp\":\"2026-12-19T10:01:05Z\",\"requestId\":\"req-2\",\"message\":{\"model\":\"claude-opus-5-5\",\"usage\":{\"input_tokens\":50,\"output_tokens\":120,\"cache_read_input_tokens\":100,\"cache_creation_input_tokens\":20}}}"
    ].joined(separator: "\n")
    try claudeLines.write(to: claudeURL, atomically: true, encoding: .utf8)
    let claudeRecs = TokenUsageAggregator.parseClaudeProjectJSONL(at: claudeURL, calendar: cal)
    expect(claudeRecs.count == 1 && claudeRecs[0].tokens.output == 120, "claude skips synthetic & missing-timestamp lines and keeps largest streaming requestId")

    // 3E. Smart cross-source deduplication (zero double counting)
    let overlap = [
        TokenUsageRecord(dedupKey: "a", timestamp: makeDate(2026, 12, 19), localDay: "2026-12-19", provider: .anthropic, model: "claude-opus-5-5", source: .tokenAtlas, tokens: TokenBreakdown(input: 1000)),
        TokenUsageRecord(dedupKey: "b", timestamp: makeDate(2026, 12, 19), localDay: "2026-12-19", provider: .anthropic, model: "claude-opus-5.5", source: .vibeUsage, tokens: TokenBreakdown(input: 100, cacheRead: 800, cacheWrite: 100)),
        TokenUsageRecord(dedupKey: "c", timestamp: makeDate(2026, 12, 19), localDay: "2026-12-19", provider: .openai, model: "gpt-6.3-astra", source: .tokenAtlas, tokens: TokenBreakdown(input: 2000)),
        TokenUsageRecord(dedupKey: "d", timestamp: makeDate(2026, 12, 19), localDay: "2026-12-19", provider: .openai, model: "gpt-6.3-astra", source: .codexLocal, tokens: TokenBreakdown(input: 1500))
    ]
    let dedup = TokenUsageAggregator.deduplicateSmart(records: overlap)
    expect(dedup.records.count == 2 && dedup.removedCount == 2, "smart dedup collapses overlapping sources")
    expect(dedup.records.first { $0.provider == .anthropic }?.source == .vibeUsage, "Claude prefers Vibe Usage")
    expect(dedup.records.first { $0.provider == .openai }?.source == .tokenAtlas, "OpenAI prefers TokenAtlas")

    // 3F. Regression: Gemini 4 display names without "4" collapse into canonical models (no double-count)
    expect(TokenPricing.normalizeModel("Gemini Neon (XHigh)") == "gemini-4-neon", "gemini-neon maps to gemini-4-neon")
    expect(TokenPricing.normalizeModel("Gemini Helium (XHigh)") == "gemini-4-helium", "gemini-helium maps to gemini-4-helium")
    expect(TokenPricing.normalizeModel("Gemini Hydrogen (XHigh)") == "gemini-4-hydrogen", "gemini-hydrogen maps to gemini-4-hydrogen")
    let geminiDup = [
        TokenUsageRecord(dedupKey: "ta|anti|2026-12-19|gemini-4-neon", timestamp: makeDate(2026, 12, 19), localDay: "2026-12-19", provider: .google, model: "gemini-4-neon", source: .tokenAtlas, tokens: TokenBreakdown(input: 100, cacheRead: 900)),
        TokenUsageRecord(dedupKey: "vu-rec|antigravity|r1", timestamp: makeDate(2026, 12, 19, 14), localDay: "2026-12-19", provider: .google, model: "gemini-neon", source: .vibeUsage, tokens: TokenBreakdown(input: 100, cacheRead: 900))
    ]
    let geminiDedup = TokenUsageAggregator.deduplicateSmart(records: geminiDup)
    expect(geminiDedup.records.count == 1 && geminiDedup.records.first?.source == .tokenAtlas, "gemini-neon dedups against gemini-4-neon preferring TokenAtlas")

    // 3G. Regression: DeepSeek prefers TokenAtlas (split cacheRead) over dshLocal (unsplit .dshw-usage.json)
    let dsDup = [
        TokenUsageRecord(dedupKey: "ta|deepseek|2026-12-14|deepseek-flash", timestamp: makeDate(2026, 12, 14), localDay: "2026-12-14", provider: .deepseek, model: "deepseek-flash", source: .tokenAtlas, tokens: TokenBreakdown(input: 100, output: 50, cacheRead: 9850)),
        TokenUsageRecord(dedupKey: "dsh|2026-12-14|deepseek-flash|0", timestamp: makeDate(2026, 12, 14), localDay: "2026-12-14", provider: .deepseek, model: "deepseek-flash", source: .dshLocal, tokens: TokenBreakdown(input: 10000))
    ]
    let dsDedup = TokenUsageAggregator.deduplicateSmart(records: dsDup)
    expect(dsDedup.records.count == 1 && dsDedup.records.first?.source == .tokenAtlas, "DeepSeek prefers TokenAtlas over unsplit dshLocal")

    // 3H. Regression: Same-day aliases in TokenAtlas sum instead of colliding & dropping tokens
    let taAliasURL = tempDir.appendingPathComponent("summary-alias.json")
    let taAliasJSON: [String: Any] = [
        "updated": makeDate(2026, 12, 20, 2).timeIntervalSince1970,
        "days": ["2026-12-19": [0, 3000]],
        "models": ["2026-12-19": [[:] as [String: Int], ["gemini-4-hydrogen": 2000, "gemini-4-hydrogen-tiered-high": 1000]]],
        "tokenParts": ["2026-12-19": ["anti": [300, 2400, 300]]]
    ]
    try JSONSerialization.data(withJSONObject: taAliasJSON).write(to: taAliasURL)
    let taAliasParsed = TokenUsageAggregator.parseTokenAtlasSummary(at: taAliasURL, calendar: cal)
    let hydrogenTotal = taAliasParsed.records.filter { $0.model == "gemini-4-hydrogen" }.reduce(Int64(0)) { $0 + $1.tokens.total }
    expect(hydrogenTotal == 3000, "TokenAtlas sums same-day aliases (got \(hydrogenTotal))")
}

// MARK: 4. Achievements (70+ Ladder, Mythic, Daily Cards ×N, Daily Quests, Silent Baseline & 0600)
do {
    expect(UsageAchievementStore.definitions.count >= 60, "achievement ladder has 60+ items (got \(UsageAchievementStore.definitions.count))")
    expect(Set(UsageAchievementStore.definitions.map(\.id)).count == UsageAchievementStore.definitions.count, "all lifetime achievement IDs unique")
    expect(Set(UsageAchievementStore.dailyDefinitions.map(\.id)).count == UsageAchievementStore.dailyDefinitions.count, "all daily card IDs unique")
    expect(AchievementRarity.mythic > .legendary && AchievementRarity.mythic.label == "神话", "mythic rarity ranks above legendary")
    expect(!UsageAchievementAlert.makeSample().bannerText.isEmpty, "sample alert produces banner text")

    let achFile = tempDir.appendingPathComponent("ach-0600.json")
    let store = UsageAchievementStore(fileURL: achFile)

    let almost = UsageAchievementMetrics(peakDayTokens: 999_999_999, totalTokens: 999_999_999)
    let r1 = store.evaluate(metrics: almost, now: makeDate(2026, 12, 19), persist: true)
    let daily1bBefore = r1.achievements.first { $0.id == "daily_1b" }!
    expect(!daily1bBefore.isUnlocked && daily1bBefore.progress > 0.999 && daily1bBefore.progress < 1.0, "999,999,999 keeps daily_1b locked at high progress")
    expect(daily1bBefore.rarity == .legendary && daily1bBefore.isFeatured, "daily_1b is featured legendary")

    let hit = UsageAchievementMetrics(
        peakDayTokens: 1_000_000_000,
        peakDayUSD: 150,
        totalTokens: 12_000_000_000,
        totalUSD: 1_200,
        longestStreakDays: 30,
        distinctModelCount: 9,
        cacheSavedUSD: 120,
        cacheHitRate: 0.78,
        billableInputTokens: 20_000_000,
        lateNightTokens: 2_000_000,
        weekendTokens: 15_000_000
    )
    let r2 = store.evaluate(metrics: hit, now: makeDate(2026, 12, 20), persist: true)
    let daily1bAfter = r2.achievements.first { $0.id == "daily_1b" }!
    expect(daily1bAfter.isUnlocked && daily1bAfter.progress == 1.0, "1,000,000,000 unlocks daily_1b")
    expect(r2.newlyUnlockedIDs.contains("daily_1b"), "daily_1b reported newly unlocked after baseline")
    expect(r2.achievements.first { $0.id == "total_10b" }?.isUnlocked == true, "total_10b unlocked")
    expect(r2.achievements.first { $0.id == "total_100b" }?.isUnlocked == false, "total_100b still locked at 12B")
    expect(r2.achievements.first { $0.id == "total_1t" }?.rarity == .mythic, "total_1t is mythic tier")
    expect(r2.achievements.first { $0.id == "streak_30" }?.isUnlocked == true, "streak_30 unlocked")
    expect(r2.achievements.first { $0.id == "models_8" }?.isUnlocked == true, "models_8 unlocked")
    expect(r2.achievements.first { $0.id == "cache_rate_70" }?.isUnlocked == true, "cache_rate_70 unlocked")
    expect(r2.achievements.first { $0.id == "night_owl" }?.isUnlocked == true, "night_owl unlocked")
    expect(r2.achievements.first { $0.id == "weekend_warrior" }?.isUnlocked == true, "weekend_warrior unlocked")
    expect(r2.achievements.first { $0.id == "spend_total_1k" }?.isUnlocked == true, "spend_total_1k unlocked")

    // Re-evaluating with lower metric keeps persisted unlock
    let r3 = store.evaluate(metrics: UsageAchievementMetrics(), now: makeDate(2026, 12, 21), persist: true)
    expect(r3.achievements.first { $0.id == "daily_1b" }?.isUnlocked == true && r3.newlyUnlockedIDs.isEmpty, "persisted unlock survives later window change")

    let attrs = try FileManager.default.attributesOfItem(atPath: achFile.path)
    let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
    expect(perms == 0o600, "achievement store file permissions must be 0600 (got \(String(perms, radix: 8)))")

    // 4B. Daily cards ×N multiplier, Daily Quests, Silent Baseline & Alert Ack
    let baseFile = tempDir.appendingPathComponent("ach-baseline.json")
    // Simulate legacy v1 file without baselineInitialized
    try "{\"unlockedAtByID\":{\"daily_1m\":\"2026-12-10T00:00:00Z\"}}".write(to: baseFile, atomically: true, encoding: .utf8)
    let baseStore = UsageAchievementStore(fileURL: baseFile)
    let d18 = DayAchievementSummary(day: "2026-12-18", date: makeDate(2026, 12, 18), totalTokens: 150_000_000, inputTokens: 20_000_000, billableInputTokens: 140_000_000, outputTokens: 2_000_000, cacheReadTokens: 120_000_000, cacheHitRate: 0.85, pricedUSD: 25, cacheSavedUSD: 50, distinctModelCount: 3, distinctProviderCount: 2)
    let d19 = DayAchievementSummary(day: "2026-12-19", date: makeDate(2026, 12, 19), totalTokens: 120_000_000, inputTokens: 20_000_000, billableInputTokens: 110_000_000, outputTokens: 1_500_000, cacheReadTokens: 90_000_000, cacheHitRate: 0.82, pricedUSD: 18, cacheSavedUSD: 32, distinctModelCount: 3, distinctProviderCount: 2)
    let d20Partial = DayAchievementSummary(day: "2026-12-20", date: makeDate(2026, 12, 20), totalTokens: 5_000_000, inputTokens: 1_000_000, billableInputTokens: 4_500_000, outputTokens: 100_000, cacheReadTokens: 3_500_000, cacheHitRate: 0.78, pricedUSD: 1, cacheSavedUSD: 2, distinctModelCount: 1, distinctProviderCount: 1)

    let firstRun = baseStore.evaluateFull(metrics: UsageAchievementMetrics(peakDayTokens: 150_000_000, totalTokens: 275_000_000), daySummaries: [d18, d19, d20Partial], now: makeDate(2026, 12, 20), calendar: cal, persist: true)
    expect(firstRun.pendingAlerts.isEmpty && firstRun.todayNewlyUnlockedLifetime.isEmpty, "first baseline run MUST NOT spam historical alerts")
    let dc100mPartial = firstRun.dailyAchievements.first { $0.id == "dc_100m" }!
    expect(dc100mPartial.totalTimesAchieved == 2 && !dc100mPartial.achievedToday && dc100mPartial.currentStreakDays == 2, "historical ×2 without today achieved")
    expect(firstRun.dailyQuests.count == 4 && firstRun.dailyQuests.contains(where: \.isRotatingBonus), "4 daily quests with 1 rotating bonus")

    // Same day grows past 100M & unlocks daily_100m/dc_100m AFTER baseline -> emits real alert with ×3!
    let d20Big = DayAchievementSummary(day: "2026-12-20", date: makeDate(2026, 12, 20), totalTokens: 180_000_000, inputTokens: 20_000_000, billableInputTokens: 170_000_000, outputTokens: 2_000_000, cacheReadTokens: 150_000_000, cacheHitRate: 0.88, pricedUSD: 22, cacheSavedUSD: 40, distinctModelCount: 3, distinctProviderCount: 2)
    let secondRun = baseStore.evaluateFull(metrics: UsageAchievementMetrics(peakDayTokens: 180_000_000, totalTokens: 450_000_000), daySummaries: [d18, d19, d20Big], now: makeDate(2026, 12, 20), calendar: cal, persist: true)
    let dc100mHit = secondRun.dailyAchievements.first { $0.id == "dc_100m" }!
    expect(dc100mHit.totalTimesAchieved == 3 && dc100mHit.achievedToday && dc100mHit.currentStreakDays == 3, "today hit upgrades multiplier to ×3 and streak 3")
    expect(secondRun.pendingAlerts.contains { $0.id == "daily|dc_100m|2026-12-20" && $0.multiplier == 3 }, "new daily alert emitted with ×3 multiplier")
    expect(secondRun.dailyQuests.allSatisfy(\.completedToday), "all 4 quests completed today")
    expect(secondRun.pendingAlerts.contains { $0.kind == .dailyGrandSlam }, "grand slam alert emitted")

    // Acknowledge alerts -> never re-fire!
    baseStore.acknowledgeAlerts(ids: secondRun.pendingAlerts.map(\.id), now: makeDate(2026, 12, 20), calendar: cal)
    let thirdRun = baseStore.evaluateFull(metrics: UsageAchievementMetrics(peakDayTokens: 180_000_000, totalTokens: 450_000_000), daySummaries: [d18, d19, d20Big], now: makeDate(2026, 12, 20), calendar: cal, persist: true)
    expect(thirdRun.pendingAlerts.isEmpty, "acknowledged alerts never re-fire")

    // 4C. Regression: Weekend streak canonicalizes Sat+Sun to 1 weekend & spans year boundary cleanly
    func makeWeekendRec(_ y: Int, _ m: Int, _ d: Int) -> TokenUsageRecord {
        let dt = makeDate(y, m, d, 14)
        let day = TokenUsageFormatter.localDayString(for: dt, calendar: cal)
        return TokenUsageRecord(
            dedupKey: "wk|\(day)",
            timestamp: dt,
            localDay: day,
            hourOfDay: 14,
            isWeekend: true,
            provider: .openai,
            model: "gpt-6.3-astra",
            source: .synthetic,
            tokens: TokenBreakdown(input: 100_000)
        )
    }
    // Single Sat+Sun weekend (default Gregorian firstWeekday=1) must count as streak 1, NOT 2.
    var sunFirstCal = Calendar(identifier: .gregorian)
    sunFirstCal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    sunFirstCal.firstWeekday = 1
    let oneWeekendSnap = TokenUsageAggregator.buildSnapshot(
        records: [makeWeekendRec(2026, 12, 19), makeWeekendRec(2026, 12, 20)],
        sources: [],
        period: .thisMonthVsLastMonth,
        now: makeDate(2026, 12, 20),
        calendar: sunFirstCal,
        achievementStore: UsageAchievementStore(fileURL: URL(fileURLWithPath: "/dev/null")),
        persistAchievements: false
    )
    let wk1Egg = oneWeekendSnap.achievements.first { $0.id == "egg_weekend_streak_4" }!
    expect(wk1Egg.currentValue == 1 && !wk1Egg.isUnlocked, "single Sat+Sun weekend counts as streak 1 (got \(wk1Egg.currentValue))")

    // Three Sat+Sun weekends (6 days) still only equal streak 3 and must NOT prematurely unlock egg_weekend_streak_4.
    let threeWeekendSnap = TokenUsageAggregator.buildSnapshot(
        records: [
            makeWeekendRec(2026, 12, 19), makeWeekendRec(2026, 12, 20),
            makeWeekendRec(2026, 12, 26), makeWeekendRec(2026, 12, 27),
            makeWeekendRec(2027, 1, 2), makeWeekendRec(2027, 1, 3)
        ],
        sources: [],
        period: .thisMonthVsLastMonth,
        now: makeDate(2027, 1, 3),
        calendar: sunFirstCal,
        achievementStore: UsageAchievementStore(fileURL: URL(fileURLWithPath: "/dev/null")),
        persistAchievements: false
    )
    let wk3Egg = threeWeekendSnap.achievements.first { $0.id == "egg_weekend_streak_4" }!
    expect(wk3Egg.currentValue == 3 && !wk3Egg.isUnlocked, "3 Sat+Sun weekends equal streak 3 and stay locked (got \(wk3Egg.currentValue))")

    // Alternating Sat W1 -> Sun W2 -> Sat W3 -> Sun W4 across year boundary unlocks egg_weekend_streak_4.
    let fourWeekendSnap = TokenUsageAggregator.buildSnapshot(
        records: [
            makeWeekendRec(2026, 12, 19),
            makeWeekendRec(2026, 12, 27),
            makeWeekendRec(2027, 1, 2),
            makeWeekendRec(2027, 1, 10)
        ],
        sources: [],
        period: .thisMonthVsLastMonth,
        now: makeDate(2027, 1, 10),
        calendar: sunFirstCal,
        achievementStore: UsageAchievementStore(fileURL: URL(fileURLWithPath: "/dev/null")),
        persistAchievements: false
    )
    let wk4Egg = fourWeekendSnap.achievements.first { $0.id == "egg_weekend_streak_4" }!
    expect(wk4Egg.currentValue == 4 && wk4Egg.isUnlocked, "Sat->Sun->Sat->Sun across year boundary unlocks egg_weekend_streak_4 (got \(wk4Egg.currentValue))")
}

#if canImport(IslandShell)
// MARK: 4D. ViewModel Poster Tab Preview Lifecycle
MainActor.assumeIsolated {
    let vm = AgentUsageViewModel.preview(kind: .thisWeekVsLastWeek, tab: .overview)
    expect(vm.posterPreviewImage == nil, "overview tab preview does not eagerly retain poster bitmap")
    vm.selectedTab = .poster
    expect(vm.posterPreviewImage != nil, "entering poster tab renders preview image")
    vm.schedulePosterPreviewRefresh()
    vm.selectedTab = .achievements
    expect(vm.posterPreviewImage == nil, "leaving poster tab cancels pending preview and releases NSImage")
}
#endif

// MARK: 5. Poster Renderer (3 Print-Grade Themes + Options + Empty Snapshot + 1800x2520 PNG)
do {
    let pngMagic: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    let preview = TokenUsageAggregator.makeSyntheticPreview(period: .thisWeekVsLastWeek, now: makeDate(2026, 12, 20), calendar: cal)

    expect(UsagePosterTheme.obsidian.label == "曜石黑", "obsidian label updated")
    expect(UsagePosterTheme.minimalLight.label == "宣纸白", "minimalLight label updated")
    expect(UsagePosterTheme.edition.label == "赤金纪念", "edition theme added")
    expect(UsagePosterOptions(customSubtitle: "   ").customSubtitle == nil, "blank customSubtitle trims to nil")
    expect(UsagePosterOptions(customSubtitle: "  年度存档  ").customSubtitle == "年度存档", "customSubtitle trimmed")

    for theme in UsagePosterTheme.allCases {
        let payload = preview.posterPayload(theme: theme, numberStyle: theme == .minimalLight ? .international : .chinese)
        guard let png = UsagePosterRenderer.renderPNG(payload: payload, theme: theme) else {
            expect(false, "renderPNG returned nil for \(theme.rawValue)")
            continue
        }
        expect(png.count > 40_000, "poster PNG non-trivial size for \(theme.rawValue) (\(png.count) bytes)")
        expect(Array(png.prefix(8)) == pngMagic, "poster PNG magic bytes valid for \(theme.rawValue)")
        if let rep = NSBitmapImageRep(data: png) {
            expect(rep.pixelsWide == 1800 && rep.pixelsHigh == 2520, "poster PNG @2x dimensions 1800x2520 (got \(rep.pixelsWide)x\(rep.pixelsHigh))")
        } else {
            expect(false, "NSBitmapImageRep failed to decode poster PNG")
        }
    }

    let optCombos: [UsagePosterOptions] = [
        UsagePosterOptions(showUSD: false, showBadges: true, customSubtitle: "无金额模式"),
        UsagePosterOptions(showUSD: true, showBadges: false, customSubtitle: "无徽章模式"),
        UsagePosterOptions(showUSD: false, showBadges: false, customSubtitle: "极简数字存档")
    ]
    for (idx, opt) in optCombos.enumerated() {
        let payload = preview.posterPayload(theme: .obsidian, numberStyle: .chinese)
        let png = UsagePosterRenderer.renderPNG(payload: payload, theme: idx == 1 ? .edition : .minimalLight, options: opt)
        expect(png != nil && (png?.count ?? 0) > 30_000, "poster option combo #\(idx) renders cleanly")
    }

    let emptySnap = TokenUsageSnapshot.empty(period: .todayVsYesterday, now: makeDate(2026, 12, 20), calendar: cal)
    let emptyPNG = UsagePosterRenderer.renderPNG(payload: emptySnap.posterPayload(), theme: .edition)
    expect(emptyPNG != nil && (emptyPNG?.count ?? 0) > 15_000, "empty snapshot renders valid edition poster without crashing")
}

// MARK: 6. Formatting Sanity
do {
    expect(TokenUsageFormatter.formatTokens(1_841_407_729, style: .chinese) == "18.41 亿", "chinese yi format")
    expect(TokenUsageFormatter.formatTokens(1_841_407_729, style: .international) == "1.84B", "international B format")
    expect(TokenUsageFormatter.formatTokens(42_500, style: .chinese) == "4.2 万" || TokenUsageFormatter.formatTokens(42_500, style: .chinese) == "4.3 万", "chinese wan format")
    expect(TokenUsageFormatter.formatUSD(1234.5) == "$1,234.50", "USD thousands separator")
    expect(TokenUsageFormatter.formatUSD(0.002) == "<$0.01", "tiny USD formatting")
    let bigDelta = UsageDelta(current: 2_933_000_000, previous: 133_000_000)
    expect(bigDelta.formattedTokenDiff(style: .chinese) == "+28.00 亿", "chinese delta diff uses yi")
    expect(bigDelta.formattedTokenDiff(style: .international) == "+2.80B", "international delta diff uses B")
    expect(bigDelta.formattedTokenDiff == "+2.80B", "default computed formattedTokenDiff stays international")
    // Verify 30-day monthly series poster renders cleanly
    let monthPreview = TokenUsageAggregator.makeSyntheticPreview(period: .thisMonthVsLastMonth, now: makeDate(2026, 12, 20), calendar: cal)
    let monthPNG = UsagePosterRenderer.renderPNG(payload: monthPreview.posterPayload(theme: .obsidian, numberStyle: .chinese), theme: .obsidian)
    expect(monthPNG != nil && (monthPNG?.count ?? 0) > 30_000, "monthly 30-day poster PNG renders cleanly")
}

print("TokenUsageChecks summary: \(passed) passed, \(failed) failed")
if failed > 0 { exit(1) }

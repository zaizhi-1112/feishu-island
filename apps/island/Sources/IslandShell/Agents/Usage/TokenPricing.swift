import Foundation

/// Curated USD pricing table per 1M tokens (reference estimates, 2026-12).
/// Models without verified pricing explicitly stay `isPriced: false` rather than disguising as $0.
public enum TokenPricing {
    /// Pricing table snapshot tag (2026-12 public API reference).
    public static let catalogVersion = "2026-12-verified"
    public static let disclaimer = "USD 为参考估算（基于 2026-12 公开 API 单价）；未定价或本地模型单独标注，不按 $0 计入。"

    /// Models explicitly blocked from ever receiving fallback pricing or counting as billed.
    public static let explicitlyUnpricedModels: Set<String> = [
        "codex-auto-review",
        "minimax-m78",
        "glm-5",
        "glm-5.2",
        "glm-5-2",
        "qwen3.8-flash-next:mlx",
        "kimi-k3.1-pro",
        "mimo-x-pro-preview",
        "deep-model",
        "hy4free",
        "auto",
        "unknown",
        "<synthetic>",
        "delivery-mirror",
        "gateway-injected"
    ]

    /// Internal / synthetic noise entries that should be ignored when scanning raw logs.
    public static let ignoredSyntheticModels: Set<String> = [
        "<synthetic>",
        "delivery-mirror",
        "gateway-injected"
    ]

    /// Keyed by normalized canonical model name.
    /// Values are USD per 1,000,000 tokens: (input, output, cacheRead, cacheWrite).
    /// Note: where vendor cacheRead price was unverified, cacheRead == input to avoid inventing fake discounts.
    public static let prices: [String: ModelTokenPrice] = {
        let entries: [ModelTokenPrice] = [
            // MARK: OpenAI / Codex (2026-12)
            ModelTokenPrice(canonicalModel: "gpt-6.3-astra", provider: .openai, inputPerMillion: 8.00, outputPerMillion: 40.00, cacheReadPerMillion: 0.40, cacheWritePerMillion: 8.00, effectiveNote: "OpenAI API <=272k"),
            ModelTokenPrice(canonicalModel: "gpt-6.2-astra", provider: .openai, inputPerMillion: 8.00, outputPerMillion: 40.00, cacheReadPerMillion: 0.40, cacheWritePerMillion: 8.00, effectiveNote: "OpenAI API <=272k"),
            ModelTokenPrice(canonicalModel: "gpt-6-astra", provider: .openai, inputPerMillion: 10.00, outputPerMillion: 50.00, cacheReadPerMillion: 1.00, cacheWritePerMillion: 10.00, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-6.2-sol", provider: .openai, inputPerMillion: 2.00, outputPerMillion: 10.00, cacheReadPerMillion: 0.10, cacheWritePerMillion: 2.00, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-6.1-sol", provider: .openai, inputPerMillion: 2.00, outputPerMillion: 10.00, cacheReadPerMillion: 0.10, cacheWritePerMillion: 2.00, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-6-sol", provider: .openai, inputPerMillion: 2.00, outputPerMillion: 10.00, cacheReadPerMillion: 0.10, cacheWritePerMillion: 2.00, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-6.1-terra", provider: .openai, inputPerMillion: 1.00, outputPerMillion: 5.00, cacheReadPerMillion: 0.05, cacheWritePerMillion: 1.00, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-6-luna", provider: .openai, inputPerMillion: 0.10, outputPerMillion: 0.50, cacheReadPerMillion: 0.01, cacheWritePerMillion: 0.10, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.6-sol", provider: .openai, inputPerMillion: 4.00, outputPerMillion: 20.00, cacheReadPerMillion: 0.40, cacheWritePerMillion: 4.00, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.6-terra", provider: .openai, inputPerMillion: 2.00, outputPerMillion: 12.00, cacheReadPerMillion: 0.20, cacheWritePerMillion: 2.00, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.6-luna", provider: .openai, inputPerMillion: 0.20, outputPerMillion: 1.20, cacheReadPerMillion: 0.02, cacheWritePerMillion: 0.20, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.5", provider: .openai, inputPerMillion: 5.00, outputPerMillion: 30.00, cacheReadPerMillion: 0.50, cacheWritePerMillion: 5.00, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.4", provider: .openai, inputPerMillion: 2.50, outputPerMillion: 15.00, cacheReadPerMillion: 0.25, cacheWritePerMillion: 2.50, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.3-codex", provider: .openai, inputPerMillion: 1.75, outputPerMillion: 14.00, cacheReadPerMillion: 0.175, cacheWritePerMillion: 1.75, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.2", provider: .openai, inputPerMillion: 1.75, outputPerMillion: 14.00, cacheReadPerMillion: 0.175, cacheWritePerMillion: 1.75, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.2-codex", provider: .openai, inputPerMillion: 1.75, outputPerMillion: 14.00, cacheReadPerMillion: 0.175, cacheWritePerMillion: 1.75, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.1", provider: .openai, inputPerMillion: 1.25, outputPerMillion: 10.00, cacheReadPerMillion: 0.125, cacheWritePerMillion: 1.25, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.1-codex", provider: .openai, inputPerMillion: 1.25, outputPerMillion: 10.00, cacheReadPerMillion: 0.125, cacheWritePerMillion: 1.25, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5.1-codex-mini", provider: .openai, inputPerMillion: 0.25, outputPerMillion: 2.00, cacheReadPerMillion: 0.025, cacheWritePerMillion: 0.25, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5", provider: .openai, inputPerMillion: 1.25, outputPerMillion: 10.00, cacheReadPerMillion: 0.125, cacheWritePerMillion: 1.25, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5-mini", provider: .openai, inputPerMillion: 0.25, outputPerMillion: 2.00, cacheReadPerMillion: 0.025, cacheWritePerMillion: 0.25, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5-nano", provider: .openai, inputPerMillion: 0.05, outputPerMillion: 0.40, cacheReadPerMillion: 0.005, cacheWritePerMillion: 0.05, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-5-codex", provider: .openai, inputPerMillion: 1.25, outputPerMillion: 10.00, cacheReadPerMillion: 0.125, cacheWritePerMillion: 1.25, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "gpt-4.1", provider: .openai, inputPerMillion: 2.00, outputPerMillion: 8.00, cacheReadPerMillion: 0.50, cacheWritePerMillion: 2.00, effectiveNote: "OpenAI legacy"),
            ModelTokenPrice(canonicalModel: "gpt-4.1-mini", provider: .openai, inputPerMillion: 0.40, outputPerMillion: 1.60, cacheReadPerMillion: 0.10, cacheWritePerMillion: 0.40, effectiveNote: "OpenAI legacy"),
            ModelTokenPrice(canonicalModel: "gpt-4o", provider: .openai, inputPerMillion: 2.50, outputPerMillion: 10.00, cacheReadPerMillion: 1.25, cacheWritePerMillion: 2.50, effectiveNote: "OpenAI legacy"),
            ModelTokenPrice(canonicalModel: "gpt-4o-mini", provider: .openai, inputPerMillion: 0.15, outputPerMillion: 0.60, cacheReadPerMillion: 0.075, cacheWritePerMillion: 0.15, effectiveNote: "OpenAI legacy"),
            ModelTokenPrice(canonicalModel: "o3", provider: .openai, inputPerMillion: 2.00, outputPerMillion: 8.00, cacheReadPerMillion: 0.50, cacheWritePerMillion: 2.00, effectiveNote: "OpenAI API"),
            ModelTokenPrice(canonicalModel: "o4-mini", provider: .openai, inputPerMillion: 1.10, outputPerMillion: 4.40, cacheReadPerMillion: 0.275, cacheWritePerMillion: 1.10, effectiveNote: "OpenAI API"),

            // MARK: Anthropic / Claude (2026-12; cacheWrite uses 5m 1.25x standard rate)
            ModelTokenPrice(canonicalModel: "claude-fable-5-2", provider: .anthropic, inputPerMillion: 8.00, outputPerMillion: 40.00, cacheReadPerMillion: 0.20, cacheWritePerMillion: 10.00, effectiveNote: "Anthropic API (1h write $16)"),
            ModelTokenPrice(canonicalModel: "claude-fable-5-1", provider: .anthropic, inputPerMillion: 10.00, outputPerMillion: 50.00, cacheReadPerMillion: 10.00, cacheWritePerMillion: 12.50, effectiveNote: "Anthropic API (cacheRead 未核实)"),
            ModelTokenPrice(canonicalModel: "claude-fable-5", provider: .anthropic, inputPerMillion: 10.00, outputPerMillion: 50.00, cacheReadPerMillion: 10.00, cacheWritePerMillion: 12.50, effectiveNote: "Anthropic API (cacheRead 未核实)"),
            ModelTokenPrice(canonicalModel: "claude-opus-5-5", provider: .anthropic, inputPerMillion: 4.00, outputPerMillion: 20.00, cacheReadPerMillion: 0.20, cacheWritePerMillion: 5.00, effectiveNote: "Anthropic API (1h write $8)"),
            ModelTokenPrice(canonicalModel: "claude-opus-5", provider: .anthropic, inputPerMillion: 5.00, outputPerMillion: 25.00, cacheReadPerMillion: 0.50, cacheWritePerMillion: 6.25, effectiveNote: "Anthropic API (1h write $10)"),
            ModelTokenPrice(canonicalModel: "claude-opus-4-8", provider: .anthropic, inputPerMillion: 5.00, outputPerMillion: 25.00, cacheReadPerMillion: 0.50, cacheWritePerMillion: 6.25, effectiveNote: "Anthropic API (1h write $10)"),
            ModelTokenPrice(canonicalModel: "claude-opus-4-7", provider: .anthropic, inputPerMillion: 5.00, outputPerMillion: 25.00, cacheReadPerMillion: 0.50, cacheWritePerMillion: 6.25, effectiveNote: "Anthropic API (1h write $10)"),
            ModelTokenPrice(canonicalModel: "claude-opus-4-6", provider: .anthropic, inputPerMillion: 5.00, outputPerMillion: 25.00, cacheReadPerMillion: 0.50, cacheWritePerMillion: 6.25, effectiveNote: "Anthropic API (1h write $10)"),
            ModelTokenPrice(canonicalModel: "claude-opus-4-5", provider: .anthropic, inputPerMillion: 5.00, outputPerMillion: 25.00, cacheReadPerMillion: 0.50, cacheWritePerMillion: 6.25, effectiveNote: "Anthropic API (1h write $10)"),
            ModelTokenPrice(canonicalModel: "claude-sonnet-5-5", provider: .anthropic, inputPerMillion: 2.00, outputPerMillion: 10.00, cacheReadPerMillion: 0.10, cacheWritePerMillion: 2.50, effectiveNote: "Anthropic API (1h write $4)"),
            ModelTokenPrice(canonicalModel: "claude-sonnet-5", provider: .anthropic, inputPerMillion: 2.00, outputPerMillion: 10.00, cacheReadPerMillion: 0.10, cacheWritePerMillion: 2.50, effectiveNote: "Anthropic API (1h write $4)"),
            ModelTokenPrice(canonicalModel: "claude-sonnet-4-6", provider: .anthropic, inputPerMillion: 3.00, outputPerMillion: 15.00, cacheReadPerMillion: 0.30, cacheWritePerMillion: 3.75, effectiveNote: "Anthropic API (1h write $6)"),
            ModelTokenPrice(canonicalModel: "claude-sonnet-4-5", provider: .anthropic, inputPerMillion: 3.00, outputPerMillion: 15.00, cacheReadPerMillion: 0.30, cacheWritePerMillion: 3.75, effectiveNote: "Anthropic API (1h write $6)"),
            ModelTokenPrice(canonicalModel: "claude-haiku-5-5", provider: .anthropic, inputPerMillion: 0.10, outputPerMillion: 0.50, cacheReadPerMillion: 0.01, cacheWritePerMillion: 0.125, effectiveNote: "Anthropic API <=100k"),
            ModelTokenPrice(canonicalModel: "claude-haiku-4-5", provider: .anthropic, inputPerMillion: 1.00, outputPerMillion: 5.00, cacheReadPerMillion: 0.10, cacheWritePerMillion: 1.25, effectiveNote: "Anthropic API (1h write $2)"),
            ModelTokenPrice(canonicalModel: "claude-3-7-sonnet", provider: .anthropic, inputPerMillion: 3.00, outputPerMillion: 15.00, cacheReadPerMillion: 0.30, cacheWritePerMillion: 3.75, effectiveNote: "Anthropic legacy"),
            ModelTokenPrice(canonicalModel: "claude-3-5-sonnet", provider: .anthropic, inputPerMillion: 3.00, outputPerMillion: 15.00, cacheReadPerMillion: 0.30, cacheWritePerMillion: 3.75, effectiveNote: "Anthropic legacy"),
            ModelTokenPrice(canonicalModel: "claude-3-5-haiku", provider: .anthropic, inputPerMillion: 0.80, outputPerMillion: 4.00, cacheReadPerMillion: 0.08, cacheWritePerMillion: 1.00, effectiveNote: "Anthropic legacy"),

            // MARK: Google / Gemini (2026-12)
            ModelTokenPrice(canonicalModel: "gemini-4-carbon", provider: .google, inputPerMillion: 4.00, outputPerMillion: 20.00, cacheReadPerMillion: 0.20, cacheWritePerMillion: 4.00, effectiveNote: "Gemini API"),
            ModelTokenPrice(canonicalModel: "gemini-4-neon", provider: .google, inputPerMillion: 3.00, outputPerMillion: 15.00, cacheReadPerMillion: 3.00, cacheWritePerMillion: 3.00, effectiveNote: "Gemini API (cacheRead 未核实)"),
            ModelTokenPrice(canonicalModel: "gemini-4-hydrogen", provider: .google, inputPerMillion: 1.50, outputPerMillion: 7.50, cacheReadPerMillion: 0.075, cacheWritePerMillion: 1.50, effectiveNote: "Gemini API"),
            ModelTokenPrice(canonicalModel: "gemini-4-helium", provider: .google, inputPerMillion: 1.50, outputPerMillion: 7.50, cacheReadPerMillion: 0.075, cacheWritePerMillion: 1.50, effectiveNote: "Gemini API"),
            ModelTokenPrice(canonicalModel: "gemini-3.8-flash", provider: .google, inputPerMillion: 0.75, outputPerMillion: 3.75, cacheReadPerMillion: 0.075, cacheWritePerMillion: 0.75, effectiveNote: "Gemini API 限时价至 2026-12-31"),
            ModelTokenPrice(canonicalModel: "gemini-3.6-flash", provider: .google, inputPerMillion: 0.75, outputPerMillion: 3.75, cacheReadPerMillion: 0.075, cacheWritePerMillion: 0.75, effectiveNote: "Gemini API 限时价至 2026-12-31"),
            ModelTokenPrice(canonicalModel: "gemini-3.1-pro", provider: .google, inputPerMillion: 2.00, outputPerMillion: 12.00, cacheReadPerMillion: 0.20, cacheWritePerMillion: 2.00, effectiveNote: "Gemini API <=200k"),
            ModelTokenPrice(canonicalModel: "gemini-2.5-pro", provider: .google, inputPerMillion: 1.25, outputPerMillion: 10.00, cacheReadPerMillion: 1.25, cacheWritePerMillion: 1.25, effectiveNote: "Gemini legacy"),
            ModelTokenPrice(canonicalModel: "gemini-2.5-flash", provider: .google, inputPerMillion: 0.30, outputPerMillion: 2.50, cacheReadPerMillion: 0.30, cacheWritePerMillion: 0.30, effectiveNote: "Gemini legacy"),

            // MARK: DeepSeek (2026-12 reference mid-rates)
            ModelTokenPrice(canonicalModel: "deepseek-v4-pro", provider: .deepseek, inputPerMillion: 1.53, outputPerMillion: 3.72, cacheReadPerMillion: 0.115, cacheWritePerMillion: 1.53, effectiveNote: "DeepSeek 参考中位（峰谷浮动）"),
            ModelTokenPrice(canonicalModel: "deepseek-v4-flash", provider: .deepseek, inputPerMillion: 0.30, outputPerMillion: 1.20, cacheReadPerMillion: 0.006, cacheWritePerMillion: 0.30, effectiveNote: "DeepSeek 标准价（谷半价）"),
            ModelTokenPrice(canonicalModel: "deepseek-v4.1-flash", provider: .deepseek, inputPerMillion: 0.30, outputPerMillion: 1.20, cacheReadPerMillion: 0.006, cacheWritePerMillion: 0.30, effectiveNote: "DeepSeek 标准价（谷半价）"),
            ModelTokenPrice(canonicalModel: "deepseek-flash", provider: .deepseek, inputPerMillion: 0.30, outputPerMillion: 1.20, cacheReadPerMillion: 0.006, cacheWritePerMillion: 0.30, effectiveNote: "DeepSeek 标准价（谷半价）"),
            ModelTokenPrice(canonicalModel: "deepseek-reasoner", provider: .deepseek, inputPerMillion: 0.55, outputPerMillion: 2.19, cacheReadPerMillion: 0.55, cacheWritePerMillion: 0.55, effectiveNote: "DeepSeek legacy"),
            ModelTokenPrice(canonicalModel: "deepseek-chat", provider: .deepseek, inputPerMillion: 0.27, outputPerMillion: 0.89, cacheReadPerMillion: 0.27, cacheWritePerMillion: 0.27, effectiveNote: "DeepSeek legacy"),

            // MARK: Zhipu / GLM
            ModelTokenPrice(canonicalModel: "glm-5.3", provider: .zhipu, inputPerMillion: 1.40, outputPerMillion: 4.40, cacheReadPerMillion: 0.26, cacheWritePerMillion: 1.40, effectiveNote: "z.ai API"),
            ModelTokenPrice(canonicalModel: "glm-5.1", provider: .zhipu, inputPerMillion: 1.40, outputPerMillion: 4.40, cacheReadPerMillion: 1.40, cacheWritePerMillion: 1.40, effectiveNote: "z.ai API (cacheRead 未核实)"),
            ModelTokenPrice(canonicalModel: "glm-5.3-flash", provider: .zhipu, inputPerMillion: 0.15, outputPerMillion: 0.50, cacheReadPerMillion: 0.03, cacheWritePerMillion: 0.15, effectiveNote: "z.ai API"),
            ModelTokenPrice(canonicalModel: "glm-5.3-flashx", provider: .zhipu, inputPerMillion: 0.37, outputPerMillion: 1.25, cacheReadPerMillion: 0.075, cacheWritePerMillion: 0.37, effectiveNote: "z.ai API"),
            ModelTokenPrice(canonicalModel: "glm-4.7", provider: .zhipu, inputPerMillion: 0.60, outputPerMillion: 2.20, cacheReadPerMillion: 0.60, cacheWritePerMillion: 0.60, effectiveNote: "z.ai legacy"),
            ModelTokenPrice(canonicalModel: "glm-4.5-air", provider: .zhipu, inputPerMillion: 0.20, outputPerMillion: 1.10, cacheReadPerMillion: 0.20, cacheWritePerMillion: 0.20, effectiveNote: "z.ai legacy"),

            // MARK: MiniMax / StepFun / Xiaomi / Cursor (mapped under existing TokenProvider cases)
            ModelTokenPrice(canonicalModel: "minimax-m4", provider: .other, inputPerMillion: 0.80, outputPerMillion: 3.10, cacheReadPerMillion: 0.05, cacheWritePerMillion: 0.80, effectiveNote: "MiniMax global std"),
            ModelTokenPrice(canonicalModel: "minimax-m3.1-flash", provider: .other, inputPerMillion: 0.15, outputPerMillion: 0.60, cacheReadPerMillion: 0.015, cacheWritePerMillion: 0.15, effectiveNote: "MiniMax global std"),
            ModelTokenPrice(canonicalModel: "step-5-preview", provider: .other, inputPerMillion: 1.00, outputPerMillion: 2.70, cacheReadPerMillion: 0.10, cacheWritePerMillion: 1.00, effectiveNote: "StepFun API"),
            ModelTokenPrice(canonicalModel: "mimo-v2.5-pro", provider: .other, inputPerMillion: 0.435, outputPerMillion: 0.87, cacheReadPerMillion: 0.0036, cacheWritePerMillion: 0.435, effectiveNote: "Xiaomi MiMo API"),
            ModelTokenPrice(canonicalModel: "composer-2.5", provider: .cursor, inputPerMillion: 0.50, outputPerMillion: 2.50, cacheReadPerMillion: 0.50, cacheWritePerMillion: 0.50, effectiveNote: "Cursor standard")
        ]
        var dict: [String: ModelTokenPrice] = [:]
        for item in entries {
            dict[item.canonicalModel] = item
        }
        return dict
    }()

    private static let aliases: [String: String] = [
        "claude-4-sonnet": "claude-sonnet-4-5",
        "claude-4.5-sonnet": "claude-sonnet-4-5",
        "claude-4.5-opus": "claude-opus-4-5",
        "claude-4.5-haiku": "claude-haiku-4-5",
        "claude-4.6-sonnet": "claude-sonnet-4-6",
        "claude-4.6-opus": "claude-opus-4-6",
        "claude-4.7-opus": "claude-opus-4-7",
        "claude-4.8-opus": "claude-opus-4-8",
        "claude-sonnet-4.6": "claude-sonnet-4-6",
        "claude-sonnet-4.5": "claude-sonnet-4-5",
        "claude-sonnet-5.5": "claude-sonnet-5-5",
        "claude-opus-4.8": "claude-opus-4-8",
        "claude-opus-4.7": "claude-opus-4-7",
        "claude-opus-4.6": "claude-opus-4-6",
        "claude-opus-4.5": "claude-opus-4-5",
        "claude-opus-5.5": "claude-opus-5-5",
        "claude-fable-5.2": "claude-fable-5-2",
        "claude-fable-5.1": "claude-fable-5-1",
        "claude-haiku-4.5": "claude-haiku-4-5",
        "claude-haiku-5.5": "claude-haiku-5-5",
        "claude-3.5-sonnet": "claude-3-5-sonnet",
        "claude-3.5-haiku": "claude-3-5-haiku",
        "claude-3.7-sonnet": "claude-3-7-sonnet",
        "gemini-4-hydrogen-tiered-high": "gemini-4-hydrogen",
        "gemini-4-hydrogen-tiered": "gemini-4-hydrogen",
        "gemini-hydrogen-tiered-high": "gemini-4-hydrogen",
        "gemini-hydrogen-tiered": "gemini-4-hydrogen",
        "gemini-neon": "gemini-4-neon",
        "gemini-helium": "gemini-4-helium",
        "gemini-hydrogen": "gemini-4-hydrogen",
        "gemini-carbon": "gemini-4-carbon",
        "deepseek-v4-flash-0731": "deepseek-v4-flash",
        "deepseek-v4-flash-vision-exp": "deepseek-v4-flash",
        "deepseek-v4.1-flash-expires-on-0910": "deepseek-v4.1-flash",
        "chatgpt-4o-latest": "gpt-4o"
    ]

    /// Classifies provider strictly by normalized model name (never trusting mixed container buckets like `extraDays.claude`).
    public static func inferProvider(for rawModel: String, fallback: TokenProvider = .other) -> (provider: TokenProvider, label: String) {
        let m = normalizeModel(rawModel)
        if m.hasPrefix("claude-") { return (.anthropic, "Anthropic") }
        if m.hasPrefix("gpt-") || m.hasPrefix("o1") || m.hasPrefix("o3") || m.hasPrefix("o4") || m.hasPrefix("codex") { return (.openai, "OpenAI") }
        if m.hasPrefix("gemini-") { return (.google, "Google") }
        if m.hasPrefix("deepseek-") { return (.deepseek, "DeepSeek") }
        if m.hasPrefix("glm-") { return (.zhipu, "Zhipu") }
        if m.hasPrefix("qwen") { return (.qwen, "Qwen") }
        if m.hasPrefix("kimi") || m.hasPrefix("moonshot") { return (.moonshot, "Moonshot") }
        if m.hasPrefix("grok-") { return (.xai, "xAI") }
        if m.hasPrefix("composer-") || m.hasPrefix("cursor-") { return (.cursor, "Cursor") }
        if m.hasPrefix("minimax-") { return (.other, "MiniMax") }
        if m.hasPrefix("step-") { return (.other, "StepFun") }
        if m.hasPrefix("mimo-") { return (.other, "Xiaomi") }
        return (fallback, fallback.displayName)
    }

    public static func isIgnoredSyntheticModel(_ raw: String) -> Bool {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ignoredSyntheticModels.contains(lowered)
    }

    public static func isExplicitlyUnpriced(_ raw: String) -> Bool {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if explicitlyUnpricedModels.contains(lowered) { return true }
        if lowered.hasPrefix("cursor-grok-") || lowered.hasPrefix("grok-4.7-") { return true }
        if lowered.hasSuffix(":mlx") { return true }
        let norm = normalizeModel(raw)
        if explicitlyUnpricedModels.contains(norm) { return true }
        if norm.hasPrefix("cursor-grok-") || norm.hasPrefix("grok-4.7-") { return true }
        if norm.hasSuffix(":mlx") { return true }
        return false
    }

    /// Normalizes vendor prefixes, spaces, effort suffixes, and date snapshots while keeping real price tiers intact.
    public static func normalizeModel(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty else { return "unknown" }

        // Preserve explicit non-priced markers untouched
        if ignoredSyntheticModels.contains(value) || value.hasSuffix(":mlx") {
            return value
        }

        // Strip vendor/gateway path prefix ("anthropic/claude-opus-4.7" -> "claude-opus-4.7")
        if let slash = value.lastIndex(of: "/") {
            let tail = String(value[value.index(after: slash)...])
            if !tail.isEmpty { value = tail }
        }

        // Collapse whitespace (e.g. "Gemini 4 Neon (High)")
        value = value.replacingOccurrences(of: " ", with: "-")
        value = value.replacingOccurrences(of: "_", with: "-")

        if let mapped = aliases[value] { return mapped }
        if prices[value] != nil { return value }
        if explicitlyUnpricedModels.contains(value) { return value }

        // Strip non-billing effort tags "(high)", "(medium)", "(xhigh)", "-priority", "-tiered-high"
        let effortSuffixes = [
            "-(xhigh)", "-(high)", "-(medium)", "-(low)",
            "-tiered-high", "-xhigh", "-high", "-medium", "-priority", "-tiered"
        ]
        for suffix in effortSuffixes where value.hasSuffix(suffix) {
            value.removeLast(suffix.count)
        }
        // Only strip trailing "-max" for Claude reasoning aliases, keeping distinct SKUs intact
        if value.hasPrefix("claude-") && value.hasSuffix("-max") {
            value.removeLast(4)
        }

        if let mapped = aliases[value] { return mapped }
        if prices[value] != nil { return value }
        if explicitlyUnpricedModels.contains(value) { return value }

        // Fast pure-string date snapshot stripping (avoids regex compilation overhead in hot loops)
        let stripped = stripDateSnapshotSuffix(value)
        if let mapped = aliases[stripped] { return mapped }
        if prices[stripped] != nil { return stripped }

        // Only replace dots with hyphens for Claude versions (keep gpt-5.4, glm-5.3, deepseek-v4.1 dots!)
        if stripped.hasPrefix("claude-") {
            let claudeHyphen = stripped.replacingOccurrences(of: ".", with: "-")
            if prices[claudeHyphen] != nil { return claudeHyphen }
            if let mapped = aliases[claudeHyphen] { return mapped }
            return claudeHyphen
        }
        return stripped.isEmpty ? value : stripped
    }

    private static func stripDateSnapshotSuffix(_ s: String) -> String {
        let bytes = Array(s.utf8)
        func isDigit(_ b: UInt8) -> Bool { b >= 48 && b <= 57 }
        // "-YYYYMMDD" (9 bytes)
        if bytes.count > 9, bytes[bytes.count - 9] == 45,
           bytes[(bytes.count - 8)...].allSatisfy(isDigit) {
            return String(decoding: bytes[..<(bytes.count - 9)], as: UTF8.self)
        }
        // "-YYYY-MM-DD" (11 bytes)
        if bytes.count > 11,
           bytes[bytes.count - 11] == 45,
           bytes[bytes.count - 6] == 45,
           bytes[bytes.count - 3] == 45,
           bytes[(bytes.count - 10)..<(bytes.count - 6)].allSatisfy(isDigit),
           bytes[(bytes.count - 5)..<(bytes.count - 3)].allSatisfy(isDigit),
           bytes[(bytes.count - 2)...].allSatisfy(isDigit) {
            return String(decoding: bytes[..<(bytes.count - 11)], as: UTF8.self)
        }
        // "-expires-on-MMDD" (16 bytes)
        let marker = Array("-expires-on-".utf8)
        if bytes.count > marker.count + 4,
           Array(bytes[(bytes.count - marker.count - 4)..<(bytes.count - 4)]) == marker,
           bytes[(bytes.count - 4)...].allSatisfy(isDigit) {
            return String(decoding: bytes[..<(bytes.count - marker.count - 4)], as: UTF8.self)
        }
        return s
    }

    public static func lookupPrice(for rawModel: String, provider: TokenProvider = .other) -> ModelTokenPrice? {
        if isExplicitlyUnpriced(rawModel) { return nil }
        let normalized = normalizeModel(rawModel)
        if let exact = prices[normalized] { return exact }
        if let mapped = aliases[normalized], let p = prices[mapped] { return p }
        if provider == .anthropic, !normalized.hasPrefix("claude-"), let p = prices["claude-\(normalized)"] {
            return p
        }
        return nil
    }

    public static func evaluate(
        model rawModel: String,
        provider: TokenProvider = .other,
        tokens: TokenBreakdown,
        reportedCostUSD: Double? = nil
    ) -> ModelCostEvaluation {
        if isExplicitlyUnpriced(rawModel) {
            return .unpriced
        }
        if let price = lookupPrice(for: rawModel, provider: provider) {
            return ModelCostEvaluation(
                isPriced: true,
                costUSD: price.costUSD(for: tokens),
                cacheSavedUSD: price.cacheSavingsUSD(for: tokens),
                matchedPriceKey: price.canonicalModel,
                usedReportedFallback: false
            )
        }
        // Only trust a strictly positive source-reported cost; never disguise unknown models as $0.
        if let reported = reportedCostUSD, reported.isFinite, reported > 0 {
            return ModelCostEvaluation(
                isPriced: true,
                costUSD: reported,
                cacheSavedUSD: 0,
                matchedPriceKey: nil,
                usedReportedFallback: true
            )
        }
        return .unpriced
    }

    public static func summarize(records: [TokenUsageRecord]) -> TokenCostSummary {
        var pricedUSD: Double = 0
        var cacheSavedUSD: Double = 0
        var unpricedModels = Set<String>()
        var unpricedTokens: Int64 = 0

        for record in records {
            let eval = evaluate(
                model: record.model,
                provider: record.provider,
                tokens: record.tokens,
                reportedCostUSD: record.reportedCostUSD
            )
            if eval.isPriced, let cost = eval.costUSD {
                pricedUSD += cost
                cacheSavedUSD += eval.cacheSavedUSD
            } else {
                unpricedModels.insert(record.model)
                unpricedTokens += record.tokens.total
            }
        }
        return TokenCostSummary(
            pricedUSD: pricedUSD,
            unpricedModelCount: unpricedModels.count,
            unpricedModels: unpricedModels.sorted(),
            unpricedTokens: unpricedTokens,
            cacheSavedUSD: cacheSavedUSD
        )
    }

    public static func displayName(for model: String) -> String {
        let normalized = normalizeModel(model)
        let exactNames: [String: String] = [
            "gpt-6.3-astra": "GPT-6.3 Astra",
            "gpt-6.2-astra": "GPT-6.2 Astra",
            "gpt-6-astra": "GPT-6 Astra",
            "gpt-6.2-sol": "GPT-6.2 Sol",
            "gpt-6.1-sol": "GPT-6.1 Sol",
            "gpt-6-sol": "GPT-6 Sol",
            "gpt-6.1-terra": "GPT-6.1 Terra",
            "gpt-6-luna": "GPT-6 Luna",
            "gpt-5.6-sol": "GPT-5.6 Sol",
            "gpt-5.6-terra": "GPT-5.6 Terra",
            "gpt-5.6-luna": "GPT-5.6 Luna",
            "gpt-5.5": "GPT-5.5",
            "gpt-5.4": "GPT-5.4",
            "gpt-5.3-codex": "GPT-5.3 Codex",
            "gpt-5.2": "GPT-5.2",
            "gpt-5.1": "GPT-5.1",
            "gpt-5": "GPT-5",
            "o3": "o3",
            "o4-mini": "o4-mini",
            "codex-auto-review": "Codex Auto Review",
            "claude-fable-5-2": "Claude Fable 5.2",
            "claude-fable-5-1": "Claude Fable 5.1",
            "claude-fable-5": "Claude Fable 5",
            "claude-opus-5-5": "Claude Opus 5.5",
            "claude-opus-5": "Claude Opus 5",
            "claude-opus-4-8": "Claude Opus 4.8",
            "claude-opus-4-7": "Claude Opus 4.7",
            "claude-opus-4-6": "Claude Opus 4.6",
            "claude-opus-4-5": "Claude Opus 4.5",
            "claude-sonnet-5-5": "Claude Sonnet 5.5",
            "claude-sonnet-5": "Claude Sonnet 5",
            "claude-sonnet-4-6": "Claude Sonnet 4.6",
            "claude-sonnet-4-5": "Claude Sonnet 4.5",
            "claude-haiku-5-5": "Claude Haiku 5.5",
            "claude-haiku-4-5": "Claude Haiku 4.5",
            "gemini-4-carbon": "Gemini 4 Carbon",
            "gemini-4-neon": "Gemini 4 Neon",
            "gemini-4-hydrogen": "Gemini 4 Hydrogen",
            "gemini-4-helium": "Gemini 4 Helium",
            "gemini-3.8-flash": "Gemini 3.8 Flash",
            "gemini-3.6-flash": "Gemini 3.6 Flash",
            "gemini-3.1-pro": "Gemini 3.1 Pro",
            "gemini-2.5-pro": "Gemini 2.5 Pro",
            "gemini-2.5-flash": "Gemini 2.5 Flash",
            "deepseek-v4-pro": "DeepSeek V4 Pro",
            "deepseek-v4-flash": "DeepSeek V4 Flash",
            "deepseek-v4.1-flash": "DeepSeek V4.1 Flash",
            "deepseek-flash": "DeepSeek Flash",
            "deepseek-reasoner": "DeepSeek R1",
            "deepseek-chat": "DeepSeek V3",
            "minimax-m4": "MiniMax M4",
            "minimax-m3.1-flash": "MiniMax M3.1 Flash",
            "minimax-m78": "MiniMax M78",
            "glm-5.3": "GLM-5.3",
            "glm-5.3-flash": "GLM-5.3 Flash",
            "glm-5.3-flashx": "GLM-5.3 FlashX",
            "glm-5.1": "GLM-5.1",
            "glm-4.7": "GLM-4.7",
            "glm-4.5-air": "GLM-4.5 Air",
            "step-5-preview": "Step 5 Preview",
            "mimo-v2.5-pro": "MiMo V2.5 Pro",
            "composer-2.5": "Composer 2.5",
            "qwen3.8-flash-next:mlx": "Qwen 3.8 Flash (本地 MLX)"
        ]
        if let nice = exactNames[normalized] { return nice }
        return model.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

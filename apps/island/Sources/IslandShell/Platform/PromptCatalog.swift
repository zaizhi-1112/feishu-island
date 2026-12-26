import AppKit
import Combine
import CoreGraphics
import Foundation

enum PromptCatalogError: LocalizedError, Equatable {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}

struct PromptItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var content: String
    var tags: [String] = []
    var order: Int = 0
}

struct PromptCategory: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var symbol: String
    var order: Int = 0
    var prompts: [PromptItem] = []
}

enum PromptSlotMode: Codable, Equatable, Hashable, Sendable {
    case web
    case promptLibrary(categoryID: String?)

    private enum CodingKeys: String, CodingKey { case kind, categoryID }
    private enum Kind: String, Codable { case web, promptLibrary }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        switch kind {
        case .web:
            self = .web
        case .promptLibrary:
            let categoryID = try container.decodeIfPresent(String.self, forKey: .categoryID)
            self = .promptLibrary(categoryID: categoryID?.isEmpty == true ? nil : categoryID)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .web:
            try container.encode(Kind.web, forKey: .kind)
        case .promptLibrary(let categoryID):
            try container.encode(Kind.promptLibrary, forKey: .kind)
            try container.encodeIfPresent(categoryID, forKey: .categoryID)
        }
    }

    var isPromptLibrary: Bool {
        if case .promptLibrary = self { return true }
        return false
    }
}

struct PromptWheelBehavior: Codable, Equatable, Sendable {
    var showDefaultTrigger = true
    var copyOnHotkeyRelease = true
    var hoverCopyEnabled = false
    var hoverCopyDelay: Double = 0.9
    var closeAfterCopy = true
    var toastDuration: Double = 0.65

    var clampedHoverCopyDelay: Double { min(max(hoverCopyDelay.isFinite ? hoverCopyDelay : 0.9, 0.4), 2.5) }
    var clampedToastDuration: Double { min(max(toastDuration.isFinite ? toastDuration : 0.65, 0.25), 1.5) }
}

struct PromptCatalogDocument: Codable, Equatable, Sendable {
    static let currentVersion = 1
    var version: Int = currentVersion
    var categories: [PromptCategory] = []
    /// Keys are "0".."7". Missing keys default to `.web`, keeping all existing URL shortcuts intact.
    var slotModes: [String: PromptSlotMode] = [:]
    var behavior: PromptWheelBehavior = .init()
}

enum PromptImportMode: String, CaseIterable, Sendable {
    case replace
    case merge
}

enum PromptSubmenuEdge: Equatable, Sendable {
    case right
    case left
}

enum PromptSafeTriangle {
    /// Checks whether `point` sits inside the padded safe triangle from `apex` to the
    /// facing edge of `submenuRect`. Supports both rightward and leftward submenu placement.
    static func contains(
        point: CGPoint,
        apex: CGPoint,
        submenuRect: CGRect,
        edge: PromptSubmenuEdge,
        horizontalPad: CGFloat = 8,
        verticalPad: CGFloat = 10
    ) -> Bool {
        guard point.x.isFinite, point.y.isFinite,
              apex.x.isFinite, apex.y.isFinite,
              !submenuRect.isNull, !submenuRect.isEmpty else { return false }
        let targetX: CGFloat
        switch edge {
        case .right:
            guard point.x >= apex.x - 2, point.x <= submenuRect.minX + horizontalPad else { return false }
            targetX = submenuRect.minX + horizontalPad
        case .left:
            guard point.x <= apex.x + 2, point.x >= submenuRect.maxX - horizontalPad else { return false }
            targetX = submenuRect.maxX - horizontalPad
        }
        let b = CGPoint(x: targetX, y: submenuRect.minY - verticalPad)
        let c = CGPoint(x: targetX, y: submenuRect.maxY + verticalPad)
        return pointInTriangle(point, a: apex, b: b, c: c)
    }

    private static func pointInTriangle(_ p: CGPoint, a: CGPoint, b: CGPoint, c: CGPoint) -> Bool {
        let d1 = cross(p, a, b)
        let d2 = cross(p, b, c)
        let d3 = cross(p, c, a)
        let eps: CGFloat = 0.5
        let hasNeg = (d1 < -eps) || (d2 < -eps) || (d3 < -eps)
        let hasPos = (d1 > eps) || (d2 > eps) || (d3 > eps)
        return !(hasNeg && hasPos)
    }

    private static func cross(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint) -> CGFloat {
        (p1.x - p3.x) * (p2.y - p3.y) - (p2.x - p3.x) * (p1.y - p3.y)
    }
}

/// Deterministic, timer-free state machine for layered category -> prompt hover tracking.
/// Callers pass monotonic timestamps so tests run instantaneously without sleeping.
struct PromptMenuHoverState: Equatable, Sendable {
    var gracePeriod: TimeInterval = 0.12
    var maxTriangleHold: TimeInterval = 0.45
    var bridgeGracePeriod: TimeInterval = 0.28

    var isOpen = false
    var isPinned = false
    var edge: PromptSubmenuEdge = .right
    var activeCategoryID: String?
    var pendingCategoryID: String?
    var pendingSince: TimeInterval?
    var triangleHoldSince: TimeInterval?
    var lastCategoryPoint: CGPoint?
    var activePromptID: String?
    var promptHoverSince: TimeInterval?
    var lastInsideAt: TimeInterval?

    mutating func open(categoryID: String? = nil, pinned: Bool = false, edge: PromptSubmenuEdge = .right, now: TimeInterval) {
        isOpen = true
        isPinned = pinned
        self.edge = edge
        activeCategoryID = categoryID
        pendingCategoryID = nil
        pendingSince = nil
        triangleHoldSince = nil
        lastCategoryPoint = nil
        activePromptID = nil
        promptHoverSince = nil
        lastInsideAt = now
    }

    mutating func close() {
        isOpen = false
        isPinned = false
        activeCategoryID = nil
        pendingCategoryID = nil
        pendingSince = nil
        triangleHoldSince = nil
        lastCategoryPoint = nil
        activePromptID = nil
        promptHoverSince = nil
        lastInsideAt = nil
    }

    mutating func hoverCategory(
        _ categoryID: String,
        at point: CGPoint,
        submenuRect: CGRect?,
        now: TimeInterval
    ) {
        guard isOpen else { return }
        lastInsideAt = now
        if activeCategoryID == nil {
            activeCategoryID = categoryID
            pendingCategoryID = nil
            pendingSince = nil
            triangleHoldSince = nil
            lastCategoryPoint = point
            activePromptID = nil
            promptHoverSince = nil
            return
        }
        if categoryID == activeCategoryID {
            pendingCategoryID = nil
            pendingSince = nil
            triangleHoldSince = nil
            lastCategoryPoint = point
            activePromptID = nil
            promptHoverSince = nil
            return
        }
        // Check whether pointer is diagonally heading from previous row toward submenu.
        if let apex = lastCategoryPoint, let rect = submenuRect,
           PromptSafeTriangle.contains(point: point, apex: apex, submenuRect: rect, edge: edge) {
            if pendingCategoryID != categoryID {
                pendingCategoryID = categoryID
                pendingSince = now
            }
            if triangleHoldSince == nil { triangleHoldSince = now }
            if let holdStart = triangleHoldSince, now - holdStart < maxTriangleHold {
                return
            }
        }
        // Enforce 120ms hover grace period when moving between categories while a submenu is shown.
        if pendingCategoryID != categoryID {
            pendingCategoryID = categoryID
            pendingSince = now
            return
        }
        if let since = pendingSince, now - since >= gracePeriod {
            commitCategory(categoryID, at: point)
        }
    }

    mutating func hoverSubmenuBridge(now: TimeInterval) {
        guard isOpen, activeCategoryID != nil else { return }
        lastInsideAt = now
        pendingCategoryID = nil
        pendingSince = nil
        triangleHoldSince = nil
    }

    mutating func hoverPrompt(_ promptID: String?, now: TimeInterval) {
        guard isOpen else { return }
        lastInsideAt = now
        pendingCategoryID = nil
        pendingSince = nil
        triangleHoldSince = nil
        if activePromptID != promptID {
            activePromptID = promptID
            promptHoverSince = promptID == nil ? nil : now
        }
    }

    mutating func hoverOutsideMenu(inBridgeCorridor: Bool, now: TimeInterval) -> Bool {
        guard isOpen else { return false }
        if inBridgeCorridor {
            lastInsideAt = now
            return false
        }
        if isPinned { return false }
        let last = lastInsideAt ?? now
        if now - last >= bridgeGracePeriod {
            close()
            return true
        }
        return false
    }

    /// Advances time-based transitions (pending category switch, hover-copy dwell).
    /// Returns true if state changed and UI should redraw.
    @discardableResult
    mutating func advance(now: TimeInterval) -> Bool {
        guard isOpen else { return false }
        var changed = false
        if let pending = pendingCategoryID, let since = pendingSince {
            let blockedByTriangle: Bool
            if let holdStart = triangleHoldSince {
                blockedByTriangle = (now - holdStart) < maxTriangleHold
            } else {
                blockedByTriangle = false
            }
            if !blockedByTriangle && (now - since) >= gracePeriod {
                commitCategory(pending, at: lastCategoryPoint)
                changed = true
            }
        }
        return changed
    }

    func hoverCopyProgress(now: TimeInterval, delay: TimeInterval) -> Double {
        guard isOpen, activePromptID != nil, let since = promptHoverSince, delay > 0 else { return 0 }
        return min(max((now - since) / delay, 0), 1)
    }

    private mutating func commitCategory(_ categoryID: String, at point: CGPoint?) {
        activeCategoryID = categoryID
        pendingCategoryID = nil
        pendingSince = nil
        triangleHoldSince = nil
        lastCategoryPoint = point
        activePromptID = nil
        promptHoverSince = nil
    }
}

protocol PromptClipboardWriting {
    @discardableResult func write(_ text: String) -> Bool
}

struct SystemPromptClipboard: PromptClipboardWriting {
    @discardableResult func write(_ text: String) -> Bool {
        let board = NSPasteboard.general
        board.clearContents()
        return board.setString(text, forType: .string)
    }
}

enum PromptCatalogDefaults {
    static let curatedSymbols: [String] = [
        "pencil.and.outline",
        "chevron.left.forwardslash.chevron.right",
        "person.3",
        "text.alignleft",
        "lightbulb",
        "globe",
        "checkmark.seal",
        "bubble.left.and.bubble.right",
        "sparkles",
        "doc.text",
        "chart.bar",
        "flag",
        "magnifyingglass",
        "clock",
        "hammer",
        "bookmark"
    ]

    static func document() -> PromptCatalogDocument {
        PromptCatalogDocument(
            version: PromptCatalogDocument.currentVersion,
            categories: categories(),
            slotModes: [:],
            behavior: .init()
        )
    }

    static func categories() -> [PromptCategory] {
        [
            PromptCategory(id: "writing", name: "写作润色", symbol: "pencil.and.outline", order: 0, prompts: [
                PromptItem(id: "writing-de-ai", title: "去 AI 味润色", content: "请改写下面这段文字：保留全部事实和核心观点，去掉套话、排比和空洞形容词，改用自然克制的短句，读起来像真人写的。", tags: ["润色", "口吻"], order: 0),
                PromptItem(id: "writing-trim-half", title: "精简压缩一半", content: "请把下面内容删减到原来约一半的字数，不丢关键结论、数字和动作项，直接给出改好后的版本。", tags: ["精简", "重写"], order: 1),
                PromptItem(id: "writing-formal", title: "口语转正式通知", content: "请把下面的草稿整理成清晰得体的正式通知，包含背景、具体变更、生效时间和需要对方配合的动作，语气平实不官僚。", tags: ["公告", "正式"], order: 2),
                PromptItem(id: "writing-titles", title: "标题批量优化", content: "基于下面内容，给我 8 个不同切入点的中文标题：避免标题党和夸大词，分别覆盖利益点、悬念、数据和直接陈述。", tags: ["标题", "策划"], order: 3),
                PromptItem(id: "writing-restructure", title: "长文结构重排", content: "请梳理下面长文的逻辑：先用一句话概括主旨，再重组为 3-5 个清晰的段落小标题，标出重复或跑题的句子。", tags: ["结构", "大纲"], order: 4)
            ]),
            PromptCategory(id: "coding", name: "代码研发", symbol: "chevron.left.forwardslash.chevron.right", order: 1, prompts: [
                PromptItem(id: "coding-root-cause", title: "先定位根因", content: "请先分析以下报错或异常行为：列出最可能的 2-3 个根因和排查证据，先不要直接改代码或做顺手重构。", tags: ["debug", "排查"], order: 0),
                PromptItem(id: "coding-review", title: "代码审阅清单", content: "请按严重程度审阅这段改动，只关注真实 bug、边界条件、并发/内存问题、权限越界和回归风险，附上精确行号与最小改法。", tags: ["review", "质量"], order: 1),
                PromptItem(id: "coding-minimal-fix", title: "最小改动修复", content: "请在保持现有接口和行为不变的前提下，给出针对该问题的最小修复方案，说明为什么这么改以及影响范围。", tags: ["修复", "最小"], order: 2),
                PromptItem(id: "coding-tests", title: "补齐边界单测", content: "请为下面函数补充高价值的单元测试，重点覆盖空输入、边界值、异常路径和重复调用，不写只重复实现的断言。", tags: ["测试", "边界"], order: 3),
                PromptItem(id: "coding-explain", title: "白话解释代码", content: "请用非技术人员能听懂的语言说明这段代码在做什么、有哪些依赖、改了它可能影响哪些功能。", tags: ["解释", "文档"], order: 4)
            ]),
            PromptCategory(id: "community", name: "社群运营", symbol: "person.3", order: 2, prompts: [
                PromptItem(id: "community-notice", title: "群公告编写", content: "请写一则发在用户群里的公告：开头一句话说清核心信息，正文分点列时间、规则和参与方式，最后附引导提问，字数控制在 200 字内。", tags: ["公告", "微信群"], order: 0),
                PromptItem(id: "community-warmup", title: "活动预热文案", content: "请基于以下活动信息写 3 条不同节奏的社群预热短文案（提前 2 天、当天上午、开场前 10 分钟），语气像群友聊天，不要营销腔。", tags: ["预热", "文案"], order: 1),
                PromptItem(id: "community-reply", title: "吐槽与负评回复", content: "用户反馈如下问题，请帮我写一段真诚、不推诿、不模板化的回复：先接住情绪并确认问题，再说明处理进展和下一步时间预期。", tags: ["客服", "公关"], order: 2),
                PromptItem(id: "community-interview", title: "用户访谈提纲", content: "围绕以下目标设计一份 15 分钟的用户访谈提纲：用具体过去行为提问，避免引导性问题，包含开场、主干追问和收尾。", tags: ["调研", "访谈"], order: 3),
                PromptItem(id: "community-weekly", title: "周报数据亮点", content: "请根据以下社群数据总结本周亮点、明显异常和下周 2 件最重要动作，避免空泛套话，每个判断附上对应数字。", tags: ["周报", "复盘"], order: 4)
            ]),
            PromptCategory(id: "summary", name: "总结提炼", symbol: "text.alignleft", order: 3, prompts: [
                PromptItem(id: "summary-tldr", title: "三句话结论先行", content: "请用不超过 3 句短话概括以下内容的核心结论、关键依据和对我最直接的影响。", tags: ["速读", "结论"], order: 0),
                PromptItem(id: "summary-meeting", title: "会议纪要转待办", content: "请从以下会议记录中提取：1）已达成的决定；2）待办事项（负责人、动作、截止时间）；3）仍未定论需要继续跟进的问题。", tags: ["会议", "待办"], order: 1),
                PromptItem(id: "summary-bullets", title: "长文要点拆解", content: "请按主题拆解下面资料的核心要点，每条不超过一句话，标出其中的关键数据、前提条件和争议点。", tags: ["要点", "梳理"], order: 2),
                PromptItem(id: "summary-compare", title: "多份资料对比表", content: "请把以下几份资料整理成 Markdown 对比表，维度包括核心主张、优势、风险/代价、适用场景和未说明的缺口。", tags: ["对比", "表格"], order: 3),
                PromptItem(id: "summary-exec", title: "一屏向上汇报", content: "请把以下材料压缩成一屏内能看完的汇报：先说状态和结论，再给 3 条支撑事实，最后写清楚需要对方拍板的具体事项。", tags: ["汇报", "精炼"], order: 4)
            ]),
            PromptCategory(id: "brainstorm", name: "头脑风暴", symbol: "lightbulb", order: 4, prompts: [
                PromptItem(id: "brainstorm-critique", title: "反向挑刺", content: "请扮演最挑剔的读者或对手，找出这个想法最容易翻车的 5 个漏洞，并给出每个漏洞对应的补救方向。", tags: ["批判", "风险"], order: 0),
                PromptItem(id: "brainstorm-angles", title: "十个差异化切角", content: "围绕以下主题给我 10 个真正不同的切入角度，每个角度用一句话说清人群、痛点和表达反差，去掉平庸套路。", tags: ["创意", "选题"], order: 1),
                PromptItem(id: "brainstorm-mvp", title: "低成本验证法", content: "我不打算立刻投入重资源，请设计 3 个可在 24 小时内低成本验证该想法的实验，写清动作、样本量和判断成败的指标。", tags: ["MVP", "验证"], order: 2),
                PromptItem(id: "brainstorm-first-principles", title: "第一性原理拆解", content: "请抛开行业惯例，把这个问题拆回到最底层的目标和约束，指出哪些步骤其实可以删掉或重做。", tags: ["拆解", "思考"], order: 3),
                PromptItem(id: "brainstorm-analogy", title: "跨行业类比启发", content: "请从 3 个完全不相关的行业里找出类似难题的成熟解法，说明背后的共同规律以及如何迁移到我当前场景。", tags: ["类比", "灵感"], order: 4)
            ]),
            PromptCategory(id: "translate", name: "翻译改写", symbol: "globe", order: 5, prompts: [
                PromptItem(id: "translate-idiomatic", title: "地道中英互译", content: "请将下面内容翻译为对应语言（中译英或英译中）：追求地道自然的表达，保留语气与术语准确度，不要逐字直译。", tags: ["翻译", "地道"], order: 0),
                PromptItem(id: "translate-localize", title: "本地化语气改写", content: "请把这段文字改写成符合中文互联网日常阅读习惯的表达，替换掉生硬的翻译腔和欧化长句。", tags: ["本地化", "去翻译腔"], order: 1),
                PromptItem(id: "translate-plain", title: "技术文档白话版", content: "请把以下技术说明翻译成业务和运营同学能秒懂的大白话：解释清楚能干什么、限制在哪、要怎么配合。", tags: ["科普", "沟通"], order: 2),
                PromptItem(id: "translate-three-tones", title: "三种风格改写", content: "请把下面这句话分别改写为 3 个版本：1）简洁专业；2）轻松友好；3）更有记忆点和传播力。", tags: ["风格", "备选"], order: 3),
                PromptItem(id: "translate-digest", title: "英文长文速读", content: "请用中文速读以下英文内容：先给核心结论，再列出 5 个关键信息点和重要专有名词的原词对照。", tags: ["速读", "摘要"], order: 4)
            ]),
            PromptCategory(id: "review", name: "方案评审", symbol: "checkmark.seal", order: 6, prompts: [
                PromptItem(id: "review-prd", title: "PRD 盲点检查", content: "请评审这份需求文档，重点找：缺失的边界和异常态、前后矛盾的规则、没定义的验收标准，以及可以砍掉的伪需求。", tags: ["PRD", "评审"], order: 0),
                PromptItem(id: "review-tradeoffs", title: "方案利弊对比", content: "请客观对比以下备选方案的收益、成本、可逆性和长期维护负担，不要和稀泥，直接给出推荐结论与前提条件。", tags: ["决策", "对比"], order: 1),
                PromptItem(id: "review-rollback", title: "风险与回滚清单", content: "上线这个改动前，请列出最关键的 5 个风险点、发生时的征兆、监测方式以及 10 分钟内可执行的安全回滚步骤。", tags: ["上线", "风险"], order: 2),
                PromptItem(id: "review-acceptance", title: "验收标准撰写", content: "请把以下模糊需求改写成可验证的验收清单，每条包含操作前置条件、动作和可观察的预期结果。", tags: ["验收", "清单"], order: 3),
                PromptItem(id: "review-priority", title: "砍需求排优先级", content: "如果工期只有一半，请帮我把下面需求分成「必须做」「可延后」「直接砍」三档，并简述判断理由。", tags: ["排期", "取舍"], order: 4)
            ]),
            PromptCategory(id: "communication", name: "日常沟通", symbol: "bubble.left.and.bubble.right", order: 7, prompts: [
                PromptItem(id: "comm-decline", title: "委婉拒绝加急", content: "请帮我写一段清楚且不伤关系的回复：说明当前排期冲突，拒绝本次临时加急，同时给出可行的替代方案或最早可承接时间。", tags: ["拒绝", "边界"], order: 0),
                PromptItem(id: "comm-nudge", title: "跨部门推进催办", content: "请写一段礼貌但不卑不亢的跟进消息，点明卡住的具体事项、影响到的节点和希望对方确认的最晚时间。", tags: ["催办", "协作"], order: 1),
                PromptItem(id: "comm-ask", title: "清晰提问模板", content: "请把我下面凌乱的问题整理成一个方便对方快速回答的消息：背景 1 句、已排查尝试 1 句、具体问题与选项 1-2 句。", tags: ["提问", "效率"], order: 2),
                PromptItem(id: "comm-feedback", title: "对事不对人反馈", content: "请把下面带情绪的吐槽改写成建设性反馈：描述具体事实、带来的影响和希望下次怎么调整。", tags: ["反馈", "复盘"], order: 3),
                PromptItem(id: "comm-polish", title: "消息高情商润色", content: "请润色我准备发给同事的消息，让表达更简洁、尊重、不冒犯，同时保持我的诉求清晰不被弱化。", tags: ["润色", "职场"], order: 4)
            ])
        ]
    }
}

@MainActor
final class PromptCatalogStore: ObservableObject {
    static let shared = PromptCatalogStore()

    static let maxCategories = 50
    static let maxPromptsPerCategory = 100
    static let maxCategoryNameLength = 24
    static let maxPromptTitleLength = 40
    static let maxPromptContentLength = 8000
    static let maxTagsPerPrompt = 10
    static let maxImportBytes = 2 * 1024 * 1024

    @Published private(set) var document: PromptCatalogDocument
    @Published private(set) var error = ""
    @Published private(set) var statusMessage = ""
    @Published private(set) var lastCopiedTitle: String?
    @Published private(set) var writable = true

    private let root: URL
    private let fileURL: URL
    var clipboard: PromptClipboardWriting = SystemPromptClipboard()
    var onCopyFeedback: ((String) -> Void)?

    var categories: [PromptCategory] {
        document.categories.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
    }

    var behavior: PromptWheelBehavior { document.behavior }

    init(root: URL? = nil, clipboard: PromptClipboardWriting = SystemPromptClipboard()) {
        self.clipboard = clipboard
        let production = Bundle.main.bundleIdentifier == "local.zaizhi.feishu-island.preview" &&
            !ProcessInfo.processInfo.arguments.contains(where: { ["--self-test", "--skin-preview", "--todo-preview", "--unified-preview"].contains($0) })
        let resolvedRoot = root ?? (production
            ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/FeishuIsland/Platform")
            : FileManager.default.temporaryDirectory.appendingPathComponent("feibao-prompts-fixture-\(ProcessInfo.processInfo.processIdentifier)"))
        self.root = resolvedRoot
        self.fileURL = resolvedRoot.appendingPathComponent("prompts.json")
        self.document = PromptCatalogDefaults.document()

        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try Self.decodeAndValidate(data)
            self.document = Self.normalized(decoded)
        } catch {
            self.writable = false
            self.error = "提示词库文件无法读取，原文件已保留；可在设置中导入备份或重置默认。"
        }
    }

    // MARK: - Slot Bindings (0..7)

    func slotMode(for index: Int) -> PromptSlotMode {
        guard (0..<8).contains(index) else { return .web }
        let mode = document.slotModes[String(index)] ?? .web
        if case .promptLibrary(let categoryID) = mode, let categoryID,
           !document.categories.contains(where: { $0.id == categoryID }) {
            return .promptLibrary(categoryID: nil)
        }
        return mode
    }

    @discardableResult
    func setSlotMode(_ index: Int, _ mode: PromptSlotMode) -> Bool {
        guard (0..<8).contains(index) else {
            error = "扇区编号无效。"
            return false
        }
        if case .promptLibrary(let categoryID) = mode, let categoryID,
           !document.categories.contains(where: { $0.id == categoryID }) {
            error = "所选提示词分类不存在。"
            return false
        }
        var next = document
        if mode == .web {
            next.slotModes.removeValue(forKey: String(index))
        } else {
            next.slotModes[String(index)] = mode
        }
        return persist(next)
    }

    func swapSlotModes(_ from: Int, _ to: Int) -> Bool {
        guard (0..<8).contains(from), (0..<8).contains(to), from != to else { return true }
        var next = document
        let first = next.slotModes[String(from)]
        let second = next.slotModes[String(to)]
        if let second { next.slotModes[String(from)] = second } else { next.slotModes.removeValue(forKey: String(from)) }
        if let first { next.slotModes[String(to)] = first } else { next.slotModes.removeValue(forKey: String(to)) }
        return persist(next)
    }

    // MARK: - Behavior Settings

    @discardableResult
    func updateBehavior(_ transform: (inout PromptWheelBehavior) -> Void) -> Bool {
        var next = document
        transform(&next.behavior)
        next.behavior.hoverCopyDelay = next.behavior.clampedHoverCopyDelay
        next.behavior.toastDuration = next.behavior.clampedToastDuration
        return persist(next)
    }

    // MARK: - Search / Lookup

    func category(id: String?) -> PromptCategory? {
        guard let id else { return nil }
        return document.categories.first { $0.id == id }
    }

    func prompt(id: String?) -> (category: PromptCategory, item: PromptItem)? {
        guard let id else { return nil }
        for category in categories {
            if let item = category.prompts.first(where: { $0.id == id }) {
                return (category, item)
            }
        }
        return nil
    }

    func filteredCategories(query: String) -> [PromptCategory] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return categories }
        return categories.compactMap { category in
            if category.name.localizedCaseInsensitiveContains(needle) { return category }
            let matches = category.prompts.filter {
                $0.title.localizedCaseInsensitiveContains(needle)
                    || $0.content.localizedCaseInsensitiveContains(needle)
                    || $0.tags.contains(where: { $0.localizedCaseInsensitiveContains(needle) })
            }
            guard !matches.isEmpty else { return nil }
            var copy = category
            copy.prompts = matches
            return copy
        }
    }

    // MARK: - Category CRUD

    @discardableResult
    func addCategory(name: String, symbol: String = "sparkles") -> PromptCategory? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSymbol = Self.sanitizedSymbol(symbol)
        guard document.categories.count < Self.maxCategories else {
            error = "最多保留 \(Self.maxCategories) 个分类。"
            return nil
        }
        guard Self.validTitle(cleanName, maxLength: Self.maxCategoryNameLength) else {
            error = "分类名称需为 1-\(Self.maxCategoryNameLength) 个字，不含控制字符。"
            return nil
        }
        let item = PromptCategory(
            id: UUID().uuidString.lowercased(),
            name: cleanName,
            symbol: cleanSymbol,
            order: (document.categories.map(\.order).max() ?? -1) + 1,
            prompts: []
        )
        var next = document
        next.categories.append(item)
        guard persist(Self.normalized(next)) else { return nil }
        statusMessage = "已新建分类「\(cleanName)」"
        return item
    }

    @discardableResult
    func updateCategory(id: String, name: String, symbol: String) -> Bool {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.validTitle(cleanName, maxLength: Self.maxCategoryNameLength) else {
            error = "分类名称需为 1-\(Self.maxCategoryNameLength) 个字，不含控制字符。"
            return false
        }
        guard let index = document.categories.firstIndex(where: { $0.id == id }) else {
            error = "未找到该分类。"
            return false
        }
        var next = document
        next.categories[index].name = cleanName
        next.categories[index].symbol = Self.sanitizedSymbol(symbol)
        return persist(Self.normalized(next))
    }

    @discardableResult
    func deleteCategory(id: String) -> Bool {
        guard let index = document.categories.firstIndex(where: { $0.id == id }) else {
            error = "未找到该分类。"
            return false
        }
        let removedName = document.categories[index].name
        var next = document
        next.categories.remove(at: index)
        for (slot, mode) in next.slotModes {
            if case .promptLibrary(let boundID) = mode, boundID == id {
                next.slotModes[slot] = .promptLibrary(categoryID: nil)
            }
        }
        guard persist(Self.normalized(next)) else { return false }
        statusMessage = "已删除分类「\(removedName)」"
        return true
    }

    @discardableResult
    func moveCategory(id: String, direction: Int) -> Bool {
        var ordered = categories
        guard let index = ordered.firstIndex(where: { $0.id == id }) else { return false }
        let target = index + direction
        guard ordered.indices.contains(target) else { return false }
        ordered.swapAt(index, target)
        for i in ordered.indices { ordered[i].order = i }
        var next = document
        next.categories = ordered
        return persist(Self.normalized(next))
    }

    @discardableResult
    func reorderCategories(fromOffsets: IndexSet, toOffset: Int) -> Bool {
        var ordered = categories
        ordered.move(fromOffsets: fromOffsets, toOffset: toOffset)
        for i in ordered.indices { ordered[i].order = i }
        var next = document
        next.categories = ordered
        return persist(Self.normalized(next))
    }

    // MARK: - Prompt CRUD

    @discardableResult
    func addPrompt(categoryID: String, title: String, content: String, tags: [String] = []) -> PromptItem? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTags = Self.cleanTags(tags)
        guard let catIndex = document.categories.firstIndex(where: { $0.id == categoryID }) else {
            error = "所属分类不存在。"
            return nil
        }
        guard document.categories[catIndex].prompts.count < Self.maxPromptsPerCategory else {
            error = "单个分类最多 \(Self.maxPromptsPerCategory) 条提示词。"
            return nil
        }
        guard Self.validTitle(cleanTitle, maxLength: Self.maxPromptTitleLength) else {
            error = "标题需为 1-\(Self.maxPromptTitleLength) 个字，不含控制字符。"
            return nil
        }
        guard !cleanContent.isEmpty, cleanContent.count <= Self.maxPromptContentLength else {
            error = "内容需为 1-\(Self.maxPromptContentLength) 个字。"
            return nil
        }
        let item = PromptItem(
            id: UUID().uuidString.lowercased(),
            title: cleanTitle,
            content: cleanContent,
            tags: cleanTags,
            order: (document.categories[catIndex].prompts.map(\.order).max() ?? -1) + 1
        )
        var next = document
        next.categories[catIndex].prompts.append(item)
        guard persist(Self.normalized(next)) else { return nil }
        statusMessage = "已添加「\(cleanTitle)」"
        return item
    }

    @discardableResult
    func updatePrompt(
        categoryID: String,
        promptID: String,
        targetCategoryID: String? = nil,
        title: String,
        content: String,
        tags: [String] = []
    ) -> Bool {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTags = Self.cleanTags(tags)
        guard Self.validTitle(cleanTitle, maxLength: Self.maxPromptTitleLength) else {
            error = "标题需为 1-\(Self.maxPromptTitleLength) 个字，不含控制字符。"
            return false
        }
        guard !cleanContent.isEmpty, cleanContent.count <= Self.maxPromptContentLength else {
            error = "内容需为 1-\(Self.maxPromptContentLength) 个字。"
            return false
        }
        guard let sourceCatIndex = document.categories.firstIndex(where: { $0.id == categoryID }),
              let itemIndex = document.categories[sourceCatIndex].prompts.firstIndex(where: { $0.id == promptID }) else {
            error = "未找到该提示词。"
            return false
        }
        var next = document
        var updated = next.categories[sourceCatIndex].prompts[itemIndex]
        updated.title = cleanTitle
        updated.content = cleanContent
        updated.tags = cleanTags
        let destinationID = targetCategoryID ?? categoryID
        if destinationID == categoryID {
            next.categories[sourceCatIndex].prompts[itemIndex] = updated
        } else {
            guard let destIndex = next.categories.firstIndex(where: { $0.id == destinationID }) else {
                error = "目标分类不存在。"
                return false
            }
            guard next.categories[destIndex].prompts.count < Self.maxPromptsPerCategory else {
                error = "目标分类已满（最多 \(Self.maxPromptsPerCategory) 条）。"
                return false
            }
            next.categories[sourceCatIndex].prompts.remove(at: itemIndex)
            updated.order = (next.categories[destIndex].prompts.map(\.order).max() ?? -1) + 1
            next.categories[destIndex].prompts.append(updated)
        }
        guard persist(Self.normalized(next)) else { return false }
        statusMessage = "已保存「\(cleanTitle)」"
        return true
    }

    @discardableResult
    func deletePrompt(categoryID: String, promptID: String) -> Bool {
        guard let catIndex = document.categories.firstIndex(where: { $0.id == categoryID }),
              let itemIndex = document.categories[catIndex].prompts.firstIndex(where: { $0.id == promptID }) else {
            error = "未找到该提示词。"
            return false
        }
        let title = document.categories[catIndex].prompts[itemIndex].title
        var next = document
        next.categories[catIndex].prompts.remove(at: itemIndex)
        guard persist(Self.normalized(next)) else { return false }
        statusMessage = "已删除「\(title)」"
        return true
    }

    @discardableResult
    func movePrompt(categoryID: String, promptID: String, direction: Int) -> Bool {
        guard let catIndex = document.categories.firstIndex(where: { $0.id == categoryID }) else { return false }
        var ordered = document.categories[catIndex].prompts.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
        guard let index = ordered.firstIndex(where: { $0.id == promptID }) else { return false }
        let target = index + direction
        guard ordered.indices.contains(target) else { return false }
        ordered.swapAt(index, target)
        for i in ordered.indices { ordered[i].order = i }
        var next = document
        next.categories[catIndex].prompts = ordered
        return persist(Self.normalized(next))
    }

    // MARK: - Copy to Clipboard

    @discardableResult
    func copyPrompt(_ item: PromptItem) -> Bool {
        guard !item.content.isEmpty else {
            error = "这条提示词内容为空，无法复制。"
            return false
        }
        guard clipboard.write(item.content) else {
            error = "未能写入系统剪贴板，请重试。"
            return false
        }
        lastCopiedTitle = item.title
        error = ""
        onCopyFeedback?(item.title)
        return true
    }

    // MARK: - Import / Export / Reset

    func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Self.normalized(document))
    }

    @discardableResult
    func importJSON(_ data: Data, mode: PromptImportMode = .replace) -> Bool {
        do {
            let incoming = try Self.decodeAndValidate(data)
            let next: PromptCatalogDocument
            switch mode {
            case .replace:
                next = Self.normalized(incoming)
            case .merge:
                next = Self.merged(base: document, incoming: incoming)
            }
            if !writable {
                guard backupCorruptFileIfNeeded() else {
                    self.error = "无法备份损坏的原文件，已停止覆盖，请先手动备份。"
                    return false
                }
                writable = true
            }
            guard persist(next) else { return false }
            let totalPrompts = next.categories.reduce(0) { $0 + $1.prompts.count }
            statusMessage = "已\(mode == .replace ? "导入" : "合并") \(next.categories.count) 个分类（共 \(totalPrompts) 条提示词）"
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func resetToDefaults(preserveSlotModes: Bool = true) -> Bool {
        if !writable {
            guard backupCorruptFileIfNeeded() else {
                error = "无法备份损坏的原文件，已停止覆盖，请先手动备份。"
                return false
            }
            writable = true
        }
        var next = PromptCatalogDefaults.document()
        if preserveSlotModes {
            let validIDs = Set(next.categories.map(\.id))
            next.slotModes = document.slotModes.mapValues { mode in
                switch mode {
                case .web: return .web
                case .promptLibrary(let categoryID):
                    if let categoryID, validIDs.contains(categoryID) { return .promptLibrary(categoryID: categoryID) }
                    return .promptLibrary(categoryID: nil)
                }
            }
        }
        guard persist(Self.normalized(next)) else { return false }
        statusMessage = "已恢复默认 8 个分类（共 40 条提示词）"
        return true
    }

    // MARK: - Validation & Persistence

    static func decodeAndValidate(_ data: Data) throws -> PromptCatalogDocument {
        guard data.count <= maxImportBytes else {
            throw PromptCatalogError.message("导入文件不能超过 2 MB。")
        }
        let decoded: PromptCatalogDocument
        do {
            decoded = try JSONDecoder().decode(PromptCatalogDocument.self, from: data)
        } catch {
            throw PromptCatalogError.message("JSON 格式无效，请确认使用的是本应用导出的提示词备份。")
        }
        guard decoded.version == PromptCatalogDocument.currentVersion else {
            throw PromptCatalogError.message("不支持的提示词文件版本：\(decoded.version)。")
        }
        guard decoded.categories.count <= maxCategories else {
            throw PromptCatalogError.message("分类数量超过上限（最多 \(maxCategories) 个）。")
        }
        var seenCatIDs = Set<String>()
        var seenPromptIDs = Set<String>()
        for category in decoded.categories {
            let catID = category.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = category.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !catID.isEmpty, catID.count <= 80, seenCatIDs.insert(catID).inserted else {
                throw PromptCatalogError.message("分类 ID 无效或存在重复。")
            }
            guard validTitle(name, maxLength: maxCategoryNameLength) else {
                throw PromptCatalogError.message("分类名称「\(name)」不合法（需 1-\(maxCategoryNameLength) 字）。")
            }
            guard category.prompts.count <= maxPromptsPerCategory else {
                throw PromptCatalogError.message("分类「\(name)」超过 \(maxPromptsPerCategory) 条上限。")
            }
            for item in category.prompts {
                let itemID = item.id.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let content = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !itemID.isEmpty, itemID.count <= 80, seenPromptIDs.insert(itemID).inserted else {
                    throw PromptCatalogError.message("提示词 ID 无效或存在重复。")
                }
                guard validTitle(title, maxLength: maxPromptTitleLength) else {
                    throw PromptCatalogError.message("提示词标题「\(title)」不合法（需 1-\(maxPromptTitleLength) 字）。")
                }
                guard !content.isEmpty, content.count <= maxPromptContentLength else {
                    throw PromptCatalogError.message("提示词「\(title)」内容为空或超过 \(maxPromptContentLength) 字。")
                }
            }
        }
        for key in decoded.slotModes.keys {
            guard let index = Int(key), (0..<8).contains(index), String(index) == key else {
                throw PromptCatalogError.message("扇区绑定键无效：\(key)。")
            }
        }
        return decoded
    }

    private static func normalized(_ doc: PromptCatalogDocument) -> PromptCatalogDocument {
        var copy = doc
        copy.version = PromptCatalogDocument.currentVersion
        let sortedCats = doc.categories.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
        copy.categories = sortedCats.enumerated().map { catIdx, cat in
            var c = cat
            c.id = cat.id.trimmingCharacters(in: .whitespacesAndNewlines)
            c.name = cat.name.trimmingCharacters(in: .whitespacesAndNewlines)
            c.symbol = sanitizedSymbol(cat.symbol)
            c.order = catIdx
            let sortedItems = cat.prompts.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
            c.prompts = sortedItems.enumerated().map { itemIdx, item in
                var p = item
                p.id = item.id.trimmingCharacters(in: .whitespacesAndNewlines)
                p.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                p.content = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
                p.tags = cleanTags(item.tags)
                p.order = itemIdx
                return p
            }
            return c
        }
        let validCatIDs = Set(copy.categories.map(\.id))
        copy.slotModes = copy.slotModes.reduce(into: [:]) { result, pair in
            switch pair.value {
            case .web: break
            case .promptLibrary(let catID):
                if let catID, validCatIDs.contains(catID) {
                    result[pair.key] = .promptLibrary(categoryID: catID)
                } else {
                    result[pair.key] = .promptLibrary(categoryID: nil)
                }
            }
        }
        copy.behavior.hoverCopyDelay = copy.behavior.clampedHoverCopyDelay
        copy.behavior.toastDuration = copy.behavior.clampedToastDuration
        return copy
    }

    private static func merged(base: PromptCatalogDocument, incoming: PromptCatalogDocument) -> PromptCatalogDocument {
        var result = normalized(base)
        var allPromptIDs = Set(result.categories.flatMap { $0.prompts.map(\.id) })
        var allCategoryIDs = Set(result.categories.map(\.id))
        for inCat in normalized(incoming).categories {
            if let existingIdx = result.categories.firstIndex(where: { $0.id == inCat.id || $0.name == inCat.name }) {
                var existingTitles = Set(result.categories[existingIdx].prompts.map(\.title))
                let sameCategoryIDs = Set(result.categories[existingIdx].prompts.map(\.id))
                for inItem in inCat.prompts where !existingTitles.contains(inItem.title) {
                    guard result.categories[existingIdx].prompts.count < maxPromptsPerCategory else { break }
                    if sameCategoryIDs.contains(inItem.id) { continue }
                    var copy = inItem
                    if allPromptIDs.contains(copy.id) {
                        copy.id = UUID().uuidString.lowercased()
                    }
                    result.categories[existingIdx].prompts.append(copy)
                    allPromptIDs.insert(copy.id)
                    existingTitles.insert(copy.title)
                }
            } else if result.categories.count < maxCategories {
                var cat = inCat
                if allCategoryIDs.contains(cat.id) {
                    cat.id = UUID().uuidString.lowercased()
                }
                allCategoryIDs.insert(cat.id)
                cat.prompts = cat.prompts.map { item in
                    var copy = item
                    if allPromptIDs.contains(copy.id) {
                        copy.id = UUID().uuidString.lowercased()
                    }
                    allPromptIDs.insert(copy.id)
                    return copy
                }
                result.categories.append(cat)
            }
        }
        return normalized(result)
    }

    private static func validTitle(_ value: String, maxLength: Int) -> Bool {
        !value.isEmpty && value.count <= maxLength && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    private static func cleanTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for tag in tags {
            let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 16,
                  !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                  seen.insert(trimmed.lowercased()).inserted else { continue }
            result.append(trimmed)
            if result.count >= maxTagsPerPrompt { break }
        }
        return result
    }

    private static func sanitizedSymbol(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 48,
              trimmed.unicodeScalars.allSatisfy({ $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "." || $0 == "_") }) else {
            return "sparkles"
        }
        return trimmed
    }

    private func backupCorruptFileIfNeeded() -> Bool {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return true }
        let stamp = Int(Date().timeIntervalSince1970)
        var backup = root.appendingPathComponent("prompts.corrupt-\(stamp).bak")
        if FileManager.default.fileExists(atPath: backup.path) {
            backup = root.appendingPathComponent("prompts.corrupt-\(stamp)-\(UUID().uuidString.prefix(6)).bak")
        }
        do {
            try FileManager.default.copyItem(at: fileURL, to: backup)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            return true
        } catch {
            return false
        }
    }

    private func persist(_ next: PromptCatalogDocument) -> Bool {
        guard writable else {
            error = "原提示词库文件未能读取，已停止覆盖。请先导入备份或重置默认。"
            return false
        }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(next).write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            document = next
            error = ""
            return true
        } catch {
            self.error = "提示词库未保存：" + error.localizedDescription
            return false
        }
    }
}

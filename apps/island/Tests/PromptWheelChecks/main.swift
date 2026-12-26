import CoreGraphics
import Foundation
#if canImport(IslandShell)
@testable import IslandShell
#endif

private final class MockClipboard: PromptClipboardWriting {
    var written: [String] = []
    var shouldSucceed = true
    func write(_ text: String) -> Bool {
        guard shouldSucceed else { return false }
        written.append(text)
        return true
    }
}

private var passed = 0
private func check(_ condition: @autoclosure () -> Bool, _ label: String, line: Int = #line) {
    guard condition() else {
        fputs("FAIL line \(line): \(label)\n", stderr)
        exit(1)
    }
    passed += 1
}

@MainActor
private func runChecks() {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("feibao-prompt-wheel-checks-\(UUID().uuidString)")
    defer {
        var trashed: NSURL?
        try? FileManager.default.trashItem(at: root, resultingItemURL: &trashed)
    }

    // 1. Default curated catalog integrity
    let defaults = PromptCatalogDefaults.categories()
    check(defaults.count == 8, "8 curated default Chinese categories")
    check(defaults.allSatisfy { $0.prompts.count >= 4 && $0.prompts.count <= 6 }, "each default category has 4-6 prompts")
    let allCatIDs = Set(defaults.map(\.id))
    let allPromptIDs = Set(defaults.flatMap { $0.prompts.map(\.id) })
    check(allCatIDs.count == 8, "default category IDs are unique")
    check(allPromptIDs.count == 40, "40 unique default prompts")
    check(defaults.allSatisfy { !$0.name.isEmpty && $0.symbol.allSatisfy(\.isASCII) }, "category names and symbols valid")
    check(defaults.flatMap(\.prompts).allSatisfy { !$0.title.isEmpty && !$0.content.isEmpty }, "all default prompts populated")

    // 2. Store init & compatibility (all 8 slots default to .web)
    let mockClipboard = MockClipboard()
    let store = PromptCatalogStore(root: root, clipboard: mockClipboard)
    check(store.writable && store.error.isEmpty, "fresh store writable")
    check(store.categories.count == 8, "store loads 8 defaults")
    check((0..<8).allSatisfy { store.slotMode(for: $0) == .web }, "all 8 slots default to web for backward compatibility")

    // 3. Category CRUD + ordering + validation
    check(store.addCategory(name: "   ") == nil, "blank category rejected")
    check(store.addCategory(name: String(repeating: "字", count: 25)) == nil, "overlong category name rejected")
    check(store.addCategory(name: "带\n换行") == nil, "control char in category name rejected")
    guard let customCat = store.addCategory(name: "产品文案", symbol: "doc.text") else {
        fatalError("failed to add custom category")
    }
    check(store.categories.count == 9, "added category persisted in memory")
    check(store.updateCategory(id: customCat.id, name: "产品宣发", symbol: "invalid symbol!"), "invalid symbol safely falls back")
    check(store.category(id: customCat.id)?.name == "产品宣发", "category renamed")
    check(store.category(id: customCat.id)?.symbol == "sparkles", "unsafe symbol replaced with safe fallback")
    check(store.moveCategory(id: customCat.id, direction: -1), "category moves up")
    check(store.categories[7].id == customCat.id, "category index updated after move up")
    check(!store.moveCategory(id: store.categories[0].id, direction: -1), "first category cannot move above 0")

    // Check file permissions 0700 dir / 0600 file
    let dirAttrs = try! FileManager.default.attributesOfItem(atPath: root.path)
    let fileAttrs = try! FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("prompts.json").path)
    check((dirAttrs[.posixPermissions] as? NSNumber)?.intValue == 0o700, "platform prompt directory has 0700 permissions")
    check((fileAttrs[.posixPermissions] as? NSNumber)?.intValue == 0o600, "prompts.json has 0600 permissions")

    // 4. Prompt CRUD + tag cleaning + cross-category move + reorder
    check(store.addPrompt(categoryID: "missing", title: "测试", content: "内容") == nil, "missing category rejected")
    check(store.addPrompt(categoryID: customCat.id, title: "", content: "内容") == nil, "empty prompt title rejected")
    check(store.addPrompt(categoryID: customCat.id, title: "标题", content: "  ") == nil, "empty prompt content rejected")
    guard let p1 = store.addPrompt(categoryID: customCat.id, title: "发布说明", content: "写一份简洁发布说明", tags: ["发布", " 发布 ", "Release", "release", ""]),
          let p2 = store.addPrompt(categoryID: customCat.id, title: "更新亮点", content: "提炼三个更新亮点", tags: ["亮点"]) else {
        fatalError("failed to add prompts")
    }
    check(p1.tags == ["发布", "Release"], "tags trimmed and deduplicated case-insensitively")
    check(store.movePrompt(categoryID: customCat.id, promptID: p2.id, direction: -1), "prompt reordered up")
    check(store.category(id: customCat.id)?.prompts.first?.id == p2.id, "reordered prompt is first")
    check(store.updatePrompt(categoryID: customCat.id, promptID: p1.id, targetCategoryID: "writing", title: "发布说明 v2", content: "更新后的发布说明", tags: ["改写"]), "prompt moved to writing category")
    check(store.category(id: customCat.id)?.prompts.count == 1, "source category lost moved prompt")
    check(store.category(id: "writing")?.prompts.count == 6, "target category gained moved prompt")

    // 5. Search & filter
    check(store.filteredCategories(query: "  ").count == 9, "blank search returns all")
    let byContent = store.filteredCategories(query: "更新后的发布说明")
    check(byContent.count == 1 && byContent[0].prompts.count == 1 && byContent[0].prompts[0].title == "发布说明 v2", "search matches content")
    let byTag = store.filteredCategories(query: "mvp")
    check(byTag.count == 1 && byTag[0].id == "brainstorm", "search matches tags case-insensitively")
    check(store.filteredCategories(query: "肯定不存在的词xyz").isEmpty, "non-matching search returns empty")

    // 6. Slot mode bindings & reload persistence
    check(!store.setSlotMode(8, .promptLibrary(categoryID: nil)), "out-of-range slot rejected")
    check(!store.setSlotMode(2, .promptLibrary(categoryID: "does-not-exist")), "unknown bound category rejected")
    check(store.setSlotMode(2, .promptLibrary(categoryID: customCat.id)), "bind slot 2 to custom category")
    check(store.setSlotMode(5, .promptLibrary(categoryID: nil)), "bind slot 5 to all prompts")
    check(store.swapSlotModes(2, 6), "swap bound slot with web slot")
    check(store.slotMode(for: 2) == .web, "old slot reverted to web after swap")
    check(store.slotMode(for: 6) == .promptLibrary(categoryID: customCat.id), "new slot received binding")

    check(store.updateBehavior {
        $0.hoverCopyEnabled = true
        $0.hoverCopyDelay = 99
        $0.toastDuration = 0.01
    }, "update behavior settings")
    check(store.behavior.hoverCopyDelay == 2.5, "hoverCopyDelay clamped to max 2.5")
    check(store.behavior.toastDuration == 0.25, "toastDuration clamped to min 0.25")

    let reloaded = PromptCatalogStore(root: root, clipboard: mockClipboard)
    check(reloaded.categories.count == 9, "categories survive reload")
    check(reloaded.slotMode(for: 6) == .promptLibrary(categoryID: customCat.id), "slot mode survives reload")
    check(reloaded.behavior.hoverCopyEnabled, "behavior survives reload")

    // Deleting bound category gracefully downgrades slot binding to nil (all categories)
    check(reloaded.deleteCategory(id: customCat.id), "delete bound custom category")
    check(reloaded.slotMode(for: 6) == .promptLibrary(categoryID: nil), "deleted bound category falls back to full library")
    check(reloaded.setSlotMode(6, .web), "switch slot back to web")

    // 7. Clipboard copy & callback
    var callbacks: [String] = []
    reloaded.onCopyFeedback = { callbacks.append($0) }
    guard let samplePrompt = reloaded.prompt(id: "coding-root-cause")?.item else {
        fatalError("missing default coding prompt")
    }
    check(reloaded.copyPrompt(samplePrompt), "copy prompt succeeds")
    check(mockClipboard.written == [samplePrompt.content], "exact prompt content written to clipboard")
    check(callbacks == [samplePrompt.title], "copy callback fired once with title")
    check(reloaded.lastCopiedTitle == samplePrompt.title, "lastCopiedTitle recorded")

    mockClipboard.shouldSucceed = false
    check(!reloaded.copyPrompt(samplePrompt), "clipboard write failure surfaced")
    check(callbacks.count == 1 && !reloaded.error.isEmpty, "failed copy does not fire feedback and sets error")
    mockClipboard.shouldSucceed = true
    check(!reloaded.copyPrompt(PromptItem(id: "empty", title: "空", content: "")), "empty prompt refused before clipboard")

    // 8. Export / Import JSON validation (replace & merge)
    let exported = try! reloaded.exportJSON()
    check(!exported.isEmpty, "exportJSON produces data")
    let importTarget = PromptCatalogStore(root: root.appendingPathComponent("import-target"), clipboard: mockClipboard)
    check(importTarget.importJSON(exported, mode: .replace), "valid export imports cleanly")
    check(importTarget.categories.count == reloaded.categories.count, "replace import matches category count")

    // Merge mode adds new category and re-IDs colliding prompt IDs across categories (both existing & new)
    let mergeDoc = PromptCatalogDocument(
        version: 1,
        categories: [
            PromptCategory(id: "writing", name: "写作润色", symbol: "pencil", order: 0, prompts: [
                PromptItem(id: "writing-dup-title", title: "去 AI 味润色", content: "重复标题", order: 0),
                PromptItem(id: "writing-de-ai", title: "同分类同ID改名", content: "同分类已有ID不应重复导入", order: 1),
                PromptItem(id: "new-writing-item", title: "新增润色条目", content: "测试合并内容", order: 2),
                PromptItem(id: "coding-review", title: "跨分类碰撞ID条目", content: "跨分类碰撞应自动重写ID而非丢弃", order: 3)
            ]),
            PromptCategory(id: "extra-cat", name: "品牌策划", symbol: "flag", order: 1, prompts: [
                PromptItem(id: "coding-root-cause", title: "品牌定位", content: "碰撞 ID 应自动重写", order: 0)
            ])
        ],
        slotModes: [:],
        behavior: .init()
    )
    let mergeData = try! JSONEncoder().encode(mergeDoc)
    check(importTarget.importJSON(mergeData, mode: .merge), "merge import succeeds")
    check(importTarget.categories.count == 9, "merge added new category")
    check(importTarget.category(id: "writing")?.prompts.count == 8, "merge appended unique & cross-category colliding-ID prompts while skipping same-category ID")
    check(importTarget.category(id: "writing")?.prompts.contains(where: { $0.title == "跨分类碰撞ID条目" && $0.id != "coding-review" }) == true, "cross-category colliding ID in existing category was re-IDed and preserved")
    let mergedPromptIDs = importTarget.categories.flatMap { $0.prompts.map(\.id) }
    check(Set(mergedPromptIDs).count == mergedPromptIDs.count, "merge guarantees globally unique prompt IDs")

    // Verify invalid imports never clobber existing data
    let beforeFail = importTarget.document
    let badPayloads: [Data] = [
        Data("not-json".utf8),
        Data("{\"version\":2,\"categories\":[],\"slotModes\":{},\"behavior\":{}}".utf8),
        Data("{\"version\":1,\"categories\":[{\"id\":\"a\",\"name\":\"重复\",\"symbol\":\"sparkles\",\"order\":0,\"prompts\":[]},{\"id\":\"a\",\"name\":\"重复2\",\"symbol\":\"sparkles\",\"order\":1,\"prompts\":[]}],\"slotModes\":{},\"behavior\":{}}".utf8),
        Data("{\"version\":1,\"categories\":[{\"id\":\"a\",\"name\":\"测试\",\"symbol\":\"sparkles\",\"order\":0,\"prompts\":[{\"id\":\"dup\",\"title\":\"一\",\"content\":\"1\",\"tags\":[],\"order\":0}]},{\"id\":\"b\",\"name\":\"测试2\",\"symbol\":\"sparkles\",\"order\":1,\"prompts\":[{\"id\":\"dup\",\"title\":\"二\",\"content\":\"2\",\"tags\":[],\"order\":0}]}],\"slotModes\":{},\"behavior\":{}}".utf8),
        Data("{\"version\":1,\"categories\":[],\"slotModes\":{\"8\":{\"kind\":\"web\"}},\"behavior\":{}}".utf8),
        Data(repeating: 0x20, count: PromptCatalogStore.maxImportBytes + 1)
    ]
    for (idx, bad) in badPayloads.enumerated() {
        check(!importTarget.importJSON(bad, mode: .replace), "malformed import #\(idx) rejected")
        check(importTarget.document == beforeFail, "failed import #\(idx) keeps existing document intact")
    }

    // 9. Corrupt file protection + backup + reset
    let corruptDir = root.appendingPathComponent("corrupt")
    try! FileManager.default.createDirectory(at: corruptDir, withIntermediateDirectories: true)
    let corruptBytes = Data("{\"version\":99,\"corrupt\":true}".utf8)
    let corruptFile = corruptDir.appendingPathComponent("prompts.json")
    try! corruptBytes.write(to: corruptFile)
    let corruptStore = PromptCatalogStore(root: corruptDir, clipboard: mockClipboard)
    check(!corruptStore.writable && !corruptStore.error.isEmpty, "corrupt prompts.json enters read-only protection")
    check(corruptStore.addCategory(name: "不应写入") == nil, "corrupt file blocks writes")
    check((try! Data(contentsOf: corruptFile)) == corruptBytes, "corrupt source file untouched")
    check(corruptStore.resetToDefaults(preserveSlotModes: false), "explicit reset backs up corrupt file and recovers")
    let files = try! FileManager.default.contentsOfDirectory(atPath: corruptDir.path)
    check(files.contains { $0.hasPrefix("prompts.corrupt-") && $0.hasSuffix(".bak") }, "corrupt file backed up before reset")
    check(corruptStore.categories.count == 8 && corruptStore.categories.flatMap(\.prompts).count == 40, "reset restores 8x5 defaults")

    // Reset preserves valid slot bindings & downgrades stale ones
    check(importTarget.setSlotMode(0, .promptLibrary(categoryID: "coding")), "bind slot 0 to default coding")
    check(importTarget.setSlotMode(1, .promptLibrary(categoryID: "extra-cat")), "bind slot 1 to custom extra-cat")
    check(importTarget.resetToDefaults(preserveSlotModes: true), "reset preserving slot modes")
    check(importTarget.slotMode(for: 0) == .promptLibrary(categoryID: "coding"), "valid default binding preserved on reset")
    check(importTarget.slotMode(for: 1) == .promptLibrary(categoryID: nil), "deleted custom binding downgraded to nil on reset")

    // 10. Safe triangle geometry (right & left placement + invalid numbers)
    let rightSubmenu = CGRect(x: 216, y: 40, width: 312, height: 300)
    let apexRight = CGPoint(x: 100, y: 80)
    check(PromptSafeTriangle.contains(point: CGPoint(x: 170, y: 150), apex: apexRight, submenuRect: rightSubmenu, edge: .right), "diagonal toward right submenu stays in triangle")
    check(!PromptSafeTriangle.contains(point: CGPoint(x: 100, y: 200), apex: apexRight, submenuRect: rightSubmenu, edge: .right), "straight down stays outside triangle")
    check(!PromptSafeTriangle.contains(point: CGPoint(x: CGFloat.nan, y: 100), apex: apexRight, submenuRect: rightSubmenu, edge: .right), "NaN rejected")

    let leftSubmenu = CGRect(x: 0, y: 40, width: 312, height: 300)
    let apexLeft = CGPoint(x: 420, y: 80)
    check(PromptSafeTriangle.contains(point: CGPoint(x: 350, y: 150), apex: apexLeft, submenuRect: leftSubmenu, edge: .left), "diagonal toward left submenu stays in triangle")
    check(!PromptSafeTriangle.contains(point: CGPoint(x: 420, y: 240), apex: apexLeft, submenuRect: leftSubmenu, edge: .left), "straight down on left-edge menu stays outside triangle")

    // 11. Safe-hover state machine
    var hover = PromptMenuHoverState()
    hover.open(categoryID: nil, pinned: false, edge: .right, now: 1.0)
    hover.hoverCategory("cat0", at: apexRight, submenuRect: rightSubmenu, now: 1.0)
    check(hover.activeCategoryID == "cat0", "first category opens immediately")

    // Diagonal sweep over cat1 and cat2 inside safe triangle stays on cat0
    hover.hoverCategory("cat1", at: CGPoint(x: 160, y: 120), submenuRect: rightSubmenu, now: 1.05)
    check(hover.activeCategoryID == "cat0" && hover.pendingCategoryID == "cat1", "diagonal move into cat1 held by safe triangle")
    hover.hoverCategory("cat2", at: CGPoint(x: 185, y: 160), submenuRect: rightSubmenu, now: 1.15)
    check(hover.activeCategoryID == "cat0", "continued diagonal sweep into cat2 never flickers submenu")
    hover.hoverSubmenuBridge(now: 1.18)
    check(hover.pendingCategoryID == nil && hover.activeCategoryID == "cat0", "entering bridge clears pending switch")
    hover.hoverPrompt("p0", now: 1.20)
    check(hover.activePromptID == "p0", "prompt selected inside submenu")
    check(abs(hover.hoverCopyProgress(now: 1.65, delay: 0.9) - 0.5) < 0.001, "hover copy progress half way")
    check(hover.hoverCopyProgress(now: 2.5, delay: 0.9) == 1.0, "hover copy progress clamped at 1")

    // Vertical move outside safe triangle waits for 120ms grace
    hover.hoverCategory("cat0", at: apexRight, submenuRect: rightSubmenu, now: 2.0)
    hover.hoverCategory("cat3", at: CGPoint(x: 100, y: 260), submenuRect: rightSubmenu, now: 2.0)
    check(hover.activeCategoryID == "cat0", "vertical switch waits during 120ms grace period")
    check(!hover.advance(now: 2.08), "80ms not yet switched")
    check(hover.advance(now: 2.13) && hover.activeCategoryID == "cat3", "commits switch after 120ms grace")

    // Triangle hold eventually releases after maxTriangleHold
    hover.hoverCategory("cat3", at: apexRight, submenuRect: rightSubmenu, now: 3.0)
    hover.hoverCategory("cat4", at: CGPoint(x: 160, y: 120), submenuRect: rightSubmenu, now: 3.05)
    check(!hover.advance(now: 3.25), "still held inside triangle at 200ms")
    check(hover.advance(now: 3.55) && hover.activeCategoryID == "cat4", "releases after maxTriangleHold")

    // Moving outside closes unpinned only after bridge grace
    check(!hover.hoverOutsideMenu(inBridgeCorridor: true, now: 4.5), "bridge corridor keeps unpinned menu open")
    check(!hover.hoverOutsideMenu(inBridgeCorridor: false, now: 4.6), "short leave within grace keeps menu open")
    check(hover.hoverOutsideMenu(inBridgeCorridor: false, now: 4.85) && !hover.isOpen, "closes after bridge grace expires")

    // Pinned menu stays open when leaving
    hover.open(categoryID: "cat0", pinned: true, edge: .right, now: 5.0)
    check(!hover.hoverOutsideMenu(inBridgeCorridor: false, now: 10.0) && hover.isOpen, "pinned menu never auto-closes on leave")

    // 12. Layout & screen-edge flip geometry (totalWidth = 236 + 8 + 296 = 540)
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let wideWheel = CGRect(x: 420, y: 250, width: 400, height: 400)
    let rightPlacement = PromptMenuLayout.menuPanelFrame(wheelFrame: wideWheel, screenBounds: screen)
    check(rightPlacement.edge == .right && rightPlacement.frame.minX == wideWheel.maxX + PromptMenuLayout.gap, "wheel with room opens menu cleanly on right")
    check(rightPlacement.frame.maxX <= screen.maxX - 8, "right menu stays within screen right bound")
    let centerWheel = CGRect(x: 520, y: 250, width: 400, height: 400)
    let clampedRight = PromptMenuLayout.menuPanelFrame(wheelFrame: centerWheel, screenBounds: screen)
    check(clampedRight.edge == .right && clampedRight.frame.minX >= screen.minX + 8 && clampedRight.frame.maxX <= screen.maxX - 8, "tight right space clamps menu inside screen bounds")
    let rightEdgeWheel = CGRect(x: 1030, y: 250, width: 400, height: 400)
    let leftPlacement = PromptMenuLayout.menuPanelFrame(wheelFrame: rightEdgeWheel, screenBounds: screen)
    check(leftPlacement.edge == .left && leftPlacement.frame.maxX <= rightEdgeWheel.minX, "right-edge wheel flips menu cleanly to left")
    check(leftPlacement.frame.minX >= screen.minX + 8, "flipped menu clamped inside screen")
    let tightLeftWheel = CGRect(x: 10, y: 250, width: 400, height: 400)
    let tightLeftPlacement = PromptMenuLayout.menuPanelFrame(wheelFrame: tightLeftWheel, screenBounds: CGRect(x: 0, y: 0, width: 900, height: 700))
    check(tightLeftPlacement.frame.minX >= 8 && tightLeftPlacement.frame.maxX <= 892, "narrow screen clamps menu within both edges")

    // Empty category submenu geometry tolerance
    let emptySub = PromptMenuLayout.submenuRect(activeCategoryIndex: 0, categoryCount: 0, promptCount: 0, edge: .right)
    check(emptySub.height >= 120 && emptySub.maxY <= PromptMenuLayout.panelHeight, "empty category submenu rect valid")

    // Non-overlapping row rects
    let catRows = (0..<8).map { PromptMenuLayout.categoryRowRect(index: $0, categoryCount: 8, edge: .right) }
    for i in 0..<7 {
        check(!catRows[i].intersects(catRows[i + 1]), "category rows do not overlap")
    }
    let promptRows = (0..<5).map { PromptMenuLayout.promptRowRect(index: $0, submenuRect: rightSubmenu) }
    for i in 0..<4 {
        check(!promptRows[i].intersects(promptRows[i + 1]), "prompt rows do not overlap")
    }

    // 13. Large-scale catalog compatibility (15 categories, 21+ prompts, 3,500-char multiline prompt)
    let longMultiline = (0..<70).map { "第 \($0 + 1) 行规则：保留完整换行与占位符 {{input_\($0)}}。" }.joined(separator: "\n")
    check(longMultiline.count >= 1800, "synthetic long multiline prompt constructed")
    var largeCategories = PromptCatalogDefaults.categories()
    for i in 0..<7 {
        let items = (0..<21).map { j in
            PromptItem(
                id: "large-\(i)-\(j)",
                title: j == 0 ? "长标题测试：复盘 Bug、返工、回滚的共同根因分析方法说明" .prefix(40).description : "示例提示词 \(i)-\(j)",
                content: j == 1 ? longMultiline : "完整内容 \(i)-\(j)",
                tags: ["示例"],
                order: j
            )
        }
        largeCategories.insert(PromptCategory(id: "large-cat-\(i)", name: "示例分类 \(i)", symbol: "photo", order: i), at: i)
        largeCategories[i].prompts = items
    }
    let largeDoc = PromptCatalogDocument(version: 1, categories: largeCategories, slotModes: [:], behavior: .init())
    let largeData = try! JSONEncoder().encode(largeDoc)
    let largeStore = PromptCatalogStore(root: root.appendingPathComponent("large-catalog"), clipboard: mockClipboard)
    check(largeStore.importJSON(largeData, mode: .replace), "large 15-category / 187-prompt catalog imports cleanly")
    check(largeStore.categories.count == 15, "all 15 categories preserved")
    check(largeStore.categories[0].prompts.count == 21, "all 21 prompts preserved in category")
    let largeCatRect = PromptMenuLayout.categoryPanelRect(categoryCount: 15, edge: .right)
    let largeSubRect = PromptMenuLayout.submenuRect(activeCategoryIndex: 14, categoryCount: 15, promptCount: 21, edge: .right)
    check(largeCatRect.height == PromptMenuLayout.panelHeight && largeCatRect.minY == 0, "15-category panel clamped to panelHeight")
    check(largeSubRect.height == PromptMenuLayout.panelHeight && largeSubRect.maxY <= PromptMenuLayout.panelHeight, "21-prompt submenu clamped to panelHeight")
    mockClipboard.written.removeAll()
    guard let longItem = largeStore.prompt(id: "large-0-1")?.item else { fatalError("missing long item") }
    check(largeStore.copyPrompt(longItem) && mockClipboard.written.first == longMultiline, "long multiline prompt copied verbatim without truncation")
    let previewText = PromptLayeredMenuView.previewLine(longMultiline)
    check(!previewText.contains("\n") && previewText.count <= 120 && !previewText.isEmpty, "submenu preview truncates multiline prompt cleanly without mutating copy payload")

    print("PASS \(passed) prompt wheel checks")
}

Task { @MainActor in
    runChecks()
    exit(0)
}
RunLoop.main.run()

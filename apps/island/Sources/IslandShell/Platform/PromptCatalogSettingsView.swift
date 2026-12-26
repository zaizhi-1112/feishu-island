import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct PromptCatalogSettingsView: View {
    @ObservedObject var store: PromptCatalogStore
    var showCloseButton: Bool = false
    @Environment(\.dismiss) private var dismiss

    @State private var search = ""
    @State private var selectedCategoryID: String?
    @State private var categoryNameDraft = ""
    @State private var newCategoryName = ""
    @State private var editingPrompt: PromptEditDraft?
    @State private var pendingDeleteCategory: PromptCategory?
    @State private var confirmingReset = false
    @State private var ioError = ""

    private var filteredCategories: [PromptCategory] {
        store.filteredCategories(query: search)
    }

    private var selectedCategory: PromptCategory? {
        if let selectedCategoryID,
           let match = filteredCategories.first(where: { $0.id == selectedCategoryID }) {
            return match
        }
        return filteredCategories.first
    }

    private var totalPromptCount: Int {
        store.categories.reduce(0) { $0 + $1.prompts.count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            IslandSettingsCard("提示词库（\(store.categories.count) 类 · \(totalPromptCount) 条）") {
                toolbar
                HStack(alignment: .top, spacing: 14) {
                    categorySidebar
                        .frame(width: 204)
                    Divider()
                    promptDetailPane
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 330, maxHeight: 420)

                if !ioError.isEmpty {
                    Text(ioError)
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !store.error.isEmpty {
                    Text(store.error)
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !store.statusMessage.isEmpty {
                    Text(store.statusMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            behaviorCard

            if showCloseButton {
                HStack {
                    Spacer()
                    Button("完成") { dismiss() }
                        .buttonStyle(IslandButtonStyle(prominent: true))
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .accessibilityIdentifier("platform.promptCatalogSettings")
        .onAppear {
            if selectedCategoryID == nil {
                selectedCategoryID = store.categories.first?.id
            }
            categoryNameDraft = selectedCategory.flatMap { store.category(id: $0.id)?.name } ?? ""
        }
        .onChange(of: selectedCategoryID) { _, newValue in
            categoryNameDraft = store.category(id: newValue)?.name ?? ""
        }
        .sheet(item: $editingPrompt) { draft in
            PromptItemEditorSheet(store: store, draft: draft)
        }
        .confirmationDialog(
            "恢复默认提示词库？",
            isPresented: $confirmingReset,
            titleVisibility: .visible
        ) {
            Button("恢复默认（保留扇区绑定）", role: .destructive) {
                if store.resetToDefaults(preserveSlotModes: true) {
                    selectedCategoryID = store.categories.first?.id
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将替换为内置 8 个分类、40 条中文提示词。如需备份请先导出 JSON。")
        }
        .confirmationDialog(
            "删除分类「\(pendingDeleteCategory?.name ?? "")」？",
            isPresented: Binding(
                get: { pendingDeleteCategory != nil },
                set: { if !$0 { pendingDeleteCategory = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除分类及其提示词", role: .destructive) {
                if let target = pendingDeleteCategory {
                    if store.deleteCategory(id: target.id) {
                        selectedCategoryID = store.categories.first?.id
                    }
                }
                pendingDeleteCategory = nil
            }
            Button("取消", role: .cancel) { pendingDeleteCategory = nil }
        } message: {
            Text("已绑定到该分类的轮盘扇区会自动切回「全部提示词」。")
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            TextField("搜索分类、标题、内容或标签", text: $search)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("platform.prompt.search")

            Menu {
                Button("合并导入（保留现有）") { importJSON(mode: .merge) }
                Button("覆盖导入（替换全部）") { importJSON(mode: .replace) }
            } label: {
                Label("导入", systemImage: "square.and.arrow.down")
            }
            .fixedSize()
            .accessibilityLabel("导入提示词 JSON")

            Button {
                exportJSON()
            } label: {
                Label("导出", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(IslandButtonStyle())
            .accessibilityLabel("导出提示词 JSON")

            Button("重置默认") {
                confirmingReset = true
            }
            .buttonStyle(IslandButtonStyle())
        }
    }

    private var categorySidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(Array(filteredCategories.enumerated()), id: \.element.id) { index, category in
                        let selected = selectedCategory?.id == category.id
                        HStack(spacing: 6) {
                            Button {
                                selectedCategoryID = category.id
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: category.symbol)
                                        .font(.system(size: 12))
                                        .frame(width: 16)
                                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                    Text(category.name)
                                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    Text("\(category.prompts.count)")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                HStack(spacing: 0) {
                                    Button {
                                        _ = store.moveCategory(id: category.id, direction: -1)
                                    } label: {
                                        Image(systemName: "arrow.up").font(.system(size: 10)).frame(width: 18, height: 22)
                                    }
                                    .disabled(index == 0)
                                    .accessibilityLabel("上移分类：" + category.name)
                                    Button {
                                        _ = store.moveCategory(id: category.id, direction: 1)
                                    } label: {
                                        Image(systemName: "arrow.down").font(.system(size: 10)).frame(width: 18, height: 22)
                                    }
                                    .disabled(index == filteredCategories.count - 1)
                                    .accessibilityLabel("下移分类：" + category.name)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.035),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                    }
                    if filteredCategories.isEmpty {
                        Text("没有匹配的分类")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 20)
                    }
                }
            }

            HStack(spacing: 6) {
                TextField("新分类名称", text: $newCategoryName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(createCategory)
                Button {
                    createCategory()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(IslandButtonStyle())
                .disabled(newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("新建分类")
            }
        }
    }

    @ViewBuilder
    private var promptDetailPane: some View {
        if let category = selectedCategory {
            let fullCategory = store.category(id: category.id) ?? category
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(PromptCatalogDefaults.curatedSymbols, id: \.self) { symbol in
                            Button {
                                _ = store.updateCategory(id: fullCategory.id, name: fullCategory.name, symbol: symbol)
                            } label: {
                                Label(symbol, systemImage: symbol)
                            }
                        }
                    } label: {
                        Image(systemName: fullCategory.symbol)
                            .font(.system(size: 14, weight: .medium))
                            .frame(width: 28, height: 28)
                            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 28)
                    .accessibilityLabel("切换分类图标")

                    TextField("分类名称", text: $categoryNameDraft)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 160)
                        .onSubmit { saveCategoryName(fullCategory) }
                    if categoryNameDraft.trimmingCharacters(in: .whitespacesAndNewlines) != fullCategory.name {
                        Button("重命名") { saveCategoryName(fullCategory) }
                            .buttonStyle(IslandButtonStyle())
                            .disabled(categoryNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    Spacer()

                    Button {
                        editingPrompt = PromptEditDraft(categoryID: fullCategory.id)
                    } label: {
                        Label("新建提示词", systemImage: "plus")
                    }
                    .buttonStyle(IslandButtonStyle(prominent: true))

                    Button(role: .destructive) {
                        pendingDeleteCategory = fullCategory
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(IslandButtonStyle())
                    .accessibilityLabel("删除当前分类")
                }

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(Array(category.prompts.enumerated()), id: \.element.id) { index, item in
                            promptRow(category: fullCategory, item: item, index: index, total: category.prompts.count)
                        }
                        if category.prompts.isEmpty {
                            VStack(spacing: 6) {
                                Text("这个分类还没有提示词")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Button("添加第一条") {
                                    editingPrompt = PromptEditDraft(categoryID: fullCategory.id)
                                }
                                .buttonStyle(IslandButtonStyle())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                        }
                    }
                }
            }
        } else {
            VStack(spacing: 8) {
                Text("在左侧选择或新建一个分类")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func promptRow(category: PromptCategory, item: PromptItem, index: Int, total: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    ForEach(item.tags.prefix(3), id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.primary.opacity(0.06), in: Capsule())
                    }
                }
                Text(item.content)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Button {
                    _ = store.copyPrompt(item)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .frame(width: 24, height: 24)
                }
                .help("复制到剪贴板")
                .accessibilityLabel("复制：" + item.title)

                Button {
                    editingPrompt = PromptEditDraft(categoryID: category.id, item: item)
                } label: {
                    Image(systemName: "pencil")
                        .frame(width: 24, height: 24)
                }
                .help("编辑")
                .accessibilityLabel("编辑：" + item.title)

                if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        _ = store.movePrompt(categoryID: category.id, promptID: item.id, direction: -1)
                    } label: {
                        Image(systemName: "arrow.up").font(.system(size: 11)).frame(width: 20, height: 24)
                    }
                    .disabled(index == 0)
                    .accessibilityLabel("上移：" + item.title)

                    Button {
                        _ = store.movePrompt(categoryID: category.id, promptID: item.id, direction: 1)
                    } label: {
                        Image(systemName: "arrow.down").font(.system(size: 11)).frame(width: 20, height: 24)
                    }
                    .disabled(index == total - 1)
                    .accessibilityLabel("下移：" + item.title)
                }

                Button(role: .destructive) {
                    _ = store.deletePrompt(categoryID: category.id, promptID: item.id)
                } label: {
                    Image(systemName: "trash").font(.system(size: 11)).frame(width: 22, height: 24)
                }
                .help("删除")
                .accessibilityLabel("删除：" + item.title)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
    }

    private var behaviorCard: some View {
        IslandSettingsCard("交互与复制") {
            Toggle(
                "在轮盘中心显示「提示词」入口",
                isOn: Binding(
                    get: { store.behavior.showDefaultTrigger },
                    set: { value in _ = store.updateBehavior { $0.showDefaultTrigger = value } }
                )
            )
            Toggle(
                "按住快捷键松手时，自动复制悬停的提示词",
                isOn: Binding(
                    get: { store.behavior.copyOnHotkeyRelease },
                    set: { value in _ = store.updateBehavior { $0.copyOnHotkeyRelease = value } }
                )
            )
            Toggle(
                "悬停驻留自动复制（谨慎开启，可能覆盖剪贴板）",
                isOn: Binding(
                    get: { store.behavior.hoverCopyEnabled },
                    set: { value in _ = store.updateBehavior { $0.hoverCopyEnabled = value } }
                )
            )
            if store.behavior.hoverCopyEnabled {
                HStack(spacing: 12) {
                    Text("驻留时长")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { store.behavior.hoverCopyDelay },
                            set: { value in _ = store.updateBehavior { $0.hoverCopyDelay = value } }
                        ),
                        in: 0.4...2.5,
                        step: 0.1
                    )
                    Text(String(format: "%.1fs", store.behavior.clampedHoverCopyDelay))
                        .font(.system(size: 12).monospacedDigit())
                        .frame(width: 38, alignment: .trailing)
                }
            }
            Toggle(
                "复制成功后自动收起轮盘",
                isOn: Binding(
                    get: { store.behavior.closeAfterCopy },
                    set: { value in _ = store.updateBehavior { $0.closeAfterCopy = value } }
                )
            )
        }
    }

    private func saveCategoryName(_ category: PromptCategory) {
        let trimmed = categoryNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if store.updateCategory(id: category.id, name: trimmed, symbol: category.symbol) {
            ioError = ""
        }
    }

    private func createCategory() {
        let trimmed = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let created = store.addCategory(name: trimmed) {
            selectedCategoryID = created.id
            categoryNameDraft = created.name
            newCategoryName = ""
            ioError = ""
        }
    }

    private func exportJSON() {
        ioError = ""
        let data: Data
        do {
            data = try store.exportJSON()
        } catch {
            ioError = "导出失败：\(error.localizedDescription)"
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "prompts-backup.json"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
                ioError = ""
            } catch {
                ioError = "导出未写入，请检查目标目录写入权限后重试。"
            }
        }
    }

    private func importJSON(mode: PromptImportMode) {
        ioError = ""
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let attrs = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard attrs.isRegularFile == true, (attrs.fileSize ?? 0) <= PromptCatalogStore.maxImportBytes else {
                    ioError = "请选择不超过 2 MB 的 JSON 文件。"
                    return
                }
                let data = try Data(contentsOf: url)
                if store.importJSON(data, mode: mode) {
                    selectedCategoryID = store.categories.first?.id
                    categoryNameDraft = store.category(id: selectedCategoryID)?.name ?? ""
                    ioError = ""
                }
            } catch {
                ioError = "未能读取所选文件，请确认文件权限后重试。"
            }
        }
    }
}

private struct PromptEditDraft: Identifiable {
    let id = UUID()
    let originalCategoryID: String
    let existingPromptID: String?
    var targetCategoryID: String
    var title: String
    var content: String
    var tagsText: String

    init(categoryID: String) {
        originalCategoryID = categoryID
        existingPromptID = nil
        targetCategoryID = categoryID
        title = ""
        content = ""
        tagsText = ""
    }

    init(categoryID: String, item: PromptItem) {
        originalCategoryID = categoryID
        existingPromptID = item.id
        targetCategoryID = categoryID
        title = item.title
        content = item.content
        tagsText = item.tags.joined(separator: "、")
    }
}

@MainActor
private struct PromptItemEditorSheet: View {
    @ObservedObject var store: PromptCatalogStore
    @State var draft: PromptEditDraft
    @Environment(\.dismiss) private var dismiss
    @State private var localError = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.existingPromptID == nil ? "新建提示词" : "编辑提示词")
                .font(.title3.bold())

            Picker("所属分类", selection: $draft.targetCategoryID) {
                ForEach(store.categories) { category in
                    Label(category.name, systemImage: category.symbol).tag(category.id)
                }
            }

            TextField("标题（1-40 字）", text: $draft.title)
                .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 6) {
                Text("提示词内容")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextEditor(text: $draft.content)
                    .font(.system(size: 13))
                    .frame(minHeight: 160)
                    .padding(6)
                    .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.1), lineWidth: 0.7))
            }

            TextField("标签（可选，逗号或顿号分隔）", text: $draft.tagsText)
                .textFieldStyle(.roundedBorder)

            if !localError.isEmpty {
                Text(localError).font(.system(size: 12)).foregroundStyle(.orange)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { save() }
                    .buttonStyle(IslandButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 500)
    }

    private func save() {
        let tags = draft.tagsText
            .split(whereSeparator: { $0 == "," || $0 == "，" || $0 == "、" || $0 == " " })
            .map(String.init)
        let ok: Bool
        if let existingID = draft.existingPromptID {
            ok = store.updatePrompt(
                categoryID: draft.originalCategoryID,
                promptID: existingID,
                targetCategoryID: draft.targetCategoryID,
                title: draft.title,
                content: draft.content,
                tags: tags
            )
        } else {
            ok = store.addPrompt(
                categoryID: draft.targetCategoryID,
                title: draft.title,
                content: draft.content,
                tags: tags
            ) != nil
        }
        if ok { dismiss() } else { localError = store.error }
    }
}

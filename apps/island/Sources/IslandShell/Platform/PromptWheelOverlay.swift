import SwiftUI

enum PromptMenuLayout {
    static let categoryWidth: CGFloat = 236
    static let gap: CGFloat = 8
    static let submenuWidth: CGFloat = 296
    static let totalWidth: CGFloat = categoryWidth + gap + submenuWidth
    static let panelHeight: CGFloat = 400

    static let headerHeight: CGFloat = 36
    static let verticalPadding: CGFloat = 8
    static let horizontalPadding: CGFloat = 6

    static let categoryRowHeight: CGFloat = 36
    static let categoryRowSpacing: CGFloat = 2

    static let promptRowHeight: CGFloat = 56
    static let promptRowSpacing: CGFloat = 4

    static func categoryPanelHeight(categoryCount: Int) -> CGFloat {
        let count = max(categoryCount, 1)
        let rowsHeight = CGFloat(count) * categoryRowHeight + CGFloat(max(0, count - 1)) * categoryRowSpacing
        return min(panelHeight, headerHeight + verticalPadding * 2 + rowsHeight)
    }

    static func categoryPanelRect(categoryCount: Int, edge: PromptSubmenuEdge) -> CGRect {
        let height = categoryPanelHeight(categoryCount: categoryCount)
        let originX: CGFloat = edge == .right ? 0 : (submenuWidth + gap)
        let originY: CGFloat = (panelHeight - height) / 2
        return CGRect(x: originX, y: originY, width: categoryWidth, height: height)
    }

    static func submenuHeight(promptCount: Int) -> CGFloat {
        if promptCount == 0 { return headerHeight + 92 }
        let rowsHeight = CGFloat(promptCount) * promptRowHeight + CGFloat(max(0, promptCount - 1)) * promptRowSpacing
        return min(panelHeight, headerHeight + verticalPadding * 2 + rowsHeight)
    }

    static func submenuRect(
        activeCategoryIndex: Int?,
        categoryCount: Int,
        promptCount: Int,
        edge: PromptSubmenuEdge
    ) -> CGRect {
        let catRect = categoryPanelRect(categoryCount: categoryCount, edge: edge)
        let height = submenuHeight(promptCount: promptCount)
        let rowY: CGFloat
        if let idx = activeCategoryIndex, idx >= 0 {
            rowY = catRect.minY + headerHeight + verticalPadding + CGFloat(idx) * (categoryRowHeight + categoryRowSpacing)
        } else {
            rowY = catRect.minY
        }
        let maxTop = max(0, panelHeight - height)
        let top = min(max(rowY - headerHeight + 2, 0), maxTop)
        let originX: CGFloat = edge == .right ? (categoryWidth + gap) : 0
        return CGRect(x: originX, y: top, width: submenuWidth, height: height)
    }

    static func bridgeRect(categoryPanelRect: CGRect, submenuRect: CGRect, edge: PromptSubmenuEdge) -> CGRect {
        let minY = min(categoryPanelRect.minY, submenuRect.minY)
        let maxY = max(categoryPanelRect.maxY, submenuRect.maxY)
        switch edge {
        case .right:
            return CGRect(x: categoryPanelRect.maxX - 2, y: minY, width: max(0, submenuRect.minX - categoryPanelRect.maxX + 4), height: maxY - minY)
        case .left:
            return CGRect(x: submenuRect.maxX - 2, y: minY, width: max(0, categoryPanelRect.minX - submenuRect.maxX + 4), height: maxY - minY)
        }
    }

    static func categoryRowRect(index: Int, categoryCount: Int, edge: PromptSubmenuEdge) -> CGRect {
        let catRect = categoryPanelRect(categoryCount: categoryCount, edge: edge)
        let y = catRect.minY + headerHeight + verticalPadding + CGFloat(index) * (categoryRowHeight + categoryRowSpacing)
        return CGRect(x: catRect.minX + horizontalPadding, y: y, width: categoryWidth - horizontalPadding * 2, height: categoryRowHeight)
    }

    static func promptRowRect(index: Int, submenuRect: CGRect) -> CGRect {
        let y = submenuRect.minY + headerHeight + verticalPadding + CGFloat(index) * (promptRowHeight + promptRowSpacing)
        return CGRect(x: submenuRect.minX + horizontalPadding, y: y, width: submenuWidth - horizontalPadding * 2, height: promptRowHeight)
    }

    /// Computes menu panel screen origin next to the wheel panel while staying inside `screenBounds`.
    static func menuPanelFrame(wheelFrame: CGRect, screenBounds: CGRect) -> (frame: CGRect, edge: PromptSubmenuEdge) {
        let rightSpace = screenBounds.maxX - wheelFrame.maxX - 8
        let leftSpace = wheelFrame.minX - screenBounds.minX - 8
        let edge: PromptSubmenuEdge = (rightSpace >= totalWidth || rightSpace >= leftSpace) ? .right : .left
        let rawX: CGFloat = edge == .right ? (wheelFrame.maxX + gap) : (wheelFrame.minX - gap - totalWidth)
        let clampedX = min(max(rawX, screenBounds.minX + 8), max(screenBounds.minX + 8, screenBounds.maxX - totalWidth - 8))
        let clampedY = min(max(wheelFrame.minY, screenBounds.minY + 8), max(screenBounds.minY + 8, screenBounds.maxY - panelHeight - 8))
        return (CGRect(x: clampedX, y: clampedY, width: totalWidth, height: panelHeight), edge)
    }
}

struct PromptMenuFrames: Equatable {
    var categoryPanel: CGRect?
    var submenuPanel: CGRect?
    var categoryRows: [String: CGRect] = [:]
    var promptRows: [String: CGRect] = [:]
}

private struct PromptMenuFrameEntry: Equatable {
    enum Kind: Hashable { case categoryPanel, submenuPanel, categoryRow(String), promptRow(String) }
    var kind: Kind
    var rect: CGRect
}

private struct PromptMenuFramesPreferenceKey: PreferenceKey {
    static var defaultValue: [PromptMenuFrameEntry] = []
    static func reduce(value: inout [PromptMenuFrameEntry], nextValue: () -> [PromptMenuFrameEntry]) {
        value.append(contentsOf: nextValue())
    }
}

enum PromptWheelPalette {
    static let surface = Color(red: 0.08, green: 0.11, blue: 0.13).opacity(0.95)
    static let headerTint = Color.white.opacity(0.03)
    static let goldBorder = Color(red: 0.78, green: 0.67, blue: 0.43)
    static let teal = Color(red: 0.07, green: 0.80, blue: 0.85)
    static let primaryText = Color(red: 0.91, green: 0.93, blue: 0.93)
    static let secondaryText = Color(red: 0.68, green: 0.73, blue: 0.75)
    static let tertiaryText = Color(red: 0.52, green: 0.58, blue: 0.60)
}

@MainActor
struct PromptLayeredMenuView: View {
    let categories: [PromptCategory]
    let activeCategoryID: String?
    let activePromptID: String?
    let edge: PromptSubmenuEdge
    var shortcutHeld: Bool = false
    var hoverCopyEnabled: Bool = false
    var hoverCopyProgress: Double = 0
    var onSelectCategory: (String) -> Void = { _ in }
    var onSelectPrompt: (PromptItem) -> Void = { _ in }
    var onOpenSettings: (() -> Void)? = nil
    var onFramesChanged: ((PromptMenuFrames) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeIndex: Int? {
        guard let activeCategoryID else { return nil }
        return categories.firstIndex { $0.id == activeCategoryID }
    }

    private var activeCategory: PromptCategory? {
        guard let activeIndex else { return nil }
        return categories[activeIndex]
    }

    private var catRect: CGRect {
        PromptMenuLayout.categoryPanelRect(categoryCount: categories.count, edge: edge)
    }

    private var subRect: CGRect? {
        guard let activeCategory else { return nil }
        return PromptMenuLayout.submenuRect(
            activeCategoryIndex: activeIndex,
            categoryCount: categories.count,
            promptCount: activeCategory.prompts.count,
            edge: edge
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            categoryPanel
                .frame(width: catRect.width, height: catRect.height)
                .offset(x: catRect.minX, y: catRect.minY)
            if let activeCategory, let subRect {
                submenuPanel(activeCategory)
                    .frame(width: subRect.width, height: subRect.height)
                    .offset(x: subRect.minX, y: subRect.minY)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: edge == .right ? -6 : 6)))
            }
        }
        .frame(width: PromptMenuLayout.totalWidth, height: PromptMenuLayout.panelHeight, alignment: .topLeading)
        .coordinateSpace(name: "promptOverlay")
        .onPreferenceChange(PromptMenuFramesPreferenceKey.self) { entries in
            guard let onFramesChanged else { return }
            var mapped = PromptMenuFrames()
            for entry in entries {
                switch entry.kind {
                case .categoryPanel: mapped.categoryPanel = entry.rect
                case .submenuPanel: mapped.submenuPanel = entry.rect
                case .categoryRow(let id): mapped.categoryRows[id] = entry.rect
                case .promptRow(let id): mapped.promptRows[id] = entry.rect
                }
            }
            onFramesChanged(mapped)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: activeCategoryID)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: activePromptID)
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("分层提示词菜单")
    }

    private var categoryPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PromptWheelPalette.goldBorder)
                Text("提示词库")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PromptWheelPalette.primaryText)
                Spacer()
                Text("\(categories.count)")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(PromptWheelPalette.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }
            .padding(.horizontal, 12)
            .frame(height: PromptMenuLayout.headerHeight)
            .background(PromptWheelPalette.headerTint)

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.6)

            if categories.isEmpty {
                VStack(spacing: 8) {
                    Text("还没有分类")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PromptWheelPalette.secondaryText)
                    if let onOpenSettings {
                        Button("去设置添加", action: onOpenSettings)
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(PromptWheelPalette.teal)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(12)
            } else {
                ScrollView(.vertical, showsIndicators: categories.count > 9) {
                    VStack(spacing: PromptMenuLayout.categoryRowSpacing) {
                        ForEach(categories) { category in
                            categoryRow(category)
                        }
                    }
                    .padding(.horizontal, PromptMenuLayout.horizontalPadding)
                    .padding(.vertical, PromptMenuLayout.verticalPadding)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .background(panelFrameShape(cornerRadius: 14))
        .reportFrame(.categoryPanel)
    }

    private func categoryRow(_ category: PromptCategory) -> some View {
        let active = category.id == activeCategoryID
        return Button { onSelectCategory(category.id) } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(active ? PromptWheelPalette.teal : Color.clear)
                    .frame(width: 2.5, height: 18)
                Image(systemName: category.symbol)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(active ? PromptWheelPalette.teal : PromptWheelPalette.goldBorder.opacity(0.9))
                    .frame(width: 18)
                Text(category.name)
                    .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? .white : PromptWheelPalette.primaryText.opacity(0.9))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(category.prompts.count)")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(active ? PromptWheelPalette.primaryText.opacity(0.8) : PromptWheelPalette.tertiaryText)
                Image(systemName: edge == .right ? "chevron.right" : "chevron.left")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(active ? PromptWheelPalette.teal : PromptWheelPalette.tertiaryText)
            }
            .padding(.horizontal, 6)
            .frame(height: PromptMenuLayout.categoryRowHeight)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(active ? PromptWheelPalette.teal.opacity(0.16) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(active ? PromptWheelPalette.teal.opacity(0.32) : Color.clear, lineWidth: 0.7)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .reportFrame(.categoryRow(category.id))
        .accessibilityLabel("\(category.name)，\(category.prompts.count) 条提示词")
    }

    private func submenuPanel(_ category: PromptCategory) -> some View {
        let hintText = shortcutHeld ? "松手复制" : (hoverCopyEnabled ? "悬停/点击复制" : "点击复制")
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: category.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PromptWheelPalette.teal)
                Text(category.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PromptWheelPalette.primaryText)
                    .lineLimit(1)
                Spacer()
                Text(hintText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(PromptWheelPalette.secondaryText)
            }
            .padding(.horizontal, 12)
            .frame(height: PromptMenuLayout.headerHeight)
            .background(PromptWheelPalette.headerTint)

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.6)

            if category.prompts.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 18))
                        .foregroundStyle(PromptWheelPalette.tertiaryText)
                    Text("这个分类还没有提示词")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PromptWheelPalette.secondaryText)
                    if let onOpenSettings {
                        Button("前往管理", action: onOpenSettings)
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(PromptWheelPalette.teal)
                    } else {
                        Text("在「设置 → 提示词库」中添加")
                            .font(.system(size: 10.5))
                            .foregroundStyle(PromptWheelPalette.tertiaryText)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(14)
            } else {
                ScrollView(.vertical, showsIndicators: category.prompts.count > 6) {
                    VStack(spacing: PromptMenuLayout.promptRowSpacing) {
                        ForEach(category.prompts) { item in
                            promptRow(item)
                        }
                    }
                    .padding(.horizontal, PromptMenuLayout.horizontalPadding)
                    .padding(.vertical, PromptMenuLayout.verticalPadding)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .background(panelFrameShape(cornerRadius: 14))
        .reportFrame(.submenuPanel)
    }

    private func promptRow(_ item: PromptItem) -> some View {
        let active = item.id == activePromptID
        return Button { onSelectPrompt(item) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(active ? .white : PromptWheelPalette.primaryText)
                            .lineLimit(1)
                        Text(Self.previewLine(item.content))
                            .font(.system(size: 10.5))
                            .foregroundStyle(active ? PromptWheelPalette.primaryText.opacity(0.76) : PromptWheelPalette.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: active ? "doc.on.doc.fill" : "doc.on.doc")
                        .font(.system(size: 11.5))
                        .foregroundStyle(active ? PromptWheelPalette.teal : PromptWheelPalette.tertiaryText)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

                if active && hoverCopyEnabled && hoverCopyProgress > 0 {
                    GeometryReader { geo in
                        Rectangle()
                            .fill(PromptWheelPalette.teal.opacity(0.85))
                            .frame(width: geo.size.width * min(max(hoverCopyProgress, 0), 1), height: 2)
                    }
                    .frame(height: 2)
                }
            }
            .frame(height: PromptMenuLayout.promptRowHeight)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(active ? PromptWheelPalette.teal.opacity(0.18) : Color.white.opacity(0.025))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(active ? PromptWheelPalette.teal.opacity(0.45) : Color.white.opacity(0.05), lineWidth: 0.75)
            )
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .reportFrame(.promptRow(item.id))
        .accessibilityLabel("\(item.title)，点击复制到剪贴板")
    }

    static func previewLine(_ content: String) -> String {
        content.prefix(120)
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func panelFrameShape(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(PromptWheelPalette.surface)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(PromptWheelPalette.goldBorder.opacity(0.36), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }
}

private extension View {
    func reportFrame(_ kind: PromptMenuFrameEntry.Kind) -> some View {
        background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: PromptMenuFramesPreferenceKey.self,
                    value: [PromptMenuFrameEntry(kind: kind, rect: geo.frame(in: .named("promptOverlay")))]
                )
            }
        )
    }
}

struct PromptCopiedToastView: View {
    let title: String
    var compact: Bool = false

    private var shortTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 14 { return trimmed }
        return String(trimmed.prefix(13)) + "…"
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: compact ? 12 : 13, weight: .semibold))
                .foregroundStyle(PromptWheelPalette.teal)
            Text("已复制到剪贴板")
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                .foregroundStyle(.white)
            if !compact && !shortTitle.isEmpty {
                Text("· \(shortTitle)")
                    .font(.system(size: 11))
                    .foregroundStyle(PromptWheelPalette.secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, compact ? 10 : 14)
        .padding(.vertical, compact ? 6 : 8)
        .background(
            Capsule()
                .fill(Color(red: 0.06, green: 0.10, blue: 0.12).opacity(0.96))
                .overlay(Capsule().strokeBorder(PromptWheelPalette.teal.opacity(0.5), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
        )
        .accessibilityLabel("已复制到剪贴板：\(shortTitle)")
    }
}


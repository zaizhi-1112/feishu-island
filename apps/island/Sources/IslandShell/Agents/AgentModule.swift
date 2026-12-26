import AppKit
import NookApp
import SwiftUI

enum AgentPanelTab: String, CaseIterable, Identifiable {
    case status
    case usage

    var id: String { rawValue }
    var title: String {
        switch self {
        case .status: return "状态"
        case .usage: return "用量"
        }
    }
}

@MainActor
final class AchievementDanmuBridge {
    static let shared = AchievementDanmuBridge()
    private var previewPlayback: DanmuPlayback?
    private var wired = false
    private var dispatchedAlertIDs = Set<String>()

    func installIfNeeded() {
        guard !wired else { return }
        wired = true
        AgentUsageViewModel.shared.onPendingAlerts = { [weak self] alerts in
            self?.deliverRealAlerts(alerts)
        }
        AgentUsageViewModel.shared.onPreviewAchievementAlert = { [weak self] alert in
            self?.previewAlert(alert)
        }
    }

    func deliverRealAlerts(_ alerts: [UsageAchievementAlert]) {
        guard !alerts.isEmpty,
              AgentStore.shared.allowsLiveReads,
              !IslandRuntime.isSkinPreview,
              !ScreenReminderSession.isLocked,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let feishu = FeishuStore.active,
              !feishu.isMuted,
              feishu.playback.options.enabled,
              !feishu.playback.options.paused,
              !feishu.playback.suspended else { return }

        var deliveredIDs: [String] = []
        for alert in alerts where !dispatchedAlertIDs.contains(alert.id) {
            let text = Self.cleanBannerText(for: alert)
            if feishu.playback.enqueueAgent(id: "ach:\(alert.id)", source: "成就达成", text: text) {
                dispatchedAlertIDs.insert(alert.id)
                deliveredIDs.append(alert.id)
            }
        }
        if !deliveredIDs.isEmpty {
            Task {
                await TokenUsageAggregator.shared.acknowledgeAlerts(ids: deliveredIDs)
            }
        }
    }

    func previewAlert(_ alert: UsageAchievementAlert) {
        guard !IslandRuntime.isSkinPreview,
              !ScreenReminderSession.isLocked else { return }
        let text = Self.cleanBannerText(for: alert)
        let previewID = "ach-preview:\(UUID().uuidString)"
        if let feishu = FeishuStore.active,
           feishu.playback.options.enabled,
           !feishu.playback.options.paused,
           !feishu.playback.suspended,
           !feishu.isMuted {
            _ = feishu.playback.enqueueAgent(id: previewID, source: "成就预览", text: text)
            return
        }
        let playback = previewPlayback ?? DanmuPlayback(headless: false)
        previewPlayback = playback
        playback.configure(
            DanmuOptions(enabled: true, paused: false),
            appearance: [
                "bubble": "dark",
                "backgroundEnabled": true,
                "borderEnabled": true,
                "fontSize": 22,
                "speed": 110,
                "corner": 12
            ]
        )
        _ = playback.enqueueAgent(id: previewID, source: "成就预览", text: text)
    }

    private static func cleanBannerText(for alert: UsageAchievementAlert) -> String {
        if let mult = alert.multiplier, mult > 1, !alert.bannerText.contains("×") {
            return "\(alert.title) ×\(mult)"
        }
        let trimmed = alert.bannerText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? alert.title : trimmed
    }
}

@MainActor
final class AgentModule: NookModule {
    nonisolated static let info: NookModuleDescriptor = {
        var info = NookModuleDescriptor(id: IslandHost.agentID, displayName: "Agent 状态", icon: "sparkles", backgroundPolicy: .stayResident)
        info.loadsAtLaunch = true; return info
    }()
    var descriptor: NookModuleDescriptor { Self.info }
    init(context: NookModuleContext) {
        AgentStore.shared.start(activities: context.services.resolve(NookLiveActivitiesKey.self))
        AchievementDanmuBridge.shared.installIfNeeded()
    }
    func makeConfiguration() -> NookConfiguration {
        var config = IslandHost.baseConfiguration(title: "Agent状态", symbol: "sparkles")
        config.setCompactLeading { AgentCompanionGlyph(store:.shared) }
        config.setCompactTrailing { AgentCompactView(store:.shared) }
        config.allowsHorizontalModuleSwipe = true
        config.setHome { UnifiedAgentIslandView(store:.shared).islandTextSize() }
        config.onReady = { IslandModuleNavigation.shared.bind(coordinator:$0) }
        return config
    }
}

extension AgentState {
    var color: Color {
        switch self { case .working: return .red; case .completed: return .green; case .waiting, .failed: return .orange; case .unknown: return .gray }
    }
}

struct AgentStatusDot: View {
    @ObservedObject var store: AgentStore
    var body: some View {
        Circle().fill(store.state.color).frame(width: 8, height: 8)
            .shadow(color: store.state.color.opacity(0.6), radius: 4)
            .accessibilityLabel("\(store.primary.name)，\(store.state.label)")
    }
}

struct AgentCompactView: View {
    @ObservedObject var store: AgentStore
    @Environment(\.nookResolvedTheme) private var theme
    var body: some View {
        HStack(spacing:6) {
            if store.state == .working { AgentStatusLight(color:.red,motion:false) }
            Text(store.preferences.isMonitoring(store.primary.id) ? "\(store.primary.name) · \(store.state == .working ? "正在运行" : store.state == .completed ? "已完成" : store.state == .waiting ? "等你确认" : store.state == .failed ? "任务中断" : "等待数据")" : "监测已暂停")
        }
        .islandFont(size:10,weight:.medium).foregroundStyle(theme.secondaryLabel).lineLimit(1).truncationMode(.tail).frame(maxWidth:200)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(store.state == .working ? store.primary.name+" · 正在运行（红色运行指示灯）" : store.primary.name+" · "+store.state.label)
    }
}

struct AgentPanel: View {
    @ObservedObject var store: AgentStore
    @ObservedObject private var usageModel: AgentUsageViewModel
    @Environment(\.nookResolvedTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @State private var profileID: String?
    @State private var tab: AgentPanelTab
    @State private var showingDetails = false

    init(
        store: AgentStore,
        profileID: String? = nil,
        initialTab: AgentPanelTab = .status,
        usageModel: AgentUsageViewModel? = nil
    ) {
        self.store = store
        _profileID = State(initialValue: profileID)
        _tab = State(initialValue: initialTab)
        _usageModel = ObservedObject(wrappedValue: usageModel ?? .shared)
    }

    private var isDark: Bool { colorScheme == .dark }
    private var profile: AgentProfile { store.preferences.islandProfile(preferredID: profileID) ?? store.primary }
    private var snapshot: AgentSnapshot { store.snapshots[profile.id] ?? AgentSnapshot() }
    private var monitoring: Bool { store.preferences.isMonitoring(profile.id) }
    private var state: AgentState { store.state(for: profile.id) }
    private var hairline: Color { isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.08) }
    private var cardSurface: Color { isDark ? Color.white.opacity(0.045) : Color.black.opacity(0.03) }
    private var primaryButtonFill: Color { isDark ? Color(red: 0.96, green: 0.95, blue: 0.94) : Color(red: 0.08, green: 0.08, blue: 0.07) }
    private var primaryButtonText: Color { isDark ? Color(red: 0.08, green: 0.08, blue: 0.09) : .white }
    private var lowQuotaWarning: Bool {
        monitoring && snapshot.quotas.contains { $0.isFresh(now: Date().timeIntervalSince1970) && $0.remainingPercent < 20 }
    }
    private var extraDetailCount: Int {
        let extraQuotas = max(0, snapshot.quotas.count - 1)
        let extraMetrics = snapshot.quotas.isEmpty ? max(0, snapshot.metrics.count - 1) : snapshot.metrics.count
        return extraQuotas + extraMetrics
    }
    private var shortStateLabel: String {
        if profile.id == "deepseek" { return snapshot.metrics.isEmpty ? "等待余额" : "账户余额" }
        if !monitoring { return "已暂停" }
        switch state {
        case .working: return "运行中"
        case .completed: return "已完成"
        case .waiting: return "待确认"
        case .failed: return "中断"
        case .unknown: return "就绪"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            topControlBar
            Rectangle().fill(hairline).frame(height: 0.5)

            if tab == .status {
                statusTabContent
            } else {
                usageTabContent
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(height: IslandHost.panelHeight, alignment: .top)
        .foregroundStyle(theme.primaryLabel)
        .accessibilityIdentifier("island.agentPanel")
        .modifier(IslandReadingModule(moduleID: IslandHost.agentID))
        .task {
            if store.allowsLiveReads && !IslandRuntime.isSkinPreview {
                usageModel.loadIfNeeded()
            }
        }
    }

    // MARK: - Top Control Bar

    private var topControlBar: some View {
        HStack(spacing: 8) {
            if store.preferences.visibleProfiles.count > 1 {
                HStack(spacing: 5) {
                    ForEach(store.preferences.visibleProfiles) { item in
                        let selected = item.id == profile.id
                        Button {
                            profileID = item.id
                            store.selectPrimary(item.id)
                        } label: {
                            AgentBrandIcon(id: item.id, size: 22, motion: false)
                                .padding(1.5)
                                .background(selected ? theme.primaryLabel.opacity(0.08) : Color.clear, in: Circle())
                                .overlay(Circle().strokeBorder(selected ? theme.primaryLabel.opacity(0.55) : hairline, lineWidth: selected ? 1.2 : 0.6))
                                .opacity(selected ? 1 : 0.52)
                        }
                        .buttonStyle(.plain)
                        .help("切换至 \(item.name)")
                        .accessibilityLabel(item.name)
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
            } else {
                AgentBrandIcon(id: profile.id, size: 22, motion: false)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(profile.name)
                    .islandFont(size: 13, weight: .semibold)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Circle().fill(monitoring ? state.color : Color.gray).frame(width: 5, height: 5)
                    Text(shortStateLabel)
                        .islandFont(size: 9.5)
                        .foregroundStyle(lowQuotaWarning ? .orange : theme.secondaryLabel)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            HStack(spacing: 2) {
                ForEach(AgentPanelTab.allCases) { item in
                    let active = tab == item
                    Button {
                        tab = item
                    } label: {
                        Text(item.title)
                            .islandFont(size: 10.5, weight: active ? .semibold : .medium)
                            .foregroundStyle(active ? theme.primaryLabel : theme.secondaryLabel)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(active ? (isDark ? Color.white.opacity(0.14) : Color.white) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? hairline : Color.clear, lineWidth: 0.6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("island.agentPanel.tab.\(item.rawValue)")
                    .accessibilityAddTraits(active ? [.isSelected] : [])
                }
            }
            .padding(2)
            .background(cardSurface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(hairline, lineWidth: 0.6))
        }
        .frame(height: 30)
    }

    // MARK: - Status Tab (Zero-Scroll Compact)

    private var statusTabContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            primaryQuotaCard

            if let secondary = secondarySummaryText {
                Button { showingDetails = true } label: {
                    HStack(spacing: 6) {
                        Text(secondary)
                            .islandFont(size: 11)
                            .foregroundStyle(theme.secondaryLabel)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Text(extraDetailCount > 0 ? "更多 · \(extraDetailCount) 项" : "查看详情")
                            .islandFont(size: 10.5, weight: .medium)
                            .foregroundStyle(theme.primaryLabel)
                        Image(systemName: "chevron.right")
                            .islandFont(size: 8.5, weight: .semibold)
                            .foregroundStyle(theme.tertiaryLabel)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(cardSurface, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(hairline, lineWidth: 0.6))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("island.agentPanel.more")
            }

            Spacer(minLength: 0)

            actionBar
        }
        .popover(isPresented: $showingDetails, arrowEdge: .bottom) {
            detailsPopover
        }
    }

    private var primaryQuotaCard: some View {
        let now = Date().timeIntervalSince1970
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                AgentPortrait(id: profile.id, size: 44, state: state, motion: store.preferences.effectsEnabled)

                if let quota = snapshot.quotas.first {
                    let fresh = quota.isFresh(now: now)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(quota.remainingUnits != nil ? "剩余积分" : quota.label)
                                .islandFont(size: 11, weight: .medium)
                                .foregroundStyle(theme.secondaryLabel)
                                .lineLimit(1)
                            if lowQuotaWarning {
                                Text("预警")
                                    .islandFont(size: 9, weight: .semibold)
                                    .foregroundStyle(.orange)
                            }
                        }
                        if let resetText = conciseResetLabel(quota, fresh: fresh) {
                            Text(resetText)
                                .islandFont(size: 10)
                                .foregroundStyle(theme.tertiaryLabel)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 1) {
                        if let left = quota.remainingUnits {
                            Text(left, format: .number.precision(.fractionLength(0...2)))
                                .islandFont(size: 24, weight: .medium, design: .rounded)
                                .monospacedDigit()
                        } else {
                            Text("\(quota.remainingPercent, specifier: "%.1f")%")
                                .islandFont(size: 24, weight: .medium, design: .rounded)
                                .monospacedDigit()
                        }
                        Text(fresh ? (quota.remainingUnits != nil ? "积分" : "剩余") : "上次记录")
                            .islandFont(size: 9.5)
                            .foregroundStyle(theme.tertiaryLabel)
                    }
                } else if let metric = snapshot.metrics.first {
                    let fresh = metric.isFresh(now: now)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(metric.label)
                            .islandFont(size: 11, weight: .medium)
                            .foregroundStyle(theme.secondaryLabel)
                        Text(fresh ? "账户实时记录" : "上次记录")
                            .islandFont(size: 10)
                            .foregroundStyle(theme.tertiaryLabel)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(metric.displayNumber)
                            .islandFont(size: 24, weight: .medium, design: .rounded)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        Text(metric.unit)
                            .islandFont(size: 9.5)
                            .foregroundStyle(theme.tertiaryLabel)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("暂无额度数据")
                            .islandFont(size: 12.5, weight: .medium)
                            .foregroundStyle(theme.primaryLabel)
                        Text("可点击「刷新」重试，或切换「用量」查看统计。")
                            .islandFont(size: 10)
                            .foregroundStyle(theme.tertiaryLabel)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
            }

            if let quota = snapshot.quotas.first {
                let fresh = quota.isFresh(now: now)
                let fillColor: Color = !fresh ? .gray : quota.remainingPercent < 20 ? .orange : (isDark ? Color(red: 0.94, green: 0.94, blue: 0.92) : Color(red: 0.12, green: 0.12, blue: 0.11))
                GeometryReader { geometry in
                    Capsule()
                        .fill(hairline)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(fillColor)
                                .frame(width: geometry.size.width * min(100, max(0, quota.remainingPercent)) / 100)
                        }
                }
                .frame(height: 4)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(hairline, lineWidth: 0.6))
    }

    private var secondarySummaryText: String? {
        let now = Date().timeIntervalSince1970
        if snapshot.quotas.count > 1 {
            let second = snapshot.quotas[1]
            let label = second.remainingUnits != nil ? "积分" : second.label
            let value = second.remainingUnits.map { "\($0.formatted(.number.precision(.fractionLength(0...2))))" } ?? String(format: "%.0f%%", second.remainingPercent)
            return "\(label) \(value)\(second.isFresh(now: now) ? "" : " · 上次记录")"
        }
        if !snapshot.quotas.isEmpty, let metric = snapshot.metrics.first {
            return "\(metric.label) \(metric.displayNumber) \(metric.unit)"
        }
        if snapshot.quotas.isEmpty && snapshot.metrics.count > 1 {
            let metric = snapshot.metrics[1]
            return "\(metric.label) \(metric.displayNumber) \(metric.unit)"
        }
        let detail = snapshot.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if !detail.isEmpty {
            return detail.replacingOccurrences(of: "\n", with: " ")
        }
        return nil
    }

    private static let resetFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter
    }()

    private func conciseResetLabel(_ quota: AgentQuota, fresh: Bool) -> String? {
        if let total = quota.totalUnits, quota.remainingUnits != nil {
            return "总计 \(Int(total.rounded())) 积分 · \(String(format: "%.1f", quota.remainingPercent))%"
        }
        if let reset = quota.resetsAt {
            let rounded = Date(timeIntervalSince1970: (reset / 60).rounded() * 60)
            return "\(Self.resetFormatter.string(from: rounded)) 重置"
        }
        return fresh ? "未提供重置时间" : "等待客户端更新"
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            Button {
                Task { await store.poll(); store.refreshQuotas() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise").islandFont(size: 10.5, weight: .medium)
                    Text(store.refreshing ? "读取中…" : "刷新")
                        .islandFont(size: 11.5, weight: .medium)
                }
                .foregroundStyle(primaryButtonText)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(primaryButtonFill, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(store.refreshing || !(monitoring || (profile.id == "codex" && store.preferences.quotaDisplayEnabled)))
            .opacity(store.refreshing ? 0.55 : 1)

            if profile.kind != "file" {
                Button { store.openAgent(profile.id) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.right").islandFont(size: 10.5, weight: .medium)
                        Text("打开").islandFont(size: 11.5, weight: .medium)
                    }
                    .foregroundStyle(theme.primaryLabel)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(cardSurface, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(hairline, lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("打开\(profile.name)")
                .help("打开\(profile.name)")
            }

            Button { showingDetails = true } label: {
                HStack(spacing: 4) {
                    Image(systemName: "info.circle").islandFont(size: 10.5, weight: .medium)
                    Text("详情").islandFont(size: 11.5, weight: .medium)
                }
                .foregroundStyle(theme.secondaryLabel)
                .padding(.horizontal, 11)
                .frame(height: 32)
                .background(cardSurface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(hairline, lineWidth: 0.6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看\(profile.name)更多额度与说明")
            .help("查看全部额度、指标与说明")
        }
    }

    // MARK: - Details Popover

    private var detailsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(profile.name) · 全部明细")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { showingDetails = false } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭明细")
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if snapshot.quotas.isEmpty && snapshot.metrics.isEmpty {
                        Text("暂无额度或余额记录。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(snapshot.quotas) { quota in
                        AgentQuotaRow(quota: quota)
                        Divider()
                    }
                    ForEach(snapshot.metrics) { metric in
                        AgentMetricRow(metric: metric)
                    }
                    if !snapshot.detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(snapshot.detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("来源：\(snapshot.source)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 280)
        }
        .padding(16)
        .frame(width: 312)
        .foregroundStyle(theme.primaryLabel)
    }

    // MARK: - Usage Tab (Zero-Scroll Compact)

    private var usageTabContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            AgentUsageIslandTabView(
                viewModel: usageModel,
                onOpenDashboard: {
                    AgentUsageDashboardWindowController.shared.open(
                        viewModel: usageModel,
                        tab: .overview,
                        appState: IslandModuleNavigation.shared.appState
                    )
                },
                onOpenPoster: {
                    AgentUsageDashboardWindowController.shared.open(
                        viewModel: usageModel,
                        tab: .poster,
                        appState: IslandModuleNavigation.shared.appState
                    )
                },
                onOpenAchievements: {
                    AgentUsageDashboardWindowController.shared.open(
                        viewModel: usageModel,
                        tab: .achievements,
                        appState: IslandModuleNavigation.shared.appState
                    )
                }
            )
            Spacer(minLength: 0)
        }
    }
}

private struct AgentMetricRow: View {
    let metric: AgentMetric
    @Environment(\.nookResolvedTheme) private var theme
    var body: some View {
        let fresh = metric.isFresh(now: Date().timeIntervalSince1970)
        HStack(alignment: .firstTextBaseline) {
            Text(metric.label).font(.system(size: 11.5)).foregroundStyle(theme.secondaryLabel)
            Spacer()
            Text(metric.displayNumber)
                .font(.system(size: 18, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(metric.unit).font(.system(size: 11)).foregroundStyle(theme.secondaryLabel)
            if !fresh { Text("上次记录").font(.system(size: 10)).foregroundStyle(theme.secondaryLabel) }
        }.padding(.vertical, 3)
    }
}

private struct AgentBrandIcon: View {
    let id: String
    let size: CGFloat
    let motion: Bool
    var body: some View {
        AgentPortrait(id: id, size: size, avatar: true, motion: motion, tapFeedback: false).accessibilityHidden(true)
    }
}

private struct AgentQuotaRow: View {
    let quota: AgentQuota
    @Environment(\.nookResolvedTheme) private var theme
    var body: some View {
        let fresh = quota.isFresh(now: Date().timeIntervalSince1970)
        let accent = !fresh ? Color.gray : quota.remainingPercent < 20 ? Color.orange : theme.primaryLabel
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(quota.remainingUnits != nil ? "剩余积分" : quota.label)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryLabel)
                Spacer()
                if let left = quota.remainingUnits {
                    Text(left, format: .number.precision(.fractionLength(0...2)))
                        .font(.system(size: 19, weight: .medium, design: .rounded))
                        .monospacedDigit()
                    Text(fresh ? "积分" : "积分 · 上次记录")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.secondaryLabel)
                } else {
                    Text("\(quota.remainingPercent, specifier: "%.1f")%")
                        .font(.system(size: 19, weight: .medium, design: .rounded))
                        .monospacedDigit()
                    Text(fresh ? "剩余" : "上次记录")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.secondaryLabel)
                }
            }
            GeometryReader { geometry in
                Capsule().fill(theme.subtleStroke)
                    .overlay(alignment: .leading) {
                        Capsule().fill(accent).frame(width: geometry.size.width * min(100, max(0, quota.remainingPercent)) / 100)
                    }
            }.frame(height: 4)
            HStack {
                if quota.remainingUnits != nil, let total = quota.totalUnits {
                    Text("总计 \(total, specifier: "%.0f") 积分 · 剩余 \(quota.remainingPercent, specifier: "%.1f")%")
                } else if let reset = quota.resetsAt {
                    Text("重置：\(Date(timeIntervalSince1970: (reset / 60).rounded() * 60).formatted(date: .abbreviated, time: .shortened))")
                } else {
                    Text("重置时间暂未提供")
                }
                Spacer()
            }.font(.system(size: 10)).foregroundStyle(theme.secondaryLabel)
        }
    }
}

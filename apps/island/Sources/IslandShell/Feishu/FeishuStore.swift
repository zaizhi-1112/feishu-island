import AppKit
import NookApp
import SwiftUI

@MainActor
public final class FeishuStore: ObservableObject {
    static weak var active: FeishuStore?
    @Published private(set) var connecting = false
    @Published private(set) var connectionHint: String?
    private var connectionTask: Task<Void, Never>?
    private var connectionAttempt: UUID?
    private var offeredAuthorizationRecovery = false
    private(set) var rulesConfigurationReadable = true
    var hasSavedConnection: Bool { defaults.data(forKey: "connection") != nil }
    var canResumeSavedConnection: Bool {
        hasSavedConnection && (connection.localAccount != nil || connection.profile == CompanyConnection.profile && CompanyConnection.shared.isEnabled(.receive))
    }

    @Published public private(set) var messages: [FeishuMessage] = []
    @Published private(set) var readingID: String?
    private(set) var readingQueue: [String] = []
    private(set) var readingAccepted = 0
    private(set) var readingPages: [String: Int] = [:]
    var onOpenReader: () -> Void = {}
    var onCloseReader: () -> Void = {}
    // AppKit does not promise a main-queue completion. Keep the system launcher
    // injectable so a background callback is covered without opening real chats.
    var launchConversation: (URL, @escaping @Sendable (String?) -> Void) -> Void = { url, complete in
        let targets = ["com.bytedance.macos.feishu", "com.bytedance.macos.lark", "com.electron.lark", "com.bytedance.Lark"]
        guard let app = targets.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first else {
            complete("未找到飞书客户端，请先安装并登录飞书。"); return
        }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            complete(error == nil ? nil : "飞书未能打开会话，请在飞书中查找该会话。")
        }
    }
    @Published public private(set) var status = "正在连接飞书…"
    @Published public private(set) var account = "本机账号"
    @Published public private(set) var enabled: Bool
    @Published public private(set) var mutedUntil: Date?
    @Published public private(set) var followed: Set<String>
    @Published var actionError: String?
    @Published public private(set) var rules: FeishuReminderRules
    @Published public private(set) var customRules: FeishuCustomRules
    public private(set) var settingsRevision: Int
    private let defaults: UserDefaults
    private var reader: AccountReader
    public let playback: DanmuPlayback
    @Published public private(set) var danmu: DanmuOptions
    @Published public private(set) var connection: FeishuConnection
    @Published var appearance: [String:Any]
    var allowsDirectoryLookup: Bool { live }

    @Published private(set) var retention = MessageRetention()
    @Published private(set) var historyError: String?
    private var archive: MessageArchive?
    private var archiveSnapshot: MessageArchiveSnapshot?
    private var pendingDesktop = Set<String>()
    private let historyWriter = DispatchQueue(label: "island.feishu.history-writer", qos: .utility)
    private var activeSave: UUID?
    private var progressDirty = false
    private var historyDirty = false
    private var lastHistorySave = Date.distantPast
    private var activities: NookLiveActivities?
    private var timer: Timer?
    private var pendingAlert: Task<Void, Never>?
    private var lastAlert = Date.distantPast
    private var pendingCount = 0
    var canAlert: () -> Bool = { true }
    private let live: Bool
    private var started = false

    public init(defaults: UserDefaults, live: Bool = false, receivingDefault: Bool = true, headlessRenderer: Bool? = nil) {
        self.defaults = defaults; self.live = live
        let savedRules = defaults.data(forKey: "reminderRules")
        let savedCustom = defaults.data(forKey: "customRules")
        let decodedRules = savedRules.flatMap { try? JSONDecoder().decode(FeishuReminderRules.self, from: $0) }
        let decodedCustom = savedCustom.flatMap { try? JSONDecoder().decode(FeishuCustomRules.self, from: $0) }
        rules = decodedRules ?? .init()
        customRules = decodedCustom ?? .init()
        rulesConfigurationReadable = (defaults.object(forKey: "reminderRules") == nil || decodedRules != nil)
            && (defaults.object(forKey: "customRules") == nil || decodedCustom != nil && decodedCustom?.validationError == nil)
        settingsRevision = defaults.integer(forKey: "settingsRevision")
        enabled = defaults.object(forKey: "enabled") as? Bool ?? receivingDefault
        danmu = defaults.data(forKey: "danmu").flatMap { try? JSONDecoder().decode(DanmuOptions.self, from: $0) } ?? .init()
        let initialConnection = defaults.data(forKey:"connection").flatMap { try? JSONDecoder().decode(FeishuConnection.self,from:$0) }.flatMap { $0.valid ? $0 : nil } ?? .init()
        connection = initialConnection
        appearance = defaults.data(forKey:"danmuAppearance").flatMap { try? JSONSerialization.jsonObject(with:$0) as? [String:Any] }.flatMap(AppearanceMCP.validate) ?? AppearanceMCP.defaults
        playback = DanmuPlayback(headless: headlessRenderer ?? !live)
        followed = Set(defaults.stringArray(forKey: "followed") ?? [])
        let mute = defaults.double(forKey: "mutedUntil")
        mutedUntil = mute > Date().timeIntervalSince1970 ? Date(timeIntervalSince1970: mute) : nil
        reader = AccountReader(cli:URL(fileURLWithPath:initialConnection.cliPath),profile:initialConnection.profile,localAccount:initialConnection.localAccount)
        retention = defaults.data(forKey: "messageRetention").flatMap { try? JSONDecoder().decode(MessageRetention.self, from: $0) }.flatMap { $0.valid ? $0 : nil } ?? .init()
        wireReader()
        playback.onFinished = { [weak self] id in
            guard let self, self.pendingDesktop.remove(id) != nil else { return }
            self.historyDirty = true
        }
        playback.onOpenConversation = { [weak self] id in
            guard let self, let message = self.messages.first(where: { $0.id == id }) else { return }
            self.open(message)
        }
        playback.configure(danmu,appearance:appearance)
        if rulesConfigurationReadable, !defaults.bool(forKey: "unifiedConversationsV1") {
            var next = customRules; next.consolidate(followed: rules.followedChats ? followed : [])
            if next.validationError == nil {
                customRules = next; followed.removeAll(); rules.followedChats = false
                defaults.set(try? JSONEncoder().encode(next), forKey: "customRules")
                defaults.set(try? JSONEncoder().encode(rules), forKey: "reminderRules")
                defaults.removeObject(forKey: "followed")
                defaults.set(true, forKey: "unifiedConversationsV1")
            }
        }
        if !enabled { status = "接收已停止" }
        if !live && IslandRuntime.isSkinPreview { status = "皮肤预览 · 未连接飞书"; account = "独立预览" }
        if !rulesConfigurationReadable {
            enabled = false // Do not replace the saved preference or original rule bytes.
            status = "消息规则读取失败，接收已暂停。原设置已保留，请恢复设置后再接收。"
            actionError = status
        }
    }

    #if DEBUG
    /// Exercise the real store callbacks with a synthetic archive and a stopped reader.
    var archiveCheckReader: AccountReader { reader }
    func startSyntheticReader(_ input: AccountReader) {
        precondition(!live, "Synthetic checks must never replace a live account")
        reader.stop(); reader = input; wireReader(); reader.start()
    }
    #endif
    private func wireReader() {
        if live {
            let namespace = connection.localAccount?.appID ?? connection.profile
            reader.retentionDays = retention.days
            reader.archiveFactory = { openID in MessageArchive(root: MessageArchive.root, key: CompanyConnection.conversationStorageKey(userID: namespace, openID: openID)) }
            reader.onRestore = { [weak self] archive, restored, now, loadedDays in
                guard let self else { return }
                var snapshot = restored
                if self.retention.days != loadedDays {
                    if self.retention.days == 0 {
                        snapshot = MessageArchiveSnapshot(accountKey: archive.key, startedAt: now)
                    } else {
                        snapshot.prune(days: self.retention.days, now: now)
                    }
                }
                snapshot.lastCleanup = now
                let sameSession = self.archive?.key == archive.key && self.retention.days == 0
                self.archive = archive
                var metadata = snapshot
                metadata.messages = []; metadata.pending = []
                self.archiveSnapshot = metadata
                if !sameSession {
                    self.messages = snapshot.messages.sorted { $0.created > $1.created }
                    self.pendingDesktop = snapshot.pending
                }
                self.historyDirty = true; self.historyError = nil
                self.restoreDesktopQueue()
                // Only a still-current account can schedule cleanup. Its pruned
                // history is saved once; the separate pass handles other accounts.
                self.lastHistorySave = .distantPast
                self.saveHistory()
                self.expireOtherArchives(now: now)
            }
            reader.onCheckpoint = { [weak self] chat, date in
                guard let self, self.retention.days > 0, self.archiveSnapshot != nil,
                      date > (self.archiveSnapshot?.checkpoints[chat] ?? .distantPast) else { return }
                self.archiveSnapshot?.checkpoints[chat] = date
                self.progressDirty = true
            }
            reader.onArchiveError = { [weak self] in self?.historyError = "本机历史暂时无法读取，原文件已保留；新消息仍会接收。" }
        }
        reader.onMessage = { [weak self] in self?.receive($0) }
        reader.onStatus = { [weak self] status in
            guard let self else { return }
            self.status = status
            if status.hasPrefix("账号接收中") { self.offeredAuthorizationRecovery = false }
            guard self.live, self.enabled, !self.connecting, !self.playback.suspended,
                  self.connection.profile == CompanyConnection.profile,
                  !self.offeredAuthorizationRecovery, FeishuConnectionBootPolicy.needsAuthorization(status) else { return }
            self.offeredAuthorizationRecovery = true
            self.connectionHint = "登录已过期，请在连接窗口重新授权；完成后会自动恢复接收。"
            CompanyConnection.shared.open(purpose: .receive)
        }
        reader.onAccount = { [weak self] in self?.account = $0 }
        playback.checkUnread = { [weak self] id, completion in
            guard let self, self.enabled else { completion(false); return }
            if self.live { self.reader.checkUnread(id,completion:completion) } else { completion(true) }
        }
    }
    @discardableResult
    public func updateConnection(_ value: FeishuConnection) -> Bool {
        guard value.valid, rulesConfigurationReadable else { return false }
        if value == connection { return true }
        FeishuImagePreview.shared.close()
        guard saveHistory(force: true) else { return false }
        archive = nil; archiveSnapshot = nil; pendingDesktop.removeAll()
        reader.stop(); enabled = false; defaults.set(false,forKey:"enabled")
        playback.resetAccount(); messages.removeAll(); pendingAlert?.cancel(); pendingAlert = nil; pendingCount = 0; activities?.end("messages")
        closeReader(); readingAccepted = 0; readingPages.removeAll()
        // Session-specific rules must never follow a different account.
        followed.removeAll(); customRules = .init(); defaults.removeObject(forKey:"followed"); defaults.removeObject(forKey:"customRules")
        connection = value; defaults.set(try? JSONEncoder().encode(value),forKey:"connection")
        reader = AccountReader(cli:URL(fileURLWithPath:value.cliPath),profile:value.profile,localAccount:value.localAccount); wireReader()
        status = "连接配置已保存，请先完成本人只读授权，再开始接收"; account = "尚未连接"; bumpSettingsRevision(); return true
    }
    public func updateDanmu(_ value: DanmuOptions) {
        guard value != danmu else { return }
        danmu = value
        defaults.set(try? JSONEncoder().encode(value), forKey: "danmu")
        playback.configure(value, appearance: appearance)
        bumpSettingsRevision()
    }
    @discardableResult
    func updateAppearance(_ input:[String:Any]) -> Bool {
        guard let value = AppearanceMCP.validate(input) else { return false }
        if NSDictionary(dictionary:appearance).isEqual(to:value) { return true }
        appearance = value; defaults.set(try? JSONSerialization.data(withJSONObject:value),forKey:"danmuAppearance")
        playback.configure(danmu,appearance:value); bumpSettingsRevision(); return true
    }
    func receiveAgentNotice(id:String,source:String,text:String) {
        guard !isMuted else { return }
        playback.enqueueAgent(id:id,source:source,text:text)
    }
    func playMultilinePreview() {
        let body = "这是一条多行消息，长文字也会从桌面飘过。\n点击文字，让它停下来慢慢看。\n鼠标移开后继续前进。这条示例不会打开真实会话。"
        let content = String(decoding: try! JSONSerialization.data(withJSONObject: ["text": body]), as: UTF8.self)
        let message = FeishuMessage(raw: ["message_id": "preview_" + UUID().uuidString, "msg_type": "text", "body": ["content": content]], chatID: "", chatName: "弹幕示例", chatKind: "p2p", ownID: "")
        _ = playback.enqueue(message, demo: true)
    }
    public func playSynthetic() {
        let message = FeishuMessage(raw:["message_id":"demo_" + UUID().uuidString,"sender":["id":"ou_demo","sender_name":"合成示例"],"msg_type":"text","body":["content":"{\"text\":\"透明试播\"}"]],chatID:"oc_demo",chatName:"演示",chatKind:"p2p",ownID:"")
        receive(message)
    }
    /// Fresh installs open the existing native authorization window once. Existing
    /// paused receivers remain paused; an enabled receiver restores in start().
    func beginAutomaticConnectionIfNeeded() {
        guard live, rulesConfigurationReadable, !defaults.bool(forKey: "firstConnectionOfferedV1") else { return }
        defaults.set(true, forKey: "firstConnectionOfferedV1")
        // The first-run guide owns the explicit connect action. Skipping stays skipped.
        guard !IslandOnboardingPolicy.isNewUser else { return }
        guard FeishuConnectionBootPolicy.shouldOffer(savedEnabled: defaults.object(forKey: "enabled") as? Bool,
                                                      hasConnection: hasSavedConnection) else { return }
        beginCompanyConnection()
    }
    var usesLocalConnection: Bool { connection.localAccount != nil }
    func openMessageConnection() {
        guard live, rulesConfigurationReadable else { return }
        CompanyConnection.shared.open(purpose: .receive)
    }
    func showLocalAccountInfo() { openMessageConnection() }
    func beginCompanyConnection() { openMessageConnection() }
    func completeCompanyConnection() {
        let company = CompanyConnection.shared
        guard live else { company.reportReceiveConnectionFailure("飞书消息组件尚未就绪，请稍后重新核对连接。"); return }
        guard rulesConfigurationReadable else { company.reportReceiveConnectionFailure("消息规则无法读取，请先在设置中检查规则。"); return }
        guard !connecting else { return }
        let attempt = UUID(), priorConnection = connection
        connecting = true; connectionAttempt = attempt
        connectionHint = "正在核对飞书账号…"
        connectionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if connectionAttempt == attempt { connecting = false; connectionTask = nil; connectionAttempt = nil } }
            do {
                let credential = try await company.prepareReceive()
                guard !Task.isCancelled, connectionAttempt == attempt else { return }
                guard connection == priorConnection else { company.reportReceiveConnectionFailure("连接设置已变化，请重新核对连接。"); return }
                guard !playback.suspended else { company.reportReceiveConnectionFailure("Mac 会话已暂停，请解锁后重新核对连接。"); return }
                if let bound = priorConnection.localAccount, bound.appID != credential.appID || bound.openID != credential.openID {
                    let message = "这次授权与当前账号不同。请先点“更换账号”，当前接收保持不变。"
                    connectionHint = message
                    company.reportReceiveConnectionFailure(message); return
                }
                if let conflict = receiveConflict { connectionHint = conflict; company.reportReceiveConnectionFailure(conflict); return }
                let savedRules = rules, savedCustom = customRules
                try company.activate(credential, purpose: .receive)
                guard updateConnection(.init(cliPath: priorConnection.cliPath, profile: CompanyConnection.profile)) else { return }
                updateSettings(enabled: true, rules: savedRules, custom: savedCustom)
                if defaults.bool(forKey: "restoreConversationAfterAccountSwitch") {
                    restoreConversationSnapshot(key: CompanyConnection.conversationStorageKey(userID: credential.appID, openID: credential.openID))
                    restoreConversationSnapshot(key: CompanyConnection.conversationStorageKey(userID: credential.userID, openID: credential.openID))
                    defaults.removeObject(forKey: "restoreConversationAfterAccountSwitch")
                }
                account = credential.userName; connectionHint = "已连接飞书，正在接收新消息。"
                await company.refreshAuthorizationStatus()
            } catch {
                let message = (error as? AccountFailure)?.detail ?? "连接未完成，请重试。"
                connectionHint = message
                company.reportReceiveConnectionFailure(message)
            }
        }
    }
    func bindLocalConnection(_ selected: FeishuConnection, resumeReceiving: Bool = true) throws {
        guard live, rulesConfigurationReadable, let account = selected.localAccount, selected.valid else { throw AccountFailure(detail: "连接配置或消息规则无效。") }
        if let conflict = receiveConflict { throw AccountFailure(detail: conflict) }
        let same = connection.localAccount?.appID == account.appID && connection.localAccount?.openID == account.openID
        let previousKey = connection.localAccount.map { CompanyConnection.conversationStorageKey(userID: $0.appID, openID: $0.openID) }
            ?? CompanyConnection.shared.boundConversationStorageKey()
            ?? CompanyConnection.conversationStorageKey(userID: "legacy-profile", openID: connection.profile + "@" + connection.cliPath)
        saveConversationSnapshot(key: previousKey)
        let preserved = customRules
        guard updateConnection(selected) else { throw AccountFailure(detail: "无法保存本机连接。") }
        if same { updateSettings(enabled: false, rules: rules, custom: preserved) }
        else { restoreConversationSnapshot(key: CompanyConnection.conversationStorageKey(userID: account.appID, openID: account.openID)) }
        self.account = account.userName
        updateSettings(enabled: resumeReceiving, rules: rules)
        // The same profile may have fresh credentials while the reader is still
        // backing off from an earlier error. Restart only an enabled receiver.
        if resumeReceiving { reconnect() }
        connectionHint = "本机直连已连接，后续启动自动恢复。"
    }
    func cancelConnection() {
        connectionTask?.cancel(); connectionTask = nil; connectionAttempt = nil; connecting = false
        connectionHint = "连接已暂停。"
    }
    private struct ConversationSnapshot: Codable {
        let rules: FeishuReminderRules
        let custom: FeishuCustomRules
        let followed: [String]
    }
    func saveConversationSnapshot(key: String) {
        guard rulesConfigurationReadable,
              let data = try? JSONEncoder().encode(ConversationSnapshot(rules: rules, custom: customRules, followed: followed.sorted())) else { return }
        defaults.set(data, forKey: "accountConversationRules." + key)
    }
    func restoreConversationSnapshot(key: String) {
        guard rulesConfigurationReadable,
              let data = defaults.data(forKey: "accountConversationRules." + key),
              let saved = try? JSONDecoder().decode(ConversationSnapshot.self, from: data),
              saved.custom.validationError == nil else { return }
        var restored = saved.custom
        restored.consolidate(followed: saved.rules.followedChats ? Set(saved.followed) : [])
        guard restored.validationError == nil else { return }
        var restoredRules = saved.rules; restoredRules.followedChats = false
        updateSettings(enabled: enabled, rules: restoredRules, custom: restored)
    }
    func requestCompanyAccountSwitch() {
        guard live, rulesConfigurationReadable else { return }
        let alert = NSAlert()
        alert.messageText = "更换连接的飞书账号？"
        alert.informativeText = "当前接收和日历同步会暂停。已有待办、完成记录和原账号提醒规则会保留。"
        alert.addButton(withTitle: "更换账号"); alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let company = CompanyConnection.shared
        if let key = connection.localAccount.map({ CompanyConnection.conversationStorageKey(userID: $0.appID, openID: $0.openID) }) ?? company.boundConversationStorageKey() { saveConversationSnapshot(key: key) }
        cancelConnection()
        if enabled { toggleReceiving() }
        _ = WorkspaceStore.shared.mutate { $0.feishuSchedule?.enabled = false }
        do { try company.resetForNativeAccountSwitch() } catch { connectionHint = error.localizedDescription; return }
        _ = updateConnection(.init(cliPath: connection.cliPath, profile: CompanyConnection.profile))
        updateSettings(enabled: false, rules: .init(), custom: .init())
        defaults.set(true, forKey: "restoreConversationAfterAccountSwitch")
        company.open(purpose: .receive)
    }
    func setConversation(_ target: FeishuRuleTarget, mode: FeishuReminderMode?) {
        var next = customRules
        if target.id.hasPrefix("ou_") {
            next.people.removeAll { $0.id == target.id }
            if let mode { next.people.append(.init(target: target, mode: mode)) }
        } else {
            next.conversations.removeAll { $0.id == target.id }
            next.groups.removeAll { $0.id == target.id }
            if let mode { next.conversations.append(.init(target: target, mode: mode)) }
        }
        guard next.validationError == nil else { actionError = next.validationError; return }
        updateSettings(enabled: enabled, rules: rules, custom: next)
    }
    var conversationRules: [FeishuTargetRule] { customRules.conversations + customRules.people + customRules.groups }
    func start(activities: NookLiveActivities) {
        self.activities = activities
        guard !started else { return }; started = true
        startReaderIfAllowed()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveHistory(force: true); self?.reader.stop() }
        }
    }
    public var isMuted: Bool { (mutedUntil ?? .distantPast) > Date() }
    public var visibleMessages: [FeishuMessage] { messages.filter { !customRules.blocks($0) } }
    public var important: [FeishuMessage] { messages.filter { $0.isImportant(followed: followed, rules: rules, custom: customRules) } }
    public var waitingCount: Int { important.filter { !$0.viewed && $0.remindAt == nil }.count }

    public func receive(_ message: FeishuMessage) {
        guard enabled, !customRules.blocks(message), !messages.contains(where: { $0.id == message.id }) else { return }
        messages.append(message)
        messages.sort { $0.created > $1.created }
        historyDirty = true
        if message.isImportant(followed: followed, rules: rules, custom: customRules) {
            if !IslandOnboardingPolicy.isNewUser && !isMuted && !playback.suspended {
                // The island and desktop are independent outputs of one read-only event.
                // Opening the island must not suppress a short floating message.
                if playback.enqueue(message) { pendingDesktop.insert(message.id) }
                readingQueue = readingQueue.filter { id in messages.contains { $0.id == id } }
                readingQueue.append(message.id); readingAccepted += 1
                if readingID == nil { readingID = readingQueue.first; onOpenReader() }
            }
        }
    }
    func rememberReadingPage(_ page: Int, for id: String) {
        guard messages.contains(where: { $0.id == id }) else { return }
        readingPages = readingPages.filter { key, _ in messages.contains { $0.id == key } }
        readingPages[id] = max(0, page)
    }
    func openReader(_ id: String) {
        guard visibleMessages.contains(where: { $0.id == id }) else { return }
        if !readingQueue.contains(id) { readingQueue.insert(id, at: 0) }
        readingID = id; markViewed(id)
    }
    func closeReader() { readingID = nil; readingQueue.removeAll(); activities?.end("reading") }
    func finishReading() {
        guard let id = readingID else { return }
        markViewed(id); readingQueue.removeAll { $0 == id }
        readingQueue = readingQueue.filter { id in visibleMessages.contains { $0.id == id } }
        readingID = readingQueue.first
        if readingID == nil { activities?.end("reading"); onCloseReader() }
    }
    func presentReadingActivity() {
        var activity = NookLiveActivity(id: "reading", priority: .high, lifetime: .ongoing,
                                        alert: .expand(.seconds(5)), accessibilityLabel: "飞书消息阅读") {
            IslandCompactGlyph(symbol: "paperplane.fill")
        } compactTrailing: {
            Text("\(self.readingQueue.count)条").font(.system(size: 10))
        } minimal: { IslandCompactGlyph(symbol: "paperplane.fill") }
        activity.setExpanded { FeishuView(store:self).islandTextSize() }
        activities?.start(activity)
    }
    var deliveryDiagnostics: [String: Any] {
        ["retained": messages.count, "important": important.count,
         "danmuAccepted": playback.accepted, "agentDanmuAccepted": playback.agentAccepted, "danmuQueued": playback.queued,
         "danmuVisible": playback.visible, "danmuPresented": playback.presented,
         "danmuSkippedRead": playback.skippedRead, "danmuUnreadRetries": playback.unreadRetries,
         "islandReadingAccepted": readingAccepted, "islandReadingPending": readingQueue.count,
         "suspended": playback.suspended, "islandCanAlert": canAlert()]
    }
    public func markViewed(_ id: String) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[i].viewed = true; historyDirty = true
    }
    public func toggleFollow(_ chatID: String) {
        if followed.contains(chatID) { followed.remove(chatID) } else { followed.insert(chatID) }
        defaults.set(Array(followed), forKey: "followed")
    }
    public func toggleMute() {
        mutedUntil = isMuted ? nil : Date().addingTimeInterval(3600)
        defaults.set(mutedUntil?.timeIntervalSince1970 ?? 0, forKey: "mutedUntil")
        pendingAlert?.cancel(); pendingAlert = nil; pendingCount = 0
        playback.clear(); activities?.end("messages")
        closeReader()
    }
    var receiveConflict: String? {
        guard live else { return nil }
        if legacyDanmuConflict(NSWorkspace.shared.runningApplications.compactMap { $0.executableURL?.path }) {
            return "检测到旧弹幕仍在运行。一切在岛暂不开启真实接收；可继续使用旧版或先看合成演示。"
        }
        return nil
    }
    private func startReaderIfAllowed() {
        guard live, enabled, rulesConfigurationReadable else { return }
        guard canResumeSavedConnection else { reader.stop(); status = "请先连接飞书，已有提醒规则已保留。"; return }
        if let conflict = receiveConflict {
            if saveHistory(force: true) {
                archive = nil; archiveSnapshot = nil; pendingDesktop.removeAll()
            }
            reader.stop(); enabled = false; defaults.set(false,forKey:"enabled"); playback.clear(); status = conflict; actionError = conflict
        } else if !reader.enabled, saveHistory(force: true) { reader.start() }
    }
    public func toggleReceiving() {
        guard rulesConfigurationReadable else { actionError = "原消息规则无法读取，已保留设置并暂停接收。"; return }
        if !enabled, let conflict = receiveConflict { actionError = conflict; status = conflict; return }
        enabled.toggle(); defaults.set(enabled, forKey: "enabled")
        bumpSettingsRevision()
        pendingAlert?.cancel(); pendingAlert = nil; pendingCount = 0
        if enabled {
            if live { startReaderIfAllowed() } else { status = "测试模式" }
        } else {
            reader.stop(); playback.clear(); activities?.end("messages")
            closeReader()
        }
    }
    private func bumpSettingsRevision() {
        settingsRevision += 1; defaults.set(settingsRevision, forKey: "settingsRevision")
    }
    public func updateSettings(enabled: Bool, rules: FeishuReminderRules, custom: FeishuCustomRules? = nil) {
        guard rulesConfigurationReadable else { actionError = "原消息规则无法读取，未覆盖设置。"; return }
        let nextCustom = custom ?? customRules
        guard nextCustom.validationError == nil else { return }
        if self.enabled != enabled { toggleReceiving() }
        guard self.rules != rules || customRules != nextCustom else { return }
        self.rules = rules
        customRules = nextCustom
        defaults.set(try? JSONEncoder().encode(nextCustom), forKey: "customRules")
        defaults.set(try? JSONEncoder().encode(rules), forKey: "reminderRules")
        bumpSettingsRevision()
        // A pending batch was selected using the old rules. Only future messages alert.
        pendingAlert?.cancel(); pendingAlert = nil; pendingCount = 0
        playback.clear(); activities?.end("messages")
        closeReader()
    }
    public func reconnect() {
        guard saveHistory(force: true) else { return }
        reader.stop(); playback.clear()
        startReaderIfAllowed()
    }
    public func remindLater(_ id: String, now: Date = Date()) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[i].remindAt = now.addingTimeInterval(600)
        messages[i].viewed = true; historyDirty = true
    }
    public func tick(now: Date = Date()) {
        let needsCleanup = retention.days > 0 && archiveSnapshot.map { $0.lastCleanup < retention.cleanupSlot(now: now) } == true
        if needsCleanup { pruneHistory(now: now) }
        saveHistory(now: now)
        if needsCleanup { expireOtherArchives(now: now) }
        restoreDesktopQueue()

        if let until = mutedUntil, until <= now {
            mutedUntil = nil; defaults.removeObject(forKey: "mutedUntil")
            if waitingCount > 0 { queueAlert() }
        }
        for i in messages.indices where messages[i].remindAt.map({ $0 <= now }) == true {
            messages[i].remindAt = nil; messages[i].viewed = false; messages[i].reminded = true; historyDirty = true
            if enabled, !customRules.blocks(messages[i]) { queueAlert() }
        }
    }
    func updateRetention(_ value: MessageRetention) {
        guard value.valid, value != retention else { return }
        retention = value; defaults.set(try? JSONEncoder().encode(value), forKey: "messageRetention")
        reader.retentionDays = value.days
        let now = Date()
        pruneHistory(now: now); saveHistory(force: true); expireOtherArchives(now: now)
        bumpSettingsRevision()
    }
    private func pruneHistory(now: Date) {
        guard var snapshot = archiveSnapshot else { return }
        snapshot.messages = messages; snapshot.pending = pendingDesktop
        if retention.days > 0 {
            snapshot.prune(days: retention.days, now: now)
            messages = snapshot.messages; pendingDesktop = snapshot.pending
            playback.overlay?.retainMessages(Set(messages.map(\.id)))
            readingQueue = readingQueue.filter { id in messages.contains { $0.id == id } }
            if let readingID, !messages.contains(where: { $0.id == readingID }) { closeReader() }
        } else { snapshot.lastCleanup = now }
        snapshot.messages = []; snapshot.pending = []
        if retention.days == 0 { snapshot.checkpoints = [:]; snapshot.startedAt = now }
        archiveSnapshot = snapshot; historyDirty = true
    }
    private func expireOtherArchives(now: Date) {
        guard live, let archive else { return }
        let days = retention.days
        historyWriter.async { [weak self] in
            do {
                try MessageArchive.expireAll(root: archive.file.deletingLastPathComponent(), days: days, now: now, excluding: archive.key)
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.archive === archive else { return }
                    self.historyError = "部分过期历史暂时未能清理，将在下次启动重试。"
                }
            }
        }
    }
    private func restoreDesktopQueue() {
        guard enabled, danmu.enabled, !isMuted, !playback.suspended, !pendingDesktop.isEmpty else { return }
        for message in messages.reversed() where pendingDesktop.contains(message.id) {
            guard message.isImportant(followed: followed, rules: rules, custom: customRules), !customRules.blocks(message) else {
                pendingDesktop.remove(message.id); historyDirty = true; continue
            }
            _ = playback.enqueue(message)
        }
    }
    @discardableResult
    private func saveHistory(force: Bool = false, now: Date = Date()) -> Bool {
        guard live else { return true }
        // A previous account may have queued retention cleanup without a dirty
        // snapshot. Drain it before any account switch, reconnect or quit.
        if force { historyWriter.sync {} }
        guard let archive, var snapshot = archiveSnapshot else { return true }
        // A synchronous flush at logout/quit follows any in-flight write. A complete
        // snapshot in this case also recovers a failure awaiting its main-thread reply.
        if activeSave != nil {
            guard force else { return true }
            historyDirty = true
        }
        guard historyDirty || progressDirty else { return true }
        guard force || now.timeIntervalSince(lastHistorySave) >= 5 else { return true }
        let full = historyDirty
        if full {
            snapshot.messages = retention.days > 0 ? messages : []
            snapshot.pending = retention.days > 0 ? pendingDesktop : []
            if retention.days == 0 { snapshot.checkpoints = [:]; snapshot.startedAt = now }
        }
        let value = snapshot, ticket = UUID()
        activeSave = ticket
        historyDirty = false; progressDirty = false; lastHistorySave = now
        let write: @Sendable () -> Bool = {
            do {
                if full { try archive.save(value) }
                else { try archive.saveCheckpoints(value.checkpoints) }
                return true
            } catch { return false }
        }
        if force {
            let success = historyWriter.sync(execute: write)
            finishSave(ticket, full: full, success: success)
            return success
        }
        historyWriter.async { [weak self] in
            let success = write()
            DispatchQueue.main.async { [weak self] in self?.finishSave(ticket, full: full, success: success) }
        }
        return true
    }
    private func finishSave(_ ticket: UUID, full: Bool, success: Bool) {
        guard activeSave == ticket else { return }
        activeSave = nil
        if success { historyError = nil }
        else {
            if full { historyDirty = true }
            progressDirty = true
            historyError = "消息暂时未能保存到这台 Mac，稍后将重试。请检查可用空间。"
        }
    }
    public func open(_ message: FeishuMessage) {
        guard let url = message.chatURL else { actionError = "缺少有效会话地址"; return }
        let id = message.id
        actionError = nil
        launchConversation(url) { [weak self] error in
            Task { @MainActor [weak self] in
                if let error { self?.actionError = error }
                else { self?.markViewed(id) }
            }
        }
    }
    private func queueAlert() {
        guard enabled, !isMuted, !playback.suspended, canAlert() else { return }
        pendingCount += 1
        guard pendingAlert == nil else { return }
        let wait = max(1, 12 - Date().timeIntervalSince(lastAlert))
        pendingAlert = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.pendingAlert = nil
            guard self.enabled, !self.isMuted, !self.playback.suspended, self.canAlert() else { self.pendingCount = 0; return }
            let count = self.pendingCount; self.pendingCount = 0
            self.lastAlert = Date()
            self.presentAlert(count: count)
        }
    }
    private func presentAlert(count: Int) {
        var activity = NookLiveActivity(id: "messages", priority: .high, lifetime: .transient(.seconds(8)),
                                        alert: .peek(.seconds(4)), accessibilityLabel: "飞书消息") {
            IslandCompactGlyph(symbol: "paperplane.fill")
        } compactTrailing: {
            IslandAlertLabel(count: count, expanded: false)
        } minimal: {
            IslandCompactGlyph(symbol: "paperplane.fill")
        }
        activity.setPeek {
            IslandAlertLabel(count: count, expanded: true)
        }
        // Keep the activity alive once opened so the timed alert cannot remove a reading view.
        activity.setExpanded {
            FeishuView(store:self).islandTextSize()
                .onAppear { self.activities?.end("messages", after: .seconds(3600)) }
                .onDisappear { self.activities?.end("messages") }
        }
        activities?.start(activity)
    }
    func loadDemo() {
        status = "演示模式 · 未连接网络"; account = "示例账号"
        for (i, kind, content, mentioned) in [(1, "group", "@_user_1 这版方案我看过了，请帮忙确认最终时间。", true), (2, "p2p", "资料已经整理好了，方便时看一下。", false), (3, "group", "今天的会议纪要已更新。", false)] {
            let demoText = i == 1 ? String(repeating: content + "\n", count: 20) : content
            let body = String(data: try! JSONSerialization.data(withJSONObject: ["text": demoText]), encoding: .utf8)!
            receive(FeishuMessage(raw: ["message_id": "demo\(i)", "create_time": String(Int(Date().timeIntervalSince1970 * 1000) - i * 60000), "msg_type": "text", "sender": ["sender_name": i == 2 ? "小林" : "项目同事"], "body": ["content": body], "mentions": mentioned ? [["id": "demo_me", "name": "佑哥", "key": "@_user_1"]] : []], chatID: "demo_chat_\(i)", chatName: i == 2 ? "小林" : "项目讨论群", chatKind: kind, ownID: "demo_me"))
        }
    }
}

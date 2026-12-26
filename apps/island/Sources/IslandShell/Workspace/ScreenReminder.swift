import AppKit
import AVFoundation
import Foundation

/// Optional on existing tasks: absence preserves the original island-only reminder.
struct ScreenReminderStyle: Codable, Equatable, Sendable {
    var materialID = "cat"
    var durationSeconds = 15
}

struct ScreenReminderMaterial: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    /// A generated basename under this workspace, never an arbitrary path or URL.
    var filename: String?
    var durationSeconds: Double
    var hasAlpha: Bool
    var bundledFilename: String?
    static let builtins = [
        Self(id:"cat",name:"猫咪走动",durationSeconds:11,hasAlpha:true,bundledFilename:"cat-walk.mov"),
        Self(id:"rick",name:"瑞克传送门",durationSeconds:10,hasAlpha:true,bundledFilename:"rick-portal.mov"),
        Self(id:"what-a-day",name:"KUN · What a Day",durationSeconds:60,hasAlpha:false,bundledFilename:"what-a-day.mp4"),
        Self(id:"gemini-greeting",name:"杰哥提醒",durationSeconds:10,hasAlpha:true,bundledFilename:"杰哥提醒.mov")
    ]
}

struct WorkScreenSchedule: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var title: String
    var fireAt: Date
    /// nil is a single countdown; repeating reminders advance from the actual check.
    var repeatMinutes: Int?
    var style = ScreenReminderStyle()
    var enabled = true
    var lastFiredAt: Date?
    /// nil preserves the pre-fusion screen reminder behavior.
    var lightOnly: Bool?
}

struct ScreenReminderRequest: Equatable, Sendable {
    var title: String
    var style: ScreenReminderStyle
    var material: ScreenReminderMaterial
    var videoURL: URL?
    var sound=false
    var isRest=false
}

enum ScreenReminderRules {
    static let actionHeight: CGFloat = 52
    static func controlsSize(in size: CGSize, isRest: Bool) -> CGSize {
        let width = max(1, min(isRest ? 680 : 520, size.width - 32))
        let stacked = isRest && width < 540
        return CGSize(width: width, height: 134 + (stacked ? actionHeight * 3 + 20 : actionHeight))
    }
    static func validate(_ style: ScreenReminderStyle, materials: [ScreenReminderMaterial]) throws {
        guard (2...120).contains(style.durationSeconds),
              let material=materials.first(where:{$0.id == style.materialID}),
              material.durationSeconds.isFinite, (0...120).contains(material.durationSeconds) else {
            throw WorkError.message("请选择可用提醒素材，显示时间设为2到120秒。")
        }
    }
    static func validate(title: String, firstFire: Date, repeatMinutes: Int?, now: Date = Date()) throws {
        guard !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, title.count <= 80,
              firstFire.timeIntervalSince1970.isFinite, abs(firstFire.timeIntervalSince(now)) <= 366*86400,
              repeatMinutes.map({ (1...10080).contains($0) }) ?? true else {
            throw WorkError.message("提醒名称最多80字；时间限一年内，循环间隔为1到10080分钟。")
        }
    }
    static func advance(_ schedule: inout WorkScreenSchedule, now: Date) {
        schedule.lastFiredAt = now
        if let minutes = schedule.repeatMinutes, (1...10080).contains(minutes) {
            // Wake/restart catches up once, never replays every missed interval.
            schedule.fireAt = now.addingTimeInterval(Double(minutes)*60)
        } else { schedule.enabled = false }
    }
    static func canDismiss(elapsed: TimeInterval) -> Bool { elapsed >= 3 }
    static func playbackSeconds(_ request: ScreenReminderRequest) -> TimeInterval {
        min(120,max(Double(request.style.durationSeconds),ceil(request.material.durationSeconds)+1))
    }
    static func visualFrame(in size: CGSize, hasAlpha: Bool, controlsHeight: CGFloat = 0) -> CGRect {
        let reserved = controlsHeight > 0 ? controlsHeight + 32 : 0
        let availableHeight = max(1,size.height-reserved)
        let factor: CGFloat = hasAlpha ? 0.72 : 0.48
        let width = max(1,min(size.width*factor,1100)), height = max(1,min(availableHeight*factor,720))
        return CGRect(x:(size.width-width)/2,y:reserved+(availableHeight-height)/2,width:width,height:height)
    }
}

enum ScreenReminderMedia {
    static let maximumBytes = 150_000_000
    static func bundledURL(_ id: String) -> URL? {
        guard let filename=ScreenReminderMaterial.builtins.first(where:{$0.id==id})?.bundledFilename else{return nil}
        if let url=Bundle.main.resourceURL?.appendingPathComponent("ScreenReminder").appendingPathComponent(filename), FileManager.default.fileExists(atPath:url.path) {return url}
        // Command-line checks use only the repository's explicitly bundled media.
        guard Bundle.main.bundleIdentifier != "local.zaizhi.feishu-island.preview" else{return nil}
        let source=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/ScreenReminder").appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath:source.path) ? source : nil
    }
    static func validateFile(_ url: URL) throws {
        let properties = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard url.isFileURL, properties.isRegularFile == true, properties.isSymbolicLink != true,
              ["mp4","mov","m4v"].contains(url.pathExtension.lowercased()),
              let size = properties.fileSize, size > 0, size <= maximumBytes else {
            throw WorkError.message("请选择150MB以内的普通MP4或MOV视频，不支持链接和替身。")
        }
    }
    static func inspect(_ url: URL) async throws -> (duration: Double, alpha: Bool) {
        try validateFile(url)
        let asset = AVURLAsset(url:url)
        guard let track = try await asset.loadTracks(withMediaType:.video).first else { throw WorkError.message("视频没有可播放画面。") }
        let duration = try await asset.load(.duration).seconds
        let size = try await track.load(.naturalSize)
        let characteristics = try await track.load(.mediaCharacteristics)
        guard duration.isFinite, duration > 0, duration <= 120, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0, size.width*size.height <= 16_000_000 else {
            throw WorkError.message("请选择120秒以内、1600万像素以内的视频。")
        }
        return (duration,characteristics.contains(.containsAlphaChannel))
    }
    static func ownedURL(_ material: ScreenReminderMaterial, root: URL) throws -> URL {
        guard let filename=material.filename, filename == URL(fileURLWithPath:filename).lastPathComponent,
              !filename.hasPrefix("."), !filename.contains("/"),
              UUID(uuidString:URL(fileURLWithPath:filename).deletingPathExtension().lastPathComponent) != nil else {
            throw WorkError.message("个人提醒素材记录无效，请重新导入。")
        }
        let url=root.appendingPathComponent("ScreenReminderMedia",isDirectory:true).appendingPathComponent(filename)
        try validateFile(url)
        return url
    }
}

/// Reuses the original reminder's AVPlayerLayer approach, while excluding its opaque
/// full-screen backdrop, key-window activation and event interception.
@MainActor final class ScreenReminderPresenter: NSObject {
    static let shared = ScreenReminderPresenter()
    private struct Entry {
        var id=UUID()
        var request:ScreenReminderRequest
        var screen:NSScreen?
        var testFrame:CGRect?
        var shouldPresent: () -> Bool
    }
    private var pending:[Entry]=[]
    private var current:Entry?
    private var resumeTimer:Timer?
    private var sleepObservers:[NSObjectProtocol]=[]
    private var sleeping=false
    private var deliveryPaused:Bool {sleeping || sessionIsLocked()}
    private(set) var deliveredTitles:[String]=[]
    var deliveryFailed:(ScreenReminderRequest,Error)->Void = {_,_ in}
    var pendingCount:Int {pending.count}
    private var windows: [NSPanel] = []
    private var player: AVPlayer?
    private var expiry: Timer?
    private var countdownTimer: Timer?
    private var automaticDismissAt: TimeInterval?
    private var countdownLabel: NSTextField?
    private(set) var remainingSeconds = 0
    private var dismissalWatchdog: DispatchWorkItem?
    private var interactionStarted: TimeInterval = 0
    private let uptime: () -> TimeInterval
    private var localEscape: Any?
    private var globalEscape: Any?
    private var lockObserver: NSObjectProtocol?
    private(set) var isPresenting = false
    private(set) var presentationCount = 0
    private(set) var lastPresentedAt: Date?
    var diagnostics: [String: Any] {
        ["isPresenting": isPresenting, "presentationCount": presentationCount, "pendingCount":pending.count, "remainingSeconds":remainingSeconds,
         "lastPresentedAt": lastPresentedAt.map { ISO8601DateFormatter().string(from:$0) } ?? "",
         "windows": windows.map { ["visible":$0.isVisible,"opaque":$0.isOpaque,"mousePassThrough":$0.ignoresMouseEvents,"canBecomeKey":$0.canBecomeKey,"width":$0.frame.width,"height":$0.frame.height,"x":$0.frame.minX,"y":$0.frame.minY] as [String:Any] }]
    }
    /// Tests construct and inspect real windows without ordering them on screen.
    let displaysWindows: Bool
    private let sessionIsLocked: () -> Bool
    init(displaysWindows: Bool = true, sessionIsLocked: @escaping () -> Bool = { ScreenReminderSession.isLocked }, uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.displaysWindows=displaysWindows; self.sessionIsLocked=sessionIsLocked; self.uptime=uptime; super.init()
        if displaysWindows {
            sleepObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main) {[weak self] _ in Task { @MainActor in self?.sleeping=true;self?.suspendForLock() }})
            sleepObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main) {[weak self] _ in Task { @MainActor in self?.sleeping=false;self?.resumePending() }})
        }
    }

    func present(_ request: ScreenReminderRequest, screen: NSScreen? = nil, testFrame: CGRect? = nil, shouldPresent: @escaping () -> Bool = { true }) throws {
        guard shouldPresent() else { return }
        guard !deliveryPaused else {throw WorkError.message("锁屏期间暂停冲屏提醒。")}
        try validateDelivery(request)
        let entry=Entry(request:request,screen:screen,testFrame:testFrame,shouldPresent:shouldPresent)
        if current != nil || !pending.isEmpty {
            guard pending.count < 32 else {throw WorkError.message("屏幕提醒较多，已改为岛内提示。")}
            pending.append(entry)
            return
        }
        try display(entry)
    }
    private func validateDelivery(_ request:ScreenReminderRequest) throws {
        guard let url=request.videoURL,url.isFileURL,FileManager.default.fileExists(atPath:url.path) else {throw WorkError.message("提醒视频不可用，请重新选择素材。")}
    }
    private func display(_ entry:Entry) throws {
        let request=entry.request,screen=entry.screen,testFrame=entry.testFrame
        try validateDelivery(request)
        guard !deliveryPaused else { throw WorkError.message("锁屏期间暂停冲屏提醒。") }
        guard !displaysWindows || testFrame == nil else { throw WorkError.message("屏幕检查坐标仅限离屏验证。") }
        guard let bounds = testFrame ?? (screen ?? NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main)?.visibleFrame else { throw WorkError.message("当前没有可用显示器。") }
        let panel=ScreenReminderPanel(contentRect:bounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title="一切在岛冲屏画面"
        panel.isReleasedWhenClosed=false; panel.level = .floating
        panel.backgroundColor = .clear; panel.isOpaque=false; panel.hasShadow=false
        panel.ignoresMouseEvents=true; panel.hidesOnDeactivate=false
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        let root=NSView(frame:CGRect(origin:.zero,size:bounds.size)); root.wantsLayer=true
        root.layer?.backgroundColor=NSColor.clear.cgColor; panel.contentView=root
        let controlsSize = ScreenReminderRules.controlsSize(in: bounds.size, isRest: request.isRest)
        let frame=ScreenReminderRules.visualFrame(in:bounds.size,hasAlpha:request.material.hasAlpha,controlsHeight:controlsSize.height)
        guard let url=request.videoURL else { throw WorkError.message("提醒视频不可用，请重新选择素材。") }
        let view=ScreenReminderVideoView(frame:frame), media=AVPlayer(url:url)
        media.isMuted = !request.sound; media.actionAtItemEnd = .pause; view.videoLayer.player=media
        root.addSubview(view); player=media
        if displaysWindows { media.play() }
        let close=ScreenReminderPanel(contentRect:CGRect(x:bounds.midX-controlsSize.width/2,y:bounds.minY+16,width:controlsSize.width,height:controlsSize.height),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        close.title="一切在岛冲屏关闭"
        close.isReleasedWhenClosed=false; close.level = .floating; close.isOpaque=false
        close.backgroundColor = .clear; close.hidesOnDeactivate=false
        close.collectionBehavior=panel.collectionBehavior
        let controls=NSView(frame:CGRect(origin:.zero,size:controlsSize));controls.wantsLayer=true
        controls.layer?.backgroundColor=NSColor(calibratedWhite:0.055,alpha:0.96).cgColor
        controls.layer?.cornerRadius=16;controls.layer?.borderWidth=1
        controls.layer?.borderColor=NSColor.white.withAlphaComponent(0.3).cgColor
        close.contentView=controls
        let caption=NSTextField(wrappingLabelWithString:request.title)
        caption.isSelectable=false;caption.alignment = .center;caption.maximumNumberOfLines=2
        caption.font = .systemFont(ofSize:22,weight:.semibold);caption.textColor = .white
        caption.frame=CGRect(x:16,y:controlsSize.height-70,width:controlsSize.width-32,height:54)
        controls.addSubview(caption)
        let countdown=NSTextField(labelWithString:"")
        countdown.alignment = .center;countdown.font = .monospacedDigitSystemFont(ofSize:20,weight:.semibold)
        countdown.textColor = .white;countdown.frame=CGRect(x:16,y:controlsSize.height-106,width:controlsSize.width-32,height:26)
        countdown.setAccessibilityIdentifier("screen.reminder.countdown")
        controls.addSubview(countdown);countdownLabel=countdown
        let actions: [(String,Selector,String)] = request.isRest
            ? [("开始休息",#selector(restDone),"restDone"),("10分钟后提醒",#selector(restLater),"restLater"),("跳过本次",#selector(dismiss),"dismiss")]
            : [("关闭提醒 ×",#selector(dismiss),"dismiss")]
        let stacked=request.isRest && controlsSize.width<540
        for (index,action) in actions.enumerated() {
            let primary=index==0
            let button=ScreenReminderActionButton(title:action.0,target:self,action:action.1)
            button.isBordered=false;button.controlSize = .large;button.wantsLayer=true
            button.font = .systemFont(ofSize:20,weight:.semibold)
            button.attributedTitle=NSAttributedString(string:action.0,attributes:[.font:button.font!,.foregroundColor:primary ? NSColor.black:NSColor.white])
            button.layer?.backgroundColor=(primary ? NSColor.white:NSColor(calibratedWhite:0.18,alpha:1)).cgColor
            button.layer?.cornerRadius=11;button.layer?.borderWidth=1
            button.layer?.borderColor=NSColor.white.withAlphaComponent(primary ? 1:0.45).cgColor
            let width=stacked ? controlsSize.width-32:(controlsSize.width-32-CGFloat(actions.count-1)*12)/CGFloat(actions.count)
            let x=stacked ? 16:16+CGFloat(index)*(width+12)
            let y=stacked ? 16+CGFloat(actions.count-1-index)*62:16
            button.frame=CGRect(x:x,y:y,width:width,height:ScreenReminderRules.actionHeight)
            button.setAccessibilityLabel(action.0);button.setAccessibilityIdentifier("screen.reminder."+action.2)
            controls.addSubview(button)
        }
        windows=[panel,close];current=entry
        interactionStarted=uptime()
        automaticDismissAt=interactionStarted+ScreenReminderRules.playbackSeconds(request)
        refreshCountdown()
        deliveredTitles.append(request.title)
        if deliveredTitles.count>64 {deliveredTitles.removeFirst()}
        if displaysWindows {
            panel.orderFrontRegardless(); close.orderFrontRegardless(); isPresenting=true
            presentationCount += 1; lastPresentedAt=Date()
            countdownTimer=Timer(timeInterval:0.2,repeats:true) { [weak self] _ in Task { @MainActor in self?.refreshCountdown() } }
            if let countdownTimer { RunLoop.main.add(countdownTimer,forMode:.common) }
            expiry=Timer.scheduledTimer(withTimeInterval:ScreenReminderRules.playbackSeconds(request),repeats:false) { [weak self] _ in Task { @MainActor in guard self?.current?.id == entry.id else{return};self?.dismiss() } }
            if let expiry { RunLoop.main.add(expiry,forMode:.common) }
            let watchdog=DispatchWorkItem { [weak self] in guard self?.current?.id == entry.id else{return};self?.dismiss() }
            dismissalWatchdog=watchdog
            DispatchQueue.main.asyncAfter(deadline:.now()+ScreenReminderRules.playbackSeconds(request)+1,execute:watchdog)
            localEscape=NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.flagsChanged,.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] event in
                guard let self, self.current?.id == entry.id else { return event }
                return self.handleLocalDismissalEvent(event)
            }
            // Global key monitoring may be unavailable without system permission. The
            // visible close control and bounded timeout do not depend on that permission.
            globalEscape=NSEvent.addGlobalMonitorForEvents(matching:[.keyDown,.flagsChanged,.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] event in
                Task { @MainActor in
                    guard let self, self.current?.id == entry.id, ScreenReminderRules.canDismiss(elapsed:ProcessInfo.processInfo.systemUptime-self.interactionStarted) else { return }; self.dismiss()
                }
            }
            lockObserver=DistributedNotificationCenter.default().addObserver(forName:NSNotification.Name("com.apple.screenIsLocked"),object:nil,queue:.main) { [weak self] _ in Task { @MainActor in self?.suspendForLock() } }
        }
    }
    @objc private func restDone(){WorkspaceStore.shared.changeRest{$0.restart(now:Date())};dismiss()}
    @objc private func restLater(){WorkspaceStore.shared.postponeRest()}
    var verificationWindows: [NSPanel] { windows }
    func handleLocalDismissalEvent(_ event: NSEvent) -> NSEvent? {
        guard current != nil, ScreenReminderRules.canDismiss(elapsed:uptime()-interactionStarted) else { return event }
        if event.window === windows.last { return event }
        let pointer = event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown
        dismiss()
        // Closing the reminder must not consume a click intended for another
        // island control or message. Keyboard dismissal retains its old behavior.
        return pointer ? event : nil
    }
    func refreshCountdown() {
        if let current, !current.shouldPresent() { dismiss(); return }
        guard let automaticDismissAt else { return }
        remainingSeconds=max(0,Int(ceil(automaticDismissAt-uptime())))
        let label=remainingSeconds>0 ? "\(remainingSeconds) 秒后自动关闭":"即将自动关闭"
        if countdownLabel?.stringValue != label { countdownLabel?.stringValue=label }
    }
    @objc func dismiss() {
        clearCurrent()
        showNext()
    }
    func dismissAll() {
        pending=[];resumeTimer?.invalidate();resumeTimer=nil;clearCurrent()
    }
    func suspendForLock() {
        if let current {pending.insert(current,at:0)}
        clearCurrent()
        guard resumeTimer == nil, !pending.isEmpty else{return}
        resumeTimer=Timer.scheduledTimer(withTimeInterval:1,repeats:true) {[weak self] _ in
            Task { @MainActor in
                guard let self,!self.deliveryPaused else{return}
                self.resumeTimer?.invalidate();self.resumeTimer=nil;self.showNext()
            }
        }
        if let resumeTimer {RunLoop.main.add(resumeTimer,forMode:.common)}
    }
    func resumePending() {
        guard !deliveryPaused,current == nil else{return}
        resumeTimer?.invalidate();resumeTimer=nil;showNext()
    }
    private func showNext() {
        guard current == nil else{return}
        guard !deliveryPaused else {suspendForLock();return}
        while !pending.isEmpty {
            let entry=pending.removeFirst()
            guard entry.shouldPresent() else { continue }
            do {try display(entry);return} catch {deliveryFailed(entry.request,error)}
        }
    }
    func removeMaterial(_ id:String) {
        pending.removeAll{$0.request.material.id==id}
        if current?.request.material.id==id {dismiss()}
    }
    private func clearCurrent() {
        current=nil
        expiry?.invalidate(); expiry=nil; dismissalWatchdog?.cancel(); dismissalWatchdog=nil
        countdownTimer?.invalidate();countdownTimer=nil;automaticDismissAt=nil;countdownLabel=nil;remainingSeconds=0
        player?.pause(); player=nil
        if let localEscape { NSEvent.removeMonitor(localEscape) }; localEscape=nil
        if let globalEscape { NSEvent.removeMonitor(globalEscape) }; globalEscape=nil
        if let lockObserver { DistributedNotificationCenter.default().removeObserver(lockObserver) }; lockObserver=nil
        windows.forEach{$0.orderOut(nil)}; windows=[]; isPresenting=false
    }
}

final class ScreenReminderPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
final class ScreenReminderActionButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
final class ScreenReminderVideoView: NSView {
    let videoLayer=AVPlayerLayer()
    override init(frame: NSRect) {
        super.init(frame:frame); wantsLayer=true; layer?.backgroundColor=NSColor.clear.cgColor
        videoLayer.backgroundColor=NSColor.clear.cgColor; videoLayer.videoGravity = .resizeAspect
        layer?.addSublayer(videoLayer)
    }
    required init?(coder:NSCoder) { nil }
    override func layout() { super.layout(); videoLayer.frame=bounds }
}
enum ScreenReminderSession {
    private static let lock = NSLock()
    private static var cachedLocked: Bool?
    private static func readSystemLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
        return session["CGSSessionScreenIsLocked"] as? Bool == true
    }
    private static let installObserversOnce: Void = {
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: nil) { _ in
            lock.lock(); cachedLocked = true; lock.unlock()
        }
        distributed.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: nil) { _ in
            lock.lock(); cachedLocked = false; lock.unlock()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let refresh: @Sendable (Notification) -> Void = { _ in
            let current = readSystemLocked()
            lock.lock(); cachedLocked = current; lock.unlock()
        }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil, using: refresh)
        workspace.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: nil, using: refresh)
        workspace.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: nil, using: refresh)
    }()
    static var isLocked: Bool {
        _ = installObserversOnce
        lock.lock()
        if let cachedLocked {
            lock.unlock()
            return cachedLocked
        }
        lock.unlock()
        let current = readSystemLocked()
        lock.lock()
        let resolved: Bool
        if let updated = cachedLocked {
            resolved = updated
        } else {
            cachedLocked = current
            resolved = current
        }
        lock.unlock()
        return resolved
    }
}

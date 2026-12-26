import AppKit
import Carbon
import SwiftUI
import NookApp

private final class HubPingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class PromptMenuPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class PromptWheelOverlayModel: ObservableObject {
    @Published var categories: [PromptCategory] = []
    @Published var promptSlotModes: [Int: PromptSlotMode] = [:]
    @Published var showPromptTrigger = true
    @Published var menuOpen = false
    @Published var menuEdge: PromptSubmenuEdge = .right
    @Published var activeCategoryID: String?
    @Published var activePromptID: String?
    @Published var promptTriggerHovered = false
    @Published var copiedToastTitle: String?
    @Published var shortcutHeld = false
    @Published var hoverCopyEnabled = false
    @Published var hoverCopyProgress: Double = 0
    var frames = PromptMenuFrames()
}

@MainActor
private struct HubPingWheelHost: View {
    let destinations: [HubPingDestination]
    @ObservedObject var gesture: HubPingGesture
    @ObservedObject var overlay: PromptWheelOverlayModel
    var activate: (HubPingDestination) -> Bool
    var cancel: () -> Void
    var onPromptTriggerTap: () -> Void
    var onPromptSlotTap: (Int) -> Void

    var body: some View {
        HubPingWheel(
            destinations: destinations,
            gesture: gesture,
            activate: activate,
            cancel: cancel,
            promptSlotModes: overlay.promptSlotModes,
            promptCategories: overlay.categories,
            showPromptTrigger: overlay.showPromptTrigger,
            promptMenuOpen: overlay.menuOpen,
            promptMenuEdge: overlay.menuEdge,
            promptTriggerHovered: overlay.promptTriggerHovered,
            copiedToastTitle: overlay.copiedToastTitle,
            onPromptTriggerTap: onPromptTriggerTap,
            onPromptSlotTap: onPromptSlotTap
        )
        .preferredColorScheme(.dark)
    }
}

@MainActor
private struct PromptLayeredMenuHost: View {
    @ObservedObject var overlay: PromptWheelOverlayModel
    var onSelectCategory: (String) -> Void
    var onSelectPrompt: (PromptItem) -> Void
    var onOpenSettings: () -> Void

    var body: some View {
        PromptLayeredMenuView(
            categories: overlay.categories,
            activeCategoryID: overlay.activeCategoryID,
            activePromptID: overlay.activePromptID,
            edge: overlay.menuEdge,
            shortcutHeld: overlay.shortcutHeld,
            hoverCopyEnabled: overlay.hoverCopyEnabled,
            hoverCopyProgress: overlay.hoverCopyProgress,
            onSelectCategory: onSelectCategory,
            onSelectPrompt: onSelectPrompt,
            onOpenSettings: onOpenSettings,
            onFramesChanged: { overlay.frames = $0 }
        )
    }
}

/// One small, transient panel at the pointer (plus an optional adjacent prompt menu
/// panel while browsing prompts). No full-screen overlay or Agent actions.
@MainActor final class HubPingLauncher {
    static let shared=HubPingLauncher()
    private var hotkey:EventHotKeyRef?
    private var handler:EventHandlerRef?
    private var panel:NSPanel?
    private var promptPanel:NSPanel?
    private var outside:Any?
    private var keys:Any?
    private var localMovement: Any?
    private var globalMovement: Any?
    private var gesture: HubPingGesture?
    private var openDirection: ((Int) -> Bool)?
    private var presentationID = UUID()
    private var shortcutDown = false
    private var releaseWatcher: Timer?
    private var keyFallback: Any?
    private var lastPressTime = -Double.greatestFiniteMagnitude
    private var expiry:Task<Void,Never>?
    private var registeredHotkey: NookHotkey?
    private let overlay = PromptWheelOverlayModel()
    private var hoverState = PromptMenuHoverState()
    private var pendingCategoryTask: Task<Void, Never>?
    private var scheduledPendingCategoryID: String?
    private var hideMenuTask: Task<Void, Never>?
    private var hoverCopyTask: Task<Void, Never>?
    private var copyDismissTask: Task<Void, Never>?
    private var closingAfterCopy = false
    private var screenBounds = CGRect(x: 0, y: 0, width: 1024, height: 768)
    private var currentDestinations: [HubPingDestination] = []
    func start() {
        guard !IslandOnboardingPolicy.isNewUser else { return }
        let preview = IslandRuntime.isSkinPreview && (Bundle.main.bundleIdentifier == "local.youzi.island.skin-preview"
            || ProcessInfo.processInfo.arguments.contains("--shortcut-preview"))
        guard preview || (Bundle.main.bundleIdentifier == "local.zaizhi.feishu-island.preview" && !IslandRuntime.isSkinPreview) else { return }
        if handler == nil {
        var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let installed=InstallEventHandler(GetApplicationEventTarget(),{ _,event,_ in
            guard let event else {return OSStatus(eventNotHandledErr)}
            var id=EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)==noErr,
                  id.signature == OSType(0x49535047) else {return OSStatus(eventNotHandledErr)}
            let kind = GetEventKind(event)
            DispatchQueue.main.async {
                if kind == UInt32(kEventHotKeyPressed) { HubPingLauncher.shared.shortcutPressed() }
                else if kind == UInt32(kEventHotKeyReleased) { HubPingLauncher.shared.shortcutReleased() }
            }
            return noErr
        },2,&types,nil,&handler)
        guard installed == noErr else { UnifiedPlatformStore.shared.reportShortcutError(); return }
        }
        let store = UnifiedPlatformStore.shared
        store.registerHotkey = { [weak self] value in self?.register(value) ?? false }
        if hotkey == nil, !register(store.hotkey) { store.reportShortcutError() }
        if keyFallback == nil {
            // App-directed key events may bypass Carbon while a settings or
            // nonactivating window owns focus. Preserve the same press/release path.
            keyFallback = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                guard let self, let value = self.registeredHotkey, UInt32(event.keyCode) == value.keyCode else { return event }
                if event.type == .keyUp, self.shortcutDown { self.shortcutReleased(); return nil }
                guard event.type == .keyDown, HubShortcutInput.matches(event, value) else { return event }
                if !event.isARepeat { self.shortcutPressed() }
                return nil
            }
        }
    }
    private func register(_ value: NookHotkey) -> Bool {
        if registeredHotkey == value, hotkey != nil { return true }
        var candidate: EventHotKeyRef?
        guard RegisterEventHotKey(value.keyCode, value.carbonModifiers, EventHotKeyID(signature: OSType(0x49535047), id: 1), GetApplicationEventTarget(), 0, &candidate) == noErr else { return false }
        if let hotkey { UnregisterEventHotKey(hotkey) }
        hotkey = candidate; registeredHotkey = value
        return true
    }
    func suspendForRecording() { if let hotkey { UnregisterEventHotKey(hotkey) }; hotkey = nil; registeredHotkey = nil; shortcutDown = false; close() }
    func resumeAfterRecording() {
        guard handler != nil else { return }
        if !register(UnifiedPlatformStore.shared.hotkey) { UnifiedPlatformStore.shared.reportShortcutError() }
    }
    private func shortcutPressed() {
        let now = ProcessInfo.processInfo.systemUptime
        guard !shortcutDown, now - lastPressTime > 0.10 else { return }
        lastPressTime = now
        if panel?.isVisible == true { close(); return }
        show(shortcutHeld: true)
        shortcutDown = true
        // Carbon can miss key-up when a nonactivating panel becomes key or a
        // modifier is released first. Observe physical release while held only.
        let code = CGKeyCode(registeredHotkey?.keyCode ?? UnifiedPlatformStore.shared.hotkey.keyCode)
        releaseWatcher = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !CGEventSource.keyState(.combinedSessionState, key: code) { self.shortcutReleased() }
            }
        }
        RunLoop.main.add(releaseWatcher!, forMode: .common)
    }
    private func shortcutReleased() {
        guard shortcutDown else { return }
        shortcutDown = false; releaseWatcher?.invalidate(); releaseWatcher = nil
        overlay.shortcutHeld = false
        guard let panel, panel.isVisible, let gesture else { return }
        guard !closingAfterCopy else { return }
        if hoverState.isOpen {
            let promptStore = PromptCatalogStore.shared
            if promptStore.behavior.copyOnHotkeyRelease,
               let promptID = hoverState.activePromptID,
               let match = promptStore.prompt(id: promptID) {
                performPromptCopy(match.item)
                return
            }
            // Release on the trigger or category keeps the menu pinned for clicking
            // without permanently disabling wheel gestures if the menu is later collapsed.
            hoverState.isPinned = true
            gesture.suppressSwipe = true
            gesture.reset(at: pointInWheel(NSEvent.mouseLocation))
            return
        }
        apply(gesture.releaseShortcut(at: pointInWheel(NSEvent.mouseLocation), mouseButtonDown: NSEvent.pressedMouseButtons != 0))
    }
    func show(shortcutHeld: Bool = false) {
        guard !ScreenReminderSession.isLocked else {return}
        close()
        let launcher=UnifiedPlatformStore.shared,workspace=WorkspaceStore.shared,promptStore=PromptCatalogStore.shared
        let diameter: CGFloat = 400
        let p=panel ?? HubPingPanel(contentRect:.init(x:0,y:0,width:diameter,height:diameter),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isReleasedWhenClosed=false;p.isOpaque=false;p.backgroundColor = .clear;p.hasShadow=false
        p.hidesOnDeactivate = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 9)
        p.title = "中台快捷轮盘"
        p.setAccessibilityIdentifier("island.hubWheel")
        p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        p.acceptsMouseMovedEvents = true
        let pointer=NSEvent.mouseLocation
        let bounds=(NSScreen.screens.first{$0.frame.contains(pointer)} ?? NSScreen.main)?.visibleFrame ?? .init(x:0,y:0,width:1024,height:768)
        screenBounds = bounds
        p.setFrame(.init(x:min(max(pointer.x-diameter/2,bounds.minX+8),bounds.maxX-diameter-8),y:min(max(pointer.y-diameter/2,bounds.minY+8),bounds.maxY-diameter-8),width:diameter,height:diameter),display:false)
        panel = p
        let interaction = HubPingGesture(diameter: diameter, origin: pointInWheel(pointer), shortcutHeld: shortcutHeld)
        gesture = interaction
        let destinations = launcher.destinations(cards:workspace.hub.cards,selectedIDs:workspace.disk.selectedCards,applications:workspace.hub.applications ?? [])
        currentDestinations = destinations
        syncOverlayFromStore(promptStore, shortcutHeld: shortcutHeld)
        let session = presentationID
        openDirection = { [weak self] id in
            guard let self else { return false }
            if case .promptLibrary(let categoryID) = promptStore.slotMode(for: id) {
                self.openPromptMenu(categoryID: categoryID ?? promptStore.categories.first?.id, pinned: true)
                return false
            }
            guard let destination = destinations.first(where: { $0.id == id }) else { return false }
            return launcher.activate(destination)
        }
        p.contentView = NSHostingView(rootView: HubPingWheelHost(
            destinations: destinations,
            gesture: interaction,
            overlay: overlay,
            activate: { [weak self] destination in
                guard let self, self.presentationID == session, self.panel?.isVisible == true else { return false }
                if case .promptLibrary(let categoryID) = promptStore.slotMode(for: destination.id) {
                    self.openPromptMenu(categoryID: categoryID ?? promptStore.categories.first?.id, pinned: true)
                    return false
                }
                interaction.cancel()
                let opened = launcher.activate(destination)
                if opened { self.close() } else { interaction.reset(at: self.pointInWheel(NSEvent.mouseLocation)) }
                return opened
            },
            cancel: { [weak self] in
                guard self?.presentationID == session else { return }
                self?.close()
            },
            onPromptTriggerTap: { [weak self] in
                guard let self, self.presentationID == session else { return }
                if self.hoverState.isOpen && self.hoverState.isPinned {
                    self.collapsePromptMenu()
                } else {
                    self.openPromptMenu(categoryID: self.hoverState.activeCategoryID, pinned: true)
                }
            },
            onPromptSlotTap: { [weak self] index in
                guard let self, self.presentationID == session else { return }
                let categoryID: String?
                if case .promptLibrary(let bound) = promptStore.slotMode(for: index) {
                    categoryID = bound ?? promptStore.categories.first?.id
                } else {
                    categoryID = nil
                }
                self.openPromptMenu(categoryID: categoryID, pinned: true)
            }
        ))
        p.makeKeyAndOrderFront(nil)
        outside=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async { if self?.presentationID == session { self?.close() } }
        }
        keys=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, self.presentationID == session else { return event }
            if event.keyCode == 53 {
                DispatchQueue.main.async { if self.presentationID == session { self.close() } }
                return nil
            }
            if self.hoverState.isOpen, self.handleMenuKey(event.keyCode) {
                return nil
            }
            return event
        }
        let movement: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let track: (NSEvent) -> Void = { [weak self] _ in
            let point = NSEvent.mouseLocation, buttons = NSEvent.pressedMouseButtons
            DispatchQueue.main.async {
                guard let self, self.presentationID == session, self.panel?.isVisible == true else { return }
                self.handlePointerMove(screenPoint: point, mouseButtonDown: buttons != 0)
            }
        }
        localMovement = NSEvent.addLocalMonitorForEvents(matching: movement) { event in track(event); return event }
        globalMovement = NSEvent.addGlobalMonitorForEvents(matching: movement, handler: track)
        scheduleExpiry(seconds: 20)
    }
    private func syncOverlayFromStore(_ store: PromptCatalogStore, shortcutHeld: Bool) {
        var slotModes: [Int: PromptSlotMode] = [:]
        for index in 0..<8 {
            let mode = store.slotMode(for: index)
            if mode.isPromptLibrary { slotModes[index] = mode }
        }
        overlay.categories = store.categories
        overlay.promptSlotModes = slotModes
        overlay.showPromptTrigger = store.behavior.showDefaultTrigger
        overlay.hoverCopyEnabled = store.behavior.hoverCopyEnabled
        overlay.shortcutHeld = shortcutHeld
        overlay.menuOpen = false
        overlay.activeCategoryID = nil
        overlay.activePromptID = nil
        overlay.promptTriggerHovered = false
        overlay.copiedToastTitle = nil
        overlay.hoverCopyProgress = 0
        overlay.frames = PromptMenuFrames()
    }
    private func scheduleExpiry(seconds: TimeInterval) {
        expiry?.cancel()
        let session = presentationID
        expiry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, self.presentationID == session else { return }
            self.close()
        }
    }
    private func handlePointerMove(screenPoint: CGPoint, mouseButtonDown: Bool) {
        guard !closingAfterCopy, let wheelPanel = panel, let interaction = gesture else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let wheelPoint = pointInWheel(screenPoint)
        let promptStore = PromptCatalogStore.shared
        let overTrigger = overlay.showPromptTrigger && HubPingWheel.promptTriggerRect(diameter: interaction.diameter).insetBy(dx: -6, dy: -6).contains(wheelPoint)
        if overlay.promptTriggerHovered != overTrigger {
            overlay.promptTriggerHovered = overTrigger
        }
        let wheelSlice = interaction.pick(wheelPoint)
        let overPromptSlot: Int? = wheelSlice.flatMap { promptStore.slotMode(for: $0).isPromptLibrary ? $0 : nil }

        if overTrigger {
            hideMenuTask?.cancel(); hideMenuTask = nil
            cancelHoverCopy()
            if !hoverState.isOpen {
                openPromptMenu(categoryID: nil, pinned: false)
            } else {
                hoverState.lastInsideAt = now
                hoverState.hoverPrompt(nil, now: now)
                syncHoverToOverlay()
            }
            interaction.suppressSwipe = true
            return
        }

        if let slot = overPromptSlot, !(promptPanel?.isVisible == true && pointInMenu(screenPoint).map({ CGRect(origin: .zero, size: CGSize(width: PromptMenuLayout.totalWidth, height: PromptMenuLayout.panelHeight)).contains($0) }) == true) {
            hideMenuTask?.cancel(); hideMenuTask = nil
            cancelHoverCopy()
            let boundCategory: String?
            if case .promptLibrary(let id) = promptStore.slotMode(for: slot) {
                boundCategory = id ?? promptStore.categories.first?.id
            } else {
                boundCategory = nil
            }
            if !hoverState.isOpen {
                openPromptMenu(categoryID: boundCategory, pinned: false)
            } else {
                hoverState.lastInsideAt = now
                if let boundCategory, boundCategory != hoverState.activeCategoryID, !hoverState.isPinned {
                    hoverState.open(categoryID: boundCategory, pinned: false, edge: overlay.menuEdge, now: now)
                    syncHoverToOverlay()
                }
            }
            interaction.suppressSwipe = true
            _ = interaction.move(to: wheelPoint, mouseButtonDown: mouseButtonDown)
            return
        }

        if hoverState.isOpen, let menuPoint = pointInMenu(screenPoint), let promptPanel, promptPanel.isVisible {
            let panelBounds = CGRect(origin: .zero, size: promptPanel.frame.size)
            let insidePanel = panelBounds.insetBy(dx: -6, dy: -6).contains(menuPoint)
            if insidePanel {
                hideMenuTask?.cancel(); hideMenuTask = nil
                processMenuHover(at: menuPoint, now: now)
                return
            }
            let inBridge = isInBridgeCorridor(screenPoint: screenPoint, wheelFrame: wheelPanel.frame, menuFrame: promptPanel.frame)
            if hoverState.hoverOutsideMenu(inBridgeCorridor: inBridge, now: now) {
                collapsePromptMenu()
            } else if !inBridge && !hoverState.isPinned {
                scheduleMenuHideCheck()
            }
            if hoverState.isOpen {
                interaction.suppressSwipe = true
                return
            }
        }

        apply(interaction.move(to: wheelPoint, mouseButtonDown: mouseButtonDown))
    }
    private func isInBridgeCorridor(screenPoint: CGPoint, wheelFrame: CGRect, menuFrame: CGRect) -> Bool {
        let verticalBand = (min(wheelFrame.minY, menuFrame.minY) - 12)...(max(wheelFrame.maxY, menuFrame.maxY) + 12)
        guard verticalBand.contains(screenPoint.y) else { return false }
        switch overlay.menuEdge {
        case .right:
            let startX = wheelFrame.midX - 24
            let endX = menuFrame.minX + 16
            return screenPoint.x >= startX && screenPoint.x <= endX
        case .left:
            let startX = menuFrame.maxX - 16
            let endX = wheelFrame.midX + 24
            return screenPoint.x >= startX && screenPoint.x <= endX
        }
    }
    private func openPromptMenu(categoryID: String?, pinned: Bool) {
        guard let wheelPanel = panel, wheelPanel.isVisible else { return }
        let store = PromptCatalogStore.shared
        overlay.categories = store.categories
        overlay.hoverCopyEnabled = store.behavior.hoverCopyEnabled
        let placement = PromptMenuLayout.menuPanelFrame(wheelFrame: wheelPanel.frame, screenBounds: screenBounds)
        let mp = promptPanel ?? PromptMenuPanel(
            contentRect: placement.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        mp.isReleasedWhenClosed = false
        mp.isOpaque = false
        mp.backgroundColor = .clear
        mp.hasShadow = false
        mp.hidesOnDeactivate = false
        mp.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 9)
        mp.title = "提示词菜单"
        mp.setAccessibilityIdentifier("island.promptMenu")
        mp.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        mp.acceptsMouseMovedEvents = true
        mp.setFrame(placement.frame, display: false)
        let session = presentationID
        mp.contentView = NSHostingView(rootView: PromptLayeredMenuHost(
            overlay: overlay,
            onSelectCategory: { [weak self] id in
                guard let self, self.presentationID == session else { return }
                let now = ProcessInfo.processInfo.systemUptime
                self.hoverState.isPinned = true
                self.hoverState.open(categoryID: id, pinned: true, edge: self.overlay.menuEdge, now: now)
                self.syncHoverToOverlay()
            },
            onSelectPrompt: { [weak self] item in
                guard let self, self.presentationID == session else { return }
                self.performPromptCopy(item)
            },
            onOpenSettings: { [weak self] in
                guard let self, self.presentationID == session else { return }
                self.close()
                UnifiedSettingsWindow.shared.open(section: .prompts)
            }
        ))
        promptPanel = mp
        overlay.menuEdge = placement.edge
        overlay.frames = PromptMenuFrames()
        let now = ProcessInfo.processInfo.systemUptime
        hoverState.open(categoryID: categoryID, pinned: pinned, edge: placement.edge, now: now)
        gesture?.suppressSwipe = true
        syncHoverToOverlay()
        mp.orderFront(nil)
        scheduleExpiry(seconds: pinned ? 60 : 30)
    }
    private func collapsePromptMenu() {
        pendingCategoryTask?.cancel(); pendingCategoryTask = nil; scheduledPendingCategoryID = nil
        hideMenuTask?.cancel(); hideMenuTask = nil
        cancelHoverCopy()
        hoverState.close()
        overlay.menuOpen = false
        overlay.activeCategoryID = nil
        overlay.activePromptID = nil
        overlay.hoverCopyProgress = 0
        promptPanel?.orderOut(nil)
        promptPanel?.contentView = nil
        gesture?.suppressSwipe = false
        gesture?.reset(at: pointInWheel(NSEvent.mouseLocation))
    }
    private func processMenuHover(at point: CGPoint, now: TimeInterval) {
        let categories = overlay.categories
        let catIndex = categories.firstIndex { $0.id == hoverState.activeCategoryID }
        let activeCategory = catIndex.map { categories[$0] }
        let fallbackSubRect = activeCategory.map {
            PromptMenuLayout.submenuRect(
                activeCategoryIndex: catIndex,
                categoryCount: categories.count,
                promptCount: $0.prompts.count,
                edge: overlay.menuEdge
            )
        }
        let liveSubRect = overlay.frames.submenuPanel ?? fallbackSubRect
        let liveCatRect = overlay.frames.categoryPanel ?? PromptMenuLayout.categoryPanelRect(categoryCount: categories.count, edge: overlay.menuEdge)

        // 1. Check submenu prompt rows first (ignore header area so scrolled-off rows never match).
        if let activeCategory, let subRect = liveSubRect, subRect.contains(point) {
            let bodyMinY = subRect.minY + PromptMenuLayout.headerHeight
            var hitPrompt: PromptItem?
            if point.y >= bodyMinY {
                for (idx, item) in activeCategory.prompts.enumerated() {
                    let rowRect = overlay.frames.promptRows[item.id] ?? PromptMenuLayout.promptRowRect(index: idx, submenuRect: subRect)
                    if rowRect.contains(point) { hitPrompt = item; break }
                }
            }
            let prevPrompt = hoverState.activePromptID
            hoverState.hoverPrompt(hitPrompt?.id, now: now)
            if prevPrompt != hoverState.activePromptID {
                syncHoverToOverlay()
                scheduleHoverCopyIfNeeded(for: hitPrompt)
            }
            return
        }

        // 2. Check bridge gap between category list and submenu.
        if let subRect = liveSubRect,
           PromptMenuLayout.bridgeRect(categoryPanelRect: liveCatRect, submenuRect: subRect, edge: overlay.menuEdge).contains(point) {
            hoverState.hoverSubmenuBridge(now: now)
            cancelHoverCopy()
            syncHoverToOverlay()
            return
        }

        // 3. Check category rows (ignore header area so scrolled-off rows never match).
        if liveCatRect.contains(point) {
            cancelHoverCopy()
            let bodyMinY = liveCatRect.minY + PromptMenuLayout.headerHeight
            var hitCategory: PromptCategory?
            if point.y >= bodyMinY {
                for (idx, category) in categories.enumerated() {
                    let rowRect = overlay.frames.categoryRows[category.id] ?? PromptMenuLayout.categoryRowRect(index: idx, categoryCount: categories.count, edge: overlay.menuEdge)
                    if rowRect.contains(point) { hitCategory = category; break }
                }
            }
            if let hitCategory {
                let previousPending = hoverState.pendingCategoryID
                hoverState.hoverCategory(hitCategory.id, at: point, submenuRect: liveSubRect, now: now)
                syncHoverToOverlay()
                if let pending = hoverState.pendingCategoryID {
                    if pending != previousPending || pendingCategoryTask == nil || scheduledPendingCategoryID != pending {
                        schedulePendingCategoryCommit(for: pending)
                    }
                } else {
                    pendingCategoryTask?.cancel(); pendingCategoryTask = nil; scheduledPendingCategoryID = nil
                }
            } else {
                hoverState.lastInsideAt = now
            }
        }
    }
    private func schedulePendingCategoryCommit(for categoryID: String) {
        pendingCategoryTask?.cancel()
        scheduledPendingCategoryID = categoryID
        let session = presentationID
        let delay = hoverState.gracePeriod + 0.015
        pendingCategoryTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self, self.presentationID == session, self.hoverState.isOpen else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if self.hoverState.advance(now: now) {
                self.scheduledPendingCategoryID = nil
                self.pendingCategoryTask = nil
                self.syncHoverToOverlay()
            } else if self.hoverState.pendingCategoryID != nil {
                // Still inside triangle hold window; check once more after remaining hold.
                let remain = max(0.05, self.hoverState.maxTriangleHold - (now - (self.hoverState.triangleHoldSince ?? now)) + 0.02)
                do { try await Task.sleep(for: .seconds(remain)) } catch { return }
                guard self.presentationID == session, self.hoverState.isOpen else { return }
                self.scheduledPendingCategoryID = nil
                self.pendingCategoryTask = nil
                if self.hoverState.advance(now: ProcessInfo.processInfo.systemUptime) {
                    self.syncHoverToOverlay()
                }
            } else {
                self.scheduledPendingCategoryID = nil
                self.pendingCategoryTask = nil
            }
        }
    }
    private func scheduleMenuHideCheck() {
        guard hideMenuTask == nil else { return }
        let session = presentationID
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - (hoverState.lastInsideAt ?? now)
        let delay = max(0.04, hoverState.bridgeGracePeriod - elapsed + 0.02)
        hideMenuTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self, self.presentationID == session else { return }
            self.hideMenuTask = nil
            guard self.hoverState.isOpen, !self.hoverState.isPinned else { return }
            if self.hoverState.hoverOutsideMenu(inBridgeCorridor: false, now: ProcessInfo.processInfo.systemUptime) {
                self.collapsePromptMenu()
            } else {
                self.scheduleMenuHideCheck()
            }
        }
    }
    private func scheduleHoverCopyIfNeeded(for item: PromptItem?) {
        cancelHoverCopy()
        let store = PromptCatalogStore.shared
        guard store.behavior.hoverCopyEnabled, let item, !closingAfterCopy else { return }
        let delay = store.behavior.clampedHoverCopyDelay
        let started = ProcessInfo.processInfo.systemUptime
        let session = presentationID
        let targetID = item.id
        hoverCopyTask = Task { @MainActor [weak self] in
            while true {
                do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
                guard let self, self.presentationID == session, !self.closingAfterCopy,
                      self.hoverState.isOpen, self.hoverState.activePromptID == targetID else { return }
                let progress = self.hoverState.hoverCopyProgress(now: ProcessInfo.processInfo.systemUptime, delay: delay)
                self.overlay.hoverCopyProgress = progress
                if progress >= 1 || (ProcessInfo.processInfo.systemUptime - started) >= delay {
                    self.performPromptCopy(item)
                    return
                }
            }
        }
    }
    private func cancelHoverCopy() {
        hoverCopyTask?.cancel(); hoverCopyTask = nil
        overlay.hoverCopyProgress = 0
    }
    private func performPromptCopy(_ item: PromptItem) {
        guard !closingAfterCopy else { return }
        let store = PromptCatalogStore.shared
        guard store.copyPrompt(item) else { return }
        cancelHoverCopy()
        pendingCategoryTask?.cancel(); pendingCategoryTask = nil; scheduledPendingCategoryID = nil
        hideMenuTask?.cancel(); hideMenuTask = nil
        if UnifiedPlatformStore.shared.preferences.soundEnabled {
            UnifiedPlatformStore.shared.playSound()
        }
        overlay.copiedToastTitle = item.title
        let session = presentationID
        if store.behavior.closeAfterCopy {
            closingAfterCopy = true
            promptPanel?.orderOut(nil)
            hoverState.close()
            overlay.menuOpen = false
            gesture?.cancel()
            let wait = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                ? min(store.behavior.clampedToastDuration, 0.45)
                : store.behavior.clampedToastDuration
            copyDismissTask?.cancel()
            copyDismissTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                guard let self, self.presentationID == session else { return }
                self.close()
            }
        } else {
            copyDismissTask?.cancel()
            copyDismissTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
                guard let self, self.presentationID == session else { return }
                self.overlay.copiedToastTitle = nil
            }
        }
    }
    private func handleMenuKey(_ keyCode: UInt16) -> Bool {
        let categories = overlay.categories
        guard !categories.isEmpty else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        switch keyCode {
        case 125, 126: // Down / Up
            let step = keyCode == 125 ? 1 : -1
            if let promptID = hoverState.activePromptID,
               let cat = categories.first(where: { $0.id == hoverState.activeCategoryID }),
               !cat.prompts.isEmpty {
                let idx = cat.prompts.firstIndex(where: { $0.id == promptID }) ?? 0
                let nextIdx = (idx + step + cat.prompts.count) % cat.prompts.count
                hoverState.hoverPrompt(cat.prompts[nextIdx].id, now: now)
                syncHoverToOverlay()
                return true
            }
            let currentIdx = categories.firstIndex(where: { $0.id == hoverState.activeCategoryID }) ?? (step > 0 ? -1 : 0)
            let nextIdx = (currentIdx + step + categories.count) % categories.count
            hoverState.open(categoryID: categories[nextIdx].id, pinned: true, edge: overlay.menuEdge, now: now)
            syncHoverToOverlay()
            return true
        case 124, 123: // Right / Left
            let entering = (overlay.menuEdge == .right && keyCode == 124) || (overlay.menuEdge == .left && keyCode == 123)
            if entering {
                let cat = categories.first(where: { $0.id == hoverState.activeCategoryID }) ?? categories[0]
                hoverState.open(categoryID: cat.id, pinned: true, edge: overlay.menuEdge, now: now)
                if let first = cat.prompts.first { hoverState.hoverPrompt(first.id, now: now) }
                syncHoverToOverlay()
            } else {
                hoverState.hoverPrompt(nil, now: now)
                syncHoverToOverlay()
            }
            return true
        case 36, 76: // Return / Enter
            if let promptID = hoverState.activePromptID,
               let match = PromptCatalogStore.shared.prompt(id: promptID) {
                performPromptCopy(match.item)
                return true
            }
            return false
        default:
            return false
        }
    }
    private func syncHoverToOverlay() {
        overlay.menuOpen = hoverState.isOpen
        overlay.activeCategoryID = hoverState.activeCategoryID
        overlay.activePromptID = hoverState.activePromptID
    }
    private func pointInWheel(_ point: CGPoint) -> CGPoint {
        guard let panel else { return .zero }
        return CGPoint(x: point.x - panel.frame.minX, y: panel.frame.maxY - point.y)
    }
    private func pointInMenu(_ point: CGPoint) -> CGPoint? {
        guard let promptPanel, promptPanel.isVisible else { return nil }
        return CGPoint(x: point.x - promptPanel.frame.minX, y: promptPanel.frame.maxY - point.y)
    }
    private func apply(_ action: HubPingGesture.Action?) {
        guard let action, panel?.isVisible == true else { return }
        guard !ScreenReminderSession.isLocked else { close(); return }
        switch action {
        case .cancel: close()
        case .open(let direction):
            if openDirection?(direction) == true { close() }
            else { gesture?.reset(at: pointInWheel(NSEvent.mouseLocation)) }
        }
    }
    func close() {
        shortcutDown = false; releaseWatcher?.invalidate(); releaseWatcher = nil
        closingAfterCopy = false
        presentationID = UUID()
        gesture?.cancel(); gesture = nil; openDirection = nil
        pendingCategoryTask?.cancel(); pendingCategoryTask = nil; scheduledPendingCategoryID = nil
        hideMenuTask?.cancel(); hideMenuTask = nil
        cancelHoverCopy()
        copyDismissTask?.cancel(); copyDismissTask = nil
        hoverState.close()
        overlay.menuOpen = false
        overlay.activeCategoryID = nil
        overlay.activePromptID = nil
        overlay.promptTriggerHovered = false
        overlay.copiedToastTitle = nil
        overlay.shortcutHeld = false
        overlay.hoverCopyProgress = 0
        expiry?.cancel();expiry=nil
        promptPanel?.orderOut(nil)
        promptPanel?.contentView = nil
        panel?.orderOut(nil)
        if let outside {NSEvent.removeMonitor(outside);self.outside=nil}
        if let keys {NSEvent.removeMonitor(keys);self.keys=nil}
        if let localMovement { NSEvent.removeMonitor(localMovement); self.localMovement = nil }
        if let globalMovement { NSEvent.removeMonitor(globalMovement); self.globalMovement = nil }
    }
}

@MainActor enum HubShortcutInput {
    static func matches(_ event: NSEvent, _ value: NookHotkey) -> Bool {
        guard UInt32(event.keyCode) == value.keyCode else { return false }
        var modifiers: UInt32 = 0
        if event.modifierFlags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if event.modifierFlags.contains(.option) { modifiers |= UInt32(optionKey) }
        if event.modifierFlags.contains(.control) { modifiers |= UInt32(controlKey) }
        if event.modifierFlags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        return modifiers == value.carbonModifiers
    }
}

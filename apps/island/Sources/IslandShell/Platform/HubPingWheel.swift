import AppKit
import CoreImage
import NookApp
import SwiftUI

/// Native port of LOLPingYourAI's eight-slice wheel. The interaction stays inside
/// a transparent circular panel, with mouse and shortcut gestures sharing geometry.
@MainActor
struct HubPingWheel: View {
    let destinations: [HubPingDestination]
    @ObservedObject var gesture: HubPingGesture
    var activate: (HubPingDestination) -> Bool
    var cancel: () -> Void = {}
    var promptSlotModes: [Int: PromptSlotMode] = [:]
    var promptCategories: [PromptCategory] = []
    var showPromptTrigger: Bool = true
    var promptMenuOpen: Bool = false
    var promptMenuEdge: PromptSubmenuEdge = .right
    var promptTriggerHovered: Bool = false
    var copiedToastTitle: String? = nil
    var onPromptTriggerTap: () -> Void = {}
    var onPromptSlotTap: (Int) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draggedSelection: Int?
    @State private var dragging = false
    @State private var cancelledGesture = false
    @State private var pulse: Int?
    @State private var pulseID = UUID()

    static let icons = ["pingwheel_retreatrender", "push", "omw", "all_in", "assist_me", "need_vision", "enemy_missing", "pingwheel_enemyvisionrender"]
    static let colors: [Color] = [.red, .green, .blue, .orange, .green, .green, .yellow, .pink]
    private var diameter: CGFloat { gesture.diameter }
    private var scale: CGFloat { diameter / 320 }
    private var hovered: Int? { dragging ? draggedSelection : gesture.selection }

    static func promptTriggerRect(diameter: CGFloat) -> CGRect {
        let scale = diameter / 320
        let width = 88 * scale
        let height = 24 * scale
        let centerY = diameter / 2 + 24 * scale
        return CGRect(x: diameter / 2 - width / 2, y: centerY - height / 2, width: width, height: height)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(Color(red: 0.14, green: 0.17, blue: 0.20).opacity(0.72))
                    .frame(width: 316 * scale, height: 316 * scale)
                ForEach(0..<8, id: \.self) { index in
                    let active = hovered == index
                    HubWheelSector(index: index, inner: 75 * scale, outer: 158 * scale)
                        .fill(active ? Color.white.opacity(0.19) : Color.clear)
                    HubWheelSector(index: index, inner: 75 * scale, outer: 158 * scale)
                        .stroke(Color(red: 0.69, green: 0.58, blue: 0.34).opacity(active ? 0.85 : 0.28), lineWidth: active ? 1.5 : 0.6)
                    icon(index)
                }
                Circle().fill(LinearGradient(colors: [Color(red: 0.13, green: 0.28, blue: 0.29), Color(red: 0.04, green: 0.10, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 146 * scale, height: 146 * scale)
                    .overlay(Circle().stroke(Color(red: 0.78, green: 0.67, blue: 0.43), lineWidth: 2.8))
                    .overlay(Circle().stroke(Color(red: 0.78, green: 0.67, blue: 0.43).opacity(0.65), lineWidth: 0.8).padding(6 * scale))
                VStack(spacing: showPromptTrigger ? 3 * scale : 5) {
                    VirxactMark().fill(.white)
                        .frame(width: (showPromptTrigger ? 34 : 48) * scale, height: (showPromptTrigger ? 34 : 48) * scale)
                        .offset(y: showPromptTrigger ? -12 * scale : 0)
                        .accessibilityLabel("虚实传媒")
                    if !showPromptTrigger {
                        Label(dragging ? "移回取消" : (gesture.shortcutHeld ? "松开打开" : "滑动 / 点击"), systemImage: "computermouse")
                            .font(.system(size: 9 * scale, weight: .semibold)).foregroundStyle(.white.opacity(0.55)).padding(.top, 6 * scale)
                    }
                }
                .opacity(copiedToastTitle == nil ? 1 : 0.14)
                .allowsHitTesting(false)
                if showPromptTrigger {
                    Text(hintText)
                        .font(.system(size: 8.5 * scale, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.58))
                        .offset(y: 48 * scale)
                        .opacity(copiedToastTitle == nil ? 1 : 0.14)
                        .allowsHitTesting(false)
                }
                if let pulse {
                    Circle().stroke(Self.colors[pulse].opacity(0.8), lineWidth: 2)
                        .frame(width: 288 * scale, height: 288 * scale)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.65).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !dragging { cancelledGesture = false }
                    dragging = true
                    if !cancelledGesture { draggedSelection = pick(value.location) }
                }
                .onEnded { value in
                    if showPromptTrigger, Self.promptTriggerRect(diameter: diameter).insetBy(dx: -4, dy: -4).contains(value.location) {
                        dragging = false; draggedSelection = nil; cancelledGesture = false
                        onPromptTriggerTap()
                        return
                    }
                    let choice = pick(value.location)
                    dragging = false; draggedSelection = nil
                    guard !cancelledGesture else { cancelledGesture = false; return }
                    if let choice {
                        if promptSlotModes[choice]?.isPromptLibrary == true {
                            onPromptSlotTap(choice)
                        } else if let destination = destinations.first(where: { $0.id == choice }) {
                            launch(destination)
                        }
                    } else if !promptMenuOpen {
                        cancel()
                    }
                })
            .overlay(alignment: .topLeading) {
                if showPromptTrigger && copiedToastTitle == nil {
                    let triggerRect = Self.promptTriggerRect(diameter: diameter)
                    Button(action: onPromptTriggerTap) {
                        promptTriggerBadge
                    }
                    .buttonStyle(.plain)
                    .frame(width: triggerRect.width, height: triggerRect.height)
                    .offset(x: triggerRect.minX, y: triggerRect.minY)
                    .accessibilityLabel("提示词库，悬停或点击展开分类")
                    .accessibilityIdentifier("island.platform.promptTrigger")
                }
            }
            .overlay(alignment: .center) {
                if let copiedToastTitle {
                    PromptCopiedToastView(title: copiedToastTitle, compact: true)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .onExitCommand { draggedSelection = nil; cancelledGesture = true; cancel() }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: promptTriggerHovered || promptMenuOpen)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("中台八方向快捷轮盘")
            .help("滑出目标方向的外圈打开；悬停或点击中心「提示词」展开分类提示词，选中即复制到剪贴板。")
            .accessibilityChildren {
                Button("关闭轮盘", action: cancel)
                if showPromptTrigger {
                    Button("打开提示词库", action: onPromptTriggerTap)
                }
                ForEach(destinations) { destination in
                    if promptSlotModes[destination.id]?.isPromptLibrary == true {
                        Button(slotTitle(destination.id, fallback: destination.title)) { onPromptSlotTap(destination.id) }
                    } else {
                        Button(destination.title) { launch(destination) }.disabled(!destination.available)
                    }
                }
            }
            .task(id: pulseID) {
                guard pulse != nil else { return }
                try? await Task.sleep(for: .milliseconds(520))
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { pulse = nil }
            }

        }
        .accessibilityIdentifier("island.platform.pingWheel")
    }

    private var hintText: String {
        if dragging { return "移回取消" }
        if promptMenuOpen {
            if gesture.shortcutHeld { return "松手复制" }
            return promptMenuEdge == .left ? "移入左侧选择" : "移入右侧选择"
        }
        if gesture.shortcutHeld { return "松开打开" }
        return "滑动 / 点击"
    }

    private var promptTriggerBadge: some View {
        let highlighted = promptTriggerHovered || promptMenuOpen
        return HStack(spacing: 4 * scale) {
            if promptMenuOpen && promptMenuEdge == .left {
                Image(systemName: "chevron.left")
                    .font(.system(size: 8.5 * scale, weight: .bold))
                    .foregroundStyle(PromptWheelPalette.teal)
            }
            Image(systemName: "sparkles")
                .font(.system(size: 9.5 * scale, weight: .semibold))
                .foregroundStyle(highlighted ? PromptWheelPalette.teal : PromptWheelPalette.goldBorder)
            Text("提示词")
                .font(.system(size: 10.5 * scale, weight: .semibold))
                .foregroundStyle(highlighted ? .white : .white.opacity(0.92))
            if !(promptMenuOpen && promptMenuEdge == .left) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5 * scale, weight: .bold))
                    .foregroundStyle(highlighted ? PromptWheelPalette.teal : PromptWheelPalette.goldBorder.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            Capsule()
                .fill(highlighted ? PromptWheelPalette.teal.opacity(0.24) : Color.white.opacity(0.09))
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    highlighted ? PromptWheelPalette.teal.opacity(0.75) : PromptWheelPalette.goldBorder.opacity(0.55),
                    lineWidth: highlighted ? 1.2 : 0.9
                )
        )
        .contentShape(Capsule())
    }

    private func slotTitle(_ index: Int, fallback: String) -> String {
        if case .promptLibrary(let catID) = promptSlotModes[index] {
            if let catID, let cat = promptCategories.first(where: { $0.id == catID }) {
                return cat.name
            }
            return "提示词库"
        }
        return fallback
    }

    private func pick(_ point: CGPoint) -> Int? {
        gesture.pick(point)
    }
    private func launch(_ destination: HubPingDestination) {
        guard destination.available, activate(destination) else { return }
        pulseID = UUID()
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.25)) { pulse = destination.id }
    }
    private func icon(_ index: Int) -> some View {
        let angle = (Double(index) * 45 - 90) * .pi / 180
        let destination = destinations.first { $0.id == index }
        let mode = promptSlotModes[index] ?? .web
        let isPrompt = mode.isPromptLibrary
        let active = hovered == index
        let title = slotTitle(index, fallback: destination?.title ?? "空位")
        let enabled = isPrompt || (destination?.available == true)
        return VStack(spacing: 4) {
            Group {
                if case .promptLibrary(let catID) = mode {
                    let symbol = catID.flatMap { id in promptCategories.first(where: { $0.id == id })?.symbol } ?? "sparkles"
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: symbol)
                            .resizable().scaledToFit()
                            .foregroundStyle(active ? PromptWheelPalette.teal : PromptWheelPalette.goldBorder)
                            .padding(3 * scale)
                        Circle().fill(PromptWheelPalette.teal).frame(width: 6 * scale, height: 6 * scale)
                            .offset(x: 2 * scale, y: -1 * scale)
                    }
                } else if let image = HubShortcutIcon.image(destination?.iconPNG) ?? HubPingAsset.image(Self.icons[index], gold: true) {
                    Image(nsImage: image).resizable().scaledToFit()
                } else { Image(systemName: "scope").resizable().scaledToFit() }
            }
            .frame(width: 29 * scale, height: 29 * scale)
            .shadow(color:.black.opacity(0.5),radius:1,y:1)
            .scaleEffect(active && !reduceMotion ? 1.12 : 1)
            Text(title).font(.system(size: 12 * scale, weight: .semibold))
                .foregroundStyle(.white.opacity(enabled ? 0.95 : 0.38))
                .lineLimit(2).multilineTextAlignment(.center).frame(width: 76 * scale, height: 30 * scale)
        }
        .frame(width: 78 * scale, height: 65 * scale)
        .opacity(enabled ? 1 : 0.44)
        .offset(x: CGFloat(cos(angle)) * 116 * scale, y: CGFloat(sin(angle)) * 116 * scale)
        .allowsHitTesting(false)
    }
}

private struct HubWheelSector: Shape {
    var index: Int
    var inner: CGFloat
    var outer: CGFloat
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let start = Angle.degrees(Double(index) * 45 - 112.5)
        let end = Angle.degrees(Double(index) * 45 - 67.5)
        var path = Path()
        path.move(to: CGPoint(x: center.x + inner * cos(start.radians), y: center.y + inner * sin(start.radians)))
        path.addLine(to: CGPoint(x: center.x + outer * cos(start.radians), y: center.y + outer * sin(start.radians)))
        path.addArc(center: center, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        path.addLine(to: CGPoint(x: center.x + inner * cos(end.radians), y: center.y + inner * sin(end.radians)))
        path.addArc(center: center, radius: inner, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

@MainActor
enum HubPingAsset {
    private static var images: [String: NSImage] = [:]
    private static let context = CIContext()
    static func image(_ name: String, gold: Bool = false) -> NSImage? {
        let key = name + (gold ? ":gold" : "")
        if let image = images[key] { return image }
        var candidates = [Bundle.main.resourceURL?.appendingPathComponent("LOLPing/\(name).png")].compactMap { $0 }
        if IslandRuntime.isSkinPreview {
            var root = URL(fileURLWithPath: #filePath)
            for _ in 0..<4 { root.deleteLastPathComponent() }
            candidates.append(root.appendingPathComponent("Resources/LOLPing/\(name).png"))
        }
        guard var image = candidates.lazy.compactMap({ NSImage(contentsOf: $0) }).first else { return nil }
        if gold, let source = image.cgImage(forProposedRect:nil,context:nil,hints:nil) {
            let tone = CIImage(cgImage:source)
                .applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:0,kCIInputBrightnessKey:0.08])
                .applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:1,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:0.87,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:0.53,w:0)])
            if let output = context.createCGImage(tone,from:tone.extent) { image = NSImage(cgImage:output,size:image.size) }
        }
        images[key] = image; return image
    }
}

/// Convenience composite view for offscreen snapshot verification of wheel + layered menus.
@MainActor
struct PromptWheelCompositeView: View {
    let destinations: [HubPingDestination]
    let gesture: HubPingGesture
    let categories: [PromptCategory]
    var promptSlotModes: [Int: PromptSlotMode] = [:]
    var activeCategoryID: String?
    var activePromptID: String?
    var showMenu: Bool = true
    var promptTriggerHovered: Bool = false
    var copiedToastTitle: String? = nil
    var shortcutHeld: Bool = false
    var hoverCopyEnabled: Bool = false
    var hoverCopyProgress: Double = 0

    var body: some View {
        HStack(alignment: .center, spacing: PromptMenuLayout.gap) {
            HubPingWheel(
                destinations: destinations,
                gesture: gesture,
                activate: { _ in true },
                promptSlotModes: promptSlotModes,
                promptCategories: categories,
                promptMenuOpen: showMenu,
                promptTriggerHovered: promptTriggerHovered,
                copiedToastTitle: copiedToastTitle
            )
            .frame(width: 400, height: 400)

            if showMenu {
                PromptLayeredMenuView(
                    categories: categories,
                    activeCategoryID: activeCategoryID,
                    activePromptID: activePromptID,
                    edge: .right,
                    shortcutHeld: shortcutHeld,
                    hoverCopyEnabled: hoverCopyEnabled,
                    hoverCopyProgress: hoverCopyProgress
                )
            }
        }
        .padding(16)
        .background(Color.clear)
        .preferredColorScheme(.dark)
    }
}

import AppKit
import Foundation

/// Pure local print-grade offscreen poster renderer (CoreGraphics / NSBitmapImageRep).
/// Full-bleed editorial typography, hairline rules, sculptural trend bars, and hand-drawn
/// concentric vector medallions. Never shows a window, never reads files, and never
/// renders prompts, paths, emails, API keys, or session IDs.
public enum UsagePosterRenderer {
    public static let defaultSize = CGSize(width: 900, height: 1260)

    private struct Palette {
        let background: NSColor
        let secondarySurface: NSColor
        let hairline: NSColor
        let hairlineStrong: NSColor
        let primaryText: NSColor
        let secondaryText: NSColor
        let tertiaryText: NSColor
        let barActive: NSColor
        let barMuted: NSColor
        let barPeak: NSColor
        let barTrack: NSColor
        let positive: NSColor
        let negative: NSColor
        let unpricedInk: NSColor
        let brandAccent: NSColor
        let sealBronze: NSColor
        let sealSilver: NSColor
        let sealGold: NSColor
        let sealLegend: NSColor
        let isEdition: Bool
        let isPaperLight: Bool
    }

    private static func palette(for theme: UsagePosterTheme) -> Palette {
        switch theme {
        case .obsidian:
            return Palette(
                background: NSColor(calibratedRed: 0.039, green: 0.039, blue: 0.043, alpha: 1),        // #0A0A0B
                secondarySurface: NSColor(calibratedWhite: 1.0, alpha: 0.035),
                hairline: NSColor(calibratedWhite: 1.0, alpha: 0.12),
                hairlineStrong: NSColor(calibratedWhite: 1.0, alpha: 0.26),
                primaryText: NSColor(calibratedRed: 0.96, green: 0.96, blue: 0.94, alpha: 1),
                secondaryText: NSColor(calibratedWhite: 0.68, alpha: 1),
                tertiaryText: NSColor(calibratedWhite: 0.44, alpha: 1),
                barActive: NSColor(calibratedRed: 0.90, green: 0.90, blue: 0.88, alpha: 0.86),
                barMuted: NSColor(calibratedWhite: 1.0, alpha: 0.22),
                barPeak: NSColor(calibratedWhite: 1.0, alpha: 1.0),
                barTrack: NSColor(calibratedWhite: 1.0, alpha: 0.07),
                positive: NSColor(calibratedRed: 0.42, green: 0.80, blue: 0.58, alpha: 1),
                negative: NSColor(calibratedRed: 0.90, green: 0.44, blue: 0.40, alpha: 1),
                unpricedInk: NSColor(calibratedRed: 0.86, green: 0.70, blue: 0.36, alpha: 1),
                brandAccent: NSColor(calibratedRed: 0.95, green: 0.95, blue: 0.93, alpha: 1),
                sealBronze: NSColor(calibratedRed: 0.74, green: 0.55, blue: 0.39, alpha: 1),
                sealSilver: NSColor(calibratedRed: 0.78, green: 0.81, blue: 0.85, alpha: 1),
                sealGold: NSColor(calibratedRed: 0.85, green: 0.72, blue: 0.46, alpha: 1),
                sealLegend: NSColor(calibratedRed: 0.92, green: 0.80, blue: 0.52, alpha: 1),
                isEdition: false,
                isPaperLight: false
            )
        case .minimalLight:
            return Palette(
                background: NSColor(calibratedRed: 0.969, green: 0.957, blue: 0.933, alpha: 1),       // #F7F4EE
                secondarySurface: NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.07, alpha: 0.03),
                hairline: NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.07, alpha: 0.14),
                hairlineStrong: NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.07, alpha: 0.32),
                primaryText: NSColor(calibratedRed: 0.078, green: 0.078, blue: 0.071, alpha: 1),      // #141412
                secondaryText: NSColor(calibratedRed: 0.34, green: 0.33, blue: 0.30, alpha: 1),
                tertiaryText: NSColor(calibratedRed: 0.52, green: 0.50, blue: 0.46, alpha: 1),
                barActive: NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.09, alpha: 0.88),
                barMuted: NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.09, alpha: 0.22),
                barPeak: NSColor(calibratedRed: 0.722, green: 0.231, blue: 0.157, alpha: 1),          // #B83B28 vermilion
                barTrack: NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.07, alpha: 0.065),
                positive: NSColor(calibratedRed: 0.12, green: 0.46, blue: 0.30, alpha: 1),
                negative: NSColor(calibratedRed: 0.722, green: 0.231, blue: 0.157, alpha: 1),
                unpricedInk: NSColor(calibratedRed: 0.65, green: 0.43, blue: 0.12, alpha: 1),
                brandAccent: NSColor(calibratedRed: 0.078, green: 0.078, blue: 0.071, alpha: 1),
                sealBronze: NSColor(calibratedRed: 0.48, green: 0.34, blue: 0.22, alpha: 1),
                sealSilver: NSColor(calibratedRed: 0.22, green: 0.22, blue: 0.20, alpha: 1),
                sealGold: NSColor(calibratedRed: 0.722, green: 0.231, blue: 0.157, alpha: 1),         // cinnabar seal
                sealLegend: NSColor(calibratedRed: 0.722, green: 0.231, blue: 0.157, alpha: 1),       // cinnabar legend
                isEdition: false,
                isPaperLight: true
            )
        case .edition:
            let gold = NSColor(calibratedRed: 0.831, green: 0.706, blue: 0.451, alpha: 1)             // #D4B473
            return Palette(
                background: NSColor(calibratedRed: 0.055, green: 0.047, blue: 0.035, alpha: 1),       // #0E0C09
                secondarySurface: gold.withAlphaComponent(0.04),
                hairline: gold.withAlphaComponent(0.20),
                hairlineStrong: gold.withAlphaComponent(0.42),
                primaryText: NSColor(calibratedRed: 0.96, green: 0.93, blue: 0.86, alpha: 1),
                secondaryText: NSColor(calibratedRed: 0.76, green: 0.71, blue: 0.62, alpha: 1),
                tertiaryText: NSColor(calibratedRed: 0.52, green: 0.48, blue: 0.40, alpha: 1),
                barActive: gold.withAlphaComponent(0.72),
                barMuted: gold.withAlphaComponent(0.22),
                barPeak: NSColor(calibratedRed: 0.95, green: 0.83, blue: 0.55, alpha: 1),
                barTrack: gold.withAlphaComponent(0.09),
                positive: NSColor(calibratedRed: 0.56, green: 0.80, blue: 0.58, alpha: 1),
                negative: NSColor(calibratedRed: 0.88, green: 0.46, blue: 0.36, alpha: 1),
                unpricedInk: gold,
                brandAccent: gold,
                sealBronze: NSColor(calibratedRed: 0.74, green: 0.54, blue: 0.36, alpha: 1),
                sealSilver: NSColor(calibratedRed: 0.80, green: 0.78, blue: 0.72, alpha: 1),
                sealGold: gold,
                sealLegend: NSColor(calibratedRed: 0.95, green: 0.82, blue: 0.50, alpha: 1),
                isEdition: true,
                isPaperLight: false
            )
        }
    }

    public static func renderPNG(
        payload: UsagePosterPayload,
        theme: UsagePosterTheme = .obsidian,
        scale: CGFloat = 2.0,
        size: CGSize = defaultSize,
        options: UsagePosterOptions = .init()
    ) -> Data? {
        guard size.width >= 360, size.height >= 480 else { return nil }
        let safeScale = max(1.0, min(3.0, scale))
        let pixelW = Int((size.width * safeScale).rounded())
        let pixelH = Int((size.height * safeScale).rounded())

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = size

        guard let baseContext = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let cg = baseContext.cgContext
        cg.saveGState()
        cg.translateBy(x: 0, y: size.height)
        cg.scaleBy(x: 1, y: -1)
        let flippedContext = NSGraphicsContext(cgContext: cg, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = flippedContext
        draw(payload: payload, theme: theme, options: options, size: size, in: cg)
        flippedContext.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        cg.restoreGState()

        return rep.representation(using: .png, properties: [:])
    }

    public static func renderImage(
        payload: UsagePosterPayload,
        theme: UsagePosterTheme = .obsidian,
        scale: CGFloat = 2.0,
        size: CGSize = defaultSize,
        options: UsagePosterOptions = .init()
    ) -> NSImage? {
        guard let pngData = renderPNG(payload: payload, theme: theme, scale: scale, size: size, options: options) else { return nil }
        let image = NSImage(data: pngData)
        image?.size = size
        return image
    }

    public static func savePNG(
        payload: UsagePosterPayload,
        theme: UsagePosterTheme = .obsidian,
        to url: URL,
        scale: CGFloat = 2.0,
        size: CGSize = defaultSize,
        options: UsagePosterOptions = .init()
    ) throws {
        guard let data = renderPNG(payload: payload, theme: theme, scale: scale, size: size, options: options) else {
            throw NSError(domain: "UsagePosterRenderer", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法生成海报 PNG 数据"])
        }
        try data.write(to: url, options: [.atomic])
    }

    @discardableResult
    public static func copyToPasteboard(
        payload: UsagePosterPayload,
        theme: UsagePosterTheme = .obsidian,
        scale: CGFloat = 2.0,
        size: CGSize = defaultSize,
        options: UsagePosterOptions = .init()
    ) -> Bool {
        guard let pngData = renderPNG(payload: payload, theme: theme, scale: scale, size: size, options: options) else { return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setData(pngData, forType: .png)
        if let image = NSImage(data: pngData), let tiff = image.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        return pb.writeObjects([item])
    }

    // MARK: - Editorial Poster Composition

    private static func draw(
        payload: UsagePosterPayload,
        theme: UsagePosterTheme,
        options: UsagePosterOptions,
        size: CGSize,
        in cg: CGContext
    ) {
        let p = palette(for: theme)
        let pad: CGFloat = 68
        let contentW = size.width - pad * 2

        // 1. Full-bleed paper/obsidian/edition background
        p.background.setFill()
        NSBezierPath(rect: CGRect(origin: .zero, size: size)).fill()

        // Delicate full-canvas subtle grain/depth only for edition & obsidian (zero ugly circle holes!)
        if p.isEdition {
            cg.saveGState()
            let gold = p.brandAccent
            let gradColors = [
                gold.withAlphaComponent(0.08).cgColor,
                gold.withAlphaComponent(0.0).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gradColors, locations: [0, 1]) {
                cg.drawRadialGradient(
                    grad,
                    startCenter: CGPoint(x: size.width * 0.5, y: 260),
                    startRadius: 0,
                    endCenter: CGPoint(x: size.width * 0.5, y: 260),
                    endRadius: 520,
                    options: []
                )
            }
            // Restrained double hairline commemorative border
            strokeRect(CGRect(x: 22, y: 22, width: size.width - 44, height: size.height - 44), color: gold.withAlphaComponent(0.30), width: 1.0, in: cg)
            strokeRect(CGRect(x: 29, y: 29, width: size.width - 58, height: size.height - 58), color: gold.withAlphaComponent(0.14), width: 0.75, in: cg)
            // Centered orbital ring motif behind hero masthead
            cg.setStrokeColor(gold.withAlphaComponent(0.09).cgColor)
            cg.setLineWidth(1.0)
            cg.addArc(center: CGPoint(x: size.width * 0.5, y: 255), radius: 196, startAngle: 0, endAngle: .pi * 2, clockwise: false)
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [3, 6])
            cg.setStrokeColor(gold.withAlphaComponent(0.07).cgColor)
            cg.addArc(center: CGPoint(x: size.width * 0.5, y: 255), radius: 214, startAngle: 0, endAngle: .pi * 2, clockwise: false)
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])
            cg.restoreGState()
        } else if !p.isPaperLight {
            // Very subtle top atmospheric falloff in obsidian
            cg.saveGState()
            let colors = [
                NSColor(calibratedWhite: 1.0, alpha: 0.045).cgColor,
                NSColor(calibratedWhite: 1.0, alpha: 0.0).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 420), options: [])
            }
            cg.restoreGState()
        }

        // Balance vertical rhythm seamlessly when badges are hidden
        let showingBadges = options.showBadges
        let heroBottomExtra: CGFloat = showingBadges ? 0 : 34
        let chartHeight: CGFloat = showingBadges ? 188 : 276
        let modelRowH: CGFloat = showingBadges ? 55 : 78

        // 2. Masthead (SINGLE Virxact broken double-arc ring anchor across entire poster)
        var y: CGFloat = 52
        drawVirxactRing(center: CGPoint(x: pad + 11, y: y + 9), radius: 10, color: p.brandAccent, in: cg)

        let brandText = p.isEdition ? "一切在岛  ·  算力纪念版" : "一切在岛  ·  TOKEN REPORT"
        drawTrackedText(
            brandText,
            at: CGPoint(x: pad + 32, y: y + 1),
            font: .systemFont(ofSize: 12.5, weight: .semibold),
            color: p.primaryText,
            tracking: 1.4
        )

        let periodRight = payload.isSyntheticPreview ? "\(payload.periodLabel)  ·  示例" : payload.periodLabel
        let rightFont = NSFont.systemFont(ofSize: 12, weight: .medium)
        let prW = measureText(periodRight, font: rightFont, tracking: 0.8).width
        drawTrackedText(
            periodRight,
            at: CGPoint(x: pad + contentW - prW, y: y + 2),
            font: rightFont,
            color: p.isEdition ? p.brandAccent : p.secondaryText,
            tracking: 0.8
        )

        y += 34
        drawRule(x: pad, y: y, width: contentW, color: p.hairlineStrong, thickness: 1.0, in: cg)
        y += 14

        // Editorial sub-line (date span left, optional custom subtitle right)
        let hasLegendary1B = payload.unlockedBadges.contains { $0.id == "daily_1b" && $0.isUnlocked }
        let defaultSubtitle = p.isEdition
            ? (hasLegendary1B ? "单日十亿成就纪念" : "本地算力档案 · 收藏版")
            : "\(payload.comparisonLabel)"
        let subtitle = options.customSubtitle ?? defaultSubtitle
        drawText(
            subtitle,
            in: CGRect(x: pad, y: y, width: contentW * 0.56, height: 18),
            font: .systemFont(ofSize: 12, weight: .regular),
            color: p.secondaryText,
            alignment: .left
        )
        let spanText = payload.dateRangeText
        let spanW = measureText(spanText, font: .monospacedDigitSystemFont(ofSize: 12, weight: .regular)).width
        drawText(
            spanText,
            at: CGPoint(x: pad + contentW - spanW, y: y),
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: p.tertiaryText
            ]
        )
        y += 38 + (heroBottomExtra * 0.4)

        // 3. Monumental Editorial Hero Number (NO rounded box!)
        let eyebrow = "总 TOKEN 消耗"
        drawTrackedText(eyebrow, at: CGPoint(x: pad, y: y), font: .systemFont(ofSize: 11.5, weight: .medium), color: p.tertiaryText, tracking: 2.0)

        // Delta inline on right aligned with eyebrow
        drawDeltaCallout(
            delta: payload.tokenDelta,
            numberStyle: payload.numberStyle,
            rightX: pad + contentW,
            y: y - 3,
            palette: p,
            in: cg
        )
        y += 24

        // Split formatted hero token string into huge light numeric + baseline-aligned unit
        let fullHero = TokenUsageFormatter.formatTokens(payload.totalTokens.total, style: payload.numberStyle)
        drawMonumentalHeroNumber(fullHero, x: pad - 3, y: y, maxWidth: contentW, palette: p)
        y += 112 + (heroBottomExtra * 0.6)

        // Subtle horizontal rule before naked metric ledger
        drawRule(x: pad, y: y, width: contentW, color: p.hairline, thickness: 1.0, in: cg)
        y += 18

        let dayCount = max(1, payload.dailySeries.count)
        let dailyAvg = payload.totalTokens.total / Int64(dayCount)
        let stats: [(String, String, NSColor)]
        if options.showUSD {
            stats = [
                ("估算价值", payload.cost.shortDisplayText, payload.cost.hasUnpricedModels ? p.unpricedInk : p.primaryText),
                ("缓存命中率", TokenUsageFormatter.formatPercent01(payload.totalTokens.cacheHitRate), p.primaryText),
                ("缓存已省", TokenUsageFormatter.formatUSD(payload.cost.cacheSavedUSD), p.positive),
                ("连续打卡", "\(payload.currentStreakDays) 天", p.primaryText)
            ]
        } else {
            stats = [
                ("周期日均", TokenUsageFormatter.formatTokens(dailyAvg, style: payload.numberStyle), p.primaryText),
                ("缓存命中率", TokenUsageFormatter.formatPercent01(payload.totalTokens.cacheHitRate), p.primaryText),
                ("连续打卡", "\(payload.currentStreakDays) 天", p.primaryText)
            ]
        }

        let colW = contentW / CGFloat(stats.count)
        for (idx, item) in stats.enumerated() {
            let cx = pad + CGFloat(idx) * colW
            if idx > 0 {
                drawVerticalRule(x: cx - 1, y: y + 2, height: 48, color: p.hairline, thickness: 0.75, in: cg)
            }
            let insetX = idx == 0 ? cx : cx + 22
            drawTrackedText(
                item.0,
                at: CGPoint(x: insetX, y: y),
                font: .systemFont(ofSize: 11, weight: .medium),
                color: p.tertiaryText,
                tracking: 1.0
            )
            drawText(
                item.1,
                in: CGRect(x: insetX, y: y + 20, width: colW - (idx == 0 ? 12 : 28), height: 32),
                font: .monospacedDigitSystemFont(ofSize: 22, weight: .medium),
                color: item.2,
                alignment: .left
            )
        }
        y += 58

        if options.showUSD && payload.cost.hasUnpricedModels {
            drawText(
                "注：含 \(payload.cost.unpricedModelCount) 个未定价模型，未按 $0 计入估算",
                at: CGPoint(x: pad, y: y - 4),
                attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .regular), .foregroundColor: p.unpricedInk]
            )
            y += 20
        } else {
            y += 10
        }

        drawRule(x: pad, y: y, width: contentW, color: p.hairline, thickness: 1.0, in: cg)
        y += 24

        // 4. Sculptural Vertical Cadence Chart (or graceful breakdown bar when < 2 days)
        drawTrendSection(
            payload: payload,
            x: pad,
            y: y,
            width: contentW,
            height: chartHeight,
            palette: p,
            in: cg
        )
        y += chartHeight + 28

        // 5. Borderless Hairline Leaderboard (Top 5)
        drawTrackedText(
            "模型分布",
            at: CGPoint(x: pad, y: y),
            font: .systemFont(ofSize: 12, weight: .semibold),
            color: p.primaryText,
            tracking: 1.6
        )
        let lbHeaderRight = options.showUSD ? "TOKEN  /  估算 USD" : "TOKEN  /  占比"
        let lbRW = measureText(lbHeaderRight, font: .systemFont(ofSize: 10.5, weight: .medium), tracking: 1.0).width
        drawTrackedText(
            lbHeaderRight,
            at: CGPoint(x: pad + contentW - lbRW, y: y + 1),
            font: .systemFont(ofSize: 10.5, weight: .medium),
            color: p.tertiaryText,
            tracking: 1.0
        )
        y += 24
        drawRule(x: pad, y: y, width: contentW, color: p.hairlineStrong, thickness: 1.0, in: cg)

        let topModels = Array(payload.topModels.prefix(5))
        if topModels.isEmpty {
            drawText(
                "当前周期暂无模型消耗记录",
                in: CGRect(x: pad, y: y + 20, width: contentW, height: 60),
                font: .systemFont(ofSize: 13.5, weight: .regular),
                color: p.tertiaryText,
                alignment: .center,
                verticalCenter: true
            )
            y += 120
        } else {
            for (idx, model) in topModels.enumerated() {
                drawLeaderboardRow(
                    index: idx + 1,
                    item: model,
                    numberStyle: payload.numberStyle,
                    showUSD: options.showUSD,
                    x: pad,
                    y: y,
                    width: contentW,
                    height: modelRowH,
                    palette: p,
                    in: cg
                )
                y += modelRowH
                drawRule(x: pad, y: y, width: contentW, color: p.hairline, thickness: 0.75, in: cg)
            }
        }

        // 6. Hand-Drawn Concentric Vector Seal / Medal Gallery
        if showingBadges {
            let footerRuleY = size.height - 80
            let sectionH: CGFloat = 178
            let available = max(sectionH, footerRuleY - y)
            let badgeY = min(footerRuleY - sectionH - 22, y + max(24, (available - sectionH) * 0.45))

            drawTrackedText(
                "成就印记",
                at: CGPoint(x: pad, y: badgeY),
                font: .systemFont(ofSize: 12, weight: .semibold),
                color: p.primaryText,
                tracking: 1.6
            )
            let countText = "已解锁 \(payload.unlockedAchievementCount) / \(payload.totalAchievementCount)"
            let ctW = measureText(countText, font: .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)).width
            drawText(
                countText,
                at: CGPoint(x: pad + contentW - ctW, y: badgeY),
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
                    .foregroundColor: p.tertiaryText
                ]
            )
            drawRule(x: pad, y: badgeY + 24, width: contentW, color: p.hairline, thickness: 0.75, in: cg)

            let badges = Array(payload.unlockedBadges.prefix(6))
            if badges.isEmpty {
                drawText(
                    "尚未解锁成就印记  ·  冲刺单日 100 万 Token",
                    in: CGRect(x: pad, y: badgeY + 46, width: contentW, height: 80),
                    font: .systemFont(ofSize: 13, weight: .regular),
                    color: p.tertiaryText,
                    alignment: .center,
                    verticalCenter: true
                )
            } else {
                let slotCount = max(badges.count, 1)
                let slotW = contentW / CGFloat(slotCount)
                let sealRadius: CGFloat = badges.count <= 4 ? 32 : 28
                let sealCenterY = badgeY + 76

                for (idx, badge) in badges.enumerated() {
                    let cx = pad + slotW * (CGFloat(idx) + 0.5)
                    let emphasize = (p.isEdition && badge.id == "daily_1b")
                    let r = emphasize ? sealRadius + 3 : sealRadius
                    drawVectorSeal(
                        badge: badge,
                        center: CGPoint(x: cx, y: sealCenterY),
                        radius: r,
                        emphasize: emphasize,
                        palette: p,
                        in: cg
                    )
                    let textTop = sealCenterY + sealRadius + 18
                    let titleRect = CGRect(x: cx - slotW * 0.46, y: textTop, width: slotW * 0.92, height: 18)
                    drawText(
                        badge.title,
                        in: titleRect,
                        font: .systemFont(ofSize: 12, weight: .semibold),
                        color: p.primaryText,
                        alignment: .center
                    )
                    let metaRect = CGRect(x: cx - slotW * 0.46, y: textTop + 18, width: slotW * 0.92, height: 15)
                    drawText(
                        "\(badge.rarity.label)  ·  \(badge.category.label)",
                        in: metaRect,
                        font: .systemFont(ofSize: 10.2, weight: .regular),
                        color: sealColor(badge.rarity, palette: p).withAlphaComponent(p.isPaperLight ? 0.92 : 0.85),
                        alignment: .center
                    )
                }
            }
        }

        // 7. Editorial Privacy Footer
        let footerY = size.height - 64
        drawRule(x: pad, y: footerY - 16, width: contentW, color: p.hairlineStrong, thickness: 0.75, in: cg)

        drawText(
            "仅含本地汇总统计，不含对话正文、路径、账号或密钥",
            at: CGPoint(x: pad, y: footerY),
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .regular),
                .foregroundColor: p.tertiaryText
            ]
        )

        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy/MM/dd HH:mm"
        let rightStamp = options.showUSD ? "参考估算  ·  \(df.string(from: payload.generatedAt))" : df.string(from: payload.generatedAt)
        let rsW = measureText(rightStamp, font: .monospacedDigitSystemFont(ofSize: 11, weight: .regular)).width
        drawText(
            rightStamp,
            at: CGPoint(x: pad + contentW - rsW, y: footerY),
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
                .foregroundColor: p.tertiaryText
            ]
        )
    }

    // MARK: - Component Painters

    private static func drawVirxactRing(center: CGPoint, radius: CGFloat, color: NSColor, in cg: CGContext) {
        cg.saveGState()
        cg.setStrokeColor(color.cgColor)
        cg.setLineCap(.round)
        // Upper outer broken arc
        cg.setLineWidth(1.6)
        cg.addArc(center: center, radius: radius, startAngle: -.pi * 0.88, endAngle: -.pi * 0.08, clockwise: false)
        cg.strokePath()
        // Lower outer broken arc
        cg.addArc(center: center, radius: radius, startAngle: .pi * 0.14, endAngle: .pi * 0.90, clockwise: false)
        cg.strokePath()
        // Inner counter arc
        cg.setLineWidth(1.0)
        cg.setStrokeColor(color.withAlphaComponent(0.55).cgColor)
        cg.addArc(center: center, radius: radius * 0.56, startAngle: .pi * 0.3, endAngle: .pi * 1.45, clockwise: false)
        cg.strokePath()
        cg.restoreGState()
    }

    private static func drawMonumentalHeroNumber(
        _ fullText: String,
        x: CGFloat,
        y: CGFloat,
        maxWidth: CGFloat,
        palette: Palette
    ) {
        // Split numeric prefix from unit suffix (e.g. "29.33" + " 亿", "1.52" + "B")
        let chars = Array(fullText)
        var splitIdx = chars.count
        for (i, ch) in chars.enumerated() {
            if !(ch.isNumber || ch == "." || ch == ",") {
                splitIdx = i
                break
            }
        }
        let numPart = String(chars[..<splitIdx]).trimmingCharacters(in: .whitespaces)
        let unitPart = String(chars[splitIdx...]).trimmingCharacters(in: .whitespaces)

        var numSize: CGFloat = 104
        var unitSize: CGFloat = 38
        while numSize > 56 {
            let nf = NSFont.monospacedDigitSystemFont(ofSize: numSize, weight: .light)
            let uf = NSFont.systemFont(ofSize: unitSize, weight: .regular)
            let totalW = measureText(numPart, font: nf).width + (unitPart.isEmpty ? 0 : measureText(" " + unitPart, font: uf).width)
            if totalW <= maxWidth { break }
            numSize -= 6
            unitSize = max(22, unitSize - 2)
        }

        let numFont = NSFont.monospacedDigitSystemFont(ofSize: numSize, weight: .light)
        let unitFont = NSFont.systemFont(ofSize: unitSize, weight: .regular)
        let numAttrs: [NSAttributedString.Key: Any] = [
            .font: numFont,
            .foregroundColor: palette.primaryText,
            .kern: -2.0
        ]
        (numPart as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: numAttrs)

        if !unitPart.isEmpty {
            let numW = (numPart as NSString).size(withAttributes: numAttrs).width
            // Exact typographic baseline alignment (descender is negative in AppKit)
            let baselineY = y + numFont.ascender
            let unitY = baselineY - unitFont.ascender
            let unitAttrs: [NSAttributedString.Key: Any] = [
                .font: unitFont,
                .foregroundColor: palette.isEdition ? palette.brandAccent : palette.secondaryText,
                .kern: 0.4
            ]
            (unitPart as NSString).draw(at: CGPoint(x: x + numW + 10, y: unitY), withAttributes: unitAttrs)
        }
    }

    private static func drawDeltaCallout(
        delta: UsageDelta,
        numberStyle: TokenNumberStyle,
        rightX: CGFloat,
        y: CGFloat,
        palette: Palette,
        in cg: CGContext
    ) {
        let color: NSColor
        let symbol: String
        switch delta.trend {
        case .up:
            color = palette.positive
            symbol = "▲"
        case .newStart:
            color = palette.positive
            symbol = "●"
        case .down:
            color = palette.negative
            symbol = "▼"
        case .flat:
            color = palette.tertiaryText
            symbol = "–"
        }

        let text = "\(symbol)  \(delta.formattedPercent)  ·  \(delta.formattedTokenDiff(style: numberStyle))"
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        let tw = measureText(text, font: font).width
        drawText(
            text,
            at: CGPoint(x: rightX - tw, y: y),
            attributes: [.font: font, .foregroundColor: color]
        )
        drawRule(x: rightX - tw, y: y + 20, width: tw, color: color.withAlphaComponent(0.35), thickness: 1.0, in: cg)
    }

    private static func drawTrendSection(
        payload: UsagePosterPayload,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat,
        palette: Palette,
        in cg: CGContext
    ) {
        drawTrackedText(
            "每日节奏",
            at: CGPoint(x: x, y: y),
            font: .systemFont(ofSize: 12, weight: .semibold),
            color: palette.primaryText,
            tracking: 1.6
        )

        if payload.dailySeries.count < 2 {
            // Single-day poster: graceful architectural stacked proportion strip of token parts
            let rightLabel = "分项构成"
            let rw = measureText(rightLabel, font: .systemFont(ofSize: 10.5, weight: .medium), tracking: 1.0).width
            drawTrackedText(rightLabel, at: CGPoint(x: x + width - rw, y: y + 1), font: .systemFont(ofSize: 10.5, weight: .medium), color: palette.tertiaryText, tracking: 1.0)

            let barY = y + 66
            let barH: CGFloat = 14
            let parts: [(String, Int64, NSColor)] = [
                ("输入", payload.totalTokens.input, palette.barPeak),
                ("缓存读取", payload.totalTokens.cacheRead, palette.barActive.withAlphaComponent(0.52)),
                ("缓存写入", payload.totalTokens.cacheWrite, palette.sealGold.withAlphaComponent(0.75)),
                ("输出", payload.totalTokens.output, palette.barMuted)
            ]
            let total = max(1, payload.totalTokens.total)
            var cursor = x
            palette.barTrack.setFill()
            NSBezierPath(rect: CGRect(x: x, y: barY, width: width, height: barH)).fill()
            for part in parts where part.1 > 0 {
                let segW = max(2, width * CGFloat(part.1) / CGFloat(total))
                part.2.setFill()
                NSBezierPath(rect: CGRect(x: cursor, y: barY, width: min(segW, x + width - cursor), height: barH)).fill()
                cursor += segW
            }

            let colW = width / CGFloat(parts.count)
            for (idx, part) in parts.enumerated() {
                let lx = x + CGFloat(idx) * colW
                part.2.setFill()
                NSBezierPath(rect: CGRect(x: lx, y: barY + 34, width: 8, height: 8)).fill()
                drawText(part.0, at: CGPoint(x: lx + 14, y: barY + 30), attributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .regular), .foregroundColor: palette.tertiaryText])
                drawText(
                    TokenUsageFormatter.formatTokens(part.1, style: payload.numberStyle),
                    at: CGPoint(x: lx + 14, y: barY + 48),
                    attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .medium), .foregroundColor: palette.primaryText]
                )
            }
            return
        }

        let bars = Array(payload.dailySeries.suffix(31))
        let peakVal = max(1, bars.map(\.tokens.total).max() ?? 1)
        let avgVal = Double(bars.reduce(Int64(0)) { $0 + $1.tokens.total }) / Double(max(1, bars.count))
        let peakTitle = payload.dailySeries.count > bars.count ? "近\(bars.count)日峰值" : "周期峰值"
        let peakLabel = "\(peakTitle) \(TokenUsageFormatter.formatTokens(peakVal, style: payload.numberStyle))"
        let pw = measureText(peakLabel, font: .monospacedDigitSystemFont(ofSize: 11, weight: .medium)).width
        drawText(
            peakLabel,
            at: CGPoint(x: x + width - pw, y: y + 1),
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: palette.barPeak]
        )

        let plotTop = y + 58
        let plotBottom = y + height - 24
        let plotH = max(60, plotBottom - plotTop)

        // Subtle horizontal guide lines (dashed)
        cg.saveGState()
        cg.setStrokeColor(palette.hairline.withAlphaComponent(0.55).cgColor)
        cg.setLineWidth(0.6)
        cg.setLineDash(phase: 0, lengths: [2, 4])
        for frac in [0.0, 0.5] {
            let gy = plotTop + plotH * CGFloat(frac)
            cg.move(to: CGPoint(x: x, y: gy))
            cg.addLine(to: CGPoint(x: x + width, y: gy))
            cg.strokePath()
        }
        cg.restoreGState()

        // Hatch reference band beneath average line on paper theme for print texture
        let avgRatio = CGFloat(min(1, max(0, avgVal / Double(peakVal))))
        let avgY = plotBottom - plotH * avgRatio
        if palette.isPaperLight && avgVal > 0 {
            drawDiagonalHatch(
                in: CGRect(x: x, y: avgY, width: width, height: plotBottom - avgY),
                color: palette.hairline.withAlphaComponent(0.42),
                spacing: 8,
                cg: cg
            )
        }

        // Sculptural slender vertical bars
        let slotW = width / CGFloat(bars.count)
        let barW: CGFloat = min(14, max(5, slotW * 0.42))
        var peakIndex = 0
        for (i, d) in bars.enumerated() {
            if d.tokens.total == peakVal { peakIndex = i; break }
        }

        var peakCenterX: CGFloat = x
        var peakBarTopY: CGFloat = plotTop

        for (i, day) in bars.enumerated() {
            let centerX = x + slotW * (CGFloat(i) + 0.5)
            // Fine 1px architectural track behind every column
            palette.barTrack.setFill()
            NSBezierPath(rect: CGRect(x: centerX - 0.5, y: plotTop, width: 1, height: plotH)).fill()

            let ratio = CGFloat(day.tokens.total) / CGFloat(peakVal)
            let h = day.tokens.total > 0 ? max(4, ratio * plotH) : 1
            let by = plotBottom - h
            let isPeak = (i == peakIndex && day.tokens.total > 0)
            let barColor = isPeak ? palette.barPeak : (day.tokens.total >= Int64(avgVal) ? palette.barActive : palette.barMuted)

            let rect = CGRect(x: centerX - barW * 0.5, y: by, width: barW, height: h)
            barColor.setFill()
            NSBezierPath(rect: rect).fill()

            if isPeak {
                peakCenterX = centerX
                peakBarTopY = by
            }
        }

        // Horizontal average hairline rule + tiny label
        if avgVal > 0 {
            cg.saveGState()
            cg.setStrokeColor(palette.hairlineStrong.cgColor)
            cg.setLineWidth(0.7)
            cg.setLineDash(phase: 0, lengths: [3, 3])
            cg.move(to: CGPoint(x: x, y: avgY))
            cg.addLine(to: CGPoint(x: x + width, y: avgY))
            cg.strokePath()
            cg.restoreGState()

            let avgText = "均 \(TokenUsageFormatter.formatTokens(Int64(avgVal.rounded()), style: payload.numberStyle))"
            let avgFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .medium)
            let aw = measureText(avgText, font: avgFont).width
            let placeRight = peakCenterX < x + width * 0.55
            let ax = placeRight ? (x + width - aw) : x
            let ay = max(plotTop, avgY - 16)
            palette.background.withAlphaComponent(0.88).setFill()
            NSBezierPath(rect: CGRect(x: ax - 3, y: ay - 1, width: aw + 6, height: 13)).fill()
            drawText(avgText, at: CGPoint(x: ax, y: ay), attributes: [.font: avgFont, .foregroundColor: palette.tertiaryText])
        }

        // Peak leader line + dot + annotation
        if peakVal > 1 {
            let leaderTop = max(y + 34, peakBarTopY - 22)
            cg.saveGState()
            cg.setStrokeColor(palette.barPeak.withAlphaComponent(0.7).cgColor)
            cg.setLineWidth(0.9)
            cg.move(to: CGPoint(x: peakCenterX, y: peakBarTopY - 2))
            cg.addLine(to: CGPoint(x: peakCenterX, y: leaderTop))
            cg.strokePath()
            cg.setFillColor(palette.barPeak.cgColor)
            cg.fillEllipse(in: CGRect(x: peakCenterX - 3, y: leaderTop - 3, width: 6, height: 6))
            cg.restoreGState()

            let callout = shortDate(bars[peakIndex].day) + "  " + TokenUsageFormatter.formatTokens(peakVal, style: payload.numberStyle)
            let cw = measureText(callout, font: .monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)).width
            let alignLeftSide = peakCenterX > x + width - cw - 20
            let tx = alignLeftSide ? (peakCenterX - cw - 10) : (peakCenterX + 10)
            drawText(callout, at: CGPoint(x: tx, y: leaderTop - 7), attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold), .foregroundColor: palette.barPeak])
        }

        // Single crisp baseline rule
        drawRule(x: x, y: plotBottom, width: width, color: palette.hairlineStrong, thickness: 1.0, in: cg)

        // Start / middle / end ticks
        let tickIndices: [Int] = bars.count <= 2 ? Array(0..<bars.count) : [0, bars.count / 2, bars.count - 1]
        for (k, ti) in tickIndices.enumerated() {
            let label = shortDate(bars[ti].day)
            let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
            let lw = measureText(label, font: font).width
            let tx: CGFloat
            if k == 0 {
                tx = x
            } else if k == tickIndices.count - 1 {
                tx = x + width - lw
            } else {
                tx = x + slotW * (CGFloat(ti) + 0.5) - lw * 0.5
            }
            drawText(label, at: CGPoint(x: tx, y: plotBottom + 8), attributes: [.font: font, .foregroundColor: palette.tertiaryText])
        }
    }

    private static func drawLeaderboardRow(
        index: Int,
        item: ModelUsageRankItem,
        numberStyle: TokenNumberStyle,
        showUSD: Bool,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat,
        palette: Palette,
        in cg: CGContext
    ) {
        let isTop = index == 1
        let centerY = y + height * 0.5

        // Left oversized monospaced rank
        let rankStr = String(format: "%02d", index)
        drawText(
            rankStr,
            at: CGPoint(x: x, y: centerY - 14),
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 22, weight: .light),
                .foregroundColor: isTop ? (palette.isEdition ? palette.brandAccent : palette.primaryText) : palette.tertiaryText
            ]
        )

        // Right numeric stack (reserved width — consistent spacing for both USD & percentage modes)
        let rightW: CGFloat = showUSD ? 156 : 140
        let tokStr = TokenUsageFormatter.formatTokens(item.tokens.total, style: numberStyle)
        let tokFont = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        drawText(
            tokStr,
            in: CGRect(x: x + width - rightW, y: centerY - 17, width: rightW, height: 20),
            font: tokFont,
            color: palette.primaryText,
            alignment: .right
        )

        if showUSD {
            let costStr = item.isPriced ? item.formattedCost : "未定价"
            drawText(
                costStr,
                in: CGRect(x: x + width - rightW, y: centerY + 3, width: rightW, height: 16),
                font: .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular),
                color: item.isPriced ? palette.tertiaryText : palette.unpricedInk,
                alignment: .right
            )
        } else {
            let shareStr = TokenUsageFormatter.formatPercent01(item.tokenShare)
            drawText(
                shareStr,
                in: CGRect(x: x + width - rightW, y: centerY + 3, width: rightW, height: 16),
                font: .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular),
                color: palette.tertiaryText,
                alignment: .right
            )
        }

        // Middle: Model name + provider + razor-thin 2.5pt bar
        let midX = x + 48
        let midW = max(120, width - 48 - rightW - 22)
        drawText(
            item.displayName,
            in: CGRect(x: midX, y: centerY - 19, width: midW, height: 20),
            font: .systemFont(ofSize: 14.5, weight: .semibold),
            color: palette.primaryText,
            alignment: .left
        )
        let providerMeta = showUSD
            ? "\(item.providerName)  ·  \(TokenUsageFormatter.formatPercent01(item.tokenShare))"
            : item.providerName
        let provW = measureText(providerMeta, font: .systemFont(ofSize: 11, weight: .regular)).width
        let nameW = min(midW - 60, measureText(item.displayName, font: .systemFont(ofSize: 14.5, weight: .semibold)).width)
        if nameW + provW + 14 < midW {
            drawText(
                providerMeta,
                at: CGPoint(x: midX + nameW + 12, y: centerY - 16),
                attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .regular), .foregroundColor: palette.tertiaryText]
            )
        }

        // Ultra-refined flat progress bar (1px track + 2.5pt solid bar)
        let barY = centerY + 11
        drawRule(x: midX, y: barY + 1, width: midW, color: palette.barTrack, thickness: 1.0, in: cg)
        if item.tokens.total > 0 {
            let fillW = max(3, midW * CGFloat(item.tokenShare))
            (isTop ? palette.barPeak : palette.barActive.withAlphaComponent(0.72)).setFill()
            NSBezierPath(rect: CGRect(x: midX, y: barY, width: fillW, height: 2.5)).fill()
        }
    }

    // MARK: - Hand-Drawn Concentric Vector Seals

    private static func drawVectorSeal(
        badge: UsageAchievement,
        center: CGPoint,
        radius: CGFloat,
        emphasize: Bool,
        palette: Palette,
        in cg: CGContext
    ) {
        let tint = sealColor(badge.rarity, palette: palette)
        cg.saveGState()

        // Optional commemorative outer halo for featured 1B seal on Edition poster
        if emphasize {
            cg.setStrokeColor(tint.withAlphaComponent(0.28).cgColor)
            cg.setLineWidth(0.75)
            cg.setLineDash(phase: 0, lengths: [2, 3])
            cg.addArc(center: center, radius: radius + 7, startAngle: 0, endAngle: .pi * 2, clockwise: false)
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])
        }

        // Subtle filled disc backing
        cg.setFillColor(tint.withAlphaComponent(palette.isPaperLight ? 0.065 : 0.08).cgColor)
        cg.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))

        // Outer concentric ring
        cg.setStrokeColor(tint.withAlphaComponent(0.88).cgColor)
        cg.setLineWidth(badge.rarity == .legendary ? 1.5 : 1.15)
        cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        cg.strokePath()

        // Engraved radial watch-dial tick marks between outer & inner rings
        let tickCount = badge.rarity == .legendary ? 32 : 24
        cg.setStrokeColor(tint.withAlphaComponent(palette.isPaperLight ? 0.45 : 0.50).cgColor)
        cg.setLineWidth(0.7)
        for i in 0..<tickCount {
            let angle = (CGFloat(i) / CGFloat(tickCount)) * .pi * 2
            let major = (i % 4 == 0)
            let rOuter = radius - 2.2
            let rInner = major ? radius - 5.6 : radius - 4.0
            cg.move(to: CGPoint(x: center.x + cos(angle) * rOuter, y: center.y + sin(angle) * rOuter))
            cg.addLine(to: CGPoint(x: center.x + cos(angle) * rInner, y: center.y + sin(angle) * rInner))
            cg.strokePath()
        }

        // Inner concentric ring
        let innerR = radius - 7.2
        cg.setStrokeColor(tint.withAlphaComponent(0.55).cgColor)
        cg.setLineWidth(0.75)
        cg.addArc(center: center, radius: innerR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        cg.strokePath()

        // Center hand-crafted geometric emblem per category / legendary status
        let glyphR = innerR * 0.48
        cg.setStrokeColor(tint.cgColor)
        cg.setFillColor(tint.cgColor)
        cg.setLineWidth(1.35)
        cg.setLineJoin(.round)
        cg.setLineCap(.round)

        if badge.id == "daily_1b" || badge.id == "daily_10b" || badge.id == "total_1t" || badge.rarity == .mythic {
            // Minimalist 3-point geometric crown
            let p1 = CGPoint(x: center.x - glyphR, y: center.y + glyphR * 0.55)
            let p2 = CGPoint(x: center.x - glyphR * 0.9, y: center.y - glyphR * 0.45)
            let p3 = CGPoint(x: center.x - glyphR * 0.35, y: center.y + glyphR * 0.05)
            let p4 = CGPoint(x: center.x, y: center.y - glyphR * 0.72)
            let p5 = CGPoint(x: center.x + glyphR * 0.35, y: center.y + glyphR * 0.05)
            let p6 = CGPoint(x: center.x + glyphR * 0.9, y: center.y - glyphR * 0.45)
            let p7 = CGPoint(x: center.x + glyphR, y: center.y + glyphR * 0.55)
            cg.move(to: p1)
            for pt in [p2, p3, p4, p5, p6, p7] { cg.addLine(to: pt) }
            cg.closePath()
            cg.strokePath()
            cg.move(to: CGPoint(x: center.x - glyphR * 0.85, y: center.y + glyphR * 0.82))
            cg.addLine(to: CGPoint(x: center.x + glyphR * 0.85, y: center.y + glyphR * 0.82))
            cg.strokePath()
        } else {
            switch badge.category {
            case .dailyPeak:
                // Sharp mountain pulse peak
                cg.move(to: CGPoint(x: center.x - glyphR, y: center.y + glyphR * 0.5))
                cg.addLine(to: CGPoint(x: center.x - glyphR * 0.35, y: center.y - glyphR * 0.25))
                cg.addLine(to: CGPoint(x: center.x, y: center.y + glyphR * 0.15))
                cg.addLine(to: CGPoint(x: center.x + glyphR * 0.45, y: center.y - glyphR * 0.7))
                cg.addLine(to: CGPoint(x: center.x + glyphR, y: center.y + glyphR * 0.5))
                cg.strokePath()
            case .cumulative:
                // 4-point crisp star burst
                let pts = (0..<8).map { i -> CGPoint in
                    let ang = CGFloat(i) * .pi / 4.0 - .pi / 2.0
                    let r = (i % 2 == 0) ? glyphR : glyphR * 0.32
                    return CGPoint(x: center.x + cos(ang) * r, y: center.y + sin(ang) * r)
                }
                cg.move(to: pts[0])
                for pt in pts.dropFirst() { cg.addLine(to: pt) }
                cg.closePath()
                cg.fillPath()
            case .streak:
                // Continuous notched ring + center dot
                cg.addArc(center: center, radius: glyphR * 0.78, startAngle: -.pi * 0.35, endAngle: .pi * 1.45, clockwise: false)
                cg.strokePath()
                cg.fillEllipse(in: CGRect(x: center.x - 2.2, y: center.y - 2.2, width: 4.4, height: 4.4))
            case .explorer:
                // Crisp 2x2 architectural squares
                let sq = glyphR * 0.62
                let gap = glyphR * 0.2
                for dx in [-sq - gap * 0.5, gap * 0.5] {
                    for dy in [-sq - gap * 0.5, gap * 0.5] {
                        cg.stroke(CGRect(x: center.x + dx, y: center.y + dy, width: sq, height: sq))
                    }
                }
            case .cacheMaster:
                // Interlocking precision hexagon
                let pts = (0..<6).map { i -> CGPoint in
                    let ang = CGFloat(i) * .pi / 3.0 - .pi / 6.0
                    return CGPoint(x: center.x + cos(ang) * glyphR * 0.9, y: center.y + sin(ang) * glyphR * 0.9)
                }
                cg.move(to: pts[0])
                for pt in pts.dropFirst() { cg.addLine(to: pt) }
                cg.closePath()
                cg.strokePath()
                cg.addArc(center: center, radius: glyphR * 0.38, startAngle: 0, endAngle: .pi * 2, clockwise: false)
                cg.strokePath()
            case .schedule:
                // Clean crescent moon outline
                cg.addArc(center: center, radius: glyphR * 0.78, startAngle: -.pi * 0.2, endAngle: .pi * 1.2, clockwise: false)
                cg.strokePath()
                cg.fillEllipse(in: CGRect(x: center.x + glyphR * 0.25, y: center.y - glyphR * 0.48, width: 3.5, height: 3.5))
            case .spending:
                // Faceted diamond ingot
                let top = CGPoint(x: center.x, y: center.y - glyphR * 0.95)
                let right = CGPoint(x: center.x + glyphR * 0.78, y: center.y)
                let bot = CGPoint(x: center.x, y: center.y + glyphR * 0.95)
                let left = CGPoint(x: center.x - glyphR * 0.78, y: center.y)
                cg.move(to: top)
                cg.addLine(to: right)
                cg.addLine(to: bot)
                cg.addLine(to: left)
                cg.closePath()
                cg.strokePath()
                cg.move(to: left)
                cg.addLine(to: right)
                cg.strokePath()
            case .output:
                // Architectural horizontal flow bars
                let ys: [CGFloat] = [-glyphR * 0.55, 0, glyphR * 0.55]
                let ws: [CGFloat] = [glyphR * 1.45, glyphR * 1.05, glyphR * 1.70]
                for (yOff, w) in zip(ys, ws) {
                    cg.move(to: CGPoint(x: center.x - glyphR * 0.82, y: center.y + yOff))
                    cg.addLine(to: CGPoint(x: center.x - glyphR * 0.82 + w, y: center.y + yOff))
                    cg.strokePath()
                }
            case .easterEgg:
                // Precision orbital spark (hidden gem)
                cg.addArc(center: center, radius: glyphR * 0.35, startAngle: 0, endAngle: .pi * 2, clockwise: false)
                cg.fillPath()
                for i in 0..<4 {
                    let ang = CGFloat(i) * .pi / 2.0
                    cg.move(to: CGPoint(x: center.x + cos(ang) * glyphR * 0.58, y: center.y + sin(ang) * glyphR * 0.58))
                    cg.addLine(to: CGPoint(x: center.x + cos(ang) * glyphR * 0.96, y: center.y + sin(ang) * glyphR * 0.96))
                    cg.strokePath()
                }
            }
        }

        cg.restoreGState()
    }

    private static func drawDiagonalHatch(in rect: CGRect, color: NSColor, spacing: CGFloat, cg: CGContext) {
        cg.saveGState()
        cg.clip(to: rect)
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(0.6)
        var sx = rect.minX - rect.height
        while sx < rect.maxX + rect.height {
            cg.move(to: CGPoint(x: sx, y: rect.maxY))
            cg.addLine(to: CGPoint(x: sx + rect.height, y: rect.minY))
            cg.strokePath()
            sx += spacing
        }
        cg.restoreGState()
    }

    private static func sealColor(_ rarity: AchievementRarity, palette: Palette) -> NSColor {
        switch rarity {
        case .bronze: return palette.sealBronze
        case .silver: return palette.sealSilver
        case .gold: return palette.sealGold
        case .legendary: return palette.sealLegend
        case .mythic: return palette.isPaperLight
            ? NSColor(calibratedRed: 0.62, green: 0.14, blue: 0.12, alpha: 1)
            : NSColor(calibratedRed: 0.99, green: 0.88, blue: 0.62, alpha: 1)
        }
    }

    private static func drawRule(x: CGFloat, y: CGFloat, width: CGFloat, color: NSColor, thickness: CGFloat, in cg: CGContext) {
        cg.saveGState()
        cg.setFillColor(color.cgColor)
        cg.fill(CGRect(x: x, y: y, width: width, height: thickness))
        cg.restoreGState()
    }

    private static func drawVerticalRule(x: CGFloat, y: CGFloat, height: CGFloat, color: NSColor, thickness: CGFloat, in cg: CGContext) {
        cg.saveGState()
        cg.setFillColor(color.cgColor)
        cg.fill(CGRect(x: x, y: y, width: thickness, height: height))
        cg.restoreGState()
    }

    private static func strokeRect(_ rect: CGRect, color: NSColor, width: CGFloat, in cg: CGContext) {
        cg.saveGState()
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(width)
        cg.stroke(rect)
        cg.restoreGState()
    }

    private static func shortDate(_ ymd: String) -> String {
        let parts = ymd.split(separator: "-")
        guard parts.count == 3 else { return ymd }
        return "\(parts[1])/\(parts[2])"
    }

    private static func drawText(_ text: String, at point: CGPoint, attributes: [NSAttributedString.Key: Any]) {
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    private static func drawTrackedText(_ text: String, at point: CGPoint, font: NSFont, color: NSColor, tracking: CGFloat) {
        (text as NSString).draw(at: point, withAttributes: [
            .font: font,
            .foregroundColor: color,
            .kern: tracking
        ])
    }

    private static func drawText(
        _ text: String,
        in rect: CGRect,
        font: NSFont,
        color: NSColor,
        alignment: NSTextAlignment,
        verticalCenter: Bool = false
    ) {
        let para = NSMutableParagraphStyle()
        para.alignment = alignment
        para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: para
        ]
        var target = rect
        if verticalCenter {
            let sz = (text as NSString).size(withAttributes: attrs)
            target.origin.y += max(0, (rect.height - sz.height) / 2)
            target.size.height = sz.height
        }
        (text as NSString).draw(in: target, withAttributes: attrs)
    }

    private static func measureText(_ text: String, font: NSFont, tracking: CGFloat = 0) -> CGSize {
        var attrs: [NSAttributedString.Key: Any] = [.font: font]
        if tracking != 0 { attrs[.kern] = tracking }
        return (text as NSString).size(withAttributes: attrs)
    }
}

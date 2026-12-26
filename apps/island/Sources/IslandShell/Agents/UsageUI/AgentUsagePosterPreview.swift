import AppKit
import NookApp
import SwiftUI

/// Gallery-style Poster Studio supporting 3 print themes (Obsidian / Minimal Paper / Gold Edition).
struct AgentUsagePosterPreview: View {
    @ObservedObject var viewModel: AgentUsageViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }
    private var ink: Color { UsageVisualPalette.inkPrimary(dark: isDark) }
    private var secondaryInk: Color { UsageVisualPalette.inkSecondary(dark: isDark) }
    private var tertiaryInk: Color { UsageVisualPalette.inkTertiary(dark: isDark) }
    private var hairline: Color { UsageVisualPalette.hairline(dark: isDark) }
    private var payload: UsagePosterPayload { viewModel.currentPosterPayload }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            posterStage
                .frame(maxWidth: .infinity)

            Rectangle()
                .fill(hairline)
                .frame(width: 0.8)

            controlColumn
                .frame(width: 268)
        }
        .background(UsageVisualPalette.stage(dark: isDark), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(hairline, lineWidth: 0.8))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .onAppear {
            if viewModel.posterPreviewImage == nil {
                viewModel.refreshPosterPreview()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.usage.poster")
    }

    private var posterStage: some View {
        let ratio = UsageVisualPalette.posterSize.width / max(1, UsageVisualPalette.posterSize.height)
        return ZStack {
            UsageVisualPalette.stage(dark: isDark)

            Group {
                if let image = viewModel.posterPreviewImage {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(ratio, contentMode: .fit)
                } else {
                    PosterStudioFallback(
                        payload: payload,
                        posterTheme: viewModel.posterTheme,
                        options: viewModel.effectivePosterOptions
                    )
                    .aspectRatio(ratio, contentMode: .fit)
                }
            }
            .frame(maxHeight: 540)
            .shadow(color: Color.black.opacity(isDark ? 0.55 : 0.18), radius: 22, x: 0, y: 12)
            .shadow(color: Color.black.opacity(isDark ? 0.25 : 0.06), radius: 4, x: 0, y: 2)
            .padding(.horizontal, 28)
            .padding(.vertical, 26)
        }
        .accessibilityLabel("分享海报实时预览，\(viewModel.posterTheme.label)主题")
    }

    private var controlColumn: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text("主题")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(secondaryInk)
                HStack(spacing: 8) {
                    ForEach(UsagePosterTheme.allCases) { candidate in
                        themeSwatch(candidate)
                    }
                }
            }

            Rectangle().fill(hairline).frame(height: 0.8)

            VStack(alignment: .leading, spacing: 12) {
                Text("版面选项")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(secondaryInk)

                optionToggleRow(
                    title: "显示美元估算",
                    isOn: Binding(
                        get: { viewModel.posterOptions.showUSD },
                        set: { next in
                            var opts = viewModel.posterOptions
                            opts.showUSD = next
                            viewModel.posterOptions = opts
                        }
                    )
                )

                optionToggleRow(
                    title: "显示成就徽章",
                    isOn: Binding(
                        get: { viewModel.posterOptions.showBadges },
                        set: { next in
                            var opts = viewModel.posterOptions
                            opts.showBadges = next
                            viewModel.posterOptions = opts
                        }
                    )
                )

                HStack {
                    Text("数字单位")
                        .font(.system(size: 12))
                        .foregroundStyle(ink)
                    Spacer()
                    Picker("数字单位", selection: $viewModel.numberStyle) {
                        ForEach(TokenNumberStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 110)
                    .accessibilityIdentifier("agent.usage.poster.numberStyle")
                }
            }

            Rectangle().fill(hairline).frame(height: 0.8)

            VStack(alignment: .leading, spacing: 7) {
                Text("自定义副标题")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(secondaryInk)
                TextField("留空则显示周期与日期", text: $viewModel.posterSubtitleDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(UsageVisualPalette.surface(dark: isDark), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(hairline, lineWidth: 0.8))
                    .onSubmit { viewModel.applyPosterSubtitle() }
                    .onChange(of: viewModel.posterSubtitleDraft) { _, _ in
                        viewModel.schedulePosterPreviewRefresh()
                    }
                    .accessibilityIdentifier("agent.usage.poster.subtitle")
            }

            Spacer(minLength: 8)

            VStack(spacing: 8) {
                Button {
                    viewModel.copyPoster()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: viewModel.copyFeedback ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .medium))
                        Text(viewModel.copyFeedback ? "已复制图片" : "复制图片")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(UsagePrimaryButtonStyle())
                .disabled(viewModel.isExportingPoster)
                .accessibilityIdentifier("agent.usage.poster.copy")

                Button {
                    viewModel.savePosterWithPanel()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 11, weight: .medium))
                        Text("保存 PNG")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(UsageSecondaryButtonStyle())
                .disabled(viewModel.isExportingPoster)
                .accessibilityIdentifier("agent.usage.poster.save")
            }

            HStack(spacing: 5) {
                Image(systemName: "lock")
                    .font(.system(size: 9))
                    .foregroundStyle(tertiaryInk)
                Text("仅含汇总数字，不含对话正文或账号信息")
                    .font(.system(size: 10))
                    .foregroundStyle(tertiaryInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let toast = viewModel.toastMessage {
                Text(toast)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(viewModel.toastIsError ? UsageVisualPalette.error(dark: isDark) : UsageVisualPalette.positive(dark: isDark))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(UsageVisualPalette.surface(dark: isDark).opacity(isDark ? 0.65 : 0.92))
    }

    private func optionToggleRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(ink)
            Spacer()
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
    }

    private func themeSwatch(_ candidate: UsagePosterTheme) -> some View {
        let selected = viewModel.posterTheme == candidate
        let spec: (bg: Color, line: Color, accent: Color, ink: Color) = {
            switch candidate {
            case .obsidian:
                return (
                    bg: Color(red: 0.04, green: 0.04, blue: 0.045),
                    line: Color.white.opacity(0.22),
                    accent: Color.white,
                    ink: Color(red: 0.94, green: 0.94, blue: 0.92)
                )
            case .minimalLight:
                return (
                    bg: Color(red: 0.969, green: 0.957, blue: 0.933), // #F7F4EE
                    line: Color.black.opacity(0.16),
                    accent: Color(red: 0.722, green: 0.231, blue: 0.157), // vermilion #B83B28
                    ink: Color(red: 0.08, green: 0.08, blue: 0.07)
                )
            case .edition:
                return (
                    bg: Color(red: 0.055, green: 0.047, blue: 0.035), // #0E0C09
                    line: Color(red: 0.831, green: 0.706, blue: 0.451).opacity(0.65),
                    accent: Color(red: 0.831, green: 0.706, blue: 0.451), // champagne gold #D4B473
                    ink: Color(red: 0.93, green: 0.86, blue: 0.71)
                )
            }
        }()

        return Button {
            viewModel.selectPosterTheme(candidate)
        } label: {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(spec.bg)
                    .frame(height: 52)
                    .overlay {
                        VStack(alignment: .leading, spacing: 5) {
                            Rectangle().fill(spec.ink.opacity(0.85)).frame(width: 24, height: 4)
                            Rectangle().fill(spec.line).frame(height: 0.7)
                            HStack(alignment: .bottom, spacing: 2.5) {
                                Rectangle().fill(spec.ink.opacity(0.32)).frame(width: 3, height: 7)
                                Rectangle().fill(spec.ink.opacity(0.45)).frame(width: 3, height: 11)
                                Rectangle().fill(spec.accent).frame(width: 3, height: 16)
                                Rectangle().fill(spec.ink.opacity(0.38)).frame(width: 3, height: 9)
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(selected ? ink : spec.line, lineWidth: selected ? 1.5 : 0.8)
                    )

                Text(candidate.label)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? ink : tertiaryInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("agent.usage.poster.theme.\(candidate.rawValue)")
    }
}

/// Editorial fallback shown only if bitmap rasterization returns nil.
private struct PosterStudioFallback: View {
    let payload: UsagePosterPayload
    let posterTheme: UsagePosterTheme
    let options: UsagePosterOptions

    var body: some View {
        let isLight = posterTheme == .minimalLight
        let bg = posterTheme == .edition
            ? Color(red: 0.055, green: 0.047, blue: 0.035)
            : isLight ? Color(red: 0.969, green: 0.957, blue: 0.933) : Color(red: 0.04, green: 0.04, blue: 0.045)
        let ink = posterTheme == .edition
            ? Color(red: 0.94, green: 0.88, blue: 0.74)
            : isLight ? Color(red: 0.08, green: 0.08, blue: 0.07) : Color(red: 0.95, green: 0.95, blue: 0.93)
        let sub = ink.opacity(0.55)
        let line = ink.opacity(0.14)
        let split = UsageVisualPalette.splitHeroTokens(payload.totalTokens.total, style: payload.numberStyle)

        VStack(alignment: .leading, spacing: 20) {
            Text(options.customSubtitle ?? "\(payload.comparisonLabel) · \(payload.dateRangeText)")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(sub)
            Rectangle().fill(line).frame(height: 0.8)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(split.number)
                    .font(.system(size: 48, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                Text(split.unit)
                    .font(.system(size: 16))
                    .foregroundStyle(sub)
            }
            if options.showUSD {
                Text(payload.cost.displayText)
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(sub)
            }
            Rectangle().fill(line).frame(height: 0.8)
            VStack(spacing: 10) {
                ForEach(payload.topModels.prefix(5)) { item in
                    HStack {
                        Text(String(format: "%02d", item.rank))
                            .font(.system(size: 11, weight: .light))
                            .monospacedDigit()
                            .foregroundStyle(sub)
                        Text(item.displayName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                        Spacer()
                        Text(TokenUsageFormatter.formatTokens(item.tokens.total, style: payload.numberStyle))
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(sub)
                    }
                    Rectangle().fill(line).frame(height: 0.5)
                }
            }
            Spacer()
            Text("仅含汇总统计，不含对话正文、路径或账号信息")
                .font(.system(size: 9))
                .foregroundStyle(sub)
        }
        .padding(28)
        .background(bg)
    }
}

import SwiftUI
import Translation

struct TranslationHostView: View {
    @ObservedObject var model: BridgeModel
    let close: () -> Void

    var body: some View {
        OverlayView(model: model, close: close)
            .translationTask(model.translationConfiguration) { session in
                await model.runTranslation(using: session)
            }
    }
}

private struct OverlayView: View {
    @ObservedObject var model: BridgeModel
    let close: () -> Void
    @State private var isHovering = false
    @State private var resizeStartWidth: Double?
    @State private var resizeStartHeight: Double?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 9) {
                Text(model.chineseText.isEmpty ? tr("Waiting for translation…", "等待翻译…") : model.chineseText)
                    .font(.system(size: model.translatedFontSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(Int(model.captionLineLimit))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(model.englishText.isEmpty ? model.status : model.englishText)
                    .font(.system(size: model.sourceFontSize, weight: .regular))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(Int(model.captionLineLimit))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 24)
            .padding(.trailing, 48)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .help(tr("Hide captions", "隐藏字幕"))
            .accessibilityLabel(tr("Hide captions", "隐藏字幕"))
            .padding(12)
            .opacity(isHovering ? 1 : 0.18)
        }
        .background(.black.opacity(model.backgroundOpacity), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(isHovering ? 0.18 : 0.10), lineWidth: 1)
        }
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(isHovering ? 0.95 : 0.35))
                .frame(width: 38, height: 38)
                .background(.white.opacity(isHovering ? 0.12 : 0.04), in: Circle())
                .contentShape(Rectangle())
                .accessibilityLabel(tr("Resize captions", "调整字幕大小"))
                .help(tr("Drag to resize the caption window", "拖动缩放字幕框"))
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if resizeStartWidth == nil {
                                resizeStartWidth = model.overlayWidth
                                resizeStartHeight = model.overlayHeight
                            }
                            model.resizeOverlay(
                                width: (resizeStartWidth ?? model.overlayWidth) + value.translation.width,
                                // SwiftUI's macOS drag coordinate grows upward here, while
                                // an AppKit panel grows downward from its top-right grip.
                                height: (resizeStartHeight ?? model.overlayHeight) - value.translation.height
                            )
                        }
                        .onEnded { _ in
                            resizeStartWidth = nil
                            resizeStartHeight = nil
                        }
                )
                .padding(5)
        }
        .padding(4)
        .onHover { isHovering = $0 }
    }

    private func tr(_ english: String, _ chinese: String) -> String {
        model.text(english, chinese)
    }
}

struct MenuContentView: View {
    @ObservedObject var model: BridgeModel
    let recenter: () -> Void
    let showOverlay: () -> Void
    let hideOverlay: () -> Void
    @State private var selectedPane = SettingsPane.general

    private enum SettingsPane: CaseIterable, Identifiable {
        case general
        case appearance
        case transcript

        var id: Self { self }
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            Picker(tr("Settings Section", "设置页面"), selection: $selectedPane) {
                ForEach(SettingsPane.allCases) { pane in
                    Text(paneTitle(pane)).tag(pane)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            ScrollView {
                Group {
                    switch selectedPane {
                    case .general:
                        generalPane
                    case .appearance:
                        appearancePane
                    case .transcript:
                        transcriptPane
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .frame(height: 320)

            Divider()

            HStack {
                Text(tr("Captions by Chrome · Translation on device", "字幕由 Chrome 生成，翻译在本机完成"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(tr("Quit", "退出")) {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut("q")
                .accessibilityLabel(tr("Quit", "退出"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
        }
        .frame(width: 390)
    }

    private var header: some View {
        HStack(spacing: 11) {
            Image(systemName: "captions.bubble.fill")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("Chrome Caption Bridge")
                    .font(.headline)
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(model.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(16)
    }

    private var statusColor: Color {
        if model.isRunning == false { return .secondary }
        if model.chineseText.isEmpty == false { return .green }
        return .orange
    }

    private var selectedSourceLanguageName: String {
        BridgeModel.sourceLanguages.first(where: { $0.code == model.sourceLanguageCode })?
            .displayName(in: model.appLanguage)
            ?? tr("Auto Detect", "自动识别")
    }

    private var selectedTargetLanguageName: String {
        BridgeModel.targetLanguages.first(where: { $0.code == model.targetLanguageCode })?
            .displayName(in: model.appLanguage)
            ?? tr("Simplified Chinese", "简体中文")
    }

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle(tr("Language", "语言"), systemImage: "character.bubble")

            VStack(spacing: 12) {
                LabeledContent(tr("App Language", "应用语言")) {
                    Picker(tr("App Language", "应用语言"), selection: $model.appLanguage) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }

                Divider()

                LabeledContent(tr("Caption Language", "识别语言")) {
                    Menu {
                        ForEach(BridgeModel.sourceLanguages) { language in
                            Button {
                                model.sourceLanguageCode = language.code
                            } label: {
                                if language.code == model.sourceLanguageCode {
                                    Label(language.displayName(in: model.appLanguage), systemImage: "checkmark")
                                } else {
                                    Text(model.canSelectSourceLanguage(language)
                                         ? language.displayName(in: model.appLanguage)
                                         : unavailableSourceLanguageTitle(language))
                                }
                            }
                            .disabled(model.canSelectSourceLanguage(language) == false)
                        }
                    } label: {
                        Text(selectedSourceLanguageName)
                            .frame(minWidth: 120, alignment: .trailing)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel(tr("Caption Language", "识别语言"))
                }

                Divider()

                LabeledContent(tr("Translate To", "翻译为")) {
                    Menu {
                        ForEach(BridgeModel.targetLanguages) { language in
                            Button {
                                model.targetLanguageCode = language.code
                            } label: {
                                if language.code == model.targetLanguageCode {
                                    Label(language.displayName(in: model.appLanguage), systemImage: "checkmark")
                                } else {
                                    Text(model.canSelectTargetLanguage(language)
                                         ? language.displayName(in: model.appLanguage)
                                         : tr(
                                            "\(language.displayName(in: model.appLanguage)) (same as source)",
                                            "\(language.displayName(in: model.appLanguage))（与原文相同）"
                                         ))
                                }
                            }
                            .disabled(model.canSelectTargetLanguage(language) == false)
                        }
                    } label: {
                        Text(selectedTargetLanguageName)
                            .frame(minWidth: 120, alignment: .trailing)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel(tr("Translate To", "翻译为"))
                }

                Divider()

                Toggle(isOn: $model.hideChromeCaptionWindow) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Hide Chrome’s Caption Window", "隐藏 Chrome 原字幕"))
                        Text(tr(
                            "Keep recognition running and show only the bilingual overlay",
                            "保留识别运行，只显示双语字幕框"
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }
            .settingsCard()

            sectionTitle(tr("Caption Controls", "字幕控制"), systemImage: "switch.2")

            HStack(spacing: 8) {
                Button {
                    model.isOverlayVisible ? hideOverlay() : showOverlay()
                } label: {
                    Label(model.isOverlayVisible ? tr("Hide", "隐藏") : tr("Show", "显示"),
                          systemImage: model.isOverlayVisible ? "eye.slash" : "eye")
                }

                Button {
                    model.toggle()
                } label: {
                    Label(model.isRunning ? tr("Pause", "暂停") : tr("Resume", "继续"),
                          systemImage: model.isRunning ? "pause.fill" : "play.fill")
                }

                Button(action: recenter) {
                    Label(tr("Center", "居中"), systemImage: "scope")
                }
            }
            .buttonStyle(.bordered)

            Text(tr(
                "Chrome Live Caption must remain enabled. The app resumes automatically when captions return.",
                "Chrome Live Caption 关闭后没有字幕来源，本应用会保持等待；重新开启后会自动继续。"
            ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var appearancePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(tr("Text", "文字"), systemImage: "textformat.size")

            VStack(spacing: 10) {
                stepperRow(tr("Translation", "译文字体"), value: $model.translatedFontSize, range: 16...48, suffix: "pt")
                Divider()
                stepperRow(tr("Original", "原文字体"), value: $model.sourceFontSize, range: 13...38, suffix: "pt")
                Divider()
                stepperRow(
                    tr("Maximum Lines", "最多显示"),
                    value: $model.captionLineLimit,
                    range: 1...5,
                    suffix: tr("lines", "行")
                )
            }
            .settingsCard()

            sectionTitle(tr("Caption Window", "字幕框"), systemImage: "rectangle.resize")

            VStack(spacing: 10) {
                sliderRow(
                    title: tr("Width", "宽度"),
                    value: Binding(
                        get: { model.overlayWidth },
                        set: { model.resizeOverlay(width: $0, height: model.overlayHeight) }
                    ),
                    range: 280...1800,
                    step: 10,
                    suffix: "px"
                )
                Divider()
                sliderRow(
                    title: tr("Height", "高度"),
                    value: Binding(
                        get: { model.overlayHeight },
                        set: { model.resizeOverlay(width: model.overlayWidth, height: $0) }
                    ),
                    range: 80...420,
                    step: 5,
                    suffix: "px"
                )
                Divider()
                sliderRow(
                    title: tr("Background", "背景"),
                    value: $model.backgroundOpacity,
                    range: 0.15...0.95,
                    step: 0.05,
                    suffix: "%",
                    displayMultiplier: 100
                )
            }
            .settingsCard()

            HStack {
                Spacer()
                Button(tr("Restore Defaults", "恢复默认外观")) {
                    model.resetAppearance()
                    recenter()
                }
            }
        }
    }

    private var transcriptPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle(tr("Transcript", "会议记录"), systemImage: "doc.text")

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: model.isRecordingTranscript ? "record.circle.fill" : "text.badge.plus")
                        .font(.system(size: 24))
                        .foregroundStyle(model.isRecordingTranscript ? .red : Color.accentColor)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.isRecordingTranscript
                             ? tr("Recording", "正在记录")
                             : tr("Record Bilingual Captions", "记录双语字幕"))
                            .font(.subheadline.weight(.semibold))
                        Text(model.isRecordingTranscript
                             ? tr(
                                "\(model.transcriptEntryCount) segments captured",
                                "已收集 \(model.transcriptEntryCount) 个片段"
                             )
                             : tr(
                                "Saves a timestamped text file when stopped",
                                "停止后自动保存带时间戳的文本"
                             ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                Button(model.isRecordingTranscript
                       ? tr("Stop & Save", "停止并保存")
                       : tr("Start Recording", "开始记录")) {
                    model.toggleTranscriptRecording()
                }
                .buttonStyle(.borderedProminent)
                .tint(model.isRecordingTranscript ? .red : .accentColor)
                .controlSize(.large)
                .frame(maxWidth: .infinity)

                Divider()

                Button {
                    model.openTranscriptFolder()
                } label: {
                    Label(tr("Show Transcripts in Finder", "在 Finder 中打开记录"), systemImage: "folder")
                }
                .buttonStyle(.borderless)
            }
            .settingsCard()

            Text(tr(
                "Transcripts include timestamps, translations, and original captions. Active recordings are saved when the app quits.",
                "记录包含时间戳、译文和原始字幕。关闭应用前若仍在记录，会自动尝试保存。"
            ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func sectionTitle(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private func unavailableSourceLanguageTitle(_ language: CaptionSourceLanguage) -> String {
        let name = language.displayName(in: model.appLanguage)
        if language.isLocallySupported == false {
            return tr("\(name) (not supported on this Mac)", "\(name)（本机不支持）")
        }
        return tr("\(name) (same as target)", "\(name)（与目标相同）")
    }

    private func paneTitle(_ pane: SettingsPane) -> String {
        switch pane {
        case .general: tr("General", "常规")
        case .appearance: tr("Appearance", "外观")
        case .transcript: tr("Transcript", "记录")
        }
    }

    private func tr(_ english: String, _ chinese: String) -> String {
        model.text(english, chinese)
    }

    private func stepperRow(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        suffix: String
    ) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(Int(value.wrappedValue)) \(suffix)")
                .font(.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 54, alignment: .trailing)
            Stepper("", value: value, in: range, step: 1)
                .labelsHidden()
        }
    }

    @ViewBuilder
    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        suffix: String,
        displayMultiplier: Double = 1
    ) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value.wrappedValue * displayMultiplier))\(suffix)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }
}

private extension View {
    func settingsCard() -> some View {
        self
            .padding(12)
            .background(
                Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.primary.opacity(0.07), lineWidth: 1)
            }
    }
}

import AppKit
import ApplicationServices
import Foundation
import Translation

private struct TranscriptEntry: Identifiable {
    let id = UUID()
    let elapsed: TimeInterval
    let english: String
    var chinese: String?
}

struct CaptionSourceLanguage: Identifiable, Hashable {
    let code: String
    let name: String
    let isLocallySupported: Bool

    var id: String { code }
}

struct TranslationTargetLanguage: Identifiable, Hashable {
    let code: String
    let name: String

    var id: String { code }
}

extension CaptionSourceLanguage {
    func displayName(in appLanguage: AppLanguage) -> String {
        LanguageNames.displayName(code: code, chineseName: name, appLanguage: appLanguage)
    }
}

extension TranslationTargetLanguage {
    func displayName(in appLanguage: AppLanguage) -> String {
        LanguageNames.displayName(code: code, chineseName: name, appLanguage: appLanguage)
    }
}

@MainActor
final class BridgeModel: ObservableObject {
    @Published private(set) var englishText = ""
    @Published private(set) var chineseText = ""
    @Published private(set) var status = "Starting…"
    @Published private(set) var isRunning = false
    @Published private(set) var isOverlayVisible = true
    @Published private(set) var isRecordingTranscript = false
    @Published private(set) var transcriptEntryCount = 0
    @Published private(set) var lastTranscriptURL: URL?
    @Published private(set) var translationConfiguration: TranslationSession.Configuration

    @Published var appLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(appLanguage.rawValue, forKey: Self.appLanguageKey)
            status = text(statusEnglish, statusChinese)
        }
    }

    @Published var sourceLanguageCode: String {
        didSet {
            guard sourceLanguageCode != oldValue else { return }
            UserDefaults.standard.set(sourceLanguageCode, forKey: Self.sourceLanguageCodeKey)
            translationConfiguration = Self.makeTranslationConfiguration(
                sourceLanguageCode,
                targetLanguageCode
            )
            lastDisplayTranslationSource = ""
            chineseText = ""
            setStatus("Switching source language…", "正在切换识别语言…")
        }
    }
    @Published var targetLanguageCode: String {
        didSet {
            guard targetLanguageCode != oldValue else { return }
            UserDefaults.standard.set(targetLanguageCode, forKey: Self.targetLanguageCodeKey)
            translationConfiguration = Self.makeTranslationConfiguration(
                sourceLanguageCode,
                targetLanguageCode
            )
            lastDisplayTranslationSource = ""
            chineseText = ""
            setStatus("Switching translation language…", "正在切换翻译语言…")
        }
    }
    @Published var hideChromeCaptionWindow: Bool {
        didSet {
            UserDefaults.standard.set(hideChromeCaptionWindow, forKey: Self.hideChromeCaptionWindowKey)
            reader.setChromeCaptionWindowHidden(hideChromeCaptionWindow)
        }
    }

    @Published var translatedFontSize: Double {
        didSet { saveAppearance() }
    }
    @Published var sourceFontSize: Double {
        didSet { saveAppearance() }
    }
    @Published var backgroundOpacity: Double {
        didSet { saveAppearance() }
    }
    @Published var captionLineLimit: Double {
        didSet { saveAppearance() }
    }
    @Published var overlayWidth: Double {
        didSet {
            saveAppearance()
            onOverlaySizeChange?(overlayWidth, overlayHeight)
        }
    }
    @Published var overlayHeight: Double {
        didSet {
            saveAppearance()
            onOverlaySizeChange?(overlayWidth, overlayHeight)
        }
    }

    var onOverlaySizeChange: ((Double, Double) -> Void)?

    static let sourceLanguages: [CaptionSourceLanguage] = [
        .init(code: "auto", name: "自动识别", isLocallySupported: true),
        .init(code: "en", name: "英语", isLocallySupported: true),
        .init(code: "da", name: "丹麦语", isLocallySupported: false),
        .init(code: "nl", name: "荷兰语", isLocallySupported: true),
        .init(code: "fr", name: "法语", isLocallySupported: true),
        .init(code: "de", name: "德语", isLocallySupported: true),
        .init(code: "hi", name: "印地语", isLocallySupported: true),
        .init(code: "id", name: "印度尼西亚语", isLocallySupported: true),
        .init(code: "it", name: "意大利语", isLocallySupported: true),
        .init(code: "ja", name: "日语", isLocallySupported: true),
        .init(code: "ko", name: "韩语", isLocallySupported: true),
        .init(code: "no", name: "挪威语", isLocallySupported: false),
        .init(code: "pl", name: "波兰语", isLocallySupported: true),
        .init(code: "pt", name: "葡萄牙语", isLocallySupported: true),
        .init(code: "es", name: "西班牙语", isLocallySupported: true),
        .init(code: "zh-Hans", name: "简体中文", isLocallySupported: true),
        .init(code: "zh-Hant", name: "繁体中文", isLocallySupported: true),
        .init(code: "sv", name: "瑞典语", isLocallySupported: false),
        .init(code: "th", name: "泰语", isLocallySupported: true),
        .init(code: "tr", name: "土耳其语", isLocallySupported: true),
    ]

    static let targetLanguages: [TranslationTargetLanguage] = [
        .init(code: "ar", name: "阿拉伯语"),
        .init(code: "zh-Hans", name: "简体中文"),
        .init(code: "zh-Hant", name: "繁体中文"),
        .init(code: "nl", name: "荷兰语"),
        .init(code: "en", name: "英语"),
        .init(code: "fr", name: "法语"),
        .init(code: "de", name: "德语"),
        .init(code: "hi", name: "印地语"),
        .init(code: "id", name: "印度尼西亚语"),
        .init(code: "it", name: "意大利语"),
        .init(code: "ja", name: "日语"),
        .init(code: "ko", name: "韩语"),
        .init(code: "pl", name: "波兰语"),
        .init(code: "pt", name: "葡萄牙语"),
        .init(code: "ru", name: "俄语"),
        .init(code: "es", name: "西班牙语"),
        .init(code: "th", name: "泰语"),
        .init(code: "tr", name: "土耳其语"),
        .init(code: "uk", name: "乌克兰语"),
        .init(code: "vi", name: "越南语"),
    ]

    private let reader = ChromeCaptionReader()
    private let translationSignals: AsyncStream<Void>
    private let translationContinuation: AsyncStream<Void>.Continuation
    private var permissionRetryTask: Task<Void, Never>?
    private var latestSegments: [String] = []
    private var previousStableSegments: [String] = []
    private var recordingBaselineReady = false
    private var recordingStartedAt: Date?
    private var transcriptEntries: [TranscriptEntry] = []
    private var pendingTranscriptSave = false
    private var transcriptSaveTimeoutTask: Task<Void, Never>?
    private var lastDisplayTranslationSource = ""
    private var statusEnglish = "Starting…"
    private var statusChinese = "正在启动…"

    private static let translatedFontSizeKey = "translatedFontSize"
    private static let sourceFontSizeKey = "sourceFontSize"
    private static let backgroundOpacityKey = "backgroundOpacity"
    private static let captionLineLimitKey = "captionLineLimit"
    private static let overlayWidthKey = "overlayWidth"
    private static let overlayHeightKey = "overlayHeight"
    private static let sourceLanguageCodeKey = "sourceLanguageCode"
    private static let targetLanguageCodeKey = "targetLanguageCode"
    private static let appLanguageKey = "appLanguage"
    private static let hideChromeCaptionWindowKey = "hideChromeCaptionWindow"

    init() {
        let defaults = UserDefaults.standard
        appLanguage = AppLanguage(
            rawValue: defaults.string(forKey: Self.appLanguageKey) ?? "en"
        ) ?? .english
        let savedSourceCode = defaults.string(forKey: Self.sourceLanguageCodeKey) ?? "auto"
        let resolvedSourceCode = Self.sourceLanguages.contains {
            $0.code == savedSourceCode && $0.isLocallySupported
        } ? savedSourceCode : "auto"
        let savedTargetCode = defaults.string(forKey: Self.targetLanguageCodeKey) ?? "zh-Hans"
        let resolvedTargetCode = Self.targetLanguages.contains {
            $0.code == savedTargetCode
        } ? savedTargetCode : "zh-Hans"
        sourceLanguageCode = resolvedSourceCode
        targetLanguageCode = resolvedTargetCode
        hideChromeCaptionWindow = defaults.object(forKey: Self.hideChromeCaptionWindowKey) as? Bool ?? false
        translationConfiguration = Self.makeTranslationConfiguration(
            resolvedSourceCode,
            resolvedTargetCode
        )
        translatedFontSize = defaults.object(forKey: Self.translatedFontSizeKey) as? Double ?? 26
        sourceFontSize = defaults.object(forKey: Self.sourceFontSizeKey) as? Double ?? 19
        backgroundOpacity = defaults.object(forKey: Self.backgroundOpacityKey) as? Double ?? 0.78
        captionLineLimit = defaults.object(forKey: Self.captionLineLimitKey) as? Double ?? 2
        overlayWidth = defaults.object(forKey: Self.overlayWidthKey) as? Double ?? 1080
        overlayHeight = defaults.object(forKey: Self.overlayHeightKey) as? Double ?? 142

        var continuation: AsyncStream<Void>.Continuation!
        translationSignals = AsyncStream(bufferingPolicy: .bufferingNewest(1)) {
            continuation = $0
        }
        translationContinuation = continuation

        reader.onCaption = { [weak self] caption in
            Task { @MainActor in
                self?.receive(caption)
            }
        }
        reader.onSegments = { [weak self] segments in
            Task { @MainActor in
                self?.receive(segments: segments)
            }
        }
        reader.onStatus = { [weak self] readerStatus in
            Task { @MainActor in
                guard let self else { return }
                self.receive(readerStatus)
            }
        }
        reader.setChromeCaptionWindowHidden(hideChromeCaptionWindow)
        status = text(statusEnglish, statusChinese)
    }

    func start() {
        guard isRunning == false, permissionRetryTask == nil else { return }

        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            setStatus(
                "Allow Chrome Caption Bridge in System Settings → Privacy & Security → Accessibility.",
                "请在系统设置 → 隐私与安全性 → 辅助功能中允许 Chrome Caption Bridge。"
            )
            waitForAccessibilityPermission()
            return
        }

        beginReading()
    }

    private func beginReading() {
        isRunning = true
        setStatus("Waiting for Chrome Live Caption", "等待 Chrome Live Caption")
        reader.start()
    }

    func stop() {
        permissionRetryTask?.cancel()
        permissionRetryTask = nil
        if isRecordingTranscript {
            stopTranscriptRecording()
        }
        guard isRunning else {
            setStatus("Paused", "已暂停")
            return
        }
        reader.stop()
        isRunning = false
        setStatus("Paused", "已暂停")
    }

    func toggle() {
        isRunning ? stop() : start()
    }

    func setOverlayVisible(_ visible: Bool) {
        isOverlayVisible = visible
    }

    func canSelectSourceLanguage(_ language: CaptionSourceLanguage) -> Bool {
        language.isLocallySupported
            && (language.code == "auto" || language.code != targetLanguageCode)
    }

    func canSelectTargetLanguage(_ language: TranslationTargetLanguage) -> Bool {
        sourceLanguageCode == "auto" || sourceLanguageCode != language.code
    }

    func resizeOverlay(width: Double, height: Double) {
        // Keep the panel usable while allowing a genuinely compact caption box.
        overlayWidth = min(max(width, 280), 1800)
        overlayHeight = min(max(height, 80), 420)
    }

    func resetAppearance() {
        translatedFontSize = 26
        sourceFontSize = 19
        backgroundOpacity = 0.78
        captionLineLimit = 2
        resizeOverlay(width: 1080, height: 142)
    }

    func toggleTranscriptRecording() {
        isRecordingTranscript ? stopTranscriptRecording() : startTranscriptRecording()
    }

    func openTranscriptFolder() {
        do {
            let folder = try transcriptFolderURL()
            NSWorkspace.shared.open(folder)
        } catch {
            setStatus(
                "Couldn’t open the transcript folder: \(error.localizedDescription)",
                "无法打开记录文件夹：\(error.localizedDescription)"
            )
        }
    }

    func finalizeTranscriptBeforeTermination() {
        if isRecordingTranscript {
            appendNewTranscriptSegments(from: latestSegments)
            isRecordingTranscript = false
        }
        if pendingTranscriptSave || transcriptEntries.isEmpty == false {
            saveTranscript()
        }
    }

    func runTranslation(using session: TranslationSession) async {
        if session.sourceLanguage != nil {
            do {
                if AXIsProcessTrusted() {
                    setStatus("Preparing the on-device translation model…", "正在准备本地翻译模型…")
                }
                try await session.prepareTranslation()
            } catch is CancellationError {
                return
            } catch {
                setStatus(
                    "Translation model isn’t ready: \(error.localizedDescription)",
                    "翻译模型未就绪：\(error.localizedDescription)"
                )
                return
            }
        } else if englishText.isEmpty {
            setStatus("Waiting for captions to detect the language", "等待字幕以自动识别语言")
        }

        if englishText.isEmpty == false {
            translationContinuation.yield(())
        }

        for await _ in translationSignals {
            if Task.isCancelled { return }

            let source = englishText
            if source.isEmpty == false, source != lastDisplayTranslationSource {
                do {
                    let response = try await session.translate(source)
                    lastDisplayTranslationSource = source
                    if source == englishText {
                        chineseText = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let englishSourceName = Self.languageName(response.sourceLanguage, appLanguage: .english)
                        let chineseSourceName = Self.languageName(response.sourceLanguage, appLanguage: .simplifiedChinese)
                        let englishTargetName = Self.languageName(response.targetLanguage, appLanguage: .english)
                        let chineseTargetName = Self.languageName(response.targetLanguage, appLanguage: .simplifiedChinese)
                        setStatus(
                            "Chrome \(englishSourceName) → \(englishTargetName)",
                            "Chrome \(chineseSourceName) → \(chineseTargetName)"
                        )
                    } else {
                        translationContinuation.yield(())
                    }
                } catch is CancellationError {
                    return
                } catch {
                    setStatus(
                        "Translation failed: \(error.localizedDescription)",
                        "翻译失败：\(error.localizedDescription)"
                    )
                }
            }

            if let index = transcriptEntries.firstIndex(where: { $0.chinese == nil }) {
                let entryID = transcriptEntries[index].id
                let entryText = transcriptEntries[index].english
                do {
                    let response = try await session.translate(entryText)
                    if let currentIndex = transcriptEntries.firstIndex(where: { $0.id == entryID }) {
                        transcriptEntries[currentIndex].chinese = response.targetText
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    // Preserve the English transcript even if one translated segment fails.
                    if let currentIndex = transcriptEntries.firstIndex(where: { $0.id == entryID }) {
                        transcriptEntries[currentIndex].chinese = ""
                    }
                }

                if transcriptEntries.contains(where: { $0.chinese == nil }) {
                    translationContinuation.yield(())
                }
            }

            if pendingTranscriptSave,
               transcriptEntries.contains(where: { $0.chinese == nil }) == false {
                saveTranscript()
            }
        }
    }

    private func receive(_ caption: String) {
        englishText = caption
        setStatus("Translating…", "正在翻译…")
        translationContinuation.yield(())
    }

    private func receive(_ readerStatus: ChromeCaptionReaderStatus) {
        switch readerStatus {
        case .accessibilityPermissionRequired:
            setStatus("Accessibility permission is required", "需要辅助功能权限")
        case .waitingForChrome:
            setStatus("Waiting for Google Chrome", "等待 Google Chrome")
        case .waitingForLiveCaption:
            setStatus("Waiting for Chrome Live Caption", "等待 Chrome Live Caption")
        case .waitingForSpeech:
            setStatus("Live Caption is on — waiting for speech", "Live Caption 已开启，等待语音")
        case .reading:
            setStatus("Reading Chrome captions", "正在读取 Chrome 字幕")
        case .cannotHideCaptionWindow:
            setStatus(
                "Chrome didn’t allow its caption window to be hidden",
                "Chrome 不允许隐藏原字幕窗口"
            )
        }
    }

    private func receive(segments: [String]) {
        latestSegments = segments
        guard isRecordingTranscript else { return }

        let stableSegments = Array(segments.dropLast())
        if recordingBaselineReady == false {
            previousStableSegments = stableSegments
            recordingBaselineReady = true
            return
        }

        appendNewTranscriptSegments(from: stableSegments)
    }

    private func startTranscriptRecording() {
        transcriptSaveTimeoutTask?.cancel()
        transcriptEntries.removeAll()
        transcriptEntryCount = 0
        recordingStartedAt = Date()
        previousStableSegments = Array(latestSegments.dropLast())
        recordingBaselineReady = latestSegments.isEmpty == false
        pendingTranscriptSave = false
        isRecordingTranscript = true
        setStatus("Recording transcript…", "会议记录中…")
    }

    private func stopTranscriptRecording() {
        guard isRecordingTranscript else { return }
        appendNewTranscriptSegments(from: latestSegments)
        isRecordingTranscript = false
        pendingTranscriptSave = true
        setStatus("Finishing transcript…", "正在完成会议记录…")
        translationContinuation.yield(())

        transcriptSaveTimeoutTask?.cancel()
        transcriptSaveTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard let self, self.pendingTranscriptSave else { return }
            self.saveTranscript()
        }
    }

    private func appendNewTranscriptSegments(from currentSegments: [String]) {
        guard currentSegments.isEmpty == false else { return }

        let maximumOverlap = min(previousStableSegments.count, currentSegments.count)
        var overlap = 0
        if maximumOverlap > 0 {
            for candidate in stride(from: maximumOverlap, through: 1, by: -1) {
                if Array(previousStableSegments.suffix(candidate)) == Array(currentSegments.prefix(candidate)) {
                    overlap = candidate
                    break
                }
            }
        }

        let additions = currentSegments.dropFirst(overlap)
        let startedAt = recordingStartedAt ?? Date()
        for segment in additions where segment.isEmpty == false {
            let normalizedSegment = normalizedTranscriptSegment(segment)
            let isRecentDuplicate = transcriptEntries.suffix(120).contains {
                normalizedTranscriptSegment($0.english) == normalizedSegment
            }
            guard isRecentDuplicate == false else { continue }

            transcriptEntries.append(
                TranscriptEntry(
                    elapsed: Date().timeIntervalSince(startedAt),
                    english: segment,
                    chinese: nil
                )
            )
        }

        previousStableSegments = currentSegments
        transcriptEntryCount = transcriptEntries.count
        if additions.isEmpty == false {
            translationContinuation.yield(())
        }
    }

    private func saveTranscript() {
        transcriptSaveTimeoutTask?.cancel()
        transcriptSaveTimeoutTask = nil
        pendingTranscriptSave = false

        guard transcriptEntries.isEmpty == false else {
            setStatus("No captions were detected to save", "没有检测到可保存的会议字幕")
            return
        }

        do {
            let folder = try transcriptFolderURL()
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let fileURL = folder.appendingPathComponent(
                "meeting_\(formatter.string(from: recordingStartedAt ?? Date())).txt"
            )

            let headerFormatter = DateFormatter()
            headerFormatter.dateStyle = .long
            headerFormatter.timeStyle = .medium
            var lines = [
                text("Chrome Caption Bridge Transcript", "Chrome Caption Bridge 会议记录"),
                text(
                    "Started: \(headerFormatter.string(from: recordingStartedAt ?? Date()))",
                    "开始时间：\(headerFormatter.string(from: recordingStartedAt ?? Date()))"
                ),
                "",
            ]

            for entry in transcriptEntries {
                lines.append("[\(formatElapsed(entry.elapsed))]")
                if let chinese = entry.chinese, chinese.isEmpty == false {
                    lines.append(text("Translation: \(chinese)", "译文：\(chinese)"))
                }
                lines.append(text("Original: \(entry.english)", "原文：\(entry.english)"))
                lines.append("")
            }

            try lines.joined(separator: "\n").write(
                to: fileURL,
                atomically: true,
                encoding: .utf8
            )
            lastTranscriptURL = fileURL
            setStatus(
                "Transcript saved: \(fileURL.lastPathComponent)",
                "会议记录已保存：\(fileURL.lastPathComponent)"
            )
            transcriptEntries.removeAll()
            transcriptEntryCount = 0
            recordingStartedAt = nil
        } catch {
            setStatus(
                "Couldn’t save the transcript: \(error.localizedDescription)",
                "保存会议记录失败：\(error.localizedDescription)"
            )
        }
    }

    private func transcriptFolderURL() throws -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = documents.appendingPathComponent("Chrome Caption Bridge Transcripts", isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder,
            withIntermediateDirectories: true,
            attributes: nil
        )
        return folder
    }

    private func formatElapsed(_ elapsed: TimeInterval) -> String {
        let totalSeconds = max(0, Int(elapsed))
        return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    private func normalizedTranscriptSegment(_ text: String) -> String {
        text
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func makeTranslationConfiguration(
        _ sourceLanguageCode: String,
        _ targetLanguageCode: String
    ) -> TranslationSession.Configuration {
        TranslationSession.Configuration(
            source: sourceLanguageCode == "auto"
                ? nil
                : Locale.Language(identifier: sourceLanguageCode),
            target: Locale.Language(identifier: targetLanguageCode)
        )
    }

    func text(_ english: String, _ chinese: String) -> String {
        appLanguage == .english ? english : chinese
    }

    private func setStatus(_ english: String, _ chinese: String) {
        statusEnglish = english
        statusChinese = chinese
        status = text(english, chinese)
    }

    private static func languageName(
        _ language: Locale.Language,
        appLanguage: AppLanguage
    ) -> String {
        let identifier = language.maximalIdentifier.lowercased()
        if let match = sourceLanguages.first(where: {
            identifier == $0.code.lowercased()
                || identifier.hasPrefix($0.code.lowercased() + "-")
        }) {
            return match.displayName(in: appLanguage)
        }
        if let match = targetLanguages.first(where: {
            identifier == $0.code.lowercased()
                || identifier.hasPrefix($0.code.lowercased() + "-")
        }) {
            return match.displayName(in: appLanguage)
        }
        return appLanguage == .english ? "Original" : "原文"
    }

    private func saveAppearance() {
        let defaults = UserDefaults.standard
        defaults.set(translatedFontSize, forKey: Self.translatedFontSizeKey)
        defaults.set(sourceFontSize, forKey: Self.sourceFontSizeKey)
        defaults.set(backgroundOpacity, forKey: Self.backgroundOpacityKey)
        defaults.set(captionLineLimit, forKey: Self.captionLineLimitKey)
        defaults.set(overlayWidth, forKey: Self.overlayWidthKey)
        defaults.set(overlayHeight, forKey: Self.overlayHeightKey)
    }

    private func waitForAccessibilityPermission() {
        permissionRetryTask = Task { [weak self] in
            while Task.isCancelled == false {
                try? await Task.sleep(nanoseconds: 750_000_000)
                guard let self else { return }

                if AXIsProcessTrusted() {
                    self.permissionRetryTask = nil
                    self.beginReading()
                    return
                }
            }
        }
    }
}

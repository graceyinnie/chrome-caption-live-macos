import AppKit
import ApplicationServices
import Foundation

enum ChromeCaptionReaderStatus: Sendable {
    case accessibilityPermissionRequired
    case waitingForChrome
    case waitingForLiveCaption
    case waitingForSpeech
    case reading
    case cannotHideCaptionWindow
}

final class ChromeCaptionReader: @unchecked Sendable {
    var onCaption: (@Sendable (String) -> Void)?
    var onSegments: (@Sendable ([String]) -> Void)?
    var onStatus: (@Sendable (ChromeCaptionReaderStatus) -> Void)?

    private let queue = DispatchQueue(label: "com.local.ChromeCaptionBridge.reader", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private var lastCaption = ""
    private var lastSegments: [String] = []
    private var shouldHideCaptionWindow = false
    private var hiddenCaptionWindow: AXUIElement?
    private var originalCaptionPosition: CGPoint?
    private let hiddenCaptionPosition = CGPoint(x: -10_000, y: -10_000)
    private let fallbackVisibleCaptionPosition = CGPoint(x: 80, y: 120)

    func start() {
        guard timer == nil else { return }

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(220), leeway: .milliseconds(40))
        timer.setEventHandler { [weak self] in
            self?.poll()
        }
        self.timer = timer
        timer.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        queue.sync {
            restoreCaptionWindowIfNeeded()
        }
    }

    func setChromeCaptionWindowHidden(_ hidden: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.shouldHideCaptionWindow = hidden
            if hidden == false {
                self.restoreCaptionWindowIfNeeded()
            }
        }
    }

    private func poll() {
        guard AXIsProcessTrusted() else {
            onStatus?(.accessibilityPermissionRequired)
            return
        }

        guard let chrome = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.google.Chrome"
        ).first else {
            onStatus?(.waitingForChrome)
            return
        }

        let application = AXUIElementCreateApplication(chrome.processIdentifier)
        guard let windows = copyElements(application, attribute: kAXWindowsAttribute as String),
              let captionWindow = windows.first(where: isLiveCaptionWindow) else {
            onStatus?(.waitingForLiveCaption)
            return
        }

        if shouldHideCaptionWindow {
            hideCaptionWindow(captionWindow)
        } else {
            restoreCaptionWindowIfNeeded()
            recoverCaptionWindowIfStranded(captionWindow)
        }

        var values: [String] = []
        collectStaticText(from: captionWindow, depth: 0, values: &values)

        let cleaned = values
            .map(normalize)
            .filter { $0.isEmpty == false && $0 != "Live Caption" }

        guard cleaned.isEmpty == false else {
            onStatus?(.waitingForSpeech)
            return
        }

        if cleaned != lastSegments {
            lastSegments = cleaned
            onSegments?(cleaned)
        }

        // Chrome exposes the rolling caption as multiple static-text nodes. Keeping
        // the newest two nodes gives translation enough context without repeatedly
        // translating the entire expanded caption history.
        let caption = cleaned.suffix(2).joined(separator: " ")
        guard caption != lastCaption else { return }

        lastCaption = caption
        onStatus?(.reading)
        onCaption?(caption)
    }

    private func isLiveCaptionWindow(_ window: AXUIElement) -> Bool {
        let title = copyString(window, attribute: kAXTitleAttribute as String) ?? ""
        return title.localizedCaseInsensitiveContains("Live Caption")
    }

    private func collectStaticText(
        from element: AXUIElement,
        depth: Int,
        values: inout [String]
    ) {
        guard depth < 16 else { return }

        if copyString(element, attribute: kAXRoleAttribute as String) == (kAXStaticTextRole as String) {
            if let value = copyString(element, attribute: kAXValueAttribute as String)
                ?? copyString(element, attribute: kAXTitleAttribute as String) {
                values.append(value)
            }
        }

        guard let children = copyElements(element, attribute: kAXChildrenAttribute as String) else {
            return
        }

        for child in children {
            collectStaticText(from: child, depth: depth + 1, values: &values)
        }
    }

    private func copyString(_ element: AXUIElement, attribute: String) -> String? {
        var rawValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &rawValue) == .success else {
            return nil
        }
        return rawValue as? String
    }

    private func copyElements(_ element: AXUIElement, attribute: String) -> [AXUIElement]? {
        var rawValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &rawValue) == .success else {
            return nil
        }
        return rawValue as? [AXUIElement]
    }

    private func hideCaptionWindow(_ window: AXUIElement) {
        if let hiddenCaptionWindow, CFEqual(hiddenCaptionWindow, window) == false {
            restoreCaptionWindowIfNeeded()
        }

        if hiddenCaptionWindow == nil {
            hiddenCaptionWindow = window
            originalCaptionPosition = visibleRestorePosition(
                copyPoint(window, attribute: kAXPositionAttribute as String)
            )
        }

        // Keep Chrome's caption bubble alive for Accessibility, but place it well
        // outside every display so only the bilingual overlay remains visible.
        var hiddenPosition = hiddenCaptionPosition
        guard let value = AXValueCreate(.cgPoint, &hiddenPosition) else { return }
        let result = AXUIElementSetAttributeValue(
            window,
            kAXPositionAttribute as CFString,
            value
        )
        if result != .success {
            onStatus?(.cannotHideCaptionWindow)
        }
    }

    private func restoreCaptionWindowIfNeeded() {
        guard let window = hiddenCaptionWindow else {
            originalCaptionPosition = nil
            return
        }

        var position = visibleRestorePosition(originalCaptionPosition)
        guard let value = AXValueCreate(.cgPoint, &position) else {
            hiddenCaptionWindow = nil
            originalCaptionPosition = nil
            return
        }

        AXUIElementSetAttributeValue(
            window,
            kAXPositionAttribute as CFString,
            value
        )
        hiddenCaptionWindow = nil
        originalCaptionPosition = nil
    }

    private func recoverCaptionWindowIfStranded(_ window: AXUIElement) {
        guard let currentPosition = copyPoint(window, attribute: kAXPositionAttribute as String),
              isHiddenCaptionPosition(currentPosition) else {
            return
        }

        var visiblePosition = fallbackVisibleCaptionPosition
        guard let value = AXValueCreate(.cgPoint, &visiblePosition) else { return }
        AXUIElementSetAttributeValue(
            window,
            kAXPositionAttribute as CFString,
            value
        )
    }

    private func visibleRestorePosition(_ position: CGPoint?) -> CGPoint {
        guard let position, isHiddenCaptionPosition(position) == false else {
            return fallbackVisibleCaptionPosition
        }
        return position
    }

    private func isHiddenCaptionPosition(_ position: CGPoint) -> Bool {
        position.x <= hiddenCaptionPosition.x + 500
            || position.y <= hiddenCaptionPosition.y + 500
    }

    private func copyPoint(_ element: AXUIElement, attribute: String) -> CGPoint? {
        var rawValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &rawValue) == .success,
              let rawValue,
              CFGetTypeID(rawValue) == AXValueGetTypeID() else {
            return nil
        }

        let value = rawValue as! AXValue
        guard
              AXValueGetType(value) == .cgPoint else {
            return nil
        }

        var point = CGPoint.zero
        guard AXValueGetValue(value, .cgPoint, &point) else { return nil }
        return point
    }

    private func normalize(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

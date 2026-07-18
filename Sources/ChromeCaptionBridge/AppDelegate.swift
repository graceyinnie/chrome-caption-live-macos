import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = BridgeModel()
    private var overlayPanel: NSPanel?
    private let positionXKey = "overlayPositionX"
    private let positionYKey = "overlayPositionY"

    func applicationDidFinishLaunching(_ notification: Notification) {
        createOverlayPanel()
        model.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.finalizeTranscriptBeforeTermination()
        model.stop()
    }

    func recenterOverlay() {
        guard let panel = overlayPanel,
              let screen = NSScreen.main ?? NSScreen.screens.first else {
            return
        }

        let visible = screen.visibleFrame
        let x = visible.midX - panel.frame.width / 2
        let y = visible.maxY - panel.frame.height - 24
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()
    }

    func showOverlay() {
        guard let panel = overlayPanel else { return }
        model.setOverlayVisible(true)
        panel.orderFrontRegardless()
        model.start()
    }

    func hideOverlay() {
        model.stop()
        model.setOverlayVisible(false)
        overlayPanel?.orderOut(nil)
    }

    private func createOverlayPanel() {
        let panel = NSPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: model.overlayWidth,
                height: model.overlayHeight
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = false
        panel.isMovableByWindowBackground = true
        panel.delegate = self
        panel.contentView = DraggableHostingView(
            rootView: TranslationHostView(model: model, close: { [weak self] in
                self?.hideOverlay()
            })
        )

        overlayPanel = panel
        model.onOverlaySizeChange = { [weak self] width, height in
            guard let panel = self?.overlayPanel else { return }
            panel.setContentSize(NSSize(width: width, height: height))
        }
        restoreOverlayPosition()
        panel.orderFrontRegardless()
    }

    private func restoreOverlayPosition() {
        guard let panel = overlayPanel else { return }

        let defaults = UserDefaults.standard
        if defaults.object(forKey: positionXKey) != nil,
           defaults.object(forKey: positionYKey) != nil {
            let origin = NSPoint(
                x: defaults.double(forKey: positionXKey),
                y: defaults.double(forKey: positionYKey)
            )
            let candidateFrame = NSRect(origin: origin, size: panel.frame.size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(candidateFrame) }) {
                panel.setFrameOrigin(origin)
                return
            }
        }

        recenterOverlay()
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowDidMove(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel else { return }
        UserDefaults.standard.set(panel.frame.origin.x, forKey: positionXKey)
        UserDefaults.standard.set(panel.frame.origin.y, forKey: positionYKey)
    }
}

private final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool {
        guard let event = NSApp.currentEvent else { return true }
        let location = convert(event.locationInWindow, from: nil)

        // Leave the right-side controls to SwiftUI. Otherwise AppKit treats the
        // resize grip as window background and moves the panel instead of resizing.
        return location.x < bounds.maxX - 56
    }
}

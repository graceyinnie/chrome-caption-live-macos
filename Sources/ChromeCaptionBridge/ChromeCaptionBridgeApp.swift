import SwiftUI

@main
struct ChromeCaptionBridgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Chrome Caption Bridge", systemImage: "captions.bubble.fill") {
            MenuContentView(
                model: appDelegate.model,
                recenter: appDelegate.recenterOverlay,
                showOverlay: appDelegate.showOverlay,
                hideOverlay: appDelegate.hideOverlay
            )
        }
        .menuBarExtraStyle(.window)
    }
}

import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let icon = Self.bundledIcon() {
            NSApp.applicationIconImage = icon
            return
        }

        // SwiftPM launches do not have the wrapped app resources, so keep a
        // runtime fallback for the About panel and development runs.
        let renderer = ImageRenderer(content: AppIconView())
        renderer.scale = 1.0
        if let image = renderer.nsImage {
            NSApp.applicationIconImage = image
        }
    }

    private static func bundledIcon() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }
}

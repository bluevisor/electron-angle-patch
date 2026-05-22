import SwiftUI
import AppKit

/// Contents of the menu-bar dropdown. Renders into a native NSMenu via
/// `.menuBarExtraStyle(.menu)`, so only menu-compatible children are used:
/// `Toggle`, `Button`, `Menu`, `Divider`, `Section`.
struct MenuContent: View {
    @ObservedObject var model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Section {
            Text(statusTitle)
            Text(statusDetail)
        }

        Divider()

        if model.apps.isEmpty {
            Text("No Electron Apps Found")
        } else {
            Section("Applications") {
                ForEach(model.apps) { app in
                    // Toggle inside a menu renders with a system checkmark when isOn.
                    Toggle(app.name, isOn: bindingForToggle(app))
                }
            }
        }

        Divider()

        Button("Refresh App List") { model.refresh() }

        Button("Patch All Apps") { model.patchAll() }
            .disabled(model.apps.isEmpty || model.apps.allSatisfy(\.isPatched))

        Button("Restore All Apps") { model.unpatchAll() }
            .disabled(model.apps.isEmpty || model.apps.allSatisfy { !$0.isPatched })

        if let err = model.lastError {
            Divider()
            Text("Last Error: \(err.truncatedForMenu)")
        }

        Divider()

        Button("Settings…") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
            // Bring the settings window to the front after SwiftUI creates it.
            DispatchQueue.main.async {
                for window in NSApp.windows where window.canBecomeKey {
                    window.makeKeyAndOrderFront(nil)
                }
            }
        }
        .keyboardShortcut(",", modifiers: .command)

        Divider()

        Button("About Electron Angle Patch") {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.orderFrontStandardAboutPanel(nil)
        }

        Button("Quit Electron Angle Patch") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    private func bindingForToggle(_ app: ElectronApp) -> Binding<Bool> {
        Binding(
            get: { app.isPatched },
            set: { _ in model.toggle(app) }
        )
    }

    private var statusTitle: String {
        if model.issueCount > 0 {
            return model.issueCount == 1 ? "1 App Needs Attention" : "\(model.issueCount) Apps Need Attention"
        }
        if model.apps.isEmpty {
            return "Watching Applications"
        }
        return "Electron Angle Patch Ready"
    }

    private var statusDetail: String {
        if model.apps.isEmpty {
            return "/Applications and ~/Applications"
        }
        return "\(model.patchedCount) Patched, \(model.originalCount) Original"
    }
}

private extension String {
    var truncatedForMenu: String {
        guard count > 64 else { return self }
        return String(prefix(61)) + "..."
    }
}

import AppKit
import SwiftUI

/// Standard macOS Settings window — opened via the "Settings…" menu item
/// (or ⌘,). Uses `.formStyle(.grouped)` so it gets the native sectioned look.
struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }

            applicationsTab
                .tabItem { Label("Applications", systemImage: "app") }
        }
        .frame(width: 620, height: 430)
    }

    private var generalTab: some View {
        Form {
            Section("Status") {
                StatusSummary(model: model)
            }

            Section {
                Toggle("Patch newly installed apps automatically",
                       isOn: $model.autoPatch)
                Toggle("Re-patch apps after they update",
                       isOn: $model.autoRepatch)
            } footer: {
                Text("New apps are detected in /Applications and ~/Applications. "
                   + "Re-patching runs when an Electron app is overwritten by an update.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Launch at login", isOn: $model.launchAtLogin)
            } footer: {
                Text("Adds Electron Angle Patch to your login items via SMAppService.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var applicationsTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(applicationsSummary)
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    model.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }

                Button {
                    model.patchAll()
                } label: {
                    Label("Patch All", systemImage: "checkmark.seal")
                }
                .disabled(model.apps.isEmpty || model.apps.allSatisfy(\.isPatched))

                Button {
                    model.unpatchAll()
                } label: {
                    Label("Restore All", systemImage: "arrow.uturn.backward")
                }
                .disabled(model.apps.isEmpty || model.apps.allSatisfy { !$0.isPatched })
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            if model.apps.isEmpty {
                ContentUnavailableView(
                    "No Electron Apps Found",
                    systemImage: "magnifyingglass",
                    description: Text("Apps in /Applications and ~/Applications appear here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.apps) { app in
                    AppRow(app: app, isPatched: bindingForToggle(app))
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }

    private var applicationsSummary: String {
        if model.apps.isEmpty {
            return "No applications"
        }
        return "\(model.apps.count) Applications"
    }

    private func bindingForToggle(_ app: ElectronApp) -> Binding<Bool> {
        Binding(
            get: { app.isPatched },
            set: { _ in model.toggle(app) }
        )
    }
}

private struct StatusSummary: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.16))
                Image(systemName: statusSymbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(statusColor)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(statusTitle)
                    .font(.headline)
                Text(statusDetail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                model.refresh()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .padding(.vertical, 2)

        if let lastError = model.lastError {
            Label(lastError, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
                .font(.callout)
        }
    }

    private var statusTitle: String {
        if model.issueCount > 0 {
            return "Needs Attention"
        }
        if model.apps.isEmpty {
            return "Watching Applications"
        }
        return "Ready"
    }

    private var statusDetail: String {
        if model.issueCount > 0 {
            return model.issueCount == 1
                ? "1 tracked app needs re-patching"
                : "\(model.issueCount) tracked apps need re-patching"
        }
        if model.apps.isEmpty {
            return "/Applications and ~/Applications"
        }
        return "\(model.patchedCount) patched, \(model.originalCount) original"
    }

    private var statusSymbol: String {
        if model.issueCount > 0 { return "exclamationmark.triangle.fill" }
        if model.apps.isEmpty { return "binoculars" }
        return "checkmark.circle.fill"
    }

    private var statusColor: Color {
        if model.issueCount > 0 { return .orange }
        if model.apps.isEmpty { return .secondary }
        return .green
    }
}

private struct AppRow: View {
    let app: ElectronApp
    @Binding var isPatched: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable()
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .lineLimit(1)
                Text(app.url.deletingLastPathComponent().path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 12)

            Text(isPatched ? "Patched" : "Original")
                .font(.caption)
                .foregroundStyle(isPatched ? .green : .secondary)
                .frame(width: 58, alignment: .trailing)

            Toggle("Patched", isOn: $isPatched)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}

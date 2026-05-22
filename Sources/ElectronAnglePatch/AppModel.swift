import Foundation
import SwiftUI
import Combine
import ServiceManagement

final class AppModel: ObservableObject {

    static let scanRoots: [URL] = [
        URL(fileURLWithPath: "/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
    ]

    @Published private(set) var apps: [ElectronApp] = []
    @Published private(set) var lastError: String?

    @Published var autoPatch: Bool {
        didSet { UserDefaults.standard.set(autoPatch, forKey: "autoPatch") }
    }
    @Published var autoRepatch: Bool {
        didSet { UserDefaults.standard.set(autoRepatch, forKey: "autoRepatch") }
    }
    @Published var launchAtLogin: Bool {
        didSet { applyLaunchAtLogin() }
    }

    private lazy var watcher: Watcher = Watcher { [weak self] _ in
        // Already on main queue (FSEventStreamSetDispatchQueue(stream, .main)).
        self?.handleFilesystemChange()
    }

    init() {
        self.autoPatch = UserDefaults.standard.bool(forKey: "autoPatch")
        if UserDefaults.standard.object(forKey: "autoRepatch") == nil {
            UserDefaults.standard.set(true, forKey: "autoRepatch")
        }
        self.autoRepatch = UserDefaults.standard.bool(forKey: "autoRepatch")
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        refresh()
        rearmWatcher()
    }

    // MARK: derived

    /// Tracked apps whose patched state has drifted (e.g. an update reverted it).
    var hasIssues: Bool {
        issueCount > 0
    }

    var patchedCount: Int {
        apps.filter(\.isPatched).count
    }

    var originalCount: Int {
        apps.count - patchedCount
    }

    var issueCount: Int {
        let tracked = Set(State.read())
        return apps.filter { tracked.contains($0.url) && !$0.isPatched }.count
    }

    // MARK: discovery + refresh

    func refresh() {
        var combined = Self.discover()
        for url in State.read() where !combined.contains(where: { $0.url == url }) {
            if FileManager.default.fileExists(atPath: url.path) {
                combined.append(ElectronApp(url: url))
            }
        }
        apps = combined.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    static func discover() -> [ElectronApp] {
        var found: [ElectronApp] = []
        for root in scanRoots {
            guard let entries = try? FileManager.default
                    .contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { continue }
            for entry in entries where entry.pathExtension == "app" {
                let app = ElectronApp(url: entry)
                if app.isElectron { found.append(app) }
            }
        }
        return found
    }

    // MARK: actions

    func toggle(_ app: ElectronApp) {
        runOp {
            if app.isPatched {
                try Patcher.unpatch(app); State.remove(app.url)
            } else {
                try Patcher.patch(app);   State.add(app.url)
            }
        } onError: { self.lastError = "\(app.name): \($0.localizedDescription)" }
        refresh()
        rearmWatcher()
    }

    func patchAll() {
        for app in apps where !app.isPatched {
            runOp {
                try Patcher.patch(app); State.add(app.url)
            } onError: { self.lastError = "\(app.name): \($0.localizedDescription)" }
        }
        refresh()
        rearmWatcher()
    }

    func unpatchAll() {
        for app in apps where app.isPatched {
            runOp {
                try Patcher.unpatch(app); State.remove(app.url)
            } onError: { self.lastError = "\(app.name): \($0.localizedDescription)" }
        }
        refresh()
        rearmWatcher()
    }

    // MARK: monitoring

    private func rearmWatcher() {
        var paths = Self.scanRoots
        paths.append(contentsOf: State.read())
        watcher.restart(paths: paths)
    }

    private func handleFilesystemChange() {
        let beforeAll     = Set(apps.map(\.url))
        let beforePatched = Set(apps.filter(\.isPatched).map(\.url))
        refresh()
        let afterAll      = Set(apps.map(\.url))
        let newInstalls   = afterAll.subtracting(beforeAll)

        if autoPatch {
            for url in newInstalls {
                guard let app = apps.first(where: { $0.url == url }), !app.isPatched else { continue }
                runOp {
                    try Patcher.patch(app); State.add(app.url)
                } onError: { self.lastError = "\(app.name): \($0.localizedDescription)" }
            }
        }

        if autoRepatch {
            for url in State.read() {
                guard let app = apps.first(where: { $0.url == url }) else { continue }
                if beforePatched.contains(url) && !app.isPatched {
                    runOp {
                        try Patcher.patch(app)
                    } onError: { self.lastError = "\(app.name): \($0.localizedDescription)" }
                }
            }
        }

        refresh()
        rearmWatcher()
    }

    // MARK: launch at login

    private func applyLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if launchAtLogin { try service.register() }
            else             { try service.unregister() }
        } catch {
            lastError = "Launch at login: \(error.localizedDescription)"
        }
    }

    // MARK: util

    private func runOp(_ block: () throws -> Void, onError: (Error) -> Void) {
        do { try block() } catch { onError(error) }
    }
}

//
//  electron-angle-patch.swift
//  Sketch: a Swift port of electron-angle-patch.sh with FSEvents-based monitoring.
//
//  Compile:  swiftc -O electron-angle-patch.swift -o electron-angle-patch
//  Run:      ./electron-angle-patch scan
//
//  Production version would split into a SwiftPM project with ArgumentParser
//  and unit tests, sign + notarize the binary, and ship as a .pkg.
//

import Foundation
import CoreServices   // FSEvents, LSRegisterURL

// MARK: - Logging

enum Log {
    static func info(_ s: String)  { print("\u{1b}[1;34m▸\u{1b}[0m \(s)") }
    static func ok(_ s: String)    { print("\u{1b}[1;32m✓\u{1b}[0m \(s)") }
    static func warn(_ s: String)  { FileHandle.standardError.write(Data("\u{1b}[1;33m!\u{1b}[0m \(s)\n".utf8)) }
    static func fail(_ s: String)  { FileHandle.standardError.write(Data("\u{1b}[1;31m✗\u{1b}[0m \(s)\n".utf8)) }
}

// MARK: - Config

enum Config {
    static let angleFlag = "--use-angle=gl"

    static let scanRoots: [URL] = [
        URL(fileURLWithPath: "/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
    ]

    static let stateDir: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/state/electron-angle-patch")
    static var stateFile: URL { stateDir.appendingPathComponent("patched.list") }
}

// MARK: - App model

struct ElectronApp: Equatable {
    let url: URL
    var infoPlistURL: URL { url.appendingPathComponent("Contents/Info.plist") }
    var macOSDir: URL     { url.appendingPathComponent("Contents/MacOS") }

    func plist() -> NSMutableDictionary? {
        NSMutableDictionary(contentsOf: infoPlistURL)
    }

    func currentExec() -> String?  { plist()?["CFBundleExecutable"] as? String }
    func originalExec() -> String? { plist()?["OriginalCFBundleExecutable"] as? String }

    /// True iff Contents/Frameworks contains an Electron or Chromium framework bundle.
    var isElectron: Bool {
        let frameworks = url.appendingPathComponent("Contents/Frameworks")
        guard let entries = try? FileManager.default
                .contentsOfDirectory(at: frameworks, includingPropertiesForKeys: nil) else {
            return false
        }
        return entries.contains { e in
            let n = e.lastPathComponent
            return n == "Electron Framework.framework"
                || n.hasSuffix("Chrome Framework.framework")
                || n.hasSuffix("Chromium Framework.framework")
        }
    }

    var isPatched: Bool {
        guard let exec = currentExec(), exec.hasSuffix("-patch") else { return false }
        return FileManager.default.isExecutableFile(atPath: macOSDir.appendingPathComponent(exec).path)
    }
}

// MARK: - Patcher

enum Patcher {

    /// Derive wrapper name from original executable. "Google Chrome" → "Chrome-patch".
    static func wrapperName(for original: String) -> String {
        let last = original.split(separator: " ").last.map(String.init) ?? original
        return "\(last)-patch"
    }

    static func patch(_ app: ElectronApp) throws {
        guard app.isElectron else { throw PatchError.notElectron(app.url) }
        if app.isPatched { Log.ok("Already patched: \(app.url.path)"); return }
        guard let plist = app.plist(),
              let orig  = plist["CFBundleExecutable"] as? String else {
            throw PatchError.noExec(app.url)
        }

        let wrapper    = wrapperName(for: orig)
        let wrapperURL = app.macOSDir.appendingPathComponent(wrapper)

        let script = """
        #!/bin/bash
        exec "$(dirname "$0")/\(orig)" \(Config.angleFlag) "$@"
        """
        try script.write(to: wrapperURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                              ofItemAtPath: wrapperURL.path)

        plist["OriginalCFBundleExecutable"] = orig
        plist["CFBundleExecutable"]         = wrapper
        plist.write(to: app.infoPlistURL, atomically: true)

        try adhocResign(app.url)
        try clearQuarantine(app.url)
        registerWithLaunchServices(app.url)

        State.add(app.url)
        Log.ok("Patched \(app.url.path)  (\(orig) → \(wrapper))")
    }

    static func unpatch(_ app: ElectronApp) throws {
        guard app.isPatched,
              let plist    = app.plist(),
              let current  = plist["CFBundleExecutable"] as? String,
              let original = plist["OriginalCFBundleExecutable"] as? String else {
            Log.warn("Not patched or missing OriginalCFBundleExecutable: \(app.url.path)")
            return
        }
        let wrapperURL = app.macOSDir.appendingPathComponent(current)

        plist["CFBundleExecutable"] = original
        plist.removeObject(forKey: "OriginalCFBundleExecutable")
        plist.write(to: app.infoPlistURL, atomically: true)

        try? FileManager.default.removeItem(at: wrapperURL)
        try adhocResign(app.url)
        try clearQuarantine(app.url)
        registerWithLaunchServices(app.url)

        State.remove(app.url)
        Log.ok("Unpatched \(app.url.path)")
    }

    // MARK: low-level

    /// Ad-hoc re-sign so macOS will load the modified bundle.
    /// Note: shells out to /usr/bin/codesign — the public Swift Security.framework path is
    /// possible but uses semi-private signing flags and ~200 lines of boilerplate.
    static func adhocResign(_ url: URL) throws {
        try run("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", url.path])
    }

    static func clearQuarantine(_ url: URL) throws {
        try run("/usr/bin/xattr", ["-cr", url.path])
    }

    /// LaunchServices registration. LSRegisterURL is deprecated since macOS 12 but
    /// remains the supported way to refresh a bundle's metadata. The newer XPC paths
    /// require entitlements only Finder/Installer hold.
    static func registerWithLaunchServices(_ url: URL) {
        LSRegisterURL(url as CFURL, true)
    }

    @discardableResult
    static func run(_ exe: String, _ args: [String]) throws -> Int32 {
        let p = Process()
        p.executableURL  = URL(fileURLWithPath: exe)
        p.arguments      = args
        p.standardOutput = Pipe()
        p.standardError  = Pipe()
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    enum PatchError: Error, CustomStringConvertible {
        case notElectron(URL), noExec(URL)
        var description: String {
            switch self {
            case .notElectron(let u): return "Not an Electron bundle: \(u.path)"
            case .noExec(let u):      return "Missing CFBundleExecutable: \(u.path)"
            }
        }
    }
}

// MARK: - State

enum State {
    static func ensureDir() {
        try? FileManager.default.createDirectory(
            at: Config.stateDir, withIntermediateDirectories: true)
    }

    static func read() -> [URL] {
        ensureDir()
        guard let text = try? String(contentsOf: Config.stateFile, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline)
                   .filter { !$0.isEmpty }
                   .map    { URL(fileURLWithPath: String($0)) }
    }

    static func write(_ urls: [URL]) {
        ensureDir()
        let text = urls.map(\.path).joined(separator: "\n") + "\n"
        try? text.write(to: Config.stateFile, atomically: true, encoding: .utf8)
    }

    static func add(_ url: URL) {
        var s = read()
        if !s.contains(url) { s.append(url); write(s) }
    }

    static func remove(_ url: URL) {
        write(read().filter { $0 != url })
    }
}

// MARK: - Discovery

func discoverApps() -> [ElectronApp] {
    var found: [ElectronApp] = []
    for root in Config.scanRoots {
        guard let entries = try? FileManager.default
                .contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { continue }
        for entry in entries where entry.pathExtension == "app" {
            let app = ElectronApp(url: entry)
            if app.isElectron { found.append(app) }
        }
    }
    return found
}

// MARK: - Monitor (FSEvents)
//
// Watches each tracked .app directory. macOS auto-updates typically atomically
// replace the bundle; the .app inode changes, so we re-discover paths every
// time the event fires and re-patch any that lost the wrapper.

final class Monitor {
    private var stream: FSEventStreamRef?
    private var watchedAppPaths: [String] = []

    func start() {
        watchedAppPaths = State.read().map(\.path)
        guard !watchedAppPaths.isEmpty else {
            Log.warn("No apps tracked. Run: electron-angle-patch patch")
            return
        }

        var context = FSEventStreamContext(
            version:         0,
            info:            Unmanaged.passUnretained(self).toOpaque(),
            retain:          nil,
            release:         nil,
            copyDescription: nil)

        let callback: FSEventStreamCallback = { _, ctx, _, eventPathsRaw, _, _ in
            // eventPathsRaw is a CFArray of CFString because kFSEventStreamCreateFlagUseCFTypes is set
            let paths = unsafeBitCast(eventPathsRaw, to: NSArray.self) as? [String] ?? []
            let monitor = Unmanaged<Monitor>.fromOpaque(ctx!).takeUnretainedValue()
            monitor.handle(paths)
        }

        stream = FSEventStreamCreate(
            nil, callback, &context,
            watchedAppPaths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.5,   // latency seconds; collapses bursts during update
            UInt32(kFSEventStreamCreateFlagUseCFTypes
                 | kFSEventStreamCreateFlagFileEvents))

        guard let stream = stream else { Log.fail("FSEventStreamCreate failed"); return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
        Log.info("Monitor running (FSEvents). Ctrl+C to stop.")
        RunLoop.main.run()
    }

    private func handle(_ changedPaths: [String]) {
        // Don't try to be smart about which event maps to which app; just re-check all.
        for url in State.read() {
            let app = ElectronApp(url: url)
            guard FileManager.default.fileExists(atPath: app.url.path) else { continue }
            if !app.isPatched {
                Log.info("Update detected, re-patching \(app.url.path)")
                do { try Patcher.patch(app) }
                catch { Log.fail("\(app.url.path): \(error)") }
            }
        }
    }
}

// MARK: - Commands

func cmdScan() {
    for app in discoverApps() {
        let state = app.isPatched ? "patched  " : "unpatched"
        print("  [\(state)] \(app.url.path)")
    }
}

func cmdPatch(_ rest: [String]) {
    let targets: [ElectronApp] = rest.isEmpty
        ? discoverApps()
        : rest.map { ElectronApp(url: URL(fileURLWithPath: $0)) }
    for app in targets {
        do { try Patcher.patch(app) } catch { Log.fail("\(app.url.path): \(error)") }
    }
}

func cmdUnpatch(_ rest: [String]) {
    let targets: [ElectronApp] = rest.isEmpty
        ? State.read().map { ElectronApp(url: $0) }
        : rest.map { ElectronApp(url: URL(fileURLWithPath: $0)) }
    for app in targets {
        do { try Patcher.unpatch(app) } catch { Log.fail("\(app.url.path): \(error)") }
    }
}

func cmdStatus() {
    for url in State.read() {
        let app = ElectronApp(url: url)
        if !FileManager.default.fileExists(atPath: url.path) {
            Log.warn("MISSING  \(url.path)")
        } else if app.isPatched {
            Log.ok("OK       \(url.path)")
        } else {
            Log.warn("REVERTED \(url.path)")
        }
    }
}

func cmdHelp() {
    print("""
    usage: electron-angle-patch <command> [args]

      scan                          List Electron/Chromium apps and patch state
      patch [app.app ...]           Patch all discovered apps, or specific paths
      unpatch [app.app ...]         Restore originals (all tracked, or specific)
      status                        Show patch state of tracked apps
      monitor                       FSEvents-driven re-apply on update

    State: \(Config.stateDir.path)
    """)
}

// MARK: - Entry

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "scan":    cmdScan()
case "patch":   cmdPatch(Array(args.dropFirst()))
case "unpatch": cmdUnpatch(Array(args.dropFirst()))
case "status":  cmdStatus()
case "monitor": Monitor().start()
default:        cmdHelp()
}

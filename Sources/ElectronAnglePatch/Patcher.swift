import Foundation
import CoreServices

enum Patcher {
    static let angleFlag = "--use-angle=gl"

    /// "Google Chrome" → "Chrome-patch", "Codex" → "Codex-patch".
    static func wrapperName(for original: String) -> String {
        let last = original.split(separator: " ").last.map(String.init) ?? original
        return "\(last)-patch"
    }

    static func patch(_ app: ElectronApp) throws {
        guard app.isElectron else { throw PatchError.notElectron(app.url) }
        if app.isPatched { return }
        guard let plist = app.plist(),
              let orig  = plist["CFBundleExecutable"] as? String else {
            throw PatchError.noExec(app.url)
        }

        let wrapper    = wrapperName(for: orig)
        let wrapperURL = app.macOSDir.appendingPathComponent(wrapper)

        let script = """
        #!/bin/bash
        exec "$(dirname "$0")/\(orig)" \(angleFlag) "$@"
        """
        try script.write(to: wrapperURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: wrapperURL.path)

        plist["OriginalCFBundleExecutable"] = orig
        plist["CFBundleExecutable"]         = wrapper
        plist.write(to: app.infoPlistURL, atomically: true)

        try run("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", app.url.path])
        try run("/usr/bin/xattr", ["-cr", app.url.path])
        LSRegisterURL(app.url as CFURL, true)
    }

    static func unpatch(_ app: ElectronApp) throws {
        guard app.isPatched,
              let plist    = app.plist(),
              let current  = plist["CFBundleExecutable"] as? String,
              let original = plist["OriginalCFBundleExecutable"] as? String else { return }

        let wrapperURL = app.macOSDir.appendingPathComponent(current)

        plist["CFBundleExecutable"] = original
        plist.removeObject(forKey: "OriginalCFBundleExecutable")
        plist.write(to: app.infoPlistURL, atomically: true)

        try? FileManager.default.removeItem(at: wrapperURL)
        try run("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", app.url.path])
        try run("/usr/bin/xattr", ["-cr", app.url.path])
        LSRegisterURL(app.url as CFURL, true)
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
            case .notElectron(let u): return "Not an Electron bundle: \(u.lastPathComponent)"
            case .noExec(let u):      return "Missing CFBundleExecutable: \(u.lastPathComponent)"
            }
        }
    }
}

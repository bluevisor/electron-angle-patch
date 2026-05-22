import Foundation

enum State {
    static let stateDir: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/state/electron-angle-patch")
    static var stateFile: URL { stateDir.appendingPathComponent("patched.list") }

    static func ensureDir() {
        try? FileManager.default.createDirectory(
            at: stateDir, withIntermediateDirectories: true)
    }

    static func read() -> [URL] {
        ensureDir()
        guard let text = try? String(contentsOf: stateFile, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline)
                   .filter { !$0.isEmpty }
                   .map    { URL(fileURLWithPath: String($0)) }
    }

    static func write(_ urls: [URL]) {
        ensureDir()
        let text = urls.map(\.path).joined(separator: "\n") + "\n"
        try? text.write(to: stateFile, atomically: true, encoding: .utf8)
    }

    static func add(_ url: URL) {
        var s = read()
        if !s.contains(url) { s.append(url); write(s) }
    }

    static func remove(_ url: URL) {
        write(read().filter { $0 != url })
    }
}

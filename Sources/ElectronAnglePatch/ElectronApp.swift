import Foundation

struct ElectronApp: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }

    var infoPlistURL: URL { url.appendingPathComponent("Contents/Info.plist") }
    var macOSDir: URL     { url.appendingPathComponent("Contents/MacOS") }

    func plist() -> NSMutableDictionary? {
        NSMutableDictionary(contentsOf: infoPlistURL)
    }

    var currentExec: String?  { plist()?["CFBundleExecutable"] as? String }
    var originalExec: String? { plist()?["OriginalCFBundleExecutable"] as? String }

    /// Heuristic: bundle contains an Electron or Chromium framework.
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
        guard let exec = currentExec, exec.hasSuffix("-patch") else { return false }
        return FileManager.default.isExecutableFile(
            atPath: macOSDir.appendingPathComponent(exec).path)
    }
}

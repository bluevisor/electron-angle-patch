import Foundation
import CoreServices

/// FSEvents-based filesystem watcher. Re-arms on path changes (call `restart(paths:)`
/// when the set of watched paths changes — e.g. after a new app is detected and added
/// to the tracked set).
final class Watcher {
    typealias EventHandler = ([String]) -> Void

    private var stream: FSEventStreamRef?
    private let handler: EventHandler

    init(handler: @escaping EventHandler) {
        self.handler = handler
    }

    func restart(paths: [URL]) {
        stop()
        guard !paths.isEmpty else { return }

        var context = FSEventStreamContext(
            version:         0,
            info:            Unmanaged.passUnretained(self).toOpaque(),
            retain:          nil,
            release:         nil,
            copyDescription: nil)

        let cb: FSEventStreamCallback = { _, ctx, _, eventPathsRaw, _, _ in
            let paths = unsafeBitCast(eventPathsRaw, to: NSArray.self) as? [String] ?? []
            let watcher = Unmanaged<Watcher>.fromOpaque(ctx!).takeUnretainedValue()
            watcher.handler(paths)
        }

        stream = FSEventStreamCreate(
            nil, cb, &context,
            paths.map(\.path) as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.5,
            UInt32(kFSEventStreamCreateFlagUseCFTypes
                 | kFSEventStreamCreateFlagFileEvents))

        guard let stream = stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    func stop() {
        guard let s = stream else { return }
        FSEventStreamStop(s)
        FSEventStreamInvalidate(s)
        FSEventStreamRelease(s)
        stream = nil
    }

    deinit { stop() }
}

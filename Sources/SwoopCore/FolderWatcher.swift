import CoreServices
import Foundation

/// Watches folders with FSEvents and reports the top-level items that changed.
///
/// Events arrive on a private serial queue. The handler only receives paths; deciding what
/// to do with them is the engine's job, on the engine actor.
public final class FolderWatcher: @unchecked Sendable {
    public typealias Handler = @Sendable ([URL]) -> Void

    private let folders: [URL]
    /// Every spelling of each watched folder (as given and with symlinks resolved).
    private let watchedPaths: Set<String>
    private let handler: Handler
    private let queue = DispatchQueue(label: "dev.swoop.watcher")
    private var stream: FSEventStreamRef?

    public init(folders: [URL], handler: @escaping Handler) {
        self.folders = folders
        self.watchedPaths = Set(folders.flatMap { [$0.standardizedFileURL.path, $0.resolvingSymlinksInPath().path] })
        self.handler = handler
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    public func start() {
        queue.sync {
            guard stream == nil else { return }
            var context = FSEventStreamContext(
                version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                retain: nil, release: nil, copyDescription: nil
            )
            let callback: FSEventStreamCallback = { _, info, _, eventPaths, _, _ in
                guard let info else { return }
                let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
                let paths = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as? [String] ?? []
                watcher.forward(paths)
            }
            let flags = FSEventStreamCreateFlags(
                kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer
            )
            guard let created = FSEventStreamCreate(
                kCFAllocatorDefault, callback, &context, folders.map(\.path) as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, flags
            ) else { return }
            FSEventStreamSetDispatchQueue(created, queue)
            FSEventStreamStart(created)
            stream = created
        }
    }

    public func stop() {
        queue.sync {
            guard let stream else { return }
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    /// Keeps only direct children of a watched folder, once each.
    private func forward(_ paths: [String]) {
        var seen = Set<String>()
        var changed: [URL] = []
        for path in paths {
            let url = URL(fileURLWithPath: path)
            let parent = url.deletingLastPathComponent()
            guard watchedPaths.contains(parent.standardizedFileURL.path)
                || watchedPaths.contains(parent.resolvingSymlinksInPath().path)
            else { continue }
            if seen.insert(url.path).inserted { changed.append(url) }
        }
        if !changed.isEmpty { handler(changed) }
    }
}

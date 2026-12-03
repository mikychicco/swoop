import Foundation

/// A file waiting for the user's decision.
public struct PendingItem: Sendable, Identifiable, Hashable {
    public var id: String { file.path }
    public var file: URL
    public var watchedFolder: URL
    public var features: FileFeatures
    public var suggestion: Suggestion
    public var detected: Date
}

public struct EngineStatus: Sendable, Equatable {
    public var destinations = 0
    public var watching: [String] = []
    /// Watched folders macOS does not let Swoop read yet (Files and Folders permission).
    public var unreadableFolders: [String] = []
    /// Desktop files still in use: they will be suggested once untouched for a while.
    public var waitingCount = 0
    public var nextWaitingDate: Date?
    public var lastIndexed: Date?
    public var indexing = false
    public var lastError: String?
    public var hasProjectRoots = false
}

/// Everything the UI needs to draw itself.
public struct EngineSnapshot: Sendable, Equatable {
    public var pending: [PendingItem] = []
    public var status = EngineStatus()
    public var recentMoves: [MoveRecord] = []
    /// Share of past decisions where the chosen folder was the 1st / a top-3 suggestion.
    public var liveAccuracy: (count: Int, top1: Double, top3: Double) = (0, 0, 0)

    public init() {}

    public static func == (lhs: EngineSnapshot, rhs: EngineSnapshot) -> Bool {
        lhs.pending == rhs.pending && lhs.status == rhs.status && lhs.recentMoves == rhs.recentMoves
            && lhs.liveAccuracy == rhs.liveAccuracy
    }
}

/// Things worth a notification.
public enum EngineEvent: Sendable {
    case suggested(PendingItem)
    case autoMoved(PendingItem, to: URL)
}

/// Coordinates watching, indexing, ranking, moving and learning. One instance per app.
public actor SwoopEngine {
    public private(set) var settings: SwoopSettings
    private let journal: Journal
    private let mover: Mover
    private let embedder = Embedder.shared
    private let clock: @Sendable () -> Date

    private var folders: [FolderProfile] = []
    private var scorer: Scorer?
    private var pending: [String: PendingItem] = [:]
    private var waiting: [String: (url: URL, folder: URL, until: Date)] = [:]
    private var checking: Set<String> = []
    /// Files that just came back through undo: list them again, but don't notify.
    private var quiet: Set<String> = []
    private var watcher: FolderWatcher?
    private var timer: Task<Void, Never>?
    private var status = EngineStatus()
    private var onUpdate: (@Sendable (EngineSnapshot) -> Void)?
    private var onEvent: (@Sendable (EngineEvent) -> Void)?

    public init(settings: SwoopSettings, journal: Journal, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.settings = settings
        self.journal = journal
        self.mover = Mover(journal: journal)
        self.clock = clock
    }

    public func setObservers(
        onUpdate: @escaping @Sendable (EngineSnapshot) -> Void,
        onEvent: @escaping @Sendable (EngineEvent) -> Void
    ) {
        self.onUpdate = onUpdate
        self.onEvent = onEvent
    }

    // MARK: Lifecycle

    /// Repairs the journal, builds the index, scans watched folders, then watches for changes.
    public func start() async {
        do { try mover.reconcile() } catch { status.lastError = error.localizedDescription }
        await reindex()
        startWatching()
        await scanAll(notify: false)
        startTimer()
    }

    public func stop() {
        watcher?.stop()
        watcher = nil
        timer?.cancel()
        timer = nil
    }

    public func updateSettings(_ newSettings: SwoopSettings) async {
        let foldersChanged = newSettings.watchedFolders != settings.watchedFolders
        let indexChanged = newSettings.projectRoots != settings.projectRoots
            || newSettings.maxDepth != settings.maxDepth || newSettings.readContent != settings.readContent
        settings = newSettings
        if indexChanged { await reindex() }
        if foldersChanged {
            watcher?.stop()
            pending.removeAll()
            waiting.removeAll()
            startWatching()
        }
        await scanAll(notify: false)
    }

    /// Rebuilds the list of destination folders from the project roots.
    public func reindex() async {
        status.indexing = true
        status.hasProjectRoots = !settings.projectRoots.isEmpty
        publish()
        let roots = settings.projectRoots.map { URL(fileURLWithPath: $0) }
        var options = IndexOptions()
        options.maxDepth = settings.maxDepth
        options.readContent = settings.readContent
        let built = await Task.detached(priority: .utility) { FolderIndexer.build(roots: roots, options: options) }.value
        // Never suggest moving a file into a watched folder (or inside one).
        let watched = watchedFolderURLs
        folders = built.filter { folder in
            !watched.contains { Paths.isInside(folder.url, $0) }
        }
        rebuildScorer()
        status.destinations = folders.count
        status.lastIndexed = clock()
        status.indexing = false
        rerankPending()
        publish()
    }

    // MARK: Arrivals

    /// Looks at every item already in the watched folders.
    public func scanAll(notify: Bool = false) async {
        for folder in watchedFolderURLs {
            let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            // Rebuild each path from the canonical folder: listings may spell /private/var as /var.
            for item in items {
                await consider(folder.appendingPathComponent(item.lastPathComponent), in: folder, notify: notify)
            }
        }
        pruneVanished()
        publish()
    }

    /// Called by the watcher. Waits until each file stops changing, then considers it.
    public func handleChanges(_ changed: [URL]) async {
        for reported in changed {
            guard let folder = watchedFolder(containing: reported) else { continue }
            let url = folder.appendingPathComponent(reported.lastPathComponent)
            guard FileManager.default.fileExists(atPath: url.path) else {
                pending.removeValue(forKey: url.path)
                waiting.removeValue(forKey: url.path)
                continue
            }
            guard checking.insert(url.path).inserted else { continue }
            Task { await self.waitUntilStable(url, in: folder) }
        }
        publish()
    }

    /// A file counts as finished when its size stays the same for two checks in a row (4 s).
    /// A file still changing after 15 minutes is handed to the 5-minute timer instead of dropped.
    private func waitUntilStable(_ url: URL, in folder: URL) async {
        var previous = Self.size(of: url)
        var steadyChecks = 0
        let deadline = Date().addingTimeInterval(15 * 60)
        while Date() < deadline {
            try? await Task.sleep(for: .seconds(2))
            guard let current = Self.size(of: url) else { break }
            steadyChecks = current == previous ? steadyChecks + 1 : 0
            previous = current
            if steadyChecks >= 2 {
                await consider(url, in: folder, notify: true)
                checking.remove(url.path)
                publish()
                return
            }
        }
        if FileManager.default.fileExists(atPath: url.path) {
            waiting[url.path] = (url, folder, clock())
        }
        checking.remove(url.path)
        publish()
    }

    private func consider(_ url: URL, in folder: URL, notify: Bool, ignoreDesktopWait: Bool = false) async {
        guard Policy.skipReason(url) == nil else { return }
        if (try? journal.isSnoozed(path: url.path, at: clock())) == true {
            pending.removeValue(forKey: url.path)
            return
        }
        let readContent = settings.readContent
        let features = await Task.detached(priority: .utility) { FileInspector.features(of: url, readContent: readContent) }.value

        if !ignoreDesktopWait,
           case .wait(let until) = Policy.readiness(lastTouched: features.lastTouched, in: folder, settings: settings, now: clock()) {
            waiting[url.path] = (url, folder, until)
            pending.removeValue(forKey: url.path)
            return
        }
        waiting.removeValue(forKey: url.path)

        guard let suggestion = suggestion(for: features), let top = suggestion.top else { return }
        let isNew = pending[url.path] == nil
        let item = PendingItem(
            file: url, watchedFolder: folder, features: features, suggestion: suggestion,
            detected: pending[url.path]?.detected ?? clock()
        )
        pending[url.path] = item

        let confirmed = (try? journal.confirmedCount(folder: top.folderPath)) ?? 0
        if Policy.shouldAutoMove(top, confirmedInFolder: confirmed, settings: settings) {
            if let destination = try? move(item, to: top.folderPath, action: .auto) {
                onEvent?(.autoMoved(item, to: destination))
            }
        } else if notify, isNew, !quiet.contains(url.path), top.confidence >= settings.notifyThreshold {
            onEvent?(.suggested(item))
        }
        quiet.remove(url.path)
    }

    // MARK: Decisions

    /// Moves the file to `folder` (the top suggestion, another suggestion, or any folder the user picked).
    @discardableResult
    public func accept(_ path: String, folder: String) throws -> URL {
        guard let item = pending[path] else { throw MoveError.sourceMissing(path) }
        let action: DecisionAction = item.suggestion.top?.folderPath == folder ? .accepted : .corrected
        do {
            return try move(item, to: folder, action: action)
        } catch {
            status.lastError = error.localizedDescription
            publish()
            throw error
        }
    }

    /// Leaves the file where it is and stops suggesting it for a while.
    public func keep(_ path: String) {
        guard let item = pending.removeValue(forKey: path) else { return }
        let until = clock().addingTimeInterval(settings.snoozeDays * 86_400)
        try? journal.snooze(path: path, until: until)
        try? journal.record(decision(for: item, folder: nil, action: .kept, batch: nil))
        publish()
    }

    /// Puts back the files of the last move (or batch of moves) and lists them again at once.
    @discardableResult
    public func undoLast() async throws -> [URL] {
        guard let batch = try journal.lastUndoableBatch() else { throw MoveError.nothingToUndo }
        let records = try journal.moves(inBatch: batch).filter { $0.state == .done }
        let restored = try mover.undo(batch: batch)
        for record in records {
            let destination = URL(fileURLWithPath: record.destination)
            let folderPath = destination.deletingLastPathComponent().path
            if let index = folders.firstIndex(where: { $0.path == folderPath }) {
                folders[index].members.removeAll { $0.relativePath == destination.lastPathComponent }
            }
        }
        quiet.formUnion(restored.map(\.path))
        rebuildScorer()
        rerankPending()
        // Back in the list right away (not only when a file event arrives), without a notification
        // and without the Desktop wait: the user just looked at this file.
        for url in restored {
            if let folder = watchedFolder(containing: url) {
                await consider(url, in: folder, notify: false, ignoreDesktopWait: true)
            }
        }
        publish()
        return restored
    }

    public func clearError() {
        status.lastError = nil
        publish()
    }

    public func snapshot() -> EngineSnapshot {
        var snapshot = EngineSnapshot()
        snapshot.pending = pending.values.sorted { ($0.detected, $0.file.lastPathComponent) > ($1.detected, $1.file.lastPathComponent) }
        status.waitingCount = waiting.count
        status.nextWaitingDate = waiting.values.map(\.until).min()
        snapshot.status = status
        snapshot.recentMoves = (try? journal.recentMoves(limit: 12)) ?? []
        snapshot.liveAccuracy = (try? journal.liveAccuracy()) ?? (0, 0, 0)
        return snapshot
    }

    /// Ranking for any file, without adding it to the pending list (used by the CLI).
    public func rank(_ url: URL) -> Suggestion? {
        suggestion(for: FileInspector.features(of: url, readContent: settings.readContent))
    }

    // MARK: Internals

    private func move(_ item: PendingItem, to folder: String, action: DecisionAction) throws -> URL {
        let batch = UUID().uuidString
        let destination = try mover.move(item.file, into: URL(fileURLWithPath: folder), batch: batch)
        try? journal.record(decision(for: item, folder: folder, action: action, batch: batch))
        pending.removeValue(forKey: item.file.path)
        // Learn at once: the folder now contains this file.
        if let index = folders.firstIndex(where: { $0.path == folder }) {
            let now = clock()
            folders[index].members.append(MemberFile(
                relativePath: destination.lastPathComponent, ext: item.features.ext,
                nameTokens: item.features.nameTokens, textTokens: Array(item.features.textTokens.prefix(40)),
                added: now, modified: now
            ))
        }
        rebuildScorer()
        rerankPending()
        publish()
        return destination
    }

    private func decision(for item: PendingItem, folder: String?, action: DecisionAction, batch: String?) -> DecisionRecord {
        DecisionRecord(
            date: clock(), fileName: item.features.name,
            tokens: Array(Set(item.features.nameTokens + item.features.domainTokens)).sorted(),
            domain: item.features.sourceDomain, ext: item.features.ext, chosenFolder: folder,
            suggested: item.suggestion.candidates.map(\.folderPath), confidence: item.suggestion.top?.confidence,
            action: action, batch: batch
        )
    }

    private func suggestion(for features: FileFeatures) -> Suggestion? {
        guard let scorer else { return nil }
        let candidates = scorer.rank(features, limit: 3)
        return candidates.isEmpty ? nil : Suggestion(file: features.url, candidates: candidates)
    }

    private func rebuildScorer() {
        let priors = (try? journal.priors()) ?? Priors()
        scorer = folders.isEmpty ? nil : Scorer(folders: folders, mode: .hybrid, priors: priors, now: clock(), embedder: embedder)
    }

    private func rerankPending() {
        for (path, item) in pending {
            if let fresh = suggestion(for: item.features) { pending[path]?.suggestion = fresh }
        }
    }

    private func pruneVanished() {
        let fm = FileManager.default
        for path in pending.keys where !fm.fileExists(atPath: path) { pending.removeValue(forKey: path) }
        for path in waiting.keys where !fm.fileExists(atPath: path) { waiting.removeValue(forKey: path) }
    }

    private func startWatching() {
        let urls = watchedFolderURLs
        status.watching = urls.map(\.path)
        status.unreadableFolders = urls.filter {
            (try? FileManager.default.contentsOfDirectory(atPath: $0.path)) == nil
        }.map(\.path)
        let watcher = FolderWatcher(folders: urls) { [weak self] changed in
            guard let self else { return }
            Task { await self.handleChanges(changed) }
        }
        watcher.start()
        self.watcher = watcher
    }

    /// Every 5 minutes: suggest Desktop files that went cold, drop vanished ones. Every 6 hours: reindex.
    private func startTimer() {
        timer?.cancel()
        timer = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                guard let self else { return }
                ticks += 1
                await self.tick(reindex: ticks % 72 == 0)
            }
        }
    }

    private func tick(reindex: Bool) async {
        if reindex { await self.reindex() }
        let now = clock()
        for (_, entry) in waiting where entry.until <= now {
            await consider(entry.url, in: entry.folder, notify: true)
        }
        // Permission may have been granted meanwhile.
        status.unreadableFolders = watchedFolderURLs.filter {
            (try? FileManager.default.contentsOfDirectory(atPath: $0.path)) == nil
        }.map(\.path)
        pruneVanished()
        publish()
    }

    /// Canonical paths (symlinks resolved), so a file has one identity whether it was found by
    /// scanning or reported by FSEvents.
    private var watchedFolderURLs: [URL] {
        settings.watchedFolders.map { URL(fileURLWithPath: Paths.canonical(URL(fileURLWithPath: $0)), isDirectory: true) }
    }

    private func watchedFolder(containing url: URL) -> URL? {
        let parent = url.deletingLastPathComponent()
        return watchedFolderURLs.first { Paths.same($0, parent) }
    }

    private func publish() {
        onUpdate?(snapshot())
    }

    private static func size(of url: URL) -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return (attributes[.size] as? NSNumber)?.int64Value
    }
}

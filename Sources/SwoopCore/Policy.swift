import Foundation

/// User settings, stored as JSON in ~/Library/Application Support/Swoop/settings.json.
public struct SwoopSettings: Codable, Sendable, Equatable {
    /// Folders Swoop watches for new files (Desktop and Downloads by default).
    public var watchedFolders: [String]
    /// Folders whose subfolders are the destinations (for example ~/Projects).
    public var projectRoots: [String]
    /// A Desktop file is suggested only after it has not been touched for this many hours.
    /// People keep in-progress files on the Desktop as reminders; filing them at once breaks that.
    public var desktopColdHours: Double
    /// Move without asking when very sure. Off by default.
    public var autoMove: Bool
    public var autoMoveThreshold: Double
    /// Auto-move only into folders the user has confirmed at least this many times.
    public var autoMoveMinConfirmed: Int
    /// "Keep here" hides a file for this many days.
    public var snoozeDays: Double
    /// Send a notification only when the top suggestion is at least this likely.
    public var notifyThreshold: Double
    public var maxDepth: Int
    /// Read file contents (PDF, text, Word) to match by topic, not just by name.
    public var readContent: Bool

    public init(
        watchedFolders: [String], projectRoots: [String], desktopColdHours: Double = 6,
        autoMove: Bool = false, autoMoveThreshold: Double = 0.95, autoMoveMinConfirmed: Int = 3,
        snoozeDays: Double = 7, notifyThreshold: Double = 0.6, maxDepth: Int = 3, readContent: Bool = true
    ) {
        self.watchedFolders = watchedFolders
        self.projectRoots = projectRoots
        self.desktopColdHours = desktopColdHours
        self.autoMove = autoMove
        self.autoMoveThreshold = autoMoveThreshold
        self.autoMoveMinConfirmed = autoMoveMinConfirmed
        self.snoozeDays = snoozeDays
        self.notifyThreshold = notifyThreshold
        self.maxDepth = maxDepth
        self.readContent = readContent
    }

    public static func defaults(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> SwoopSettings {
        SwoopSettings(
            watchedFolders: [home.appendingPathComponent("Desktop").path, home.appendingPathComponent("Downloads").path],
            projectRoots: []
        )
    }

    public static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Swoop", isDirectory: true)
    }

    public static var defaultURL: URL { supportDirectory.appendingPathComponent("settings.json") }
    public static var journalURL: URL { supportDirectory.appendingPathComponent("journal.sqlite") }

    public static func load(from url: URL = defaultURL) -> SwoopSettings {
        guard let data = try? Data(contentsOf: url),
              let settings = try? JSONDecoder().decode(SwoopSettings.self, from: data)
        else { return .defaults() }
        return settings
    }

    public func save(to url: URL = SwoopSettings.defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

public enum Readiness: Sendable, Equatable {
    case ready
    /// Not yet: a Desktop file still in use. Look again after this date.
    case wait(until: Date)
}

/// Rules about which files to suggest, and when.
public enum Policy {
    public static let ignoredNames: Set<String> = [".DS_Store", ".localized", "Icon\r", "desktop.ini", "Thumbs.db"]
    /// Installers and apps clutter Downloads but never belong in a project folder.
    public static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "app", "iso", "xip"]

    /// Why Swoop should never suggest this item, or nil if it may.
    public static func skipReason(_ url: URL) -> String? {
        let name = url.lastPathComponent
        if name.hasPrefix(".") || ignoredNames.contains(name) { return "hidden" }
        if FileInspector.partialExtensions.contains(url.pathExtension.lowercased()) { return "still downloading" }
        if installerExtensions.contains(url.pathExtension.lowercased()) { return "installer" }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isAliasFileKey, .isHiddenKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return "unreadable" }
        if values.isHidden == true { return "hidden" }
        if values.isSymbolicLink == true || values.isAliasFile == true { return "alias" }
        if values.isDirectory == true, values.isPackage != true { return "folder" }
        return nil
    }

    public static func isDesktop(_ folder: URL) -> Bool {
        folder.lastPathComponent == "Desktop"
    }

    public static func readiness(lastTouched: Date, in folder: URL, settings: SwoopSettings, now: Date) -> Readiness {
        guard isDesktop(folder), settings.desktopColdHours > 0 else { return .ready }
        let readyAt = lastTouched.addingTimeInterval(settings.desktopColdHours * 3600)
        return readyAt <= now ? .ready : .wait(until: readyAt)
    }

    public static func shouldAutoMove(_ candidate: Candidate, confirmedInFolder: Int, settings: SwoopSettings) -> Bool {
        settings.autoMove
            && candidate.confidence >= settings.autoMoveThreshold
            && confirmedInFolder >= settings.autoMoveMinConfirmed
    }
}

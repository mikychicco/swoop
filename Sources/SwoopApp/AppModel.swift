import AppKit
import SwoopCore
import SwiftUI
import UserNotifications

/// Bridges the engine actor to SwiftUI. All UI state lives here, on the main actor.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot = EngineSnapshot()
    @Published private(set) var settings: SwoopSettings
    @Published private(set) var notificationsAllowed: Bool?
    /// Short-lived message under the header ("Moved … to …").
    @Published var flash: String?
    /// Real "Open at login" state, read from macOS (off until the person turns it on).
    @Published private(set) var opensAtLogin = false
    @Published private(set) var loginItemMessage: String?
    private let loginItem = LoginItemController(service: SystemLoginItem())

    /// nil only when not even an in-memory move log can be opened; moves and undo are then off.
    let engine: SwoopEngine?
    let unavailableReason: String?
    private let notifier = Notifier()
    private let persistSettings: Bool
    private var flashTask: Task<Void, Never>?
    private lazy var windows = WindowPresenter(model: self)

    init(settings: SwoopSettings? = nil, journalPath: String? = nil, persistSettings: Bool = true) {
        let settings = settings ?? SwoopSettings.load()
        self.settings = settings
        self.persistSettings = persistSettings
        var journal: Journal?
        var reason: String?
        do {
            journal = try Journal(path: journalPath ?? SwoopSettings.journalURL.path)
        } catch {
            // Never run without a journal on disk silently: fall back to memory and say so.
            if let memory = try? Journal(path: ":memory:") {
                journal = memory
                flash = "Could not open the move log. Undo will not survive a restart."
            } else {
                reason = "Swoop can't open its move log, so moving files and undo are turned off. Restart your Mac or reinstall Swoop, then try again."
            }
        }
        engine = journal.map { SwoopEngine(settings: settings, journal: $0) }
        unavailableReason = reason
    }

    func start(notifications: Bool = true) {
        guard let engine else { return }
        Task {
            await engine.setObservers(
                onUpdate: { [weak self] snapshot in Task { @MainActor in self?.snapshot = snapshot } },
                onEvent: { [weak self] event in Task { @MainActor in self?.handle(event) } }
            )
            await engine.start()
        }
        guard notifications else { return }
        notifier.onResponse = { [weak self] response in self?.handle(response) }
        notifier.setUp { [weak self] allowed in self?.notificationsAllowed = allowed }
    }

    func refreshLoginItem() {
        opensAtLogin = loginItem.isEnabled
        loginItemMessage = loginItem.pendingMessage
    }

    func setOpensAtLogin(_ on: Bool) {
        let result = loginItem.setEnabled(on)
        opensAtLogin = result.isEnabled
        loginItemMessage = result.message
    }

    // MARK: Decisions

    func move(_ item: PendingItem, to folderPath: String) {
        guard let engine else { return }
        Task {
            do {
                let destination = try await engine.accept(item.id, folder: folderPath)
                show("Moved “\(item.file.lastPathComponent)” to \(Self.shortName(destination.deletingLastPathComponent().path))")
            } catch {
                show(error.localizedDescription)
                await engine.clearError()
            }
        }
    }

    func choose(_ item: PendingItem) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Move Here"
        panel.message = "Where should “\(item.file.lastPathComponent)” go?"
        if let first = item.suggestion.top?.folderURL.deletingLastPathComponent() { panel.directoryURL = first }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        move(item, to: folder.path)
    }

    func keep(_ item: PendingItem) {
        guard let engine else { return }
        Task {
            await engine.keep(item.id)
            show("Keeping “\(item.file.lastPathComponent)” here for \(Int(settings.snoozeDays)) days")
        }
    }

    func undo() {
        guard let engine else { return }
        Task {
            do {
                let restored = try await engine.undoLast()
                show(restored.count == 1 ? "Put “\(restored[0].lastPathComponent)” back" : "Put \(restored.count) files back")
            } catch {
                show(error.localizedDescription)
            }
        }
    }

    func rescan() {
        guard let engine else { return }
        Task {
            await engine.reindex()
            await engine.scanAll()
        }
    }

    // MARK: Settings

    func update(_ change: (inout SwoopSettings) -> Void) {
        var next = settings
        change(&next)
        guard next != settings else { return }
        settings = next
        if persistSettings {
            do { try next.save() } catch { show("Could not save settings: \(error.localizedDescription)") }
        }
        Task { await engine?.updateSettings(next) }
    }

    func addProjectFolders() {
        let picked = pickFolders(message: "Choose the folders that hold your projects. Swoop suggests their subfolders as destinations.")
        update { settings in
            settings.projectRoots = Array(NSOrderedSet(array: settings.projectRoots + picked.map(\.path))) as? [String] ?? settings.projectRoots
        }
    }

    func addWatchedFolders() {
        let picked = pickFolders(message: "Choose folders where new files land.")
        update { settings in
            settings.watchedFolders = Array(NSOrderedSet(array: settings.watchedFolders + picked.map(\.path))) as? [String] ?? settings.watchedFolders
        }
    }

    private func pickFolders(message: String) -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.message = message
        panel.prompt = "Add"
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.urls : []
    }

    // MARK: Navigation

    func showInbox() { windows.showInbox() }
    func showSettings() { windows.showSettings() }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    func open(_ url: URL) { NSWorkspace.shared.open(url) }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
    }

    func openNotificationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    // MARK: Events

    private func handle(_ event: EngineEvent) {
        switch event {
        case .suggested(let item): notifier.postSuggestion(item)
        case .autoMoved(let item, let destination): notifier.postAutoMove(item, to: destination)
        }
    }

    private func handle(_ response: Notifier.Response) {
        switch response {
        case .move(let path, let folder):
            if let item = snapshot.pending.first(where: { $0.id == path }) { move(item, to: folder) }
        case .keep(let path):
            if let item = snapshot.pending.first(where: { $0.id == path }) { keep(item) }
        case .undo:
            undo()
        case .open:
            showInbox()
        }
    }

    private func show(_ message: String) {
        flash = message
        flashTask?.cancel()
        flashTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.flash = nil
        }
    }

    /// "/Users/me/Projects/Acme Robotics/Invoices" → "Acme Robotics › Invoices"
    static func shortName(_ path: String) -> String {
        let parts = path.split(separator: "/").suffix(2)
        return parts.joined(separator: " › ")
    }
}

/// Posts notifications and turns the user's taps into responses.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    enum Response {
        case move(path: String, folder: String)
        case keep(path: String)
        case undo
        case open
    }

    var onResponse: ((Response) -> Void)?
    private var allowed = false

    /// Notifications need a real app bundle (scripts/build-app.sh makes one).
    private var available: Bool { Bundle.main.bundleIdentifier != nil }

    func setUp(_ completion: @escaping @MainActor (Bool) -> Void) {
        guard available else { completion(false); return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let move = UNNotificationAction(identifier: "MOVE", title: "Move")
        let keep = UNNotificationAction(identifier: "KEEP", title: "Keep Here")
        let undo = UNNotificationAction(identifier: "UNDO", title: "Undo")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "SUGGESTION", actions: [move, keep], intentIdentifiers: []),
            UNNotificationCategory(identifier: "AUTOMOVE", actions: [undo], intentIdentifiers: []),
        ])
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor [weak self] in
                self?.allowed = granted
                completion(granted)
            }
        }
    }

    func postSuggestion(_ item: PendingItem) {
        guard available, allowed, let top = item.suggestion.top else { return }
        let content = UNMutableNotificationContent()
        content.title = "Move “\(item.file.lastPathComponent)”?"
        content.subtitle = "→ \(AppModel.shortName(top.folderPath)) · \(Int((top.confidence * 100).rounded()))% sure"
        content.body = top.reasons.prefix(2).joined(separator: " · ")
        content.categoryIdentifier = "SUGGESTION"
        content.userInfo = ["path": item.id, "folder": top.folderPath]
        content.threadIdentifier = "swoop.suggestions"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.id, content: content, trigger: nil))
    }

    func postAutoMove(_ item: PendingItem, to destination: URL) {
        guard available, allowed else { return }
        let content = UNMutableNotificationContent()
        content.title = "Filed “\(item.file.lastPathComponent)”"
        content.subtitle = "→ \(AppModel.shortName(destination.deletingLastPathComponent().path))"
        content.categoryIdentifier = "AUTOMOVE"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let path = info["path"] as? String
        let folder = info["folder"] as? String
        let action = response.actionIdentifier
        completionHandler()
        Task { @MainActor [weak self] in
            switch action {
            case "MOVE": if let path, let folder { self?.onResponse?(.move(path: path, folder: folder)) }
            case "KEEP": if let path { self?.onResponse?(.keep(path: path)) }
            case "UNDO": self?.onResponse?(.undo)
            default: self?.onResponse?(.open)
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }
}

/// Opens the Inbox and Settings as ordinary windows (a menu bar app has no Dock icon to reopen them).
@MainActor
final class WindowPresenter {
    private weak var model: AppModel?
    private var inbox: NSWindow?
    private var settings: NSWindow?

    init(model: AppModel) { self.model = model }

    func showInbox() {
        guard let model else { return }
        inbox = inbox ?? makeWindow(title: "Swoop", size: NSSize(width: 460, height: 620), view: PanelView(inWindow: true).environmentObject(model))
        present(inbox)
    }

    func showSettings() {
        guard let model else { return }
        settings = settings ?? makeWindow(title: "Swoop Settings", size: NSSize(width: 520, height: 640), view: SettingsView().environmentObject(model))
        present(settings)
    }

    private func makeWindow(title: String, size: NSSize, view: some View) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
        )
        window.title = title
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.center()
        return window
    }

    private func present(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

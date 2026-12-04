import SwoopCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel

    private var settings: SwoopSettings { model.settings }
    private var status: EngineStatus { model.snapshot.status }

    var body: some View {
        Form {
            Section {
                FolderList(paths: settings.projectRoots, empty: "No project folders yet.") { path in
                    model.update { $0.projectRoots.removeAll { $0 == path } }
                }
                HStack {
                    Button("Add Project Folder…") { model.addProjectFolders() }
                    Spacer()
                    Text(indexLine).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Project folders")
            } footer: {
                Text("Their subfolders (up to \(settings.maxDepth) levels) are the destinations. Code projects are destinations too, but Swoop never files into their insides.")
            }

            Section("Watched folders") {
                FolderList(paths: settings.watchedFolders, empty: "Not watching anything.") { path in
                    model.update { $0.watchedFolders.removeAll { $0 == path } }
                }
                Button("Add Watched Folder…") { model.addWatchedFolders() }
            }

            Section {
                Picker("Suggest Desktop files after", selection: binding(\.desktopColdHours)) {
                    Text("right away").tag(0.0)
                    Text("1 hour untouched").tag(1.0)
                    Text("6 hours untouched").tag(6.0)
                    Text("1 day untouched").tag(24.0)
                    Text("3 days untouched").tag(72.0)
                }
                Toggle("Read file contents (PDF, Word, text, images, scans)", isOn: binding(\.readContent))
            } header: {
                Text("Timing")
            } footer: {
                Text("People keep work in progress on the Desktop as a reminder, so Swoop waits until a file goes quiet. Downloads are suggested as soon as they finish.")
            }

            Section {
                Toggle("Move automatically when very sure", isOn: binding(\.autoMove))
            } header: {
                Text("Auto-move")
            } footer: {
                Text("Only when Swoop is at least \(Int(settings.autoMoveThreshold * 100))% sure and you have already confirmed that folder \(settings.autoMoveMinConfirmed) times. You get a notification with Undo. Files are only ever renamed within the same disk, never deleted.")
            }

            Section {
                Toggle("Open at login", isOn: Binding(
                    get: { model.opensAtLogin },
                    set: { model.setOpensAtLogin($0) }
                ))
                if let message = model.loginItemMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Startup")
            }

            Section("Notifications") {
                HStack {
                    Text(notificationLine)
                    Spacer()
                    Button("Open Notification Settings") { model.openNotificationSettings() }
                }
            }

            Section("How it's doing") {
                LabeledContent("Your decisions", value: "\(model.snapshot.liveAccuracy.count)")
                if model.snapshot.liveAccuracy.count > 0 {
                    LabeledContent("Top suggestion chosen", value: "\(Int((model.snapshot.liveAccuracy.top1 * 100).rounded()))%")
                    LabeledContent("Chosen folder in top 3", value: "\(Int((model.snapshot.liveAccuracy.top3 * 100).rounded()))%")
                }
                Text("Measure it on your own folders any time: `swoop eval --roots ~/Projects`")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, minHeight: 560)
        .onAppear { model.refreshLoginItem() }
    }

    private var indexLine: String {
        if status.indexing { return "Indexing…" }
        guard let date = status.lastIndexed else { return "" }
        return "\(status.destinations) folders · indexed \(date.formatted(.relative(presentation: .named)))"
    }

    private var notificationLine: String {
        switch model.notificationsAllowed {
        case .some(true): "On — you get a banner with Move and Keep Here."
        case .some(false): "Off — suggestions still appear in the menu bar."
        case .none: "Not available in this build (run the .app from scripts/build-app.sh)."
        }
    }

    private func binding<Value: Equatable>(_ keyPath: WritableKeyPath<SwoopSettings, Value>) -> Binding<Value> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { newValue in model.update { $0[keyPath: keyPath] = newValue } }
        )
    }
}

private struct FolderList: View {
    let paths: [String]
    let empty: String
    let remove: (String) -> Void

    var body: some View {
        if paths.isEmpty {
            Text(empty).foregroundStyle(.secondary)
        }
        ForEach(paths, id: \.self) { path in
            HStack {
                Image(systemName: "folder").foregroundStyle(.secondary)
                Text((path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button {
                    remove(path)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .help("Remove")
            }
        }
    }
}

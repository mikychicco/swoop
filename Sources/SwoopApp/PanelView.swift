import AppKit
import SwoopCore
import SwiftUI

/// The menu bar panel (also shown as the Inbox window): files waiting for a decision.
///
/// Keyboard: ↑/↓ select · 1/2/3 move to that suggestion · K keep here · C choose folder · ⌘Z undo.
struct PanelView: View {
    @EnvironmentObject var model: AppModel
    var inWindow = false
    /// Off for image rendering: ScrollView does not render offscreen.
    var scrollable = true

    @State private var selection: String?
    @FocusState private var focused: Bool

    private var items: [PendingItem] { model.snapshot.pending }
    private var status: EngineStatus { model.snapshot.status }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let reason = model.unavailableReason { banner(reason) }
            if let flash = model.flash { banner(flash) }
            Divider().opacity(0.5)
            content
            Divider().opacity(0.5)
            footer
        }
        .frame(width: inWindow ? nil : 400)
        .frame(minHeight: inWindow ? 480 : nil)
        .background(Theme.background)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear {
            focused = true
            if selection == nil { selection = items.first?.id }
        }
        .onChange(of: items.map(\.id)) { _, ids in
            if selection.map({ !ids.contains($0) }) ?? true { selection = ids.first }
        }
        .onKeyPress(phases: .down) { press in handleKey(press) }
    }

    // MARK: Sections

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "bird.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Swoop").font(.system(size: 14, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            IconButton(symbol: "arrow.clockwise", help: "Rescan folders") { model.rescan() }
            IconButton(symbol: "gearshape", help: "Settings") { model.showSettings() }
            if !inWindow {
                IconButton(symbol: "power", help: "Quit Swoop") { NSApp.terminate(nil) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var subtitle: String {
        if status.indexing { return "Reading your project folders…" }
        if !status.hasProjectRoots { return "Not set up yet" }
        let watched = status.watching.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: " & ")
        return "\(watched) · \(status.destinations) folders"
    }

    @ViewBuilder
    private var content: some View {
        if !status.hasProjectRoots, !status.indexing {
            onboarding
        } else {
            VStack(spacing: 0) {
                if !status.unreadableFolders.isEmpty { permissionWarning }
                if items.isEmpty {
                    emptyState
                } else if scrollable {
                    ScrollView { list }.frame(maxHeight: inWindow ? .infinity : 460)
                } else {
                    list
                }
            }
        }
    }

    private var list: some View {
        LazyVStack(spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                PendingRow(item: item, selected: item.id == selection, shortcutsVisible: item.id == selection)
                    .onTapGesture { selection = item.id }
            }
        }
        .padding(10)
    }

    private var onboarding: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.plus").font(.system(size: 30)).foregroundStyle(Theme.accent)
            Text("Where do your projects live?").font(.system(size: 14, weight: .semibold))
            Text("Pick the folders that hold your projects, for example ~/Projects. Swoop learns what each subfolder contains and suggests where new Desktop and Downloads files belong. Nothing leaves your Mac.")
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            PillButton(title: "Choose Project Folders…", prominent: true) { model.addProjectFolders() }
        }
        .padding(24)
    }

    private var permissionWarning: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.trianglebadge.exclamationmark").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("Swoop can't see \(status.unreadableFolders.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: " and ")).")
                    .font(.system(size: 12, weight: .semibold))
                Text("Allow it in System Settings › Privacy & Security › Files and Folders.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                PillButton(title: "Open Privacy Settings") { model.openPrivacySettings() }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.1)))
        .padding(10)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle").font(.system(size: 28)).foregroundStyle(.green)
            Text("All tidy").font(.system(size: 14, weight: .semibold))
            if status.waitingCount > 0 {
                Text("\(status.waitingCount) Desktop file\(status.waitingCount == 1 ? " is" : "s are") still in use. Swoop will suggest \(status.waitingCount == 1 ? "it" : "them") after \(Int(model.settings.desktopColdHours)) h untouched.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("New files on your Desktop and in Downloads will show up here.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let last = model.snapshot.recentMoves.first(where: { $0.state == .done }) {
                Image(systemName: "arrow.turn.down.right").font(.system(size: 10)).foregroundStyle(.secondary)
                Text("\(URL(fileURLWithPath: last.source).lastPathComponent) → \(AppModel.shortName(URL(fileURLWithPath: last.destination).deletingLastPathComponent().path))")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                PillButton(title: "Undo ⌘Z") { model.undo() }
            } else {
                Text(accuracyLine).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var accuracyLine: String {
        let accuracy = model.snapshot.liveAccuracy
        guard accuracy.count > 0 else { return "↑↓ select · 1 2 3 move · K keep · C choose" }
        return "\(accuracy.count) decisions · top pick right \(Int((accuracy.top1 * 100).rounded()))%"
    }

    private func banner(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Theme.accent.opacity(0.12))
    }

    // MARK: Keyboard

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        if press.modifiers.contains(.command), press.characters == "z" { model.undo(); return .handled }
        guard let current = items.firstIndex(where: { $0.id == selection }) ?? (items.isEmpty ? nil : 0) else { return .ignored }
        let item = items[current]
        switch press.key {
        case .downArrow: selection = items[min(current + 1, items.count - 1)].id; return .handled
        case .upArrow: selection = items[max(current - 1, 0)].id; return .handled
        default: break
        }
        switch press.characters.lowercased() {
        case "1", "2", "3":
            let index = Int(press.characters)! - 1
            guard index < item.suggestion.candidates.count else { return .ignored }
            model.move(item, to: item.suggestion.candidates[index].folderPath)
            return .handled
        case "k": model.keep(item); return .handled
        case "c": model.choose(item); return .handled
        case "\r": model.move(item, to: item.suggestion.candidates[0].folderPath); return .handled
        default: return .ignored
        }
    }
}

/// One waiting file with its three suggestions.
struct PendingRow: View {
    @EnvironmentObject var model: AppModel
    let item: PendingItem
    let selected: Bool
    let shortcutsVisible: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                FileIcon(url: item.file)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.file.lastPathComponent)
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(origin).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                IconButton(symbol: "eye", help: "Open") { model.open(item.file) }
            }

            VStack(spacing: 5) {
                ForEach(Array(item.suggestion.candidates.enumerated()), id: \.offset) { index, candidate in
                    CandidateButton(index: index, candidate: candidate, primary: index == 0, showKey: shortcutsVisible) {
                        model.move(item, to: candidate.folderPath)
                    }
                }
            }

            HStack(spacing: 6) {
                PillButton(title: shortcutsVisible ? "Keep here  K" : "Keep here") { model.keep(item) }
                PillButton(title: shortcutsVisible ? "Choose…  C" : "Choose…") { model.choose(item) }
                Spacer()
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(selected ? Theme.accent.opacity(0.7) : Theme.hairline, lineWidth: selected ? 1.5 : 1)
                )
        )
        .contentShape(Rectangle())
    }

    private var origin: String {
        var parts = [item.watchedFolder.lastPathComponent]
        if let domain = item.features.sourceDomain { parts.append("from \(domain)") }
        parts.append(item.detected.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
    }
}

/// A destination: folder name, confidence bar and the strongest reason.
struct CandidateButton: View {
    let index: Int
    let candidate: Candidate
    let primary: Bool
    let showKey: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text("\(index + 1)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(primary ? Theme.accent : Color.secondary.opacity(0.25)))
                    .foregroundStyle(primary ? Color.white : Color.primary)
                    .opacity(showKey || primary ? 1 : 0.7)
                VStack(alignment: .leading, spacing: 2) {
                    folderName
                    if let reason = candidate.reasons.first {
                        Text(reason).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                ConfidenceBar(value: candidate.confidence, primary: primary)
            }
            .padding(.horizontal, 9).padding(.vertical, primary ? 7 : 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(primary ? Theme.accent.opacity(hovering ? 0.16 : 0.10) : Color.primary.opacity(hovering ? 0.06 : 0.025))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(candidate.reasons.joined(separator: "\n"))
    }

    private var folderName: some View {
        let parts = candidate.displayName.split(separator: "/").map(String.init)
        let leaf = parts.last ?? candidate.displayName
        let parent = parts.dropLast().suffix(2).joined(separator: " › ")
        return HStack(spacing: 4) {
            if !parent.isEmpty {
                Text(parent + " ›").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(leaf).font(.system(size: 12, weight: primary ? .semibold : .medium)).lineLimit(1)
        }
    }
}

struct ConfidenceBar: View {
    let value: Double
    let primary: Bool

    var body: some View {
        HStack(spacing: 5) {
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08)).frame(width: 34, height: 4)
                Capsule().fill(primary ? Theme.accent : Color.secondary).frame(width: max(2, 34 * value), height: 4)
            }
            Text("\(Int((value * 100).rounded()))%")
                .font(.system(size: 10.5, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .trailing)
        }
    }
}

struct FileIcon: View {
    let url: URL
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .frame(width: 30, height: 30)
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.08 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { hovering = $0 }
        .help(help)
    }
}

struct PillButton: View {
    let title: String
    var prominent = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(
                    Capsule().fill(prominent ? Theme.accent.opacity(hovering ? 0.9 : 1) : Color.primary.opacity(hovering ? 0.1 : 0.06))
                )
                .foregroundStyle(prominent ? Color.white : Color.primary)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

enum Theme {
    static let accent = Color(red: 0.20, green: 0.45, blue: 0.95)
    static let background = Color(nsColor: .windowBackgroundColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let hairline = Color.primary.opacity(0.08)
}

import AppKit
import SwoopCore
import SwiftUI

/// `SwoopApp --render-preview out.png`: builds the demo folders in a temporary directory, runs the
/// real engine on them, and renders the panel to a PNG. Used for README screenshots and as a smoke
/// test of the whole pipeline (index → watch folders → rank → UI). Never touches real folders.
@MainActor
enum PreviewRenderer {
    static func run(output: URL) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                try await render(to: output)
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("Preview failed: \(error)\n".utf8))
                exit(1)
            }
        }
        app.run()
    }

    static func render(to output: URL) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("swoop-preview-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let demo = try DemoCorpus.create(at: root)
        var settings = SwoopSettings(watchedFolders: [demo.desktop.path, demo.downloads.path], projectRoots: [demo.projects.path])
        settings.desktopColdHours = 0

        let model = AppModel(settings: settings, journalPath: ":memory:", persistSettings: false)
        model.start(notifications: false)

        // Wait for the engine to index and rank the demo files.
        for _ in 0..<100 where model.snapshot.pending.count < 6 || model.snapshot.status.indexing {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard !model.snapshot.pending.isEmpty else { throw PreviewError.noSuggestions }
        try await Task.sleep(for: .milliseconds(300))

        let view = PanelView(scrollable: false)
            .environmentObject(model)
            .frame(width: 400)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { throw PreviewError.renderFailed }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw PreviewError.renderFailed }
        try png.write(to: output)
        print("Wrote \(output.path) (\(model.snapshot.pending.count) suggestions, \(image.width)×\(image.height))")
    }

    enum PreviewError: Error {
        case noSuggestions, renderFailed
    }
}

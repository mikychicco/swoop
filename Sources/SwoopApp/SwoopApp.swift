import AppKit
import SwoopCore
import SwiftUI

@main
enum Entry {
    static func main() {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--render-preview"), index + 1 < arguments.count {
            PreviewRenderer.run(output: URL(fileURLWithPath: arguments[index + 1]))
        } else {
            SwoopApp.main()
        }
    }
}

struct SwoopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel

    init() {
        let model = AppModel()
        _model = StateObject(wrappedValue: model)
        model.start()
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView().environmentObject(model)
        } label: {
            MenuBarLabel(count: model.snapshot.pending.count)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Bird icon, with the number of waiting files when there are any.
struct MenuBarLabel: View {
    let count: Int
    var body: some View {
        if count > 0 {
            HStack(spacing: 3) {
                Image(systemName: "bird.fill")
                Text("\(count)")
            }
        } else {
            Image(systemName: "bird")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // A menu bar app: no Dock icon (also set by LSUIElement in the bundle's Info.plist).
        NSApp.setActivationPolicy(.accessory)
    }
}

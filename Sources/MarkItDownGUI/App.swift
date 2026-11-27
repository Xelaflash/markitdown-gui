import AppKit
import SwiftUI

@main
struct MarkItDownGUIApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("MarkItDown GUI", id: "main") {
            RootView()
                .environment(appDelegate.engine)
                .environment(appDelegate.store)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultSize(width: 420, height: 360)
        .commands {
            AppCommands(engine: appDelegate.engine, store: appDelegate.store)
        }
    }
}

/// Owns the long-lived models so files opened via the Dock icon or Finder can be
/// queued even before the window exists.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let engine = EngineManager()
    let store = ConversionStore()

    override init() {
        super.init()
        engine.onReadyChange = { [store] ready in store.engineReady = ready }
    }

    /// Files dropped on the Dock icon, or opened with "Open With".
    func application(_ application: NSApplication, open urls: [URL]) {
        store.enqueue(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct AppCommands: Commands {
    let engine: EngineManager
    let store: ConversionStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") { store.isImporterPresented = true }
                .keyboardShortcut("o")
                .disabled(!engine.state.isReady)
        }
        CommandMenu("Engine") {
            Button("Reinstall Engine…") { engine.isReinstallConfirmationPresented = true }
                .disabled(store.isProcessing || engine.state == .installing || engine.state == .checking)
            Button("Open Engine Folder") {
                try? FileManager.default.createDirectory(at: Paths.engineRoot, withIntermediateDirectories: true)
                NSWorkspace.shared.open(Paths.engineRoot)
            }
        }
    }
}

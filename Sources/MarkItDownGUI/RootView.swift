import AppKit
import SwiftUI

/// Shows the setup screen until the engine is ready, then the drop zone.
struct RootView: View {
    @Environment(EngineManager.self) private var engine

    var body: some View {
        @Bindable var engine = engine

        Group {
            if engine.state.isReady {
                DropZoneView()
                    .transition(.opacity)
            } else {
                SetupView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: engine.state.isReady)
        .padding(20)
        .padding(.top, 8)
        .frame(width: 420)
        .frame(minHeight: 360)
        .background(VisualEffectBackground().ignoresSafeArea())
        .task { await engine.bootstrap() }
        .confirmationDialog(
            "Reinstall the MarkItDown engine?",
            isPresented: $engine.isReinstallConfirmationPresented
        ) {
            Button("Reinstall", role: .destructive) {
                Task { await engine.reinstall() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The engine folder will be deleted and downloaded again. This takes about a minute and needs internet.")
        }
    }
}

/// A behind-window material, so the window blends with the desktop like other
/// lightweight utility windows.
struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

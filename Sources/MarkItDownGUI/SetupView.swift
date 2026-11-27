import AppKit
import SwiftUI

/// First-run engine install: progress, last log line, and errors with Retry.
struct SetupView: View {
    @Environment(EngineManager.self) private var engine
    @Environment(ConversionStore.self) private var store
    @State private var copied = false

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)

            Image(systemName: isFailed ? "exclamationmark.triangle" : "shippingbox")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(isFailed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                .symbolEffect(.pulse, isActive: !isFailed)
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(isFailed ? "Setup failed" : "Setting up MarkItDown")
                    .font(.title3.weight(.semibold))
                Text("One-time install, about 1 minute. Requires internet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)

            if case .failed(let message) = engine.state {
                failure(message)
            } else {
                progress
            }

            if store.pendingCount > 0 {
                Text(store.pendingCount == 1
                     ? "1 file is waiting and will be converted when setup finishes."
                     : "\(store.pendingCount) files are waiting and will be converted when setup finishes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .onChange(of: engine.state) { _, state in
            if case .failed(let message) = state {
                AccessibilityNotification.Announcement("Setup failed. \(message)").post()
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = engine.state { return true }
        return false
    }

    private var progress: some View {
        VStack(spacing: 8) {
            ProgressView()
                .progressViewStyle(.linear)
                .frame(maxWidth: 260)
                .accessibilityLabel("Installing")
            Text(statusLine)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 340)
                .accessibilityLabel("Status: \(statusLine)")
        }
    }

    private var statusLine: String {
        switch engine.state {
        case .unknown, .checking: "Checking the engine…"
        case .missing: "Preparing…"
        default: engine.lastLogLine ?? "Starting…"
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 12) {
            Text(message)
                .font(.callout)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .frame(maxWidth: 340)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button("Copy Log") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(engine.logText + "\n\n" + message, forType: .string)
                    copied = true
                }
                .help("Copy the full install log to the clipboard")

                Button("Retry") {
                    copied = false
                    Task { await engine.install() }
                }
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)

            if copied {
                Text("Log copied")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

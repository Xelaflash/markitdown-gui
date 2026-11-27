import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The main screen: a drop area plus the most recent conversions.
struct DropZoneView: View {
    @Environment(ConversionStore.self) private var store
    @State private var isTargeted = false

    var body: some View {
        @Bindable var store = store

        VStack(spacing: 16) {
            dropZone
            recentList
        }
        .fileImporter(
            isPresented: $store.isImporterPresented,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result { store.enqueue(urls) }
        }
    }

    // MARK: Drop zone

    private var dropZone: some View {
        Button {
            store.isImporterPresented = true
        } label: {
            VStack(spacing: 8) {
                Image(systemName: isTargeted ? "doc.text.fill" : "doc.text")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .contentTransition(.symbolEffect(.replace))
                Text("Drop files here")
                    .font(.headline)
                Text("or click to choose")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: store.jobs.isEmpty ? 280 : 150)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isTargeted ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(.clear))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary.opacity(0.6)),
                        style: StrokeStyle(lineWidth: 2, dash: [7, 5])
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.defaultAction)
        .animation(.easeOut(duration: 0.15), value: isTargeted)
        .animation(.easeInOut(duration: 0.2), value: store.jobs.isEmpty)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted, perform: handleDrop)
        .accessibilityLabel("Drop zone")
        .accessibilityHint("Drop files here, or press to choose files to convert to Markdown. Results are saved to your Desktop.")
        .help("Drop files to convert them to Markdown on your Desktop")
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let loaders = providers.map(FileURLLoader.init)
        Task { @MainActor in
            var urls: [URL] = []
            for loader in loaders {
                if let url = await loader.load() { urls.append(url) }
            }
            store.enqueue(urls)
        }
        return !providers.isEmpty
    }

    // MARK: Recent conversions

    @ViewBuilder
    private var recentList: some View {
        if !store.jobs.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Recent")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .accessibilityAddTraits(.isHeader)

                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(store.visibleJobs) { job in
                            JobRow(job: job)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One row of the recent conversions list.
private struct JobRow: View {
    let job: ConversionJob

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            statusIcon
                .frame(width: 16)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(job.fileName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(job.fileName), \(statusDescription)")

            if case .done(let output) = job.state {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([output])
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.borderless)
                .help("Show in Finder")
                .accessibilityLabel("Show \(output.lastPathComponent) in Finder")
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch job.state {
        case .queued:
            Image(systemName: "clock").foregroundStyle(.secondary)
        case .converting:
            ProgressView().controlSize(.mini)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }

    private var detail: String? {
        switch job.state {
        case .queued: "Waiting…"
        case .converting: "Converting…"
        case .done(let output): "Saved as \(output.lastPathComponent)"
        case .failed(let message): message
        }
    }

    private var statusDescription: String {
        switch job.state {
        case .queued: "queued"
        case .converting: "converting"
        case .done(let output): "done, saved as \(output.lastPathComponent) on the Desktop"
        case .failed(let message): "failed: \(message)"
        }
    }
}

/// Wraps an `NSItemProvider` so a dropped file URL can be loaded with async/await.
private struct FileURLLoader: @unchecked Sendable {
    let provider: NSItemProvider

    func load() async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                continuation.resume(returning: url)
            }
        }
    }
}

import Foundation
import Observation
import SwiftUI

enum JobState: Equatable {
    case queued
    case converting(startedAt: Date)
    case done(URL)
    case failed(String)
    case cancelled

    var isFinished: Bool {
        switch self {
        case .done, .failed, .cancelled: true
        case .queued, .converting: false
        }
    }
}

struct ConversionJob: Identifiable, Equatable {
    let id = UUID()
    let input: URL
    var state: JobState = .queued

    var fileName: String { input.lastPathComponent }
}

/// FIFO queue of conversions. Files are converted one at a time, in the order
/// they were added. Nothing runs until the engine is ready.
@MainActor
@Observable
final class ConversionStore {
    /// Oldest first.
    private(set) var jobs: [ConversionJob] = []

    /// Drives the file importer (click on the drop zone, or Cmd-O).
    var isImporterPresented = false

    var engineReady = false {
        didSet { if engineReady { startIfNeeded() } }
    }

    private(set) var isProcessing = false

    /// Progress of the current batch: files added since the queue was last empty.
    private(set) var batchTotal = 0
    private(set) var batchCompleted = 0

    var pendingCount: Int { jobs.filter { !$0.state.isFinished }.count }

    /// The job being converted right now, if any.
    var currentJob: ConversionJob? {
        jobs.first { if case .converting = $0.state { true } else { false } }
    }

    /// What the UI lists, newest first: every unfinished job, plus enough
    /// finished ones to show at least five rows.
    var visibleJobs: [ConversionJob] {
        let newestFirst = Array(jobs.reversed())
        return Array(newestFirst.prefix(max(5, pendingCount)))
    }

    func enqueue(_ urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        if pendingCount == 0 {
            batchTotal = 0
            batchCompleted = 0
        }
        batchTotal += files.count
        jobs.append(contentsOf: files.map { ConversionJob(input: $0) })
        trimHistory()
        if files.count > 1 { announce("\(files.count) files added") }
        startIfNeeded()
    }

    /// Cancel one job: a queued job is skipped, a running conversion is stopped.
    func cancel(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        switch jobs[index].state {
        case .queued:
            jobs[index].state = .cancelled
            batchCompleted += 1
            announce("\(jobs[index].fileName) cancelled")
        case .converting:
            currentConversion?.cancel()
        default:
            break
        }
    }

    /// Cancel the running conversion and everything still waiting.
    func cancelAll() {
        for job in jobs where job.state == .queued { cancel(job.id) }
        currentConversion?.cancel()
    }

    @ObservationIgnored private var currentConversion: Task<URL, Error>?

    private func startIfNeeded() {
        guard engineReady, !isProcessing, jobs.contains(where: { $0.state == .queued }) else { return }
        isProcessing = true
        Task { await processQueue() }
    }

    private func processQueue() async {
        defer { isProcessing = false }
        while engineReady, let index = jobs.firstIndex(where: { $0.state == .queued }) {
            let id = jobs[index].id
            let input = jobs[index].input
            update(id, .converting(startedAt: Date()))
            announce("Converting \(input.lastPathComponent), \(batchCompleted + 1) of \(batchTotal)")
            defer { batchCompleted += 1 }

            let accessing = input.startAccessingSecurityScopedResource()
            defer { if accessing { input.stopAccessingSecurityScopedResource() } }

            let conversion = Task { try await Converter.convert(input) }
            currentConversion = conversion
            defer { currentConversion = nil }

            do {
                let output = try await conversion.value
                update(id, .done(output))
                announce("\(input.lastPathComponent) converted to \(output.lastPathComponent)")
            } catch is CancellationError {
                update(id, .cancelled)
                announce("\(input.lastPathComponent) cancelled")
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                update(id, .failed(message))
                announce("\(input.lastPathComponent) failed: \(message)")
            }
        }
    }

    private func update(_ id: UUID, _ state: JobState) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].state = state
    }

    /// Keep memory bounded: drop old finished jobs beyond the last 50.
    private func trimHistory() {
        let finished = jobs.filter(\.state.isFinished)
        guard finished.count > 50 else { return }
        let dropIDs = Set(finished.prefix(finished.count - 50).map(\.id))
        jobs.removeAll { dropIDs.contains($0.id) }
    }

    private func announce(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }
}

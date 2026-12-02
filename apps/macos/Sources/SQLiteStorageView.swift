import ShouCore
import ShouPlatform
import SwiftUI

struct SQLiteStorageAction: View {
    let model: AppModel
    let session: StorageSession
    let node: StorageNode

    var body: some View {
        if node.kind == "file", ["sqlite", "sqlite3", "db"].contains((node.name as NSString).pathExtension.lowercased()) {
            Button(model.t("Review SQLite Storage…")) { session.sqliteReviewNode = node }
                .disabled(model.busy)
                .accessibilityIdentifier("storage.sqlite.review")
        }
    }
}

struct SQLiteStorageView: View {
    let model: AppModel
    let scan: StorageScan
    let node: StorageNode
    @Environment(\.dismiss) private var dismiss
    @State private var review: SQLiteStorageReview?
    @State private var result: SQLiteStorageObservation?
    @State private var issue: String?
    @State private var loading = true
    @State private var executing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.t("SQLite Storage")).font(ShouType.title)
            Text(StorageRemovalPolicy.absolute(root: scan.rootPath, relative: node.path))
                .font(ShouType.caption.monospaced()).textSelection(.enabled)
            if executing {
                ProgressView(model.t("Compacting SQLite database…"))
            } else if loading {
                ProgressView(model.t("Checking SQLite storage…"))
            } else if let review {
                metric("Allocated space before compaction", review.observation.file.allocatedBytes)
                if let result {
                    metric("Allocated space after compaction", result.file.allocatedBytes)
                } else {
                    metric("Estimated unused pages", review.observation.reusableBytes)
                    if let reason = review.observation.blockingReason {
                        Text(model.diagnostic(reason)).foregroundStyle(ShouPalette.secondary)
                    } else if issue == nil {
                        Text(model.t("Compaction reorganizes the database and preserves its records. Quit the owning app before continuing."))
                            .foregroundStyle(ShouPalette.secondary)
                    }
                }
            }
            if let issue { Text(model.diagnostic(issue)).foregroundStyle(ShouPalette.warning) }
            Divider()
            HStack {
                if executing {
                    Button(model.t("Stop")) { model.cancel() }.disabled(model.stopRequested)
                } else {
                    Button(model.t("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
                Spacer()
                if !loading && !executing && result == nil {
                    Button(model.t("Check Again")) { Task { await load() } }.disabled(model.busy)
                    if let review, review.observation.blockingReason == nil, issue == nil {
                        Button(model.t("Compact Database")) { compact(review) }
                            .buttonStyle(.borderedProminent).tint(ShouPalette.accent).disabled(model.busy)
                            .accessibilityIdentifier("storage.sqlite.compact")
                    }
                }
            }
        }.font(ShouType.body).padding(24).frame(width: 560, alignment: .leading)
            .interactiveDismissDisabled(executing)
            .task { if review == nil && result == nil && !executing { await load() } }
    }

    private func metric(_ label: String, _ bytes: Int64) -> some View {
        HStack { Text(model.t(label)); Spacer(); Text(model.bytes(bytes)).monospacedDigit() }
    }

    private func load() async {
        guard let engine = model.engine else { loading = false; return }
        loading = true
        issue = nil
        review = nil
        defer { loading = false }
        do { review = try await engine.reviewSQLiteStorage(scanID: scan.id, path: node.path, platform: NativeSQLiteStorage()) }
        catch { if !Task.isCancelled { issue = error.localizedDescription } }
    }

    private func compact(_ review: SQLiteStorageReview) {
        guard !model.busy, model.engine != nil else { return }
        executing = true
        issue = nil
        model.executeSQLiteStorage(review) { outcome in
            executing = false
            switch outcome {
            case .success(let observation): result = observation
            case .failure(let error): issue = error.localizedDescription
            }
        }
    }
}

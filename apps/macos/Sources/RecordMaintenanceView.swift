import ShouCore
import SwiftUI

struct RecordMaintenanceAction: View {
    let model: AppModel
    let session: StorageSession
    let node: StorageNode

    var body: some View {
        if let scope = session.maintenanceScope(for: node) {
            Button(model.t("Review Record Cleanup…")) { session.recordMaintenanceScope = scope }
                .disabled(model.busy)
        }
    }
}

struct RecordMaintenanceButton: View {
    var model: AppModel
    var identifier="settings.clean-scan-records"
    @State private var presented=false
    var body: some View {
        Button(model.t("Shou storage…")) { presented=true }
            .disabled(model.busy).accessibilityIdentifier(identifier)
            .sheet(isPresented: $presented) { RecordMaintenanceView(model: model) }
    }
}

struct RecordMaintenanceView: View {
    var model: AppModel
    var scope: RecordMaintenanceScope = .all
    @Environment(\.dismiss) private var dismiss
    @State private var preview: RecordRetentionPreview?
    @State private var keepLatest=true
    @State private var includeFinishedHistory=false
    @State private var loading=false
    @State private var issue: String?
    @State private var collectedBytes: Int64?
    private var policy: RecordRetentionPolicy { .init(keepLatestScans: scope != .spaceIndexes && keepLatest) }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            let title = scope == .spaceIndexes ? "Space indexes" : scope == .finishedHistory ? "Finished Cleanup History" : "Shou storage"
            Text(model.t(title)).font(ShouType.title.weight(.semibold))
            let detail = scope == .spaceIndexes ? "Deleting reviewed indexes also removes their saved scans. Run a new scan to browse those results."
                : scope == .finishedHistory ? "Delete finished cleanup records together with their file lists."
                : "Scan indexes, plans and recovery dependencies are reviewed separately from your files."
            Text(model.t(detail))
                .font(ShouType.body).foregroundStyle(ShouPalette.secondary)
            if scope == .all {
                Toggle(model.t("Keep the latest scan for later inspection"), isOn: $keepLatest).disabled(loading)
                    .onChange(of: keepLatest) { _, _ in preview=nil; load() }
                Toggle(model.t("Also delete finished cleanup history and its file lists"), isOn: $includeFinishedHistory).disabled(loading)
                    .accessibilityIdentifier("records.include-finished-history")
                    .onChange(of: includeFinishedHistory) { _, _ in preview=nil; load() }
            }
            Text(model.t("Recoverable, unfinished and uncertain records are kept. Your files, settings and credentials stay in place."))
                .font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
            if loading { ProgressView().controlSize(.small) }
            if let preview {
                HStack {
                    Text(model.t("Total") + " " + model.bytes(preview.totalBytes))
                    Spacer()
                    Text(String(format: model.t("%lld records, %@ of local data"), locale: model.language.locale,
                        preview.records.count, model.bytes(preview.removableBytes)))
                }.font(ShouType.body).monospacedDigit()
                if scope == .all && preview.quotaExcessBytes > 0 {
                    Label(model.t("Protected records exceed the cleanup quota.") + " " + model.bytes(preview.quotaExcessBytes), systemImage: "info.circle")
                        .font(ShouType.caption).foregroundStyle(ShouPalette.warning)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(preview.collections) { collection in
                            HStack {
                                Text(collectionTitle(collection.collection))
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(model.bytes(collection.totalBytes))
                                    Text(model.t("Reviewable records") + " " + model.bytes(collection.removableBytes)).font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                                }
                            }.font(ShouType.body)
                            Divider()
                        }
                        Text(model.t("Why records are kept")).font(ShouType.body.weight(.medium))
                        ForEach(preview.retentionReasons) { reason in
                            HStack { Text(reasonTitle(reason.reason)); Spacer(); Text(model.bytes(reason.byteCount)).monospacedDigit() }.font(ShouType.caption)
                        }
                        Text(model.t("Retention reasons can overlap. Recovery and active plans remain protected."))
                            .font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                    }
                }
                if !preview.issues.isEmpty { Text(model.t("Some records need verification and were kept.")).foregroundStyle(ShouPalette.warning) }
            }
            if let collectedBytes { Text(model.t("Records removed") + " " + model.bytes(collectedBytes) + "\n" + model.t("Scan again to measure current disk usage.")).font(ShouType.body).foregroundStyle(ShouPalette.success) }
            if let issue { Text(model.diagnostic(issue)).font(ShouType.caption).foregroundStyle(ShouPalette.danger) }
            HStack {
                Button(model.t("Done")) { dismiss() }.keyboardShortcut(.cancelAction).disabled(loading)
                Spacer()
                Button(model.t("Check Again")) { load() }.disabled(loading)
                Button(model.t("Delete reviewed records"), role: .destructive) { collect() }
                    .buttonStyle(.borderedProminent).tint(ShouPalette.danger)
                    .disabled(loading || preview?.records.isEmpty != false)
            }
        }.padding(24).frame(width: 650, height: 560).interactiveDismissDisabled(loading).task { load() }
    }
    private func load() {
        guard !loading, let engine=model.engine else { return }
        loading=true; issue=nil
        let policy=policy, includeHistory=includeFinishedHistory
        Task {
            defer { loading=false }
            do { preview=try await engine.recordRetentionPreview(policy: policy, includeFinishedHistory: includeHistory, scope: scope) }
            catch { issue=error.localizedDescription }
        }
    }
    private func collect() {
        guard !loading, !model.busy, let engine=model.engine, let preview else { return }
        let reviewed=preview.records, policy=policy, includeHistory=includeFinishedHistory
        loading=true; model.busy=true; issue=nil; collectedBytes=nil
        Task {
            defer {
                loading=false; model.busy=false
                model.space.restart(app: model)
                model.largeFiles.storage.restart(app: model)
            }
            do {
                let result=try await engine.collectRecords(policy: policy, reviewedRecords: reviewed, includeFinishedHistory: includeHistory, scope: scope)
                collectedBytes=result.removableBytes
                await model.refresh()
                self.preview=try await engine.recordRetentionPreview(policy: policy, includeFinishedHistory: includeHistory, scope: scope)
            } catch { issue=error.localizedDescription; self.preview=nil }
        }
    }
    private func collectionTitle(_ value: String) -> String {
        model.t(["storage-catalogs":"Space indexes", "storage-scans":"Space scans", "storage-plan-manifests":"Plan file lists", "storage-plans":"Space cleanup plans", "history":"Cleanup history", "followups":"Recovery records", "history-manifests":"Recovery file lists", "history-summaries":"History summaries", "scans":"Cleanup scans", "plans":"Cleanup plans"][value] ?? value)
    }
    private func reasonTitle(_ value: String) -> String {
        model.t(["active_plan":"Active plan dependency", "grace_period":"Recently created", "latest_scan":"Latest scan", "history_dependency":"History dependency", "recovery_dependency":"Recovery dependency", "within_policy":"Within retention policy", "verification_required":"Needs verification"][value] ?? value)
    }
}

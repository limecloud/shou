import SwiftUI
import ShouCore

struct CleanupApplicationClosePanel: View {
    @Bindable var model: AppModel
    let hasRunningApps: Bool
    @State private var applications=[ApplicationDefinition]()
    @State private var selected=Set<String>()
    @State private var loading=true
    @State private var issue: String?
    private var scanKey: String { model.systemResult?.snapshots.map(\.id).joined(separator: ":") ?? "" }
    private var unresolved: [ApplicationCloseResult] { model.cleanupApplicationCloseResults.filter { $0.state != "closed" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                let title = hasRunningApps ? "Apps using cleanup files" : "Application quit results"
                Label(model.t(title), systemImage: "app.badge").font(ShouType.body.weight(.medium))
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                if hasRunningApps {
                    Button {
                        model.closeSelectedCleanupApplications(applications.filter { selected.contains($0.id) })
                    } label: {
                        HStack(spacing: 8) {
                            if model.busy && !model.scanning { ProgressView().controlSize(.small) }
                            Text(model.t("Quit Selected Apps & Refresh"))
                        }
                    }.disabled(model.busy || selected.isEmpty || loading)
                        .accessibilityIdentifier("cleanup.quit-selected")
                }
            }
            let outcomes = Dictionary(uniqueKeysWithValues: unresolved.map { ($0.applicationId, $0) })
            let visibleIDs = Set(applications.map(\.id))
            let remaining = unresolved.filter { !visibleIDs.contains($0.applicationId) }
            let rows = applications.filter { outcomes[$0.id] != nil } + applications.filter { outcomes[$0.id] == nil }
            if !applications.isEmpty || !remaining.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(remaining) { result in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(result.name).font(ShouType.body)
                                outcome(result)
                            }
                        }
                        ForEach(rows) { app in
                            VStack(alignment: .leading, spacing: 4) {
                                Toggle(app.name, isOn: Binding(get: { selected.contains(app.id) }, set: { if $0 { selected.insert(app.id) } else { selected.remove(app.id) } }))
                                    .toggleStyle(.checkbox).font(ShouType.body).disabled(model.busy)
                                    .accessibilityIdentifier("cleanup.quit-app." + app.id)
                                if let result = outcomes[app.id] { outcome(result) }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: min(112, CGFloat(applications.count + unresolved.count) * 30))
            }
            if !applications.isEmpty && unresolved.isEmpty {
                Text(model.t("Save your work first. Apps that stay open will remain blocked."))
                    .font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
            }
            if let issue = model.cleanupApplicationCloseIssue ?? issue {
                Text(model.diagnostic(issue)).font(ShouType.caption).foregroundStyle(ShouPalette.warning)
            }
        }.padding(16)
        .background(ShouPalette.surface, in: RoundedRectangle(cornerRadius: ShouDesign.cardRadius))
        .overlay { RoundedRectangle(cornerRadius: ShouDesign.cardRadius).stroke(ShouPalette.border, lineWidth: ShouDesign.hairlineWidth) }
        .padding(.horizontal, ShouDesign.workspaceInset).padding(.bottom, 18)
        .task(id: scanKey) {
            applications=[]; selected=[]; issue=nil; loading=false
            guard hasRunningApps, let engine=model.engine, let scans=model.systemResult?.snapshots else { return }
            loading=true
            do {
                let plan=try await engine.cleanupApplicationClosePlan(scanIds: scans.map(\.id))
                guard !Task.isCancelled else { return }
                applications=plan.applications
                if applications.isEmpty && unresolved.isEmpty { issue="Quit affected apps, then scan again." }
            } catch { if !Task.isCancelled { issue=error.localizedDescription } }
            guard !Task.isCancelled else { return }
            loading=false
        }
    }

    private func outcome(_ result: ApplicationCloseResult) -> some View {
        let message: String
        switch result.error {
        case "Application processes and helpers could not be verified.":
            message = "Could not verify that the app quit. Quit it manually and scan again."
        case let error?:
            message = error
        case nil:
            message = "Still running. Save your work and quit the application."
        }
        return Text(model.diagnostic(message)).font(ShouType.caption).foregroundStyle(ShouPalette.warning)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("cleanup.quit-result." + result.applicationId)
    }
}

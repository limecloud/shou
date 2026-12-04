import ShouCore
import SwiftUI

/// A task inspector beside the size browser, with independent rule decisions.
struct AIInvestigationInspector: View {
    var model: AppModel
    @Bindable var session: AIWorkspaceSession
    @State private var editing: AIConnection?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(model.t("AI Investigation")).font(ShouType.body.weight(.semibold))
                Spacer()
                Button { session.loadHistory(app: model) } label: { Image(systemName: "clock.arrow.circlepath") }
                    .buttonStyle(.plain).help(model.t("Saved Investigations"))
                    .accessibilityLabel(model.t("Saved Investigations"))
                    .disabled(session.running || session.preparingFollowUp || session.investigation?.status == .waiting)
                Button { session.showingInspector=false } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).help(model.t("Close Inspector")).accessibilityLabel(model.t("Close Inspector"))
            }.font(ShouType.body).padding(.horizontal, 16).frame(height: 48)
            ShouDivider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Label(session.folder, systemImage: "folder").font(ShouType.body.weight(.medium))
                        .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                        .help(session.folder)
                    if session.stale(app: model) {
                        Label(model.t("Refresh the scan before reviewing cleanup."), systemImage: "arrow.clockwise.circle")
                            .font(ShouType.body).foregroundStyle(ShouPalette.warning)
                    }
                    if !session.enabled {
                        Toggle(model.t("Enable AI Investigation"), isOn: $session.enabled).toggleStyle(.switch)
                            .accessibilityIdentifier("ai.inspector.enable")
                    }
                    if let state=session.investigation { investigation(state) }
                    else { setup }
                    if let issue=session.issue { Text(model.diagnostic(issue)).font(ShouType.caption).foregroundStyle(ShouPalette.danger).textSelection(.enabled) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            if session.running || session.investigation != nil || session.stale(app: model) {
                ShouDivider()
                HStack {
                    Spacer()
                    if session.running || session.investigation?.status == .waiting {
                        Button(model.t(session.stopping ? "Stopping investigation…" : "Stop Investigation")) { session.stop() }
                            .disabled(session.stopping).accessibilityIdentifier("ai.investigation.stop")
                    } else {
                        Button(model.t("New Investigation")) { session.requestLaunch(app: model, path: session.folder) }
                            .disabled(model.busy || model.space.scanning || session.preparingFollowUp)
                    }
                }.padding(.horizontal, 16).frame(height: 44)
            }
        }.foregroundStyle(ShouPalette.text).tint(ShouPalette.accent).background(ShouPalette.surface)
            .accessibilityIdentifier("ai.investigation.inspector")
            .sheet(item: $editing) { AIConnectionEditor(model: model, connection: $0, didSave: { session.loadConnections() }) }
            .sheet(item: $session.review) { PersonalRuleReviewView(model: model, record: $0, fromInvestigation: true) }
            .sheet(isPresented: $session.showingHistory) { history }
    }
    private var history: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(model.t("Saved Investigations")).font(ShouType.title.bold())
            if session.loadingHistory { ProgressView() }
            List(session.savedInvestigations) { state in
                Button { session.restore(state, app: model) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(state.scope).font(ShouType.body.weight(.semibold))
                        Text(state.connection.name + ", " + model.t(statusTitle(state.status))).font(ShouType.caption)
                        Text(state.createdAt, style: .date).font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("ai.history.open." + state.id)
            }.disabled(session.loadingHistory)
            if let issue=session.issue { Text(model.diagnostic(issue)).font(ShouType.caption).foregroundStyle(ShouPalette.danger).textSelection(.enabled) }
            HStack {
                Spacer()
                Button(model.t("Done")) { session.showingHistory=false }.keyboardShortcut(.cancelAction)
            }
        }.padding(24).frame(minWidth: 480, minHeight: 360)
    }
    private var setup: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !session.connections.contains(where: \.usesMainModel) {
                Button(model.t("Add Connection…")) { editing=AIConnection(decision: DecisionConnection()) }
                    .buttonStyle(.borderedProminent)
            } else {
                Picker(model.t("AI Configuration"), selection: $session.connectionId) {
                    ForEach(session.connections.filter(\.usesMainModel)) { Text($0.name).tag($0.id) }
                }.pickerStyle(.menu)
                if let connection=session.connections.first(where: { $0.id == session.connectionId }) {
                    let endpoints=[connection.baseURL, connection.decisionEnabled ? connection.decision?.baseURL : nil].compactMap { $0 }
                    Text(Set(endpoints.compactMap { URL(string: $0)?.host }).sorted().joined(separator: ", "))
                        .font(ShouType.caption).foregroundStyle(ShouPalette.secondary).textSelection(.enabled)
                }
                DisclosureGroup(model.t("Investigation Options")) {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker(model.t("Investigation Goal"), selection: $session.goal) {
                            Text(model.t("Find Cleanup Candidates")).tag(AIInvestigationGoal.investigate)
                            Text(model.t("Show largest entries locally")).tag(AIInvestigationGoal.space)
                            Text(model.t("Create reusable rules")).tag(AIInvestigationGoal.rules)
                        }
                        TextField(model.t("What should be kept? (optional)"), text: $session.request, axis: .vertical)
                            .lineLimit(2...4).textFieldStyle(.roundedBorder).accessibilityIdentifier("ai.investigation.request")
                        if let connection=session.connections.first(where: { $0.id == session.connectionId }) {
                            Button(model.t("Edit Connection…")) { editing=connection }.buttonStyle(.link)
                        }
                    }.padding(.top, 8)
                }
                if session.goal != .space {
                    Text(model.t("Sends relative names, sizes and your answers. File contents stay on this Mac."))
                        .font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                }
                Button { session.start(app: model) } label: {
                    Text(model.t(session.goal == .space ? "Start Investigation" : "Find Cleanup Candidates")).frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).controlSize(.regular)
                    .disabled(!session.enabled || session.stale(app: model) || session.request.count > 2000 || model.busy)
                    .accessibilityIdentifier("ai.investigation.start")
                if session.request.count > 2000 { Text(model.t("Keep investigation instructions within 2000 characters.")).font(ShouType.caption).foregroundStyle(ShouPalette.warning) }
            }
        }
    }
    @ViewBuilder private func investigation(_ state: AIInvestigation) -> some View {
        progressHeader(state)
        if let issue=state.issue { Text(model.diagnostic(issue)).font(ShouType.body).foregroundStyle(ShouPalette.warning) }
        if state.status == .waiting && !session.running { questionForm(state) }
        if !session.running && state.status != .waiting && !state.advice.isEmpty { suggestions(state) }
        if let folders=state.followUpFolders, !session.running, !folders.isEmpty { followUpFolders(folders, state: state) }
        else if state.goal != .space && state.status == .complete && state.advice.isEmpty && !session.running {
            Label(model.t("No cleanup rules to review for this folder."), systemImage: "info.circle")
                .font(ShouType.body).foregroundStyle(ShouPalette.secondary)
        }
        if !session.running {
            DisclosureGroup(model.t("Investigation Details")) {
                VStack(alignment: .leading, spacing: 12) {
                    if !state.summary.isEmpty { Text(state.summary).font(ShouType.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                    if !state.evidence.isEmpty { evidenceDisclosure(state) }
                    if let reviews=state.decisionReviews, !reviews.isEmpty { decisionDisclosure(reviews) }
                    if let usage=state.serviceUsage {
                        DisclosureGroup(model.t("Service Usage")) {
                            ForEach(usage) { value in
                                Text(value.service + ": " + String(format: model.t("%lld requests, %lld reported tokens"), value.requests, value.reportedTokens)).font(ShouType.caption.monospacedDigit())
                            }
                            ForEach(state.escalationReasons ?? [], id: \.self) { Text($0).font(ShouType.caption) }
                        }
                    }
                    Text(state.connection.name + ", " + state.connection.serviceSummary).font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                    Text(String(format: model.t("%lld steps, %lld evidence rows"), state.steps, state.evidenceRows))
                        .font(ShouType.caption.monospacedDigit()).foregroundStyle(ShouPalette.secondary)
                }.padding(.top, 8)
            }.font(ShouType.body)
        }
    }
    private func statusColor(_ status: AIInvestigationStatus) -> Color {
        if session.running { return ShouPalette.text }
        switch status {
        case .limited, .failed: return ShouPalette.warning
        case .complete: return ShouPalette.success
        default: return ShouPalette.secondary
        }
    }
    private func followUpFolders(_ folders: [AIObservedEvidence], state: AIInvestigation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.t("Folders to Investigate Next")).font(ShouType.body.weight(.semibold))
            ForEach(folders) { folder in
                let path=AIEvidencePolicy.relative(folder.path, scope: state.scope)
                let size=(folder.complete ? "" : "≥ ") + model.bytes(folder.allocatedBytes)
                Button { session.prepareFollowUp(folder, app: model) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "folder").foregroundStyle(ShouPalette.secondary)
                        Text(path).lineLimit(2).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(size).font(ShouType.caption.monospacedDigit()).fixedSize()
                        Image(systemName: "chevron.right").foregroundStyle(ShouPalette.secondary)
                    }.padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .font(ShouType.body).buttonStyle(.plain).help(path)
                .accessibilityLabel(model.t("Investigate This Folder") + ", " + path + ", " + size)
                .accessibilityIdentifier("ai.investigation.follow-up")
            }
            if session.preparingFollowUp { ProgressView().controlSize(.small) }
        }
        .disabled(model.busy || model.space.scanning || session.preparingFollowUp || session.importing)
    }
    private func decisionDisclosure(_ reviews: [AIDecisionReview]) -> some View {
        DisclosureGroup(model.t("Structured Decisions")) {
            VStack(alignment: .leading, spacing: 10) {
                Text(model.t("A decision confidence is not a guarantee of safe deletion. Rule preview and your confirmation are still required."))
                    .font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                ForEach(Array(reviews.enumerated()), id: \.offset) { _, review in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(review.path).font(ShouType.caption.monospaced()).textSelection(.enabled)
                        Text(model.t(verdictTitle(review.verdict)))
                            .font(ShouType.body)
                        Text(review.model).font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                    }
                }
            }.padding(.top, 8)
        }
    }
    private func verdictTitle(_ verdict: String) -> String {
        switch verdict {
        case "supported": "Evidence supports draft review"
        case "retain", "personal": "Retain this content"
        case "generated": "Generated content hypothesis"
        case "dependencies": "Dependency content hypothesis"
        case "mixed": "Mixed purposes; inspect children"
        default: "More evidence needed"
        }
    }
    private func progressHeader(_ state: AIInvestigation) -> some View {
        HStack(spacing: 8) {
            if session.running { ProgressView().controlSize(.small) }
            else { Image(systemName: state.status == .waiting ? "questionmark.bubble" : state.status == .complete ? "checkmark.circle" : "pause.circle") }
            Text(model.t(session.stopping ? "Stopping investigation…" : session.running ? state.activity : statusTitle(state.status)))
                .font(ShouType.body.weight(.medium))
        }.foregroundStyle(statusColor(state.status)).accessibilityElement(children: .combine)
    }
    private func statusTitle(_ status: AIInvestigationStatus) -> String {
        switch status {
        case .waiting: "Waiting for your answer"
        case .complete: "Investigation finished"
        case .failed: "Investigation failed"
        case .limited: "Investigation limit reached"
        case .cancelled: "Investigation cancelled."
        case .running: "Preparing investigation…"
        }
    }
    private func evidenceDisclosure(_ state: AIInvestigation) -> some View {
        DisclosureGroup(model.t("Observed Index Evidence")) {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.t("Saved scan metadata; current files are checked again in rule preview."))
                    .font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                ForEach(Array(state.evidence.prefix(40))) { item in
                    HStack(alignment: .firstTextBaseline) {
                        Text(AIEvidencePolicy.relative(item.path, scope: state.scope)).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                        Spacer(minLength: 8)
                        Text((item.complete ? "" : "≥ ") + model.bytes(item.allocatedBytes)).monospacedDigit().fixedSize()
                    }.font(ShouType.caption)
                }
                if state.evidence.count > 40 { Text(model.t("Showing the first 40 paths. Use a smaller folder for a focused investigation.")).font(ShouType.caption).foregroundStyle(ShouPalette.secondary) }
            }.padding(.top, 8)
        }
    }
    @ViewBuilder private func questionForm(_ state: AIInvestigation) -> some View {
        ForEach(state.questions) { question in questionCard(question) }
        Button(model.t("Continue Investigation")) { session.resume(app: model) }
            .buttonStyle(.borderedProminent)
            .disabled(!session.enabled || session.stopping || session.stale(app: model) || !answersComplete(state))
            .accessibilityIdentifier("ai.investigation.continue")
    }
    private func answersComplete(_ state: AIInvestigation) -> Bool {
        state.questions.allSatisfy { question in
            let answer=session.answers[question.id] ?? ""
            return !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && answer.count <= 2000
        }
    }
    private func questionCard(_ question: AIQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(question.text).font(ShouType.body.weight(.semibold)).textSelection(.enabled)
            ForEach(question.choices, id: \.self) { choice in
                Button { session.answers[question.id]=choice } label: {
                    HStack(alignment: .top) {
                        Image(systemName: session.answers[question.id] == choice ? "largecircle.fill.circle" : "circle")
                        Text(choice).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.bordered)
            }
            TextField(model.t("Your answer"), text: Binding(get: { session.answers[question.id] ?? "" }, set: { session.answers[question.id]=$0 }), axis: .vertical)
                .lineLimit(2...5).textFieldStyle(.roundedBorder)
        }
    }
    @ViewBuilder private func suggestions(_ state: AIInvestigation) -> some View {
        Text(model.t("Cleanup Candidates")).font(ShouType.body.weight(.semibold))
        ForEach(state.advice) { advice in adviceCard(advice, state: state) }
    }
    private func adviceCard(_ advice: AIAdvice, state: AIInvestigation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ShouDivider()
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                let path=AIEvidencePolicy.relative(advice.path, scope: state.scope)
                Text(path == "." ? (advice.path as NSString).lastPathComponent : path)
                    .font(ShouType.body.weight(.medium)).lineLimit(2).truncationMode(.middle).help(advice.path)
                Spacer(minLength: 4)
                if let evidence=state.evidence.first(where: { $0.path == advice.path }) {
                    Text((evidence.complete ? "" : "≥ ") + model.bytes(evidence.allocatedBytes))
                        .font(ShouType.caption.monospacedDigit()).foregroundStyle(ShouPalette.secondary).fixedSize()
                }
            }
            Button(model.t("Review Cleanup…")) { session.preview(advice, app: model) }
                .disabled(session.running || session.importing || session.preparingFollowUp || session.stale(app: model) || model.busy)
                .accessibilityIdentifier("ai.advice.preview")
        }
    }
}

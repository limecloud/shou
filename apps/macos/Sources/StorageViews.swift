import SwiftUI
import ShouCore
import AppKit
import QuickLook

@MainActor private func measuredSize(_ node: StorageNode?, model: AppModel) -> String {
    if node?.isComplete == false && node?.allocatedBytes == 0 && node?.fileCount == 0 { return model.t("Not measured") }
    return (node?.isComplete == false ? "≥ " : "") + model.bytes(node?.allocatedBytes ?? 0)
}

struct StorageBrowser: View {
    @Bindable var model: AppModel
    let inspector: Bool
    var body: some View {
        StorageAnalysisView(model: model, session: model.space, inspector: inspector)
    }
}

private enum StorageKeyboardArea: Hashable { case list, map }
private struct StorageAgentContext: Identifiable {
    let path: String
    var id: String { path }
}

private struct StorageAnalysisView: View {
    @Bindable var model: AppModel
    @Bindable var session: StorageSession
    let inspector: Bool
    @State private var agentContext: StorageAgentContext?
    @State private var previewURL: URL?
    @State private var showingCoverage=false
    @State private var showingComparison=false
    @State private var showingDockerStorage=false
    @FocusState private var keyboardArea: StorageKeyboardArea?
    var body: some View {
        VStack(spacing: 0) {
            if !session.scanning && session.scan == nil { ScanAccessBanner(model: model) }
            if session.scanning { scanning }
            else if session.scan == nil { entry }
            else { results }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .inspector(isPresented: $model.ai.showingInspector) {
            AIInvestigationInspector(model: model, session: model.ai)
                .inspectorColumnWidth(min: 300, ideal: 340, max: 420)
        }
        .onChange(of: session.scan?.id) { _, _ in model.ai.stop() }
        .onChange(of: session.hasChanges) { _, changed in if changed { model.ai.stop() } }
        .task { session.loadLocations() }
        .task(id: "\(session.scan?.id ?? ""):\(session.path):\(session.detailed)") { session.loadPresentation(app: model) }
        .sheet(item: $agentContext) { AgentRuleSetupView(model: model, contextPath: $0.path) }
        .sheet(isPresented: $showingComparison) {
            if let scan=session.scan { StorageComparisonView(model: model, scanId: scan.id, initialPath: session.path) }
        }
        .sheet(isPresented: $showingDockerStorage) { DockerStorageView(model: model) }
        .sheet(item: $session.sqliteReviewNode) { node in
            if let scan = session.scan { SQLiteStorageView(model: model, scan: scan, node: node) }
        }
        .sheet(isPresented: Binding(get: { session.recordMaintenanceScope != nil }, set: { if !$0 { session.recordMaintenanceScope = nil } })) {
            if let scope = session.recordMaintenanceScope { RecordMaintenanceView(model: model, scope: scope) }
        }
        .quickLookPreview($previewURL)
    }
    private var entry: some View {
        WorkspaceStartPage(eyebrow: model.t("Space Analysis"), title: model.t("See your space clearly."),
            subtitle: model.t("Find what takes up space. Keep what matters."), kind: .space,
            footnote: model.t("Scanning reads file sizes. Nothing is selected or deleted automatically.")) {
            VStack(alignment: .leading, spacing: 18) {
                Picker(model.t("Scan Location"), selection: $session.location) {
                    ForEach(session.locations) { item in Label(item.name, systemImage: item.symbol).tag(item.path) }
                }.labelsHidden().frame(maxWidth: 310).controlSize(.large).accessibilityLabel(model.t("Scan Location"))
                HStack(spacing: 18) {
                    Button { session.start(app: model) } label: { Label(model.t("Start Scan"), systemImage: "magnifyingglass") }
                        .buttonStyle(WorkspacePrimaryButtonStyle()).disabled(model.busy)
                        .keyboardShortcut(.defaultAction).accessibilityIdentifier("storage.start")
                    Button(model.t("Choose Folder…")) { session.chooseFolder(app: model) }.buttonStyle(.link).disabled(model.busy)
                }
            }
        }.accessibilityIdentifier("storage.welcome")
    }
    private var scanning: some View { StorageScanProgressView(model: model, session: session) }
    private var results: some View {
        VStack(spacing: 0) {
            navigation
            Divider()
            if session.showsRecordMaintenance {
                HStack(spacing: 10) {
                    Text(model.t("Review Shou's scan data and finished history before cleaning them."))
                        .font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                    Spacer(minLength: 8)
                    RecordMaintenanceButton(model: model, identifier: "storage.clean-shou-records")
                }.padding(.horizontal, 16).padding(.vertical, 8)
                Divider()
            }
            if session.showsDockerStorage {
                HStack(spacing: 10) {
                    Text(model.t("Clean Docker objects and reclaim virtual disk space through the owning backend."))
                        .font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                    Spacer(minLength: 8)
                    DockerStorageButton(model: model)
                }.padding(.horizontal, 16).padding(.vertical, 8)
                Divider()
            }
            if let suffix=session.extensionFilter {
                HStack { Text(model.t("Highlighted extension") + ": " + (suffix.isEmpty ? model.t("No Extension") : "." + suffix)); Button(model.t("Clear")) { session.extensionFilter=nil }; Spacer() }.font(ShouType.caption).padding(6)
            }
            if session.detailed {
                StorageDetailedView(session: session, model: model)
            } else {
            HSplitView {
                directoryList.frame(minWidth: 320, idealWidth: 380, maxWidth: 510)
                    .overlay { if session.loadingDirectory { ProgressView().controlSize(.large) } }
                chart.frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
            }
            }
            Divider()
            selectionBar
        }
    }
    private var coverageDescription: String {
        model.t(session.actionableCoverage.isEmpty ? "Some storage could not be measured." : "Complete This Scan")
    }
    private var investigationPath: String {
        if session.selected.count == 1, let path=session.selected.first, session.index.nodes[path]?.kind == "directory" { return path }
        if let path=session.focus, session.index.nodes[path]?.kind == "directory" { return path }
        return session.path
    }
    private var navigation: some View {
        HStack(spacing: 10) {
            ControlGroup {
                Button { session.goBack() } label: { Image(systemName: "chevron.left") }.disabled(session.back.isEmpty)
                    .help(model.t("Back")).accessibilityLabel(model.t("Back"))
                Button { session.goForward() } label: { Image(systemName: "chevron.right") }.disabled(session.forward.isEmpty)
                    .help(model.t("Forward")).accessibilityLabel(model.t("Forward"))
                Button { session.navigate(StorageIndex.parent(session.path)) } label: { Image(systemName: "arrow.up") }.disabled(session.path == ".")
                    .help(model.t("Up One Level")).accessibilityLabel(model.t("Up One Level"))
            }.controlSize(.small).fixedSize()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Button { session.navigate(".") } label: {
                        Label(session.locations.first { $0.path == session.location }?.name ?? session.location, systemImage: "internaldrive")
                    }
                    let parts=session.path == "." ? [] : session.path.split(separator: "/").map(String.init)
                    ForEach(parts.indices, id: \.self) { i in
                        Image(systemName: "chevron.right").font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                        Button(parts[i]) { session.navigate(parts[...i].joined(separator: "/")) }
                    }
                }.buttonStyle(.borderless).font(ShouType.body).fixedSize(horizontal: true, vertical: false)
            }.frame(maxWidth: .infinity, alignment: .leading)
            viewMode
            Button { model.ai.openFromStorage(app: model, targetScope: investigationPath) } label: {
                Label(model.t("Find Cleanup Candidates"), systemImage: "sparkles")
            }.disabled(session.loadingDirectory || model.busy).help(model.t("Investigate this folder with your model"))
                .accessibilityIdentifier("storage.investigate")
            Menu {
                Button(model.t("Docker storage…")) { showingDockerStorage=true }
                    .disabled(model.busy).accessibilityIdentifier("storage.docker-storage-menu")
                Button(model.t("Compare Analyses…")) { showingComparison=true }
                    .disabled(session.hasChanges || model.busy).accessibilityIdentifier("storage.compare")
                Divider()
                Button(model.t(session.copyingAnalysis ? "Preparing…" : session.analysisCopied ? "Copied" : "Copy for AI")) { session.copyAnalysis(app: model) }
                    .disabled(session.copyingAnalysis || session.loadingDirectory || model.busy).accessibilityIdentifier("storage.copy-analysis")
            } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                .help(model.t("Analysis Actions")).accessibilityLabel(model.t("Analysis Actions"))
            if session.analysisHandoffStarted {
                Button(model.t("Review AI Rules…")) {
                    Task { await model.refreshExternalChanges(); model.reviewPersonalRules=true; model.section="rules"; model.externalRulesChanged=false }
                }.disabled(model.busy).accessibilityIdentifier("storage.review-ai-rules")
            }
            if session.currentFolderIncomplete {
                Button { showingCoverage=true } label: {
                    Label(model.t("Scan Coverage"), systemImage: session.actionableCoverage.isEmpty ? "info.circle" : "exclamationmark.triangle")
                }.labelStyle(.iconOnly).buttonStyle(.borderless)
                    .foregroundStyle(session.actionableCoverage.isEmpty ? ShouPalette.secondary : ShouPalette.warning)
                    .help(coverageDescription).accessibilityLabel(model.t("Scan Coverage") + ": " + coverageDescription)
                    .accessibilityIdentifier("storage.coverage")
                    .popover(isPresented: $showingCoverage) {
                        StorageCoverageView(model: model, session: session, dismiss: { showingCoverage=false })
                    }
            }
            Button { session.start(app: model, retainPath: true) } label: {
                Label(model.t("Refresh"), systemImage: "arrow.clockwise")
            }.labelStyle(.iconOnly).buttonStyle(.borderless).disabled(model.busy)
                .help(model.t(session.hasChanges ? "Selected items processed. Refresh to measure current disk usage." : "Refresh"))
                .accessibilityIdentifier("storage.refresh")
            Button(model.t("Start Over")) { session.restart(app: model) }.buttonStyle(.borderless).disabled(model.busy).fixedSize()
        }.padding(.horizontal, 16).frame(height: 42).background(.bar)
    }
    private var viewMode: some View {
        Picker(model.t("View"), selection: $session.detailed) {
            Text(model.t("Simple")).tag(false)
            Text(model.t("Detailed")).tag(true)
        }.pickerStyle(.segmented).labelsHidden().frame(width: 130)
            .accessibilityLabel(model.t("View")).accessibilityIdentifier("storage.view-mode")
    }
    private var directoryList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(ShouPalette.secondary)
                TextField(model.t("Filter this folder"), text: $session.query).textFieldStyle(.plain)
                    .accessibilityIdentifier("storage.filter")
                if !session.query.isEmpty { Button { session.query="" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain) }
            }.padding(8).background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 7)).padding(10)
            HStack {
                let eligible=session.eligibleChildren
                let count=eligible.filter { session.isSelected($0.path) }.count
                SelectionCheckbox(state: count == 0 ? .off : count == eligible.count ? .on : .mixed,
                    enabled: !eligible.isEmpty && !model.busy, label: model.t("Select All in This Folder"),
                    identifier: "storage.select-all") { session.selectVisible(app: model) }
                    .frame(width: 18, height: 18).help(model.t("Select All in This Folder"))
                Text(model.t("Name")).font(ShouType.caption.weight(.medium))
                Spacer()
                Picker(model.t("Sort"), selection: $session.sort) {
                    Text(model.t("Size")).tag("size")
                    Text(model.t("Name")).tag("name")
                    Text(model.t("Files")).tag("count")
                }.labelsHidden().frame(width: 105).controlSize(.small).accessibilityLabel(model.t("Sort"))
            }.padding(.horizontal, 16).padding(.bottom, 8)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(session.children) { node in row(node).id(node.path) }
                    }.padding(.vertical, 4)
                }
                .focusable().focusEffectDisabled().focused($keyboardArea, equals: .list)
                .onKeyPress(keys: [.space, .escape, "a"], action: handleKeyPress)
                .onChange(of: session.focus) { _, path in if let path { proxy.scrollTo(path, anchor: .center) } }
            }
            if session.children.isEmpty {
                Text(model.t(session.query.isEmpty ? "This folder is empty." : "No matching items.")).font(ShouType.body).foregroundStyle(ShouPalette.secondary).padding()
            }
        }.background(ShouPalette.surface)
    }
    private func row(_ node: StorageNode) -> some View {
        let reason=session.reason(node), checked=session.isSelected(node.path)
        let mixed = !checked && session.selected.contains { $0.hasPrefix(node.path + "/") }
        let emphasized=session.focus == node.path || session.hovered == node.path
        return HStack(spacing: 10) {
            if let scope = session.maintenanceScope(for: node) {
                Button { session.recordMaintenanceScope = scope } label: {
                    Image(systemName: "externaldrive.badge.minus").frame(width: 18, height: 18)
                }.buttonStyle(.plain).foregroundStyle(ShouPalette.accent).disabled(model.busy)
                    .help(model.t("Review Record Cleanup…"))
                    .accessibilityLabel(model.t("Review Record Cleanup…") + " " + node.name)
                    .accessibilityIdentifier("storage.review-records." + node.name)
            } else {
                SelectionCheckbox(state: checked ? .on : mixed ? .mixed : .off,
                    enabled: reason == nil && !model.busy, label: model.t("Select Item") + " " + node.name,
                    identifier: "storage.select." + node.path) { session.toggle(node, app: model) }
                    .frame(width: 18, height: 18)
                    .help(reason.map(model.t) ?? model.t("Select Item"))
            }
            Image(nsImage: NSWorkspace.shared.icon(forFile: absolute(node.path))).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(node.name).font(ShouType.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    if node.isComplete == false {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(ShouPalette.warning)
                            .help(model.t("Incomplete measurement. The displayed size is a lower bound."))
                    }
                    Spacer(minLength: 4)
                    Text(measuredSize(node, model: model)).font(ShouType.caption.weight(.medium)).monospacedDigit().foregroundStyle(ShouPalette.secondary)
                }
                GeometryReader { geo in
                    Capsule().fill(color(node.path).opacity(0.65)).frame(width: max(2, geo.size.width * min(1, Double(node.allocatedBytes) / Double(max(1, session.index.nodes[session.path]?.allocatedBytes ?? 1)))))
                }.frame(height: 3)
                if node.kind == "directory" {
                    Text(String(format: model.t("%lld files"), node.fileCount)).font(.system(size: ShouDesign.captionFontSize)).foregroundStyle(ShouPalette.secondary)
                }
            }
            if node.kind == "directory" {
                Button { session.navigate(node.path) } label: { Image(systemName: "chevron.right").font(ShouType.caption.weight(.semibold)).frame(width: 20, height: 32) }
                    .buttonStyle(.plain).foregroundStyle(ShouPalette.secondary).help(model.t("Open Directory")).accessibilityLabel(model.t("Open Directory") + " " + node.name)
            } else { Color.clear.frame(width: 20) }
        }.padding(.horizontal, 14).padding(.vertical, 10)
            .background(emphasized ? ShouPalette.accent.opacity(0.12) : checked ? ShouPalette.accent.opacity(0.045) : .clear)
            .contentShape(Rectangle()).onTapGesture(count: 2) { if node.kind == "directory" { session.navigate(node.path) } }
            .onTapGesture { session.focus=node.path; keyboardArea = .list }
            .contextMenu { actions(node) }
    }
    private var chart: some View {
        VStack(alignment: .leading, spacing: 14) {
            let node=session.index.nodes[session.hovered ?? session.focus ?? session.path]
            HStack(alignment: .firstTextBaseline) {
                Text(node?.path == "." ? model.t("Measured Space") : node?.name ?? model.t("Measured Space")).font(ShouType.body.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(measuredSize(node, model: model)).font(ShouType.body.weight(.semibold)).monospacedDigit()
            }
            StorageTreemap(session: session, model: model, color: color,
                focus: { session.focus=$0; keyboardArea = .map },
                customize: { model.ai.requestLaunch(app: model, path: absolute($0)) },
                preview: { previewURL=URL(fileURLWithPath: absolute($0)) })
                .focusable().focusEffectDisabled().focused($keyboardArea, equals: .map)
                .onKeyPress(keys: [.space, .escape, "a"], action: handleKeyPress)
            HStack {
                Spacer()
                if let path = session.focus, let focused = session.index.nodes[path] {
                    SQLiteStorageAction(model: model, session: session, node: focused)
                    RecordMaintenanceAction(model: model, session: session, node: focused)
                }
            }
            if inspector, let path=session.focus, let node=session.index.nodes[path] {
                Divider()
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(absolute(path)).font(ShouType.caption.monospaced()).textSelection(.enabled).lineLimit(3).truncationMode(.middle)
                        Text(model.bytes(node.allocatedBytes) + ", " + String(format: model.t("%lld files"), node.fileCount)).font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                        if let reason=session.reason(node) { Text(model.t(reason)).font(ShouType.caption).foregroundStyle(ShouPalette.secondary) }
                    }
                    Spacer()
                    Menu { actions(node) } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).frame(width: 25)
                }.frame(minHeight: 65, alignment: .top)
            }
        }.padding(20)
    }
    private var selectionBar: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.circle").foregroundStyle(session.selected.isEmpty ? ShouPalette.secondary : ShouPalette.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.selected.isEmpty ? model.t("Select files or folders to remove") : String(format: model.t("%lld items selected"), session.selected.count)).font(ShouType.body)
                if !session.selected.isEmpty { Text(model.bytes(session.selectedBytes)).font(ShouType.caption.monospacedDigit()).foregroundStyle(ShouPalette.secondary) }
            }
            if !session.selected.isEmpty { Button(model.t("Clear Selection")) { session.selected=[] }.buttonStyle(.borderless).disabled(model.busy) }
            Spacer()
            if session.reviewing {
                ProgressView().controlSize(.small)
                Button(model.t("Stop")) { session.stop() }
            } else {
                StorageRemovalButton(model: model, session: session)
            }
        }.padding(.horizontal, 14).padding(.vertical, 8).background(.bar)
    }
    @ViewBuilder private func actions(_ node: StorageNode) -> some View {
        Button(model.t("Reveal in Finder")) { session.reveal(node.path) }
        Button(model.t("Copy Path")) { session.copy(node.path) }
        SQLiteStorageAction(model: model, session: session, node: node)
        RecordMaintenanceAction(model: model, session: session, node: node)
        if node.kind == "directory" { Button(model.t("Open Directory")) { session.navigate(node.path) } }
        Divider()
        Button(model.t(session.isSelected(node.path) ? "Deselect Item" : "Select Item")) { session.toggle(node, app: model) }.disabled(session.reason(node) != nil || model.busy)
        Button(model.t("Select All in This Folder")) { session.selectVisible(app: model) }.disabled(model.busy)
        if node.kind == "directory" {
            Divider()
            Button(model.t("Investigate This Folder")) { model.ai.requestLaunch(app: model, path: absolute(node.path)) }.disabled(model.busy)
        }
        Button(model.t("Quick Look")) { previewURL=URL(fileURLWithPath: absolute(node.path)) }
    }
    private func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
        guard keyboardArea != nil, !model.busy else { return .ignored }
        if press.key == "a", press.modifiers == .command {
            session.selectVisible(app: model, toggle: false)
            return .handled
        }
        if press.key == .escape { session.selected=[]; return .handled }
        if press.key == .space, press.modifiers.isEmpty, let path=session.focus {
            previewURL=URL(fileURLWithPath: absolute(path)); return .handled
        }
        return .ignored
    }
    private func absolute(_ path: String) -> String { StorageRemovalPolicy.absolute(root: session.scan?.rootPath ?? session.location, relative: path) }
    private func color(_ path: String) -> Color {
        let palette=[ShouDesign.simpleMapBlue, ShouDesign.simpleMapGreen, ShouDesign.simpleMapPurple, ShouDesign.simpleMapOrange, ShouDesign.simpleMapTeal, ShouDesign.simpleMapRose]
        let hash=path.utf8.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1) }
        return palette[Int(hash % UInt64(palette.count))]
    }
}

struct StorageCoverageView: View {
    var model: AppModel
    var session: StorageSession
    var dismiss: () -> Void
    @State private var copied: String?
    var body: some View {
        let notes=session.coverageNotes
        let needsAccess=notes.contains(where: \.needsDiskAccess)
        let canRetry=notes.contains(where: \.canRetry)
        VStack(alignment: .leading, spacing: 12) {
            Text(model.t("Scan Coverage")).font(ShouType.body.weight(.semibold))
            if needsAccess {
                Text(model.t("Some folders need disk access.")).font(ShouType.body)
                Button(model.t("Review Disk Access…")) {
                    dismiss()
                    Task { @MainActor in await Task.yield(); model.scanAccess.showingSetup=true }
                }.buttonStyle(.borderedProminent).disabled(model.busy)
            } else if canRetry {
                Text(model.t("Some storage could not be measured.")).font(ShouType.body)
                Button(model.t("Measure This Folder Again")) {
                    dismiss()
                    session.rescanCurrentFolder(app: model)
                }.buttonStyle(.borderedProminent).disabled(model.busy)
            } else if notes.contains(where: { ["cloud_placeholder", "cloud_directory_unmeasured"].contains($0.code) }) {
                Text(model.t("Cloud folders stay online. The scan measures local storage.")).font(ShouType.body)
            } else {
                Text(model.t("Some storage could not be measured.")).font(ShouType.body)
            }
            if !notes.isEmpty {
                ShouDivider()
                DisclosureGroup(model.t("Details")) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(notes.prefix(50).enumerated()), id: \.offset) { _, note in
                                noteRow(note)
                            }
                            if notes.count > 50 {
                                Text(model.t("Showing the first 50 scan notes.")).font(ShouType.caption).foregroundStyle(ShouPalette.secondary)
                            }
                        }.padding(.vertical, 8)
                    }.frame(maxHeight: 210)
                }.font(ShouType.caption)
            }
        }.frame(width: 300, alignment: .leading).padding(16)
            .foregroundStyle(ShouPalette.text).tint(ShouPalette.accent).background(ShouPalette.surface)
    }
    private func noteRow(_ note: StorageCoverageNote) -> some View {
        let issue=note.code + ": " + note.path
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(model.t(note.systemManaged ? "Managed by the system; no action is needed." : reason(note.code)))
                    .font(ShouType.body.weight(.medium))
                if !note.path.isEmpty {
                    Text(ProgressPresentation.shortPath(note.path)).font(ShouType.caption)
                        .foregroundStyle(ShouPalette.secondary).textSelection(.enabled).help(note.path)
                }
                if !note.systemManaged && ["unreadable", "unreadable_directory"].contains(note.code) {
                    AccessRecoveryControls(model:model,requirement:.administrator) {
                        dismiss()
                        session.rescanCurrentFolder(app: model)
                    }.buttonStyle(.link)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !note.path.isEmpty {
                Button {
                    let path=StorageRemovalPolicy.absolute(root: session.scan?.rootPath ?? "/", relative: note.path)
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(path, forType: .string)
                    copied=issue
                } label: { Image(systemName: copied == issue ? "checkmark" : "doc.on.doc") }
                    .buttonStyle(.borderless).help(model.t("Copy Path"))
                    .accessibilityLabel(model.t("Copy Path"))
            }
        }
    }
    private func reason(_ code: String) -> String {
        switch code {
        case "authorization_required": "Disk access is required for this location."
        case "unreadable", "unreadable_directory": "This location could not be read."
        case "changed_during_scan", "changed_directory": "This location changed during scanning."
        case "cloud_placeholder": "Cloud-only content was not downloaded."
        case "cloud_directory_unmeasured": "Some cloud folder contents are online only."
        case "cross_filesystem": "This location belongs to another volume."
        case "resource_limit": "This location exceeded a scan resource boundary."
        case "additional_coverage_issues": "Additional scan notes are summarized here."
        default: "This location could not be fully measured."
        }
    }
}

private struct StorageTreemap: View {
    @Bindable var session: StorageSession
    var model: AppModel
    var color: (String) -> Color
    var focus: (String) -> Void
    var customize: (String) -> Void
    var preview: (String) -> Void
    private var nodes: [StorageNode] {
        let all=session.measuredChildren
        guard all.count > 160 else { return all }
        let remaining=all.dropFirst(160)
        return Array(all.prefix(160)) + [StorageNode(path: "", kind: "remainder", logicalBytes: remaining.reduce(0) { $0 + $1.logicalBytes }, allocatedBytes: remaining.reduce(0) { $0 + $1.allocatedBytes }, fileCount: remaining.reduce(0) { $0 + $1.fileCount }, newestModifiedNanoseconds: 0)]
    }
    var body: some View {
        GeometryReader { geometry in
            let nodes=nodes, lookup=Dictionary(uniqueKeysWithValues: nodes.map { ($0.path,$0) })
            let tiles=SpaceMap.layout(nodes, width: geometry.size.width, height: geometry.size.height)
            ZStack(alignment: .topLeading) {
                if tiles.isEmpty {
                    ContentUnavailableView(model.t(session.index.nodes[session.path]?.isComplete == false ? "This folder could not be fully measured" : "No allocated data in this folder"), systemImage: "folder")
                }
                ForEach(tiles) { tile in
                    if let node=lookup[tile.id] {
                        let selected=session.isSelected(node.path), focused=session.focus == node.path || session.hovered == node.path
                        ZStack(alignment: .topTrailing) {
                            Rectangle().fill(color(node.path).opacity(focused || selected ? 0.37 : 0.20))
                            if tile.width > 65 && tile.height > 42 {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(node.kind == "remainder" ? model.t("Other Entries") : node.name).font(ShouType.body.weight(.medium)).lineLimit(2).truncationMode(.middle)
                                    Text(measuredSize(node, model: model)).font(ShouType.caption.monospacedDigit()).foregroundStyle(ShouPalette.secondary)
                                }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).foregroundStyle(ShouPalette.text)
                            }
                            if tile.width > 45 && tile.height > 40, session.reason(node) == nil {
                                Button { session.toggle(node, app: model) } label: {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(ShouType.body)
                                        .foregroundStyle(selected ? ShouPalette.accent : ShouPalette.secondary)
                                }.buttonStyle(.plain).padding(8).disabled(model.busy)
                                    .accessibilityLabel(model.t("Select Item") + " " + node.name)
                            }
                        }
                        .overlay {
                            Rectangle().strokeBorder(selected || focused ? ShouPalette.accent : ShouPalette.border, lineWidth: ShouDesign.hairlineWidth)
                                .allowsHitTesting(false)
                        }
                        .frame(width: max(0, tile.width-3), height: max(0, tile.height-3))
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { if node.kind == "directory" { session.navigate(node.path) } }
                        .onTapGesture { if node.kind != "remainder" { focus(node.path) } }
                        .onHover { session.hovered=$0 ? node.path : nil }
                        .position(x: tile.x+tile.width/2, y: tile.y+tile.height/2)
                        .help(node.path + ", " + model.bytes(node.allocatedBytes))
                        .accessibilityLabel(node.name + " " + model.bytes(node.allocatedBytes))
                        .contextMenu {
                            if node.kind != "remainder" {
                                Button(model.t("Reveal in Finder")) { session.reveal(node.path) }
                                Button(model.t("Copy Path")) { session.copy(node.path) }
                                Button(model.t("Quick Look")) { preview(node.path) }
                                SQLiteStorageAction(model: model, session: session, node: node)
                                RecordMaintenanceAction(model: model, session: session, node: node)
                                Button(model.t(session.isSelected(node.path) ? "Deselect Item" : "Select Item")) { session.toggle(node, app: model) }.disabled(session.reason(node) != nil || model.busy)
                                if node.kind == "directory" {
                                    Button(model.t("Open Directory")) { session.navigate(node.path) }
                                    Button(model.t("Investigate This Folder")) { customize(node.path) }.disabled(model.busy)
                                }
                            }
                        }
                    }
                }
            }
        }.frame(minHeight: 220).background(ShouPalette.surface)
    }
}

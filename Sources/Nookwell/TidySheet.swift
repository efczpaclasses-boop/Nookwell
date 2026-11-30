#if canImport(SwiftUI) && canImport(AppKit)
import NookwellCore
import SwiftUI

/// Downloads tidy. Nothing moves until Continue reaches Move or Apply, and Undo lasts until Keep.
struct TidySheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var downloads: URL
    var onClose: () -> Void

    @State private var stage: Stage = .loading
    @State private var choice: TidyPathChoice = .keepFolders
    @State private var plan = TidyPlan(root: "", moves: [], skipped: [], counts: [], removals: [])
    @State private var suggestions: [TidySuggestion] = []
    @State private var userFolders: [String] = []
    @State private var previewing = false
    @State private var showList = true
    @State private var editingPlan = false
    @State private var confirm = false
    @State private var journalURL: URL?
    @State private var notice = ""
    @State private var moving = false
    private let memory: TidySkipMemory
    private let choices: TidyChoiceStore
    private let executor: TidyExecutor

    init(downloads: URL, onClose: @escaping () -> Void) {
        self.downloads = downloads
        self.onClose = onClose
        let directory = Self.journalDirectory()
        memory = TidySkipMemory(directory: directory)
        choices = TidyChoiceStore(directory: directory)
        executor = TidyExecutor(journalDirectory: directory)
    }

    var body: some View {
        Group {
            switch stage {
            case .loading: ProgressView("Reading Downloads…").frame(width: 560, height: 300)
            case .question: question
            case .tray: tray
            case .suggestions: suggestionList
            case .review: review
            }
        }
        .background(theme.color("bg.raised"))
        .task { await load() }
        .confirmationDialog(confirmTitle, isPresented: $confirm, titleVisibility: .visible) {
            Button("Move") { Task { await runMove() } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var includedMoves: [TidyPlannedMove] { plan.moves.filter { $0.included } }

    private var confirmTitle: String {
        "Move \(includedMoves.count) files into \(Set(includedMoves.map(\.destinationFolder)).count) folders inside Downloads?"
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tidy Downloads").font(.system(size: 22, weight: .semibold)).foregroundStyle(theme.color("text.primary"))
            Text("Keep your folders as they are?").font(.system(size: 15, weight: .semibold))
            Text("You have \(userFolders.count) folders in Downloads. Nookwell never moves them unless you say so.")
                .font(.system(size: 13)).foregroundStyle(theme.color("text.secondary"))
            HStack(spacing: 12) {
                choiceCard(.keepFolders, "Keep my folders", "New files go into your folders when they clearly fit. Then pick any folder tidy-ups you want, one by one.")
                choiceCard(.newLayout, "Suggest a new layout", "Nookwell plans a fresh structure, which may move your folders. You check every move before anything happens.")
            }
            HStack {
                Spacer()
                Button("Cancel") { onClose() }.keyboardShortcut(.cancelAction)
                Button("Continue") { Task { await choose(choice) } }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 300)
    }

    private func choiceCard(_ path: TidyPathChoice, _ title: String, _ body: String) -> some View {
        Button { choice = path } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.color("text.primary"))
                Text(body).font(.system(size: 11)).foregroundStyle(theme.color("text.secondary")).fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .foregroundStyle(theme.color(choice == path ? "accent.onFill" : "text.primary"))
            .background(theme.color(choice == path ? "selection" : "bg.card"), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.color("accent.ink"), lineWidth: choice == path ? 2 : 1))
        }
        .buttonStyle(.plain)
    }

    private var tray: some View {
        VStack(alignment: .leading, spacing: 12) {
            header("\(includedMoves.count) files · \(previewing ? "preview" : "nothing moved yet")")
            if previewing || showList {
                compartmentList
            } else {
                heap
            }
            Text("Subfolders, hidden files and downloads in progress stay put.")
                .font(.system(size: 11)).foregroundStyle(theme.color("text.tertiary"))
            if !notice.isEmpty {
                Text(notice).font(.system(size: 11)).foregroundStyle(theme.color("warning.ink"))
            }
            HStack {
                Button(previewing ? "Play back" : "Preview sort") { previewing.toggle() }
                    .disabled(moving)
                Spacer()
                Text("You can undo this.").font(.system(size: 11)).foregroundStyle(theme.color("text.secondary"))
                if journalURL != nil {
                    Button("Undo") { undo() }
                    Button("Keep") { keep() }
                }
                Button("Cancel") { onClose() }
                Button("Move \(includedMoves.count) files") { confirm = true }
                    .disabled(includedMoves.isEmpty || moving || journalURL != nil)
            }
        }
        .padding(20)
        .frame(width: 880, height: 560)
        .animation(reduceMotion ? .easeOut(duration: TidyMotion.previewSeconds(reduceMotion: true)) : .easeOut(duration: 0.4), value: previewing)
    }

    private var heap: some View {
        let shown = Array(plan.moves.prefix(300))
        return ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                ForEach(shown) { item in
                    Text(item.name).font(.system(size: 11)).lineLimit(2)
                        .frame(width: 72, height: 64)
                        .background(theme.color("bg.card"), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(theme.color("text.primary"))
                }
            }
            if plan.moves.count > 300 {
                Text("+\(plan.moves.count - 300) more").font(.system(size: 11)).foregroundStyle(theme.color("text.secondary"))
            }
        }
    }

    private var compartmentList: some View {
        List {
            ForEach(groups, id: \.name) { group in
                Section(group.name) {
                    Toggle(isOn: binding(forGroup: group.name)) {
                        Text("\(group.name)  \(group.items.count)").font(.system(size: 13, weight: .semibold))
                    }
                    ForEach(group.items) { item in
                        Toggle(isOn: binding(for: item.id)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).lineLimit(1)
                                if let reason = item.reason, !reason.isEmpty {
                                    Text(reason).font(.system(size: 11)).foregroundStyle(theme.color("text.secondary"))
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Folder tidy-ups — apply the ones you like").font(.system(size: 22, weight: .semibold))
            Text("Nothing changes until you press Apply on a row. Each one can be undone.")
                .font(.system(size: 13)).foregroundStyle(theme.color("text.secondary"))
            List(suggestions) { suggestion in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(label(suggestion.kind))   \(suggestion.before)  →  \(suggestion.after)")
                        Text(suggestion.reason).font(.system(size: 11)).foregroundStyle(theme.color("text.secondary"))
                    }
                    Spacer()
                    Button("Skip") { skip(suggestion) }
                    Button("Apply") { Task { await apply(suggestion) } }
                }
            }
            HStack {
                if journalURL != nil {
                    Button("Undo") { undo() }
                    Button("Keep") { keep() }
                }
                Spacer()
                Button("Done") { onClose() }
            }
            if !notice.isEmpty { Text(notice).font(.system(size: 11)).foregroundStyle(theme.color("warning.ink")) }
        }
        .padding(20)
        .frame(width: 880, height: 560)
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Proposed layout for Downloads").font(.system(size: 22, weight: .semibold))
            Text("\(includedMoves.count) moves").font(.system(size: 13)).foregroundStyle(theme.color("text.secondary"))
            Text("Folder moves are marked \"folder\". You can undo the whole plan in one step.")
                .font(.system(size: 11)).foregroundStyle(theme.color("text.secondary"))
            List(plan.moves) { item in
                Toggle(isOn: binding(for: item.id)) {
                    HStack {
                        Text(item.name).fontWeight(item.isDirectory ? .semibold : .regular)
                        if item.isDirectory {
                            Text("folder").font(.system(size: 11)).padding(.horizontal, 6)
                                .background(theme.color("kind.other"), in: Capsule())
                                .foregroundStyle(theme.color("kind.other.on"))
                        }
                        Spacer()
                        Text("→ \(item.destinationFolder)").foregroundStyle(theme.color("text.secondary"))
                    }
                }
                .disabled(!editingPlan && journalURL != nil)
            }
            if !notice.isEmpty { Text(notice).font(.system(size: 11)).foregroundStyle(theme.color("warning.ink")) }
            HStack {
                Button("Cancel") { onClose() }
                Spacer()
                if journalURL != nil {
                    Button("Undo") { undo() }
                    Button("Keep") { keep() }
                }
                Button(editingPlan ? "Approve \(includedMoves.count) moves" : "Edit plan") {
                    if editingPlan { confirm = true } else { editingPlan = true }
                }
                if !editingPlan {
                    Button("Approve all") { confirm = true }.disabled(journalURL != nil || moving)
                }
            }
        }
        .padding(20)
        .frame(width: 960, height: 620)
    }

    private func header(_ subtitle: String) -> some View {
        HStack {
            Text("Tidy Downloads").font(.system(size: 22, weight: .semibold))
            Spacer()
            Text(subtitle).foregroundStyle(theme.color("text.secondary"))
            Picker("View", selection: $showList) {
                Text("Tray").tag(false)
                Text("List").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 140)
        }
    }

    private var groups: [(name: String, items: [TidyPlannedMove])] {
        let order = Dictionary(grouping: plan.moves, by: \.destinationFolder)
        return order.keys.sorted().map { ($0, order[$0] ?? []) }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding {
            plan.moves.first { $0.id == id }?.included ?? false
        } set: { value in
            guard editingPlan || stage == .tray || stage == .review else { return }
            if let index = plan.moves.firstIndex(where: { $0.id == id }) {
                plan.moves[index].included = value
            }
        }
    }

    private func binding(forGroup name: String) -> Binding<Bool> {
        Binding {
            plan.moves.filter { $0.destinationFolder == name }.allSatisfy(\.included)
        } set: { value in
            for index in plan.moves.indices where plan.moves[index].destinationFolder == name {
                plan.moves[index].included = value
            }
        }
    }

    private func load() async {
        let root = downloads
        let stored = choices.load()
        let prepared = await Task.detached(priority: .utility) { () -> (Bool, [String], TidyPlan, TidyPlan, [TidySuggestion]) in
            let folders = TidyFlow.userFolderNames(in: root)
            let profiles = TidyFlow.profiles(in: root)
            let base = (try? TidyPlanner().plan(folder: root)) ?? TidyPlan(root: root.path, moves: [], skipped: [], counts: [], removals: [])
            let kept = TidyFlow.keepFoldersPlan(base: base, profiles: profiles, userFolders: folders)
            let fresh = TidyFlow.newLayoutPlan(base: base, profiles: profiles, root: base.root)
            let ideas = TidySuggestions.propose(root: base.root, profiles: profiles, names: [:])
            return (TidyFlow.needsQuestion(userFolders: folders), folders, kept, fresh, ideas)
        }.value
        userFolders = prepared.1
        suggestions = prepared.4.filter { !memory.isHidden($0) }
        if prepared.0 {
            choice = stored ?? .keepFolders
            stage = .question
            plan = prepared.2
        } else {
            plan = prepared.2
            stage = .tray
        }
        self.keptPlan = prepared.2
        self.freshPlan = prepared.3
    }

    @State private var keptPlan = TidyPlan(root: "", moves: [], skipped: [], counts: [], removals: [])
    @State private var freshPlan = TidyPlan(root: "", moves: [], skipped: [], counts: [], removals: [])

    private func choose(_ path: TidyPathChoice) async {
        try? choices.save(path)
        plan = path == .keepFolders ? keptPlan : freshPlan
        stage = path == .keepFolders ? .tray : .review
    }

    private func runMove() async {
        moving = true
        let snapshot = plan
        let runner = executor
        let report = await Task.detached(priority: .utility) {
            try? runner.perform(snapshot)
        }.value
        moving = false
        guard let report else { notice = "Could not move those files."; return }
        journalURL = report.journalURL
        if let stopped = report.stopped {
            notice = "Stopped at \(URL(fileURLWithPath: stopped.path).lastPathComponent). \(report.moved.count) moved."
        } else if stage == .review {
            notice = "Applied the plan · \(report.moved.count) moves · Undo"
        } else {
            notice = "Moved \(report.moved.count) files · Undo"
            if choice == .keepFolders { stage = .suggestions }
        }
    }

    private func apply(_ suggestion: TidySuggestion) async {
        let edit = planFor(suggestion)
        let runner = executor
        let report = await Task.detached(priority: .utility) { try? runner.perform(edit) }.value
        journalURL = report?.journalURL
        notice = report?.stopped == nil ? "Applied · Undo" : "That tidy-up could not be finished."
        suggestions.removeAll { $0.id == suggestion.id }
    }

    private func planFor(_ suggestion: TidySuggestion) -> TidyPlan {
        let root = downloads.path
        switch suggestion.kind {
        case .rename:
            return TidyPlan(root: root, moves: [TidyPlannedMove(
                name: suggestion.after, sourcePath: suggestion.sourcePath, compartment: .other, byteSize: 0,
                isDirectory: true, destinationFolder: "", included: true,
                proposedRelativePath: suggestion.after, reason: suggestion.reason
            )], skipped: [], counts: [], removals: [])
        case .nest:
            let parent = suggestion.after
            return TidyPlan(root: root, moves: [TidyPlannedMove(
                name: suggestion.before, sourcePath: suggestion.sourcePath, compartment: .other, byteSize: 0,
                isDirectory: true, destinationFolder: parent, included: true,
                proposedRelativePath: "\(parent)/\(suggestion.before)", reason: suggestion.reason
            )], skipped: [], counts: [], removals: [])
        case .merge:
            let source = suggestion.sourcePath
            let names = (try? FileManager.default.contentsOfDirectory(atPath: source)) ?? []
            let moves = names.filter { !$0.hasPrefix(".") }.map { name in
                TidyPlannedMove(
                    name: name, sourcePath: source + "/" + name, compartment: .other, byteSize: 0,
                    isDirectory: false, destinationFolder: suggestion.after, included: true,
                    proposedRelativePath: "\(suggestion.after)/\(name)", reason: "merge"
                )
            }
            return TidyPlan(root: root, moves: moves, skipped: [], counts: [], removals: [source])
        }
    }

    private func skip(_ suggestion: TidySuggestion) {
        try? memory.skip(suggestion)
        suggestions.removeAll { $0.id == suggestion.id }
    }

    private func undo() {
        let report = try? executor.undoLatest()
        let skipped = report?.skipped.count ?? 0
        notice = skipped == 0 ? "Moved back." : "\(report?.restored.count ?? 0) moved back · \(skipped) changed since Tidy"
        journalURL = nil
    }

    private func keep() {
        if let journalURL { try? executor.keep(journalAt: journalURL) }
        else { try? executor.keepLatest() }
        self.journalURL = nil
        notice = "Kept. Undo will not offer that tidy."
    }

    private func label(_ kind: TidyEditKind) -> String {
        switch kind {
        case .rename: return "Rename"
        case .merge: return "Merge"
        case .nest: return "Nest"
        }
    }

    static func downloadsFolder() -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    }

    private static func journalDirectory() -> URL {
        if let support = try? TidyExecutor.defaultDirectory() {
            try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            return support
        }
        let fallback = FileManager.default.temporaryDirectory.appendingPathComponent("nookwell-tidy-journal", isDirectory: true)
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }
}

private enum Stage {
    case loading, question, tray, suggestions, review
}
#endif

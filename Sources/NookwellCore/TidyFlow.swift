import Foundation

public enum TidyPathChoice: String, Codable, Sendable {
    case keepFolders
    case newLayout
}

public enum TidyMotion {
    /// Preview flight. Reduce Motion is a cross-fade, not a flight.
    public static func previewSeconds(reduceMotion: Bool) -> Double {
        reduceMotion ? 0.2 : 1.2
    }
}

public enum TidyWords {
    public static let stops: Set<String> = [
        "the", "and", "copy", "final", "new", "untitled", "img", "scan", "file", "download"
    ]

    public static func tokens(_ raw: String) -> Set<String> {
        var words: [String] = []
        var current = ""
        func flush() {
            let word = current.lowercased()
            current = ""
            guard word.count >= 3, word.contains(where: \.isLetter) else { return }
            guard !Self.stops.contains(word), !Self.isNumber(word) else { return }
            var folded = word
            if folded.count > 3, folded.hasSuffix("s"), !folded.hasSuffix("ss") {
                folded.removeLast()
            }
            guard folded.count >= 3, !Self.stops.contains(folded) else { return }
            words.append(folded)
        }
        var previous: Character?
        for character in raw {
            if character == " " || character == "-" || character == "_" || character == "." {
                flush()
                previous = character
                continue
            }
            if let previous, boundary(previous, character) { flush() }
            current.append(character)
            previous = character
        }
        flush()
        return Set(words)
    }

    private static func boundary(_ previous: Character, _ next: Character) -> Bool {
        (previous.isLowercase && next.isUppercase)
            || (previous.isLetter && next.isNumber)
            || (previous.isNumber && next.isLetter)
    }

    private static func isNumber(_ word: String) -> Bool {
        word.allSatisfy(\.isNumber)
    }
}

public struct ProfileChild: Equatable, Sendable {
    public var name: String
    public var isDirectory: Bool
    public var modified: Date
    public var sourceSite: String?

    public init(name: String, isDirectory: Bool = false, modified: Date = .distantPast, sourceSite: String? = nil) {
        self.name = name
        self.isDirectory = isDirectory
        self.modified = modified
        self.sourceSite = sourceSite
    }
}

public struct FolderProfile: Equatable, Sendable {
    public var name: String
    public var nameWords: Set<String>
    public var keywords: Set<String>
    public var kindShare: [String: Double]
    public var dominantKind: String?
    public var sourceSite: String?
    public var fileCount: Int
}

public enum TidyProfile {
    public static let childCap = 500

    public static func make(name: String, children: [ProfileChild]) -> FolderProfile {
        let files = children.filter { !$0.isDirectory }
            .sorted { $0.modified > $1.modified }
            .prefix(Self.childCap)
        var counts: [String: Int] = [:]
        var wordCounts: [String: Int] = [:]
        var sites: [String: Int] = [:]
        for file in files {
            let kind = kindName(file.name)
            counts[kind, default: 0] += 1
            for word in TidyWords.tokens((file.name as NSString).deletingPathExtension) {
                wordCounts[word, default: 0] += 1
            }
            if let site = file.sourceSite, !site.isEmpty {
                sites[site, default: 0] += 1
            }
        }
        let total = max(files.count, 1)
        var share: [String: Double] = [:]
        for (kind, count) in counts {
            share[kind] = Double(count) / Double(files.isEmpty ? 1 : files.count)
        }
        let keywords = Set(wordCounts.filter { $0.value >= 3 && Double($0.value) / Double(total) >= 0.30 }.map(\.key))
        let dominant = counts.max { $0.value < $1.value }?.key
        let site = sites.first { Double($0.value) / Double(total) >= 0.50 }?.key
        return FolderProfile(
            name: name,
            nameWords: TidyWords.tokens(name),
            keywords: keywords,
            kindShare: share,
            dominantKind: files.isEmpty ? nil : dominant,
            sourceSite: site,
            fileCount: files.count
        )
    }

    public static func kindName(_ filename: String) -> String {
        let kind = KindClassifier.kind(filename: filename)
        if kind == .image, ScreenshotNames.matches(filename) { return TidyCompartment.screenshots.rawValue }
        return TidyCompartment.forFile(kind: kind, name: filename).rawValue
    }
}

public struct TidyScore: Equatable, Sendable {
    public var total: Double
    public var reasons: [String]
}

public enum TidyMatch {
    public static func score(fileName: String, kindFolder: String, profile: FolderProfile, sourceSite: String? = nil) -> TidyScore {
        let words = TidyWords.tokens(fileName)
        var total = 0.0
        var reasons: [String] = []
        if !profile.nameWords.isDisjoint(with: words) {
            total += 0.60
            if let word = profile.nameWords.intersection(words).sorted().first {
                reasons.append("name: \(word)")
            }
        }
        if !profile.keywords.isDisjoint(with: words) {
            total += 0.40
            if let word = profile.keywords.intersection(words).sorted().first {
                reasons.append("keyword: \(word)")
            }
        }
        let share = profile.kindShare[kindFolder] ?? 0
        if share >= 0.60 {
            total += 0.40 * share
            reasons.append("\(Int((share * 100).rounded())) % \(kindFolder)")
        }
        if let sourceSite, let folderSite = profile.sourceSite, sourceSite == folderSite {
            total += 0.30
            reasons.append("site: \(sourceSite)")
        }
        return TidyScore(total: min(1, total), reasons: reasons)
    }

    /// Highest score wins only at ≥ 0.70 and a lead of ≥ 0.15. Otherwise no folder.
    public static func winner(fileName: String, kindFolder: String, profiles: [FolderProfile], sourceSite: String? = nil) -> (FolderProfile, TidyScore)? {
        let ranked = profiles.map { profile in
            (profile, score(fileName: fileName, kindFolder: kindFolder, profile: profile, sourceSite: sourceSite))
        }.sorted { $0.1.total > $1.1.total }
        guard let best = ranked.first, best.1.total >= 0.70 else { return nil }
        let second = ranked.dropFirst().first?.1.total ?? 0
        guard best.1.total - second >= 0.15 else { return nil }
        return best
    }
}

public enum TidyKinds {
    /// A user folder whose name is a kind, or a known alias such as Music → Audio.
    public static func kindFolder(named name: String) -> String? {
        let folded = TidyWords.tokens(name).sorted().joined(separator: " ")
        let raw = name.trimmingCharacters(in: .whitespaces).lowercased()
        let aliases: [String: String] = [
            "image": "Images", "photo": "Images", "picture": "Images",
            "video": "Videos", "movie": "Videos",
            "audio": "Audio", "music": "Audio",
            "pdf": "PDFs",
            "document": "Documents", "doc": "Documents",
            "archive": "Archives",
            "installer": "Installers",
            "code": "Code",
            "screenshot": "Screenshots",
            "other": "Other"
        ]
        if let kind = aliases[raw] ?? aliases[folded] { return kind }
        if let match = TidyCompartment.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame }) {
            return match.rawValue
        }
        return nil
    }
}

public enum TidyEditKind: String, Codable, Sendable {
    case rename, merge, nest
}

public struct TidySuggestion: Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: TidyEditKind
    public var before: String
    public var after: String
    public var reason: String
    public var sourcePath: String
    public var targetPath: String?
    public var fingerprint: String
}

public enum TidySuggestions {
    public static func propose(root: String, profiles: [FolderProfile], names: [String: String]) -> [TidySuggestion] {
        var found: [TidySuggestion] = []
        for profile in profiles {
            if let suggestion = rename(root: root, profile: profile, fingerprint: names[profile.name] ?? "") {
                found.append(suggestion)
            }
        }
        let list = profiles
        for index in list.indices {
            for other in list.indices where other > index {
                if let suggestion = merge(root: root, list[index], list[other], names: names) {
                    found.append(suggestion)
                }
            }
        }
        for index in list.indices {
            for other in list.indices where other != index {
                if let suggestion = nest(root: root, parent: list[index], child: list[other]) {
                    found.append(suggestion)
                    break
                }
            }
        }
        return Array(found.prefix(10))
    }

    private static func rename(root: String, profile: FolderProfile, fingerprint: String) -> TidySuggestion? {
        guard looksGeneric(profile.name) else { return nil }
        let dominantShare = profile.kindShare[profile.dominantKind ?? ""] ?? 0
        guard profile.keywords.count >= 1 && profile.fileCount >= 3 || dominantShare >= 0.80 else { return nil }
        guard profile.fileCount >= 3 || !profile.keywords.isEmpty else { return nil }
        let hasKeywords = profile.keywords.count >= 1 && profile.fileCount >= 3
        guard hasKeywords || dominantShare >= 0.80 else { return nil }
        let proposed = profile.keywords.sorted().first.map(capitalised) ?? (profile.dominantKind ?? profile.name)
        guard proposed.caseInsensitiveCompare(profile.name) != .orderedSame else { return nil }
        return TidySuggestion(
            id: "rename:\(profile.name)",
            kind: .rename,
            before: profile.name,
            after: proposed,
            reason: hasKeywords ? "\(profile.fileCount) files share a word" : "mostly \(profile.dominantKind ?? "one kind")",
            sourcePath: root + "/" + profile.name,
            targetPath: root + "/" + proposed,
            fingerprint: fingerprint
        )
    }

    private static func merge(root: String, _ a: FolderProfile, _ b: FolderProfile, names: [String: String]) -> TidySuggestion? {
        let sameName = stem(a.name) == stem(b.name) && !stem(a.name).isEmpty
        let shared = a.keywords.intersection(b.keywords)
        let union = a.keywords.union(b.keywords)
        let overlap = union.isEmpty ? 0 : Double(shared.count) / Double(union.count)
        let sameKind = a.dominantKind != nil && a.dominantKind == b.dominantKind
        guard sameName || (overlap >= 0.80 && sameKind) else { return nil }
        let source = a.name.count >= b.name.count ? a : b
        let target = source.name == a.name ? b : a
        return TidySuggestion(
            id: "merge:\(source.name)->\(target.name)",
            kind: .merge,
            before: source.name,
            after: target.name,
            reason: sameName ? "same name" : "shared words · \(source.dominantKind ?? "same kind")",
            sourcePath: root + "/" + source.name,
            targetPath: root + "/" + target.name,
            fingerprint: (names[source.name] ?? "") + "|" + (names[target.name] ?? "")
        )
    }

    private static func nest(root: String, parent: FolderProfile, child: FolderProfile) -> TidySuggestion? {
        let parentWords = parent.name.lowercased().split(separator: " ").map(String.init)
        let childWords = child.name.lowercased().split(separator: " ").map(String.init)
        guard TidySuggestions.stem(parent.name) != TidySuggestions.stem(child.name) else { return nil }
        guard !parentWords.isEmpty, childWords.count > parentWords.count, Array(childWords.prefix(parentWords.count)) == parentWords else {
            return nil
        }
        return TidySuggestion(
            id: "nest:\(child.name)->\(parent.name)",
            kind: .nest,
            before: child.name,
            after: parent.name,
            reason: "name starts with \"\(parent.name)\"",
            sourcePath: root + "/" + child.name,
            targetPath: root + "/" + parent.name,
            fingerprint: child.name + "|" + parent.name
        )
    }

    static func looksGeneric(_ name: String) -> Bool {
        let folded = name.trimmingCharacters(in: .whitespaces).lowercased()
        if folded == "untitled folder" || folded.hasPrefix("new folder") { return true }
        let stripped = folded.replacingOccurrences(of: " ", with: "")
        return !stripped.isEmpty && stripped.allSatisfy { $0.isNumber || $0 == "-" || $0 == "_" }
    }

    static func stem(_ name: String) -> String {
        var text = name.lowercased()
        text = text.replacingOccurrences(of: " copy", with: "")
        while let last = text.split(separator: " ").last, last.allSatisfy(\.isNumber) {
            text = text.split(separator: " ").dropLast().joined(separator: " ")
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func capitalised(_ word: String) -> String {
        guard let first = word.first else { return word }
        return first.uppercased() + word.dropFirst()
    }
}

public struct TidySkipMemory: Sendable {
    public var fileURL: URL
    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("tidy-skips.json")
    }

    public func isHidden(_ suggestion: TidySuggestion) -> Bool {
        guard let stored = load()[suggestion.id] else { return false }
        return stored == suggestion.fingerprint
    }

    public func skip(_ suggestion: TidySuggestion) throws {
        var map = load()
        map[suggestion.id] = suggestion.fingerprint
        let data = try JSONEncoder().encode(map)
        try data.write(to: fileURL, options: .atomic)
    }

    private func load() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }
}

public struct TidyChoiceStore: Sendable {
    public var fileURL: URL
    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("tidy-choice.json")
    }

    public func load() -> TidyPathChoice? {
        guard let data = try? Data(contentsOf: fileURL),
              let raw = String(data: data, encoding: .utf8) else { return nil }
        return TidyPathChoice(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public func save(_ choice: TidyPathChoice) throws {
        try Data(choice.rawValue.utf8).write(to: fileURL, options: .atomic)
    }
}

public enum TidyFlow {
    public static func needsQuestion(userFolders: [String]) -> Bool { !userFolders.isEmpty }

    public static func userFolderNames(in root: URL) -> [String] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return [] }
        return names.filter { name in
            var isDirectory: ObjCBool = false
            let path = root.appendingPathComponent(name).path
            guard fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { return false }
            if name.hasPrefix(".") { return false }
            if TidyCompartment.matchesDestination(name) { return false }
            return true
        }.sorted()
    }

    public static func profiles(in root: URL) -> [FolderProfile] {
        userFolderNames(in: root).map { name in
            let folder = root.appendingPathComponent(name, isDirectory: true)
            let children = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: [])) ?? []
            let described = children.map { url -> ProfileChild in
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
                return ProfileChild(
                    name: url.lastPathComponent,
                    isDirectory: values?.isDirectory == true,
                    modified: values?.contentModificationDate ?? .distantPast
                )
            }
            return TidyProfile.make(name: name, children: described)
        }
    }

    /// Path A: matching user folders, otherwise a kind folder (the user's own, when they named one).
    public static func keepFoldersPlan(base: TidyPlan, profiles: [FolderProfile], userFolders: [String]) -> TidyPlan {
        var plan = base
        plan.moves = base.moves.map { item in
            var copy = item
            guard !item.isDirectory, item.compartment != .duplicates else { return copy }
            if let (profile, score) = TidyMatch.winner(fileName: item.name, kindFolder: item.compartment.rawValue, profiles: profiles) {
                copy.destinationFolder = profile.name
                copy.reason = score.reasons.joined(separator: " · ")
            } else if let named = userFolders.first(where: { TidyKinds.kindFolder(named: $0) == item.compartment.rawValue }) {
                copy.destinationFolder = named
                copy.reason = "your \(named) folder"
            }
            copy.proposedRelativePath = "\(copy.destinationFolder)/\(copy.name)"
            return copy
        }
        return plan
    }

    /// Path B: loose files by kind, exact copies, kind-heavy folders nested, merge pairs folded in.
    public static func newLayoutPlan(base: TidyPlan, profiles: [FolderProfile], root: String) -> TidyPlan {
        var moves = base.moves
        var removals: [String] = []
        let suggestions = TidySuggestions.propose(root: root, profiles: profiles, names: [:])
        var mergedInto: [String: String] = [:]
        for suggestion in suggestions where suggestion.kind == .merge {
            mergedInto[suggestion.before] = suggestion.after
        }
        for profile in profiles {
            let share = profile.kindShare[profile.dominantKind ?? ""] ?? 0
            let nest = share >= 0.80 ? profile.dominantKind : nil
            if let targetName = mergedInto[profile.name] {
                let finalFolder = nest.map { "\($0)/\(targetName)" } ?? targetName
                if let children = try? FileManager.default.contentsOfDirectory(atPath: root + "/" + profile.name) {
                    for child in children where !child.hasPrefix(".") {
                        let source = root + "/" + profile.name + "/" + child
                        var isDirectory: ObjCBool = false
                        _ = FileManager.default.fileExists(atPath: source, isDirectory: &isDirectory)
                        moves.append(TidyPlannedMove(
                            name: child,
                            sourcePath: source,
                            compartment: .other,
                            byteSize: 0,
                            isDirectory: isDirectory.boolValue,
                            destinationFolder: finalFolder,
                            included: true,
                            proposedRelativePath: "\(finalFolder)/\(child)",
                            reason: "merge into \(targetName)"
                        ))
                    }
                }
                removals.append(root + "/" + profile.name)
                continue
            }
            if let kind = nest {
                moves.append(TidyPlannedMove(
                    name: profile.name,
                    sourcePath: root + "/" + profile.name,
                    compartment: TidyCompartment.allCases.first { $0.rawValue == kind } ?? .other,
                    byteSize: 0,
                    isDirectory: true,
                    destinationFolder: kind,
                    included: true,
                    proposedRelativePath: "\(kind)/\(profile.name)",
                    reason: "mostly \(kind)"
                ))
            }
        }
        var plan = base
        plan.moves = moves
        plan.removals = removals
        return plan
    }

    public static func pathsStayInside(_ plan: TidyPlan) -> Bool {
        plan.moves.allSatisfy { item in
            TidyPaths.contains(item.sourcePath, in: plan.root)
                && TidyPaths.contains(plan.root + "/" + item.proposedRelativePath, in: plan.root)
        }
    }
}

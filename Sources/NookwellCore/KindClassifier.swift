import Foundation
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// Classifies a file by its UTType when the system has one, otherwise by extension.
/// Installers are recognised before archives. JSON, YAML and Markdown count as code.
public enum KindClassifier {
    private static let genericTypeIDs: Set<String> = [
        "public.data", "public.content", "public.item", "public.directory", "public.symlink"
    ]
    private static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg"]
    private static let installerTypeIDs: Set<String> = [
        "com.apple.disk-image",
        "com.apple.disk-image-udif",
        "com.apple.installer-package",
        "com.apple.installer-package-archive"
    ]
    private static let codeExtensions: Set<String> = [
        "json", "yaml", "yml", "md", "markdown",
        "swift", "py", "js", "ts", "jsx", "tsx", "c", "h", "m", "mm", "cpp", "hpp",
        "rs", "go", "rb", "java", "kt", "sh"
    ]
    private static let codeTypeIDs: Set<String> = [
        "public.json", "public.yaml", "public.markdown", "public.source-code",
        "net.daringfireball.markdown"
    ]
    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "heic", "heif", "tif", "tiff", "webp", "bmp", "svg"
    ]
    private static let videoExtensions: Set<String> = [
        "mov", "mp4", "m4v", "avi", "mkv", "webm", "mpg", "mpeg"
    ]
    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "aiff", "aif", "flac"
    ]
    private static let archiveExtensions: Set<String> = [
        "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz"
    ]
    private static let documentExtensions: Set<String> = [
        "txt", "rtf", "rtfd", "doc", "docx", "pages", "numbers", "key",
        "xls", "xlsx", "ppt", "pptx", "csv", "tsv", "odt", "ods", "odp",
        "html", "htm", "xml"
    ]

    /// `typeIdentifier` is a UTType identifier from the file, when macOS has one.
    /// Generic identifiers such as `public.data` fall through to the extension.
    public static func kind(filename: String, typeIdentifier: String? = nil) -> FileKind {
        let ext = fileExtension(of: filename)
        if installerExtensions.contains(ext) { return .installer }
        let specific = typeIdentifier.flatMap { genericTypeIDs.contains($0) ? nil : $0 }
        if let specific, installerTypeIDs.contains(specific) { return .installer }
        if let specific, let fromID = kind(fromSpecificIdentifier: specific, ext: ext) {
            return fromID
        }
        return kind(fromExtension: ext)
    }

    static func fileExtension(of filename: String) -> String {
        let name = (filename as NSString).lastPathComponent
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        let ext = name[name.index(after: dot)...]
        guard !ext.isEmpty else { return "" }
        return String(ext).lowercased()
    }

    private static func kind(fromSpecificIdentifier id: String, ext: String) -> FileKind? {
        if codeTypeIDs.contains(id) || (codeExtensions.contains(ext) && id == "public.text") {
            return .code
        }
        #if canImport(UniformTypeIdentifiers)
        if let type = UTType(id) {
            if conformsToInstaller(type) { return .installer }
            if type.conforms(to: .pdf) { return .pdf }
            if type.conforms(to: .image) { return .image }
            if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
            if type.conforms(to: .audio) { return .audio }
            if type.conforms(to: .archive) || type.conforms(to: .zip) { return .archive }
            if codeExtensions.contains(ext) || codeTypeIDs.contains(type.identifier) || type.conforms(to: .sourceCode) {
                return .code
            }
            if type.conforms(to: .json) { return .code }
            if isDocument(type) { return .document }
            let fallback = kind(fromExtension: ext)
            return fallback == .other ? nil : fallback
        }
        #endif
        if id == "public.image" || id.hasPrefix("public.jpeg") || id.hasPrefix("public.png")
            || id.hasPrefix("public.heic") || id == "public.svg-image" {
            return .image
        }
        if id == "public.movie" || id == "public.video" || id.hasPrefix("public.mpeg") { return .video }
        if id == "public.audio" || id == "public.mp3" { return .audio }
        if id == "com.adobe.pdf" || id == "public.pdf" { return .pdf }
        if id == "public.archive" || id == "public.zip" { return .archive }
        if codeTypeIDs.contains(id) { return .code }
        if id == "public.text" || id == "public.plain-text" || id == "public.presentation"
            || id == "public.spreadsheet" {
            return codeExtensions.contains(ext) ? .code : .document
        }
        return nil
    }

    private static func kind(fromExtension ext: String) -> FileKind {
        if ext.isEmpty { return .other }
        if installerExtensions.contains(ext) { return .installer }
        if ext == "pdf" { return .pdf }
        if imageExtensions.contains(ext) { return .image }
        if videoExtensions.contains(ext) { return .video }
        if audioExtensions.contains(ext) { return .audio }
        if archiveExtensions.contains(ext) { return .archive }
        if codeExtensions.contains(ext) { return .code }
        if documentExtensions.contains(ext) { return .document }
        return .other
    }

    #if canImport(UniformTypeIdentifiers)
    private static func conformsToInstaller(_ type: UTType) -> Bool {
        for id in installerTypeIDs {
            if let known = UTType(id), type.conforms(to: known) { return true }
        }
        return false
    }

    private static func isDocument(_ type: UTType) -> Bool {
        if type.conforms(to: .text) { return true }
        let ids = [
            "public.presentation", "public.spreadsheet",
            "com.microsoft.word.doc", "org.openxmlformats.wordprocessingml.document",
            "com.microsoft.excel.xls", "org.openxmlformats.spreadsheetml.sheet",
            "com.microsoft.powerpoint.ppt", "org.openxmlformats.presentationml.presentation",
            "com.apple.iwork.pages.sffpages", "com.apple.iwork.pages.pages",
            "com.apple.iwork.numbers.sffnumbers", "com.apple.iwork.numbers.numbers",
            "com.apple.iwork.keynote.sffkey", "com.apple.iwork.keynote.key"
        ]
        for id in ids {
            if let known = UTType(id), type.conforms(to: known) { return true }
        }
        return false
    }
    #endif
}

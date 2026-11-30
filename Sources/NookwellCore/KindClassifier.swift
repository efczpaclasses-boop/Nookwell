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
    /// Generic identifiers such as `public.data` fall through to the header, then the extension.
    /// `header` is the first few bytes of the file. A recognised header wins over the extension,
    /// except a zip header keeps a document or code extension (a .docx is a zip).
    public static func kind(filename: String, typeIdentifier: String? = nil, header: Data? = nil) -> FileKind {
        let ext = fileExtension(of: filename)
        if installerExtensions.contains(ext) { return .installer }
        let specific = typeIdentifier.flatMap { genericTypeIDs.contains($0) ? nil : $0 }
        if let specific, installerTypeIDs.contains(specific) { return .installer }
        if let specific, let fromID = kind(fromSpecificIdentifier: specific, ext: ext) {
            return fromID
        }
        if let header, let sniffed = kind(fromHeader: header, ext: ext) {
            return sniffed
        }
        return kind(fromExtension: ext)
    }

    /// Cheap content check. Returns nil when the bytes are not a type we recognise.
    static func kind(fromHeader header: Data, ext: String) -> FileKind? {
        guard let sniffed = sniff(header) else { return nil }
        if sniffed == .archive, documentExtensions.contains(ext) || codeExtensions.contains(ext) {
            return codeExtensions.contains(ext) ? .code : .document
        }
        return sniffed
    }

    private static func sniff(_ data: Data) -> FileKind? {
        if hasPrefix(data, [0x25, 0x50, 0x44, 0x46]) { return .pdf }
        if hasPrefix(data, [0x89, 0x50, 0x4E, 0x47]) { return .image }
        if hasPrefix(data, [0xFF, 0xD8, 0xFF]) { return .image }
        if hasPrefix(data, Array("GIF8".utf8)) { return .image }
        if hasPrefix(data, Array("fLaC".utf8)) { return .audio }
        if hasPrefix(data, Array("ID3".utf8)) { return .audio }
        if data.count >= 2, data[0] == 0xFF, data[1] == 0xFB || data[1] == 0xF3 || data[1] == 0xF2 || data[1] == 0xFA {
            return .audio
        }
        if hasPrefix(data, [0xD0, 0xCF, 0x11, 0xE0]) { return .document }
        if hasPrefix(data, Array("xar!".utf8)) { return .installer }
        if hasPrefix(data, [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]) { return .archive }
        if hasPrefix(data, Array("Rar!".utf8)) { return .archive }
        if hasPrefix(data, [0x1F, 0x8B]) { return .archive }
        if hasPrefix(data, [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]) { return .archive }
        if hasPrefix(data, Array("BZh".utf8)) { return .archive }
        if hasPrefix(data, [0x50, 0x4B, 0x03, 0x04]) || hasPrefix(data, [0x50, 0x4B, 0x05, 0x06])
            || hasPrefix(data, [0x50, 0x4B, 0x07, 0x08]) {
            return .archive
        }
        if data.count >= 12, hasPrefix(data, Array("RIFF".utf8)) {
            let mark = data.subdata(in: 8..<12)
            if mark.elementsEqual(Array("WEBP".utf8)) { return .image }
            if mark.elementsEqual(Array("WAVE".utf8)) { return .audio }
        }
        if data.count >= 12, hasPrefix(data, Array("FORM".utf8)) {
            let mark = data.subdata(in: 8..<12)
            if mark.elementsEqual(Array("AIFF".utf8)) || mark.elementsEqual(Array("AIFC".utf8)) { return .audio }
        }
        if data.count >= 12, data.subdata(in: 4..<8).elementsEqual(Array("ftyp".utf8)) {
            let brand = data.subdata(in: 8..<12)
            if brand.elementsEqual(Array("M4A ".utf8)) || brand.elementsEqual(Array("M4B ".utf8)) { return .audio }
            let imageBrands = ["heic", "heix", "hevc", "mif1", "msf1"]
            if imageBrands.contains(where: { brand.prefix(4).elementsEqual(Array($0.utf8)) }) { return .image }
            return .video
        }
        return nil
    }

    private static func hasPrefix(_ data: Data, _ bytes: [UInt8]) -> Bool {
        guard data.count >= bytes.count else { return false }
        return data.prefix(bytes.count).elementsEqual(bytes)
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

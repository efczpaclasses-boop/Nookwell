import Foundation

/// Decimal byte counts, matching the way macOS counts file sizes (1 KB = 1,000 bytes).
public enum ByteText {
    public static func format(_ bytes: Int64) -> String {
        let bytes = max(0, bytes)
        if bytes < 1_000 { return "\(bytes) bytes" }
        let units = ["KB", "MB", "GB", "TB", "PB"]
        var value = bytes
        var unitIndex = -1
        while value >= 1_000 && unitIndex < units.count - 1 {
            unitIndex += 1
            if unitIndex < units.count - 1 && value / 1_000 >= 1_000 {
                value /= 1_000
                continue
            }
            break
        }
        let whole = value / 1_000
        var tenth = (value % 1_000) / 100
        let remainder = (value % 1_000) % 100
        if remainder >= 50 { tenth += 1 }
        var wholeOut = whole
        if tenth == 10 {
            wholeOut += 1
            tenth = 0
        }
        if wholeOut >= 1_000 && unitIndex < units.count - 1 {
            unitIndex += 1
            wholeOut = 1
            tenth = 0
        }
        if tenth == 0 {
            return "\(wholeOut) \(units[unitIndex])"
        }
        return "\(wholeOut).\(tenth) \(units[unitIndex])"
    }
}

public enum FolderText {
    public static func itemCount(_ count: Int) -> String {
        count == 1 ? "1 item" : "\(count) items"
    }

    /// "31 items · 74 MB", or "31 items · —" until the size walk finishes. "—" when the count is unknown.
    public static func folderSummary(count: Int?, bytes: Int64?, sizeReady: Bool) -> String {
        guard let count else { return "—" }
        let items = itemCount(count)
        guard sizeReady, let bytes else { return "\(items) · —" }
        return "\(items) · \(ByteText.format(bytes))"
    }

    public static func status(itemCount count: Int, bytesAvailable: Int64?) -> String {
        let items = itemCount(count)
        guard let bytesAvailable else { return items }
        return "\(items) · \(ByteText.format(bytesAvailable)) available"
    }

    public static func badgeLetters(filename: String) -> String {
        let ext = KindClassifier.fileExtension(of: filename)
        guard !ext.isEmpty else { return "—" }
        return String(ext.prefix(3)).uppercased()
    }

    public static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    public static func fileMeta(kind: FileKind, byteSize: Int64?, pixels: String?, duration: String?) -> String {
        if kind == .image, let pixels { return "\(kind.label) · \(pixels)" }
        if kind == .video, let duration { return "\(kind.label) · \(duration)" }
        let size = byteSize.map(ByteText.format) ?? "—"
        return "\(kind.label) · \(size)"
    }
}

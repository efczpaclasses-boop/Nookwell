#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import QuickLookThumbnailing

/// Thumbnails for cards that are on screen. The cache holds 150 images. A card that scrolls away cancels its request.
@MainActor
final class ThumbnailLoader {
    static let shared = ThumbnailLoader()
    private let cache = NSCache<CacheKey, NSImage>()

    init() {
        cache.countLimit = 150
        cache.totalCostLimit = 32 * 1024 * 1024
    }

    func thumbnail(for url: URL, pointSize: CGSize) async -> NSImage? {
        let key = CacheKey(url: url, pointSize: pointSize)
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = await Self.render(url: url, pointSize: pointSize) else { return nil }
        guard !Task.isCancelled else { return nil }
        let cost = max(1, Int(pointSize.width * pointSize.height * 16))
        cache.setObject(image, forKey: key, cost: cost)
        return image
    }

    private static func render(url: URL, pointSize: CGSize) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: pointSize,
            scale: 2,
            representationTypes: .thumbnail
        )
        let box = ResumeBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                box.arm(continuation)
                QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                    let cgImage = representation?.cgImage
                    if let cgImage {
                        Task { @MainActor in
                            box.resume(NSImage(cgImage: cgImage, size: pointSize))
                        }
                    } else {
                        box.resume(nil)
                    }
                }
            }
        } onCancel: {
            QLThumbnailGenerator.shared.cancel(request)
            box.resume(nil)
        }
    }
}

private final class CacheKey: NSObject {
    let value: String

    init(url: URL, pointSize: CGSize) {
        value = "\(url.path)|\(Int(pointSize.width))x\(Int(pointSize.height))"
    }

    override var hash: Int { value.hash }
    override func isEqual(_ object: Any?) -> Bool {
        (object as? CacheKey)?.value == value
    }
}

/// Resumes a thumbnail continuation once, whether the image arrives or the card scrolls away.
private final class ResumeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<NSImage?, Never>?
    private var hasPending = false
    private var pending: NSImage?

    func arm(_ continuation: CheckedContinuation<NSImage?, Never>) {
        lock.lock()
        if hasPending {
            let image = pending
            lock.unlock()
            continuation.resume(returning: image)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func resume(_ image: NSImage?) {
        lock.lock()
        if let continuation {
            self.continuation = nil
            lock.unlock()
            continuation.resume(returning: image)
            return
        }
        if !hasPending {
            hasPending = true
            pending = image
        }
        lock.unlock()
    }
}
#endif

#if canImport(SwiftUI) && canImport(AppKit)
import AVFoundation
import Foundation
import ImageIO

/// Header-only reads for a card that is on screen. Images report pixel size; videos report duration.
enum MediaFacts {
    static func pixelSize(at url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let raw = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
        else { return nil }
        let props = raw as NSDictionary
        guard let width = intValue(props[kCGImagePropertyPixelWidth]),
              let height = intValue(props[kCGImagePropertyPixelHeight]),
              width > 0, height > 0 else { return nil }
        return (width, height)
    }

    static func durationSeconds(at url: URL) async -> Double? {
        let options: [String: Any] = [AVURLAssetPreferPreciseDurationAndTimingKey: false]
        let asset = AVURLAsset(url: url, options: options)
        do {
            let time = try await asset.load(.duration)
            guard time.isNumeric else { return nil }
            let seconds = time.seconds
            guard seconds.isFinite, seconds > 0 else { return nil }
            return seconds
        } catch {
            return nil
        }
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let number = value as? Int { return number }
        return nil
    }
}
#endif

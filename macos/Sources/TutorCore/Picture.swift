import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pictures for cards. They are drawn anew and small, so place, camera and other data in the file are gone.
public enum Picture {
    public static let types: [UTType] = [.png, .jpeg, .heic, .gif, .tiff, .webP, .bmp]
    /// Slow for large ones; not for the main thread.
    public static func small(_ data: Data) throws -> Data {
        guard data.count <= Limits.file else { throw Refusal("The picture is larger than 100 MB.") }
        guard let s = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(s) > 0,
              let t = CGImageSourceGetType(s).flatMap({ UTType($0 as String) }), types.contains(where: { t.conforms(to: $0) }),
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { throw Refusal("This is not a picture that can be used. PNG, JPEG, HEIC, GIF, TIFF, WebP and BMP work.") }
        guard w > 0, h > 0, w <= 60_000, h <= 60_000, w * h <= 200_000_000 else { throw Refusal("The picture has too many points.") }
        for side in [Limits.pictureSide, 1_000, 600] {
            guard let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: min(side, max(w, h))] as CFDictionary) else { throw Refusal(Reason.damaged) }
            let isClear = ![.none, .noneSkipFirst, .noneSkipLast].contains(i.alphaInfo)
            for (type, quality) in isClear || max(w, h) <= 400 ? [(UTType.png, 1.0)] : [(UTType.jpeg, 0.85), (.jpeg, 0.6)] {
                let out = NSMutableData()
                guard let to = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { continue }
                CGImageDestinationAddImage(to, i, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
                if CGImageDestinationFinalize(to), out.length > 0, out.length <= Limits.picture { return out as Data }
            }
        }
        throw Refusal("The picture could not be made small enough.")
    }
}

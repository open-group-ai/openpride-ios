import Foundation
import UIKit
import UniformTypeIdentifiers

/// Prepares a poster image or PDF for `POST /api/v1/organize/extract` on the device.
/// Images are redrawn (which drops EXIF/GPS and other metadata) and JPEG-encoded under the API's image limit.
enum PosterEncoding {
    /// Raw upload limit of the API (`INTAKE_MAX_BYTES`).
    static let maxUploadBytes = 1_468_000
    /// Images must stay under the AI gateway's 1 MiB per image; keep a margin.
    static let maxImageBytes = 1_000_000
    static let maxDimension: CGFloat = 2048

    /// Downscales and JPEG-encodes an image so it fits `maxImageBytes`. Throws `image_too_large` if it cannot.
    static func jpeg(from image: UIImage, limit: Int = maxImageBytes) throws -> Data {
        var side = min(maxDimension, max(image.size.width, image.size.height))
        guard side > 0 else { throw APIError.invalid("unsupported_type") }
        while side >= 320 {
            let scaled = redraw(image, maxSide: side)
            for q in [0.8, 0.7, 0.6, 0.5, 0.4] as [CGFloat] {
                if let d = scaled.jpegData(compressionQuality: q), d.count <= limit { return d }
            }
            side *= 0.75
        }
        throw APIError.invalid("image_too_large")
    }

    static func jpeg(fromImageData data: Data) throws -> Data {
        guard let img = UIImage(data: data) else { throw APIError.invalid("unsupported_type") }
        return try jpeg(from: img)
    }

    /// Checks a PDF before upload (size and signature); the server extracts its text and stores nothing.
    static func pdf(_ data: Data) throws -> Data {
        guard !data.isEmpty else { throw APIError.invalid("empty_file") }
        guard data.count <= maxUploadBytes else { throw APIError.invalid("file_too_large") }
        guard data.starts(with: Array("%PDF".utf8)) else { throw APIError.invalid("unsupported_type") }
        return data
    }

    /// Redraws at scale 1 (also applies the EXIF orientation), so no source metadata survives.
    private static func redraw(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        let ratio = min(1, maxSide / longest)
        let size = CGSize(width: max(1, (image.size.width * ratio).rounded()), height: max(1, (image.size.height * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

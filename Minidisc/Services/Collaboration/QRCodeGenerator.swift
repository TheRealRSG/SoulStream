import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

enum QRCodeGenerator {
    /// Renders a high-contrast QR with a 4-module quiet zone. Pass `fitting` to
    /// size the bitmap for a specific surface such as CarPlay's max image size.
    static func image(
        from string: String,
        scale: CGFloat = 12,
        fitting: CGSize? = nil,
        quietZoneModules: Int = 4
    ) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }

        let moduleScale = max(scale, 1)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: moduleScale, y: moduleScale))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let qrImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }

        let quietPixels = CGFloat(max(quietZoneModules, 0)) * moduleScale
        let qrSize = CGSize(width: qrImage.width, height: qrImage.height)
        let canvasSize = CGSize(
            width: qrSize.width + quietPixels * 2,
            height: qrSize.height + quietPixels * 2
        )
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        let composed = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvasSize))
            ctx.cgContext.interpolationQuality = .none
            ctx.cgContext.setShouldAntialias(false)
            UIImage(cgImage: qrImage).draw(
                in: CGRect(x: quietPixels, y: quietPixels, width: qrSize.width, height: qrSize.height)
            )
        }

        guard let fitting, fitting.width > 0, fitting.height > 0 else {
            return composed.withRenderingMode(.alwaysOriginal)
        }
        return resizeNearestNeighbor(composed, fitting: fitting)
    }

    private static func resizeNearestNeighbor(_ image: UIImage, fitting: CGSize) -> UIImage {
        let side = min(fitting.width, fitting.height)
        let target = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let resized = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: target))
            ctx.cgContext.interpolationQuality = .none
            ctx.cgContext.setShouldAntialias(false)
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.withRenderingMode(.alwaysOriginal)
    }
}

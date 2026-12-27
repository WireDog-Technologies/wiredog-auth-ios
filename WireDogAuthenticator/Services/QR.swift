import CoreImage.CIFilterBuiltins
import ImageIO
import SwiftUI

enum QR {
    static func image(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// The texts of the QR codes in a picture. Large pictures are scaled down first.
    static func read(_ data: Data) -> [String] {
        guard data.count < 30_000_000, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 3000,
              ] as CFDictionary),
              let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else { return [] }
        return detector.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }
}

/// White card with a QR code.
struct QRCard: View {
    let text: String
    var side: CGFloat = 240

    var body: some View {
        Group {
            if let image = QR.image(text) {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
            } else {
                Text("Couldn't make the QR code").foregroundStyle(WD.ink)
            }
        }
        .padding(14)
        .frame(width: side, height: side)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("QR code")
    }
}

import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// QR payload + image for pairing a receiver by camera.
enum PairingCode {
    /// `remotemic://10.0.0.5:8125?media=60000`
    static func payload(address: String, controlPort: UInt16, mediaPort: UInt16) -> String {
        "remotemic://\(address):\(controlPort)?media=\(mediaPort)"
    }

    static func image(for payload: String, scale: CGFloat = 12) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
              let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

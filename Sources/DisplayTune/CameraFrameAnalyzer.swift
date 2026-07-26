import CoreVideo
import DisplayTuneCameraProtocol
import Foundation

enum CameraFrameAnalyzer {
    static func analyze(_ pixelBuffer: CVPixelBuffer) -> CameraFrameSample? {
        guard CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA else {
            return nil
        }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)
        }
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return nil
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard width > 16, height > 16 else { return nil }

        let roiWidth = max(width * 2 / 5, 8)
        let roiHeight = max(height * 2 / 5, 8)
        let startX = (width - roiWidth) / 2
        let startY = (height - roiHeight) / 2
        let step = max(min(width, height) / 180, 2)
        let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)

        var redSum = 0.0
        var greenSum = 0.0
        var blueSum = 0.0
        var luminanceSum = 0.0
        var luminanceSquaredSum = 0.0
        var clipped = 0
        var dark = 0
        var count = 0

        for y in stride(from: startY, to: startY + roiHeight, by: step) {
            let row = bytes.advanced(by: y * bytesPerRow)
            for x in stride(from: startX, to: startX + roiWidth, by: step) {
                let pixel = row.advanced(by: x * 4)
                let blue = Double(pixel[0]) / 255
                let green = Double(pixel[1]) / 255
                let red = Double(pixel[2]) / 255
                let luminance = red * 0.2126 + green * 0.7152 + blue * 0.0722

                redSum += red
                greenSum += green
                blueSum += blue
                luminanceSum += luminance
                luminanceSquaredSum += luminance * luminance
                if max(red, green, blue) >= 0.985 {
                    clipped += 1
                }
                if max(red, green, blue) <= 0.025 {
                    dark += 1
                }
                count += 1
            }
        }
        guard count > 0 else { return nil }

        let sampleCount = Double(count)
        let meanLuminance = luminanceSum / sampleCount
        let variance = max(
            luminanceSquaredSum / sampleCount - meanLuminance * meanLuminance,
            0
        )
        return CameraFrameSample(
            rgb: CameraRGB(
                red: redSum / sampleCount,
                green: greenSum / sampleCount,
                blue: blueSum / sampleCount
            ),
            standardDeviation: sqrt(variance),
            clippedFraction: Double(clipped) / sampleCount,
            darkFraction: Double(dark) / sampleCount,
            depthMeters: nil,
            capturedAt: Date()
        )
    }
}

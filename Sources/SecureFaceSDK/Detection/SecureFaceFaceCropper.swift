import CoreGraphics
import CoreImage
import CoreVideo
import Foundation

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceFaceCropOptions: Equatable {
    public var outputSize: Int
    public var paddingRatio: CGFloat

    public init(
        outputSize: Int = 160,
        paddingRatio: CGFloat = 0.18
    ) {
        self.outputSize = outputSize
        self.paddingRatio = max(0, paddingRatio)
    }
}

@available(iOS 15.0, macOS 10.15, *)
public enum SecureFaceFaceCropError: Error, Equatable {
    case invalidOutputSize
    case invalidSourceSize
    case invalidFaceCount(expected: Int, received: Int)
    case missingFaceBoundingBox
    case invalidFaceBoundingBox
    case destinationBufferCreationFailed
    case destinationBufferAccessFailed
}

@available(iOS 15.0, macOS 10.15, *)
extension SecureFaceFaceCropError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidOutputSize:
            return "Output size must be greater than zero."
        case .invalidSourceSize:
            return "Source pixel buffer size is invalid."
        case let .invalidFaceCount(expected, received):
            return "Expected \(expected) face, but received \(received)."
        case .missingFaceBoundingBox:
            return "Face bounding box is missing in the assessment."
        case .invalidFaceBoundingBox:
            return "Face bounding box is invalid."
        case .destinationBufferCreationFailed:
            return "Unable to create destination pixel buffer for face crop."
        case .destinationBufferAccessFailed:
            return "Unable to read destination pixel buffer bytes."
        }
    }
}

@available(iOS 15.0, macOS 10.15, *)
public final class SecureFaceFaceCropper {
    private let ciContext: CIContext

    public init(ciContext: CIContext = CIContext()) {
        self.ciContext = ciContext
    }

    public func makeBGRFaceCrop(
        from pixelBuffer: CVPixelBuffer,
        assessment: SecureFaceFaceLandmarkAssessment,
        options: SecureFaceFaceCropOptions = SecureFaceFaceCropOptions()
    ) throws -> [UInt8] {
        guard assessment.faceCount == 1 else {
            throw SecureFaceFaceCropError.invalidFaceCount(expected: 1, received: assessment.faceCount)
        }
        guard let faceBoundingBox = assessment.faceBoundingBoxNormalized else {
            throw SecureFaceFaceCropError.missingFaceBoundingBox
        }
        return try makeBGRFaceCrop(
            from: pixelBuffer,
            normalizedFaceBoundingBox: faceBoundingBox,
            options: options
        )
    }

    public func makeBGRFaceCrop(
        from pixelBuffer: CVPixelBuffer,
        normalizedFaceBoundingBox: CGRect,
        options: SecureFaceFaceCropOptions = SecureFaceFaceCropOptions()
    ) throws -> [UInt8] {
        guard options.outputSize > 0 else {
            throw SecureFaceFaceCropError.invalidOutputSize
        }

        let sourceWidth = CVPixelBufferGetWidth(pixelBuffer)
        let sourceHeight = CVPixelBufferGetHeight(pixelBuffer)
        guard sourceWidth > 0, sourceHeight > 0 else {
            throw SecureFaceFaceCropError.invalidSourceSize
        }

        guard let safeFaceBox = Self.normalizedRectClamped(normalizedFaceBoundingBox) else {
            throw SecureFaceFaceCropError.invalidFaceBoundingBox
        }

        let cropRect = Self.squareCropRectInPixels(
            normalizedFaceBoundingBox: safeFaceBox,
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            paddingRatio: options.paddingRatio
        )
        guard cropRect.width > 0, cropRect.height > 0 else {
            throw SecureFaceFaceCropError.invalidFaceBoundingBox
        }

        let ciInput = CIImage(cvPixelBuffer: pixelBuffer)
        let ciCropRect = CGRect(
            x: cropRect.origin.x,
            y: CGFloat(sourceHeight) - cropRect.maxY,
            width: cropRect.width,
            height: cropRect.height
        )
        let cropped = ciInput.cropped(to: ciCropRect)
        let normalizedCrop = cropped.transformed(
            by: CGAffineTransform(
                translationX: -ciCropRect.origin.x,
                y: -ciCropRect.origin.y
            )
        )
        let scale = CGFloat(options.outputSize) / cropRect.width
        let scaled = normalizedCrop.transformed(
            by: CGAffineTransform(scaleX: scale, y: scale)
        )

        let destination = try Self.makeDestinationPixelBuffer(size: options.outputSize)
        let outputBounds = CGRect(x: 0, y: 0, width: options.outputSize, height: options.outputSize)
        ciContext.render(
            scaled,
            to: destination,
            bounds: outputBounds,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )

        return try Self.readBGRBytes(
            from: destination,
            width: options.outputSize,
            height: options.outputSize
        )
    }

    private static func makeDestinationPixelBuffer(size: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes: [NSString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]

        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            size,
            size,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &buffer
        )

        guard status == kCVReturnSuccess, let buffer else {
            throw SecureFaceFaceCropError.destinationBufferCreationFailed
        }
        return buffer
    }

    private static func readBGRBytes(
        from pixelBuffer: CVPixelBuffer,
        width: Int,
        height: Int
    ) throws -> [UInt8] {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw SecureFaceFaceCropError.destinationBufferAccessFailed
        }

        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        var output = [UInt8](repeating: 0, count: width * height * 3)

        for y in 0..<height {
            let sourceRow = baseAddress
                .advanced(by: y * bytesPerRow)
                .assumingMemoryBound(to: UInt8.self)
            let outputRowOffset = y * width * 3

            for x in 0..<width {
                let sourcePixelOffset = x * 4
                let outputPixelOffset = outputRowOffset + (x * 3)
                output[outputPixelOffset] = sourceRow[sourcePixelOffset]
                output[outputPixelOffset + 1] = sourceRow[sourcePixelOffset + 1]
                output[outputPixelOffset + 2] = sourceRow[sourcePixelOffset + 2]
            }
        }

        return output
    }

    private static func squareCropRectInPixels(
        normalizedFaceBoundingBox: CGRect,
        sourceWidth: Int,
        sourceHeight: Int,
        paddingRatio: CGFloat
    ) -> CGRect {
        let imageWidth = CGFloat(sourceWidth)
        let imageHeight = CGFloat(sourceHeight)

        let faceRect = CGRect(
            x: normalizedFaceBoundingBox.origin.x * imageWidth,
            y: normalizedFaceBoundingBox.origin.y * imageHeight,
            width: normalizedFaceBoundingBox.width * imageWidth,
            height: normalizedFaceBoundingBox.height * imageHeight
        )

        let requestedSide = max(faceRect.width, faceRect.height) * (1 + (paddingRatio * 2))
        let side = max(1, min(requestedSide, min(imageWidth, imageHeight)))
        let halfSide = side / 2

        let centerX = faceRect.midX
        let centerY = faceRect.midY
        let clampedCenterX = min(max(centerX, halfSide), imageWidth - halfSide)
        let clampedCenterY = min(max(centerY, halfSide), imageHeight - halfSide)

        return CGRect(
            x: clampedCenterX - halfSide,
            y: clampedCenterY - halfSide,
            width: side,
            height: side
        )
    }

    private static func normalizedRectClamped(_ rect: CGRect) -> CGRect? {
        let x = max(0, min(1, rect.origin.x))
        let y = max(0, min(1, rect.origin.y))
        let maxX = max(x, min(1, rect.maxX))
        let maxY = max(y, min(1, rect.maxY))
        let width = maxX - x
        let height = maxY - y
        guard width > 0, height > 0 else { return nil }
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

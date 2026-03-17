import AVFoundation
import Foundation
#if canImport(Vision)
import Vision
#endif

#if canImport(MediaPipeTasksVision)
import MediaPipeTasksVision
#endif

@available(iOS 15.0, macOS 10.15, *)
public protocol SecureFaceMediaPipeFaceDetectorDelegate: AnyObject {
    func secureFaceMediaPipeDetector(
        _ detector: SecureFaceMediaPipeFaceDetector,
        didUpdate assessment: SecureFaceFaceAssessment
    )
    func secureFaceMediaPipeDetector(
        _ detector: SecureFaceMediaPipeFaceDetector,
        didFail error: Error
    )
}

@available(iOS 15.0, macOS 10.15, *)
public extension SecureFaceMediaPipeFaceDetectorDelegate {
    func secureFaceMediaPipeDetector(
        _ detector: SecureFaceMediaPipeFaceDetector,
        didFail error: Error
    ) {}
}

@available(iOS 15.0, macOS 10.15, *)
public enum SecureFaceMediaPipeError: Error, Equatable {
    case mediaPipeNotLinked
    case modelFileNotFound(path: String)
    case missingImageBuffer
    case unsupportedPixelFormat(OSType)
    case detectorNotReady
    case invalidTimestamp
}

@available(iOS 15.0, macOS 10.15, *)
extension SecureFaceMediaPipeError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .mediaPipeNotLinked:
            return "MediaPipeTasksVision is not linked and no compatible fallback detector is available."
        case let .modelFileNotFound(path):
            return "MediaPipe model file not found at path: \(path)."
        case .missingImageBuffer:
            return "Sample buffer does not contain a valid image buffer."
        case let .unsupportedPixelFormat(format):
            return "Unsupported pixel format \(format). Configure camera pixel format to kCVPixelFormatType_32BGRA."
        case .detectorNotReady:
            return "Face detector is not initialized."
        case .invalidTimestamp:
            return "Sample buffer timestamp is invalid."
        }
    }
}

@available(iOS 15.0, macOS 10.15, *)
public final class SecureFaceMediaPipeFaceDetector: NSObject {
    public struct Configuration {
        public var modelPath: String?
        public var modelName: String
        public var modelFileExtension: String
        public var modelDirectory: String?
        public var rules: SecureFaceFaceGateRules
        public var minDetectionConfidence: Float
        public var minSuppressionThreshold: Float
        public var callbackQueue: DispatchQueue

        public init(
            modelPath: String? = nil,
            modelName: String = "blaze_face_short_range",
            modelFileExtension: String = "tflite",
            modelDirectory: String? = "Models",
            rules: SecureFaceFaceGateRules = SecureFaceFaceGateRules(),
            minDetectionConfidence: Float = 0.80,
            minSuppressionThreshold: Float = 0.3,
            callbackQueue: DispatchQueue = .main
        ) {
            self.modelPath = modelPath
            self.modelName = modelName
            self.modelFileExtension = modelFileExtension
            self.modelDirectory = modelDirectory
            self.rules = rules
            self.minDetectionConfidence = minDetectionConfidence
            self.minSuppressionThreshold = minSuppressionThreshold
            self.callbackQueue = callbackQueue
        }
    }

    public weak var delegate: SecureFaceMediaPipeFaceDetectorDelegate?
    public weak var forwardCameraDelegate: SecureFaceCameraDelegate?

    public var onAssessment: ((SecureFaceFaceAssessment) -> Void)?
    public var onError: ((Error) -> Void)?

    public let configuration: Configuration

#if canImport(MediaPipeTasksVision)
    private var faceDetector: FaceDetector?
#endif
    private let resolvedModelPath: String

    public init(configuration: Configuration) throws {
        self.configuration = configuration
#if canImport(MediaPipeTasksVision)
        resolvedModelPath = try Self.resolveModelPath(from: configuration)
#else
        resolvedModelPath = ""
#endif
        super.init()

#if canImport(MediaPipeTasksVision)
        let options = FaceDetectorOptions()
        options.baseOptions.modelAssetPath = resolvedModelPath
        options.runningMode = .liveStream
        options.minDetectionConfidence = configuration.minDetectionConfidence
        options.minSuppressionThreshold = configuration.minSuppressionThreshold
        options.faceDetectorLiveStreamDelegate = self
        faceDetector = try FaceDetector(options: options)
#endif
    }

    public func process(sampleBuffer: CMSampleBuffer) {
        do {
            let timestamp = try makeTimestampInMilliseconds(from: sampleBuffer)

#if canImport(MediaPipeTasksVision)
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                throw SecureFaceMediaPipeError.missingImageBuffer
            }
            let formatType = CVPixelBufferGetPixelFormatType(pixelBuffer)
            guard formatType == kCVPixelFormatType_32BGRA else {
                throw SecureFaceMediaPipeError.unsupportedPixelFormat(formatType)
            }
            guard let faceDetector else {
                throw SecureFaceMediaPipeError.detectorNotReady
            }
            let image = try MPImage(sampleBuffer: sampleBuffer)
            try faceDetector.detectAsync(image: image, timestampInMilliseconds: timestamp)
#else
            try processWithVision(sampleBuffer: sampleBuffer, timestampInMilliseconds: timestamp)
#endif
        } catch {
            emitError(error)
        }
    }

#if !canImport(MediaPipeTasksVision)
    private func processWithVision(
        sampleBuffer: CMSampleBuffer,
        timestampInMilliseconds: Int
    ) throws {
#if canImport(Vision)
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            throw SecureFaceMediaPipeError.missingImageBuffer
        }

        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(
            cvPixelBuffer: pixelBuffer,
            orientation: .up,
            options: [:]
        )
        try handler.perform([request])

        let observations = request.results ?? []
        let bestConfidence = observations.map(\.confidence).max() ?? 0

        let assessment = SecureFaceFaceGateEvaluator.evaluate(
            timestampInMilliseconds: timestampInMilliseconds,
            faceCount: observations.count,
            bestConfidence: bestConfidence,
            rules: configuration.rules
        )
        emitAssessment(assessment)
#else
        throw SecureFaceMediaPipeError.mediaPipeNotLinked
#endif
    }
#endif

    private static func resolveModelPath(from configuration: Configuration) throws -> String {
        if let explicitPath = configuration.modelPath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !explicitPath.isEmpty
        {
            guard FileManager.default.fileExists(atPath: explicitPath) else {
                throw SecureFaceMediaPipeError.modelFileNotFound(path: explicitPath)
            }
            return explicitPath
        }

        if let bundledPath = resolveBundledModelPath(from: configuration) {
            return bundledPath
        }

        throw SecureFaceMediaPipeError.modelFileNotFound(
            path: expectedBundledModelLocation(from: configuration)
        )
    }

    private static func resolveBundledModelPath(from configuration: Configuration) -> String? {
        #if SWIFT_PACKAGE
        if let path = lookupModelPath(in: Bundle.module, configuration: configuration) {
            return path
        }
        #endif

        if let path = lookupModelPath(in: Bundle.main, configuration: configuration) {
            return path
        }

        let frameworkBundle = Bundle(for: SecureFaceMediaPipeFaceDetector.self)
        return lookupModelPath(in: frameworkBundle, configuration: configuration)
    }

    private static func lookupModelPath(in bundle: Bundle, configuration: Configuration) -> String? {
        // SwiftPM can flatten processed resources at bundle root, so search both root and directory.
        if let path = bundle.path(
            forResource: configuration.modelName,
            ofType: configuration.modelFileExtension
        ) {
            return path
        }

        if let directory = configuration.modelDirectory, !directory.isEmpty,
           let path = bundle.path(
               forResource: configuration.modelName,
               ofType: configuration.modelFileExtension,
               inDirectory: directory
           )
        {
            return path
        }

        return nil
    }

    private static func expectedBundledModelLocation(from configuration: Configuration) -> String {
        let fileName = "\(configuration.modelName).\(configuration.modelFileExtension)"
        guard let directory = configuration.modelDirectory, !directory.isEmpty else {
            return fileName
        }
        return "\(directory)/\(fileName)"
    }

    private func makeTimestampInMilliseconds(from sampleBuffer: CMSampleBuffer) throws -> Int {
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let seconds = CMTimeGetSeconds(timestamp)
        guard seconds.isFinite, !seconds.isNaN else {
            throw SecureFaceMediaPipeError.invalidTimestamp
        }
        return Int(seconds * 1_000)
    }

    private func emitAssessment(_ assessment: SecureFaceFaceAssessment) {
        configuration.callbackQueue.async { [weak self] in
            guard let self else { return }
            delegate?.secureFaceMediaPipeDetector(self, didUpdate: assessment)
            onAssessment?(assessment)
        }
    }

    private func emitError(_ error: Error) {
        configuration.callbackQueue.async { [weak self] in
            guard let self else { return }
            delegate?.secureFaceMediaPipeDetector(self, didFail: error)
            onError?(error)
        }
    }
}

@available(iOS 15.0, macOS 10.15, *)
extension SecureFaceMediaPipeFaceDetector: SecureFaceCameraDelegate {
    public func secureFaceCamera(_ camera: SecureFaceCamera, didOutput sampleBuffer: CMSampleBuffer) {
        process(sampleBuffer: sampleBuffer)
        forwardCameraDelegate?.secureFaceCamera(camera, didOutput: sampleBuffer)
    }

    public func secureFaceCamera(_ camera: SecureFaceCamera, didOutput pixelBuffer: CVPixelBuffer) {
        forwardCameraDelegate?.secureFaceCamera(camera, didOutput: pixelBuffer)
    }

    public func secureFaceCamera(_ camera: SecureFaceCamera, didFail error: Error) {
        forwardCameraDelegate?.secureFaceCamera(camera, didFail: error)
        emitError(error)
    }

    public func secureFaceCamera(_ camera: SecureFaceCamera, didChangeRunning isRunning: Bool) {
        forwardCameraDelegate?.secureFaceCamera(camera, didChangeRunning: isRunning)
    }
}

#if canImport(MediaPipeTasksVision)
@available(iOS 15.0, macOS 10.15, *)
extension SecureFaceMediaPipeFaceDetector: FaceDetectorLiveStreamDelegate {
    public func faceDetector(
        _ faceDetector: FaceDetector,
        didFinishDetection result: FaceDetectorResult?,
        timestampInMilliseconds: Int,
        error: Error?
    ) {
        if let error {
            emitError(error)
            return
        }

        let detections = result?.detections ?? []
        let bestConfidence = detections
            .flatMap(\.categories)
            .map(\.score)
            .max() ?? 0

        let assessment = SecureFaceFaceGateEvaluator.evaluate(
            timestampInMilliseconds: timestampInMilliseconds,
            faceCount: detections.count,
            bestConfidence: bestConfidence,
            rules: configuration.rules
        )
        emitAssessment(assessment)
    }
}
#endif

import AVFoundation
import CoreGraphics
import Foundation

#if canImport(MediaPipeTasksVision)
import MediaPipeTasksVision
#endif
#if canImport(Vision)
import Vision
#endif

@available(iOS 15.0, macOS 10.15, *)
public protocol SecureFaceMediaPipeFaceLandmarkerDelegate: AnyObject {
    func secureFaceMediaPipeFaceLandmarker(
        _ landmarker: SecureFaceMediaPipeFaceLandmarker,
        didUpdate assessment: SecureFaceFaceLandmarkAssessment
    )
    func secureFaceMediaPipeFaceLandmarker(
        _ landmarker: SecureFaceMediaPipeFaceLandmarker,
        didFail error: Error
    )
}

@available(iOS 15.0, macOS 10.15, *)
public extension SecureFaceMediaPipeFaceLandmarkerDelegate {
    func secureFaceMediaPipeFaceLandmarker(
        _ landmarker: SecureFaceMediaPipeFaceLandmarker,
        didFail error: Error
    ) {}
}

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceFaceLandmarkAssessment {
    public let timestampInMilliseconds: Int
    public let faceCount: Int
    public let firstFaceLandmarkCount: Int
    public let blendshapeScores: [String: Float]
    public let yawScore: Float
    public let faceBoundingBoxNormalized: CGRect?
    public let challengeProgress: SecureFaceChallengeProgress

    public var isChallengeSequenceCompleted: Bool {
        faceCount == 1 &&
            challengeProgress.totalSteps > 0 &&
            challengeProgress.isCompleted
    }
}

@available(iOS 15.0, macOS 10.15, *)
public enum SecureFaceMediaPipeLandmarkerError: Error, Equatable {
    case mediaPipeNotLinked
    case modelFileNotFound(path: String)
    case missingImageBuffer
    case unsupportedPixelFormat(OSType)
    case landmarkerNotReady
    case invalidTimestamp
}

@available(iOS 15.0, macOS 10.15, *)
extension SecureFaceMediaPipeLandmarkerError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .mediaPipeNotLinked:
            return "MediaPipeTasksVision is not linked. FaceLandmarker requires MediaPipe in the SDK target."
        case let .modelFileNotFound(path):
            return "FaceLandmarker model file not found at path: \(path)."
        case .missingImageBuffer:
            return "Sample buffer does not contain a valid image buffer."
        case let .unsupportedPixelFormat(format):
            return "Unsupported pixel format \(format). Configure camera pixel format to kCVPixelFormatType_32BGRA."
        case .landmarkerNotReady:
            return "Face landmarker is not initialized."
        case .invalidTimestamp:
            return "Sample buffer timestamp is invalid."
        }
    }
}

@available(iOS 15.0, macOS 10.15, *)
public final class SecureFaceMediaPipeFaceLandmarker: NSObject {
    private struct FallbackChallengeDescriptor {
        let name: String
        let minScore: Float
        let minHoldMilliseconds: Int
    }

    private struct FallbackTrackingState {
        var referenceCenterX: Float?
        var referenceArea: Float?

        mutating func reset() {
            referenceCenterX = nil
            referenceArea = nil
        }
    }

    private static let fallbackPresenceChallengeName = "sf_fallback_presencia"
    private static let fallbackMoveLeftChallengeName = "sf_fallback_mover_izquierda"
    private static let fallbackMoveRightChallengeName = "sf_fallback_mover_derecha"
    private static let fallbackMoveCloserChallengeName = "sf_fallback_acercar"
    private static let fallbackMoveFartherChallengeName = "sf_fallback_alejar"
    private static let fallbackChallengeBattery: [FallbackChallengeDescriptor] = [
        .init(name: fallbackPresenceChallengeName, minScore: 1.0, minHoldMilliseconds: 1_000),
        .init(name: fallbackMoveLeftChallengeName, minScore: 0.85, minHoldMilliseconds: 600),
        .init(name: fallbackMoveRightChallengeName, minScore: 0.85, minHoldMilliseconds: 600),
        .init(name: fallbackMoveCloserChallengeName, minScore: 0.85, minHoldMilliseconds: 600),
        .init(name: fallbackMoveFartherChallengeName, minScore: 0.85, minHoldMilliseconds: 600),
    ]

    public struct Configuration {
        public var modelPath: String?
        public var modelName: String
        public var modelFileExtension: String
        public var modelDirectory: String?
        public var numFaces: Int
        public var minFaceDetectionConfidence: Float
        public var minFacePresenceConfidence: Float
        public var minTrackingConfidence: Float
        public var outputFaceBlendshapes: Bool
        public var outputFacialTransformationMatrixes: Bool
        public var challengeSteps: [SecureFaceChallengeStep]
        public var challengeThresholds: SecureFaceChallengeThresholds
        public var callbackQueue: DispatchQueue

        public init(
            modelPath: String? = nil,
            modelName: String = "face_landmarker",
            modelFileExtension: String = "task",
            modelDirectory: String? = "Models",
            numFaces: Int = 1,
            minFaceDetectionConfidence: Float = 0.80,
            minFacePresenceConfidence: Float = 0.5,
            minTrackingConfidence: Float = 0.5,
            outputFaceBlendshapes: Bool = true,
            outputFacialTransformationMatrixes: Bool = false,
            challengeSteps: [SecureFaceChallengeStep] = [SecureFaceChallengeStep.randomEasyChallenge()],
            challengeThresholds: SecureFaceChallengeThresholds = SecureFaceChallengeThresholds(),
            callbackQueue: DispatchQueue = .main
        ) {
            self.modelPath = modelPath
            self.modelName = modelName
            self.modelFileExtension = modelFileExtension
            self.modelDirectory = modelDirectory
            self.numFaces = max(1, numFaces)
            self.minFaceDetectionConfidence = minFaceDetectionConfidence
            self.minFacePresenceConfidence = minFacePresenceConfidence
            self.minTrackingConfidence = minTrackingConfidence
            self.outputFaceBlendshapes = outputFaceBlendshapes
            self.outputFacialTransformationMatrixes = outputFacialTransformationMatrixes
            self.challengeSteps = challengeSteps.isEmpty
                ? [SecureFaceChallengeStep.randomEasyChallenge()]
                : challengeSteps
            self.challengeThresholds = challengeThresholds
            self.callbackQueue = callbackQueue
        }
    }

    public weak var delegate: SecureFaceMediaPipeFaceLandmarkerDelegate?
    public weak var forwardCameraDelegate: SecureFaceCameraDelegate?

    public var onAssessment: ((SecureFaceFaceLandmarkAssessment) -> Void)?
    public var onError: ((Error) -> Void)?

    public let configuration: Configuration

#if canImport(MediaPipeTasksVision)
    private var faceLandmarker: FaceLandmarker?
#endif
    private let resolvedModelPath: String
    private let evaluationQueue = DispatchQueue(label: "com.secureface.sdk.landmarker.evaluation")
    private var challengeEngine: SecureFaceChallengeEngine
#if !canImport(MediaPipeTasksVision)
    private var fallbackTrackingState = FallbackTrackingState()
#endif

    public init(configuration: Configuration) throws {
        self.configuration = configuration
#if canImport(MediaPipeTasksVision)
        challengeEngine = SecureFaceChallengeEngine(
            steps: configuration.challengeSteps,
            thresholds: configuration.challengeThresholds
        )
#else
        challengeEngine = SecureFaceChallengeEngine(
            steps: Self.challengeStepsForFallback(from: configuration.challengeSteps),
            thresholds: configuration.challengeThresholds
        )
#endif

#if canImport(MediaPipeTasksVision)
        resolvedModelPath = try Self.resolveModelPath(from: configuration)
#else
        resolvedModelPath = ""
#endif
        super.init()

#if canImport(MediaPipeTasksVision)
        let options = FaceLandmarkerOptions()
        options.baseOptions.modelAssetPath = resolvedModelPath
        options.runningMode = .liveStream
        options.numFaces = configuration.numFaces
        options.minFaceDetectionConfidence = configuration.minFaceDetectionConfidence
        options.minFacePresenceConfidence = configuration.minFacePresenceConfidence
        options.minTrackingConfidence = configuration.minTrackingConfidence
        options.outputFaceBlendshapes = configuration.outputFaceBlendshapes
        options.outputFacialTransformationMatrixes = configuration.outputFacialTransformationMatrixes
        options.faceLandmarkerLiveStreamDelegate = self
        faceLandmarker = try FaceLandmarker(options: options)
#endif
    }

    public func resetChallenges() {
        evaluationQueue.sync {
            challengeEngine.reset()
#if !canImport(MediaPipeTasksVision)
            fallbackTrackingState.reset()
#endif
        }
    }

    public func updateChallengeSteps(_ steps: [SecureFaceChallengeStep]) {
        evaluationQueue.sync {
#if canImport(MediaPipeTasksVision)
            challengeEngine.steps = steps.isEmpty
                ? [SecureFaceChallengeStep.randomEasyChallenge()]
                : steps
#else
            challengeEngine.steps = Self.challengeStepsForFallback(from: steps)
#endif
        }
    }

    public func process(sampleBuffer: CMSampleBuffer) {
        do {
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                throw SecureFaceMediaPipeLandmarkerError.missingImageBuffer
            }

            let formatType = CVPixelBufferGetPixelFormatType(pixelBuffer)
            guard formatType == kCVPixelFormatType_32BGRA else {
                throw SecureFaceMediaPipeLandmarkerError.unsupportedPixelFormat(formatType)
            }

            let timestamp = try makeTimestampInMilliseconds(from: sampleBuffer)

#if canImport(MediaPipeTasksVision)
            guard let faceLandmarker else {
                throw SecureFaceMediaPipeLandmarkerError.landmarkerNotReady
            }
            let image = try MPImage(sampleBuffer: sampleBuffer)
            try faceLandmarker.detectAsync(image: image, timestampInMilliseconds: timestamp)
#else
            try processWithVisionFallback(
                sampleBuffer: sampleBuffer,
                timestampInMilliseconds: timestamp
            )
#endif
        } catch {
            emitError(error)
        }
    }

    private func makeTimestampInMilliseconds(from sampleBuffer: CMSampleBuffer) throws -> Int {
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let seconds = CMTimeGetSeconds(timestamp)
        guard seconds.isFinite, !seconds.isNaN else {
            throw SecureFaceMediaPipeLandmarkerError.invalidTimestamp
        }
        return Int(seconds * 1_000)
    }

    private func emitAssessment(_ assessment: SecureFaceFaceLandmarkAssessment) {
        configuration.callbackQueue.async { [weak self] in
            guard let self else { return }
            delegate?.secureFaceMediaPipeFaceLandmarker(self, didUpdate: assessment)
            onAssessment?(assessment)
        }
    }

    private func emitError(_ error: Error) {
        configuration.callbackQueue.async { [weak self] in
            guard let self else { return }
            delegate?.secureFaceMediaPipeFaceLandmarker(self, didFail: error)
            onError?(error)
        }
    }

    private static func resolveModelPath(from configuration: Configuration) throws -> String {
        if let explicitPath = configuration.modelPath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !explicitPath.isEmpty
        {
            guard FileManager.default.fileExists(atPath: explicitPath) else {
                throw SecureFaceMediaPipeLandmarkerError.modelFileNotFound(path: explicitPath)
            }
            return explicitPath
        }

        if let bundledPath = resolveBundledModelPath(from: configuration) {
            return bundledPath
        }

        throw SecureFaceMediaPipeLandmarkerError.modelFileNotFound(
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
        let frameworkBundle = Bundle(for: SecureFaceMediaPipeFaceLandmarker.self)
        return lookupModelPath(in: frameworkBundle, configuration: configuration)
    }

    private static func lookupModelPath(in bundle: Bundle, configuration: Configuration) -> String? {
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

    private static func challengeStepsForFallback(
        from steps: [SecureFaceChallengeStep]
    ) -> [SecureFaceChallengeStep] {
        let safeSteps = steps.isEmpty
            ? [SecureFaceChallengeStep.randomEasyChallenge()]
            : steps
        let battery = fallbackChallengeBattery.shuffled()

        return safeSteps.enumerated().map { index, step in
            let fallbackChallenge = battery[index % battery.count]
            return SecureFaceChallengeStep(
                challenge: .customBlendshape(
                    name: fallbackChallenge.name,
                    minScore: fallbackChallenge.minScore
                ),
                holdDurationMilliseconds: max(
                    step.holdDurationMilliseconds,
                    fallbackChallenge.minHoldMilliseconds
                )
            )
        }
    }

#if !canImport(MediaPipeTasksVision)
    private func processWithVisionFallback(
        sampleBuffer: CMSampleBuffer,
        timestampInMilliseconds: Int
    ) throws {
#if canImport(Vision)
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            throw SecureFaceMediaPipeLandmarkerError.missingImageBuffer
        }

        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(
            cvPixelBuffer: pixelBuffer,
            orientation: .up,
            options: [:]
        )
        try handler.perform([request])

        let faceObservations = request.results ?? []
        let primaryFace = faceObservations.first
        let faceCount = faceObservations.count
        let blendshapeScores = makeFallbackBlendshapeScores(
            faceCount: faceCount,
            primaryFace: primaryFace
        )

        let challengeProgress = evaluationQueue.sync {
            challengeEngine.evaluate(
                SecureFaceChallengeFrameInput(
                    timestampInMilliseconds: timestampInMilliseconds,
                    faceCount: faceCount,
                    blendshapeScores: blendshapeScores,
                    yawScore: 0
                )
            )
        }

        let assessment = SecureFaceFaceLandmarkAssessment(
            timestampInMilliseconds: timestampInMilliseconds,
            faceCount: faceCount,
            firstFaceLandmarkCount: 0,
            blendshapeScores: blendshapeScores,
            yawScore: 0,
            faceBoundingBoxNormalized: Self.makeVisionBoundingBox(primaryFace),
            challengeProgress: challengeProgress
        )
        emitAssessment(assessment)
#else
        throw SecureFaceMediaPipeLandmarkerError.mediaPipeNotLinked
#endif
    }

#if canImport(Vision)
    private func makeFallbackBlendshapeScores(
        faceCount: Int,
        primaryFace: VNFaceObservation?
    ) -> [String: Float] {
        guard faceCount == 1, let primaryFace else {
            fallbackTrackingState.reset()
            return [:]
        }

        let box = primaryFace.boundingBox
        let centerX = Float(box.midX)
        let area = max(0.0001, Float(box.width * box.height))

        if fallbackTrackingState.referenceCenterX == nil || fallbackTrackingState.referenceArea == nil {
            fallbackTrackingState.referenceCenterX = centerX
            fallbackTrackingState.referenceArea = area
        }

        let referenceCenterX = fallbackTrackingState.referenceCenterX ?? centerX
        let referenceArea = max(0.0001, fallbackTrackingState.referenceArea ?? area)

        let deltaX = centerX - referenceCenterX
        let areaRatio = area / referenceArea

        return [
            Self.fallbackPresenceChallengeName: 1,
            Self.fallbackMoveLeftChallengeName: Self.clamp(((-deltaX) - 0.05) / 0.12),
            Self.fallbackMoveRightChallengeName: Self.clamp((deltaX - 0.05) / 0.12),
            Self.fallbackMoveCloserChallengeName: Self.clamp((areaRatio - 1.18) / 0.22),
            Self.fallbackMoveFartherChallengeName: Self.clamp((0.88 - areaRatio) / 0.20),
        ]
    }

    private static func makeVisionBoundingBox(_ faceObservation: VNFaceObservation?) -> CGRect? {
        guard let box = faceObservation?.boundingBox else { return nil }
        let converted = CGRect(
            x: box.origin.x,
            y: 1 - box.origin.y - box.height,
            width: box.width,
            height: box.height
        )
        return normalizedRectClamped(converted)
    }
#endif
#endif

    private static func clamp(_ value: Float) -> Float {
        max(0, min(1, value))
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

@available(iOS 15.0, macOS 10.15, *)
extension SecureFaceMediaPipeFaceLandmarker: SecureFaceCameraDelegate {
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
extension SecureFaceMediaPipeFaceLandmarker: FaceLandmarkerLiveStreamDelegate {
    public func faceLandmarker(
        _ faceLandmarker: FaceLandmarker,
        didFinishDetection result: FaceLandmarkerResult?,
        timestampInMilliseconds: Int,
        error: Error?
    ) {
        if let error {
            emitError(error)
            return
        }

        let landmarksByFace = result?.faceLandmarks ?? []
        let faceCount = landmarksByFace.count
        let firstFaceLandmarkCount = landmarksByFace.first?.count ?? 0
        let yawScore = Self.estimateYawScore(from: landmarksByFace.first ?? [])
        let blendshapeScores = Self.makeBlendshapeScores(from: result?.faceBlendshapes ?? [])
        let faceBoundingBoxNormalized = Self.estimateBoundingBoxNormalized(from: landmarksByFace.first ?? [])

        let challengeProgress = evaluationQueue.sync {
            challengeEngine.evaluate(
                SecureFaceChallengeFrameInput(
                    timestampInMilliseconds: timestampInMilliseconds,
                    faceCount: faceCount,
                    blendshapeScores: blendshapeScores,
                    yawScore: yawScore
                )
            )
        }

        let assessment = SecureFaceFaceLandmarkAssessment(
            timestampInMilliseconds: timestampInMilliseconds,
            faceCount: faceCount,
            firstFaceLandmarkCount: firstFaceLandmarkCount,
            blendshapeScores: blendshapeScores,
            yawScore: yawScore,
            faceBoundingBoxNormalized: faceBoundingBoxNormalized,
            challengeProgress: challengeProgress
        )
        emitAssessment(assessment)
    }

    private static func makeBlendshapeScores(from faceBlendshapes: [Classifications]) -> [String: Float] {
        guard let first = faceBlendshapes.first else {
            return [:]
        }

        var scores: [String: Float] = [:]
        scores.reserveCapacity(first.categories.count)
        for category in first.categories {
            guard let categoryName = category.categoryName, !categoryName.isEmpty else { continue }
            scores[categoryName] = category.score
        }
        return scores
    }

    private static func estimateYawScore(from landmarks: [NormalizedLandmark]) -> Float {
        let noseTipIndex = 1
        let leftCheekIndex = 234
        let rightCheekIndex = 454

        guard landmarks.indices.contains(noseTipIndex),
              landmarks.indices.contains(leftCheekIndex),
              landmarks.indices.contains(rightCheekIndex)
        else {
            return 0
        }

        let noseX = landmarks[noseTipIndex].x
        let leftX = landmarks[leftCheekIndex].x
        let rightX = landmarks[rightCheekIndex].x
        let width = rightX - leftX
        guard abs(width) > 0.0001 else {
            return 0
        }

        let ratio = (noseX - leftX) / width
        let yaw = (ratio - 0.5) * 2
        return max(-1, min(1, yaw))
    }

    private static func estimateBoundingBoxNormalized(from landmarks: [NormalizedLandmark]) -> CGRect? {
        guard !landmarks.isEmpty else { return nil }

        var minX: Float = 1
        var minY: Float = 1
        var maxX: Float = 0
        var maxY: Float = 0

        for landmark in landmarks {
            minX = min(minX, landmark.x)
            minY = min(minY, landmark.y)
            maxX = max(maxX, landmark.x)
            maxY = max(maxY, landmark.y)
        }

        let rect = CGRect(
            x: CGFloat(max(0, min(1, minX))),
            y: CGFloat(max(0, min(1, minY))),
            width: CGFloat(max(0, min(1, maxX)) - max(0, min(1, minX))),
            height: CGFloat(max(0, min(1, maxY)) - max(0, min(1, minY)))
        )
        return normalizedRectClamped(rect)
    }
}
#endif

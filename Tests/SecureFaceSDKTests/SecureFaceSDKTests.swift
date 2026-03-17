import AVFoundation
import XCTest
@testable import SecureFaceSDK

final class SecureFaceSDKTests: XCTestCase {
    @available(iOS 15.0, macOS 10.15, *)
    func testDefaultConfigurationValues() {
        let config = SecureFaceCamera.Configuration()

        XCTAssertEqual(config.preset, .high)
        XCTAssertEqual(config.videoOrientation, .portrait)
        XCTAssertTrue(config.isMirrored)
        XCTAssertNil(config.preferredFPS)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testSecretRegisterIfNeededCreatesOnlyOnce() throws {
        let store = makeSecretStore()
        try store.deleteSecret()

        let first = try store.registerIfNeeded()
        let second = try store.registerIfNeeded()

        XCTAssertEqual(first, .created)
        XCTAssertEqual(second, .existing)
        XCTAssertTrue(try store.hasSecret())
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testSecretRotateReplacesValue() throws {
        let store = makeSecretStore()
        try store.deleteSecret()
        _ = try store.registerIfNeeded()

        let current = try store.secret()
        let rotated = try store.rotateSecret()
        let loadedAfterRotation = try store.secret()

        XCTAssertEqual(current.count, 32)
        XCTAssertEqual(rotated.count, 32)
        XCTAssertNotEqual(current, rotated)
        XCTAssertEqual(rotated, loadedAfterRotation)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testSecretDeleteRemovesValue() throws {
        let store = makeSecretStore()
        try store.deleteSecret()
        _ = try store.registerIfNeeded()

        try store.deleteSecret()

        XCTAssertFalse(try store.hasSecret())
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testFaceGateAcceptsSingleFaceAboveThreshold() {
        let rules = SecureFaceFaceGateRules(requiresSingleFace: true, minConfidence: 0.80)
        let assessment = SecureFaceFaceGateEvaluator.evaluate(
            timestampInMilliseconds: 1000,
            faceCount: 1,
            bestConfidence: 0.82,
            rules: rules
        )

        XCTAssertEqual(assessment.decision, .accepted)
        XCTAssertTrue(assessment.isAccepted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testFaceGateRejectsMultipleFaces() {
        let rules = SecureFaceFaceGateRules(requiresSingleFace: true, minConfidence: 0.80)
        let assessment = SecureFaceFaceGateEvaluator.evaluate(
            timestampInMilliseconds: 1000,
            faceCount: 2,
            bestConfidence: 0.99,
            rules: rules
        )

        XCTAssertEqual(assessment.decision, .multipleFaces)
        XCTAssertFalse(assessment.isAccepted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testFaceGateRejectsLowConfidence() {
        let rules = SecureFaceFaceGateRules(requiresSingleFace: true, minConfidence: 0.80)
        let assessment = SecureFaceFaceGateEvaluator.evaluate(
            timestampInMilliseconds: 1000,
            faceCount: 1,
            bestConfidence: 0.79,
            rules: rules
        )

        XCTAssertEqual(assessment.decision, .lowConfidence)
        XCTAssertFalse(assessment.isAccepted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testFaceGateRejectsWhenNoFaceIsDetected() {
        let rules = SecureFaceFaceGateRules(requiresSingleFace: true, minConfidence: 0.80)
        let assessment = SecureFaceFaceGateEvaluator.evaluate(
            timestampInMilliseconds: 1000,
            faceCount: 0,
            bestConfidence: 0,
            rules: rules
        )

        XCTAssertEqual(assessment.decision, .noFace)
        XCTAssertFalse(assessment.isAccepted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testFaceGateDefaultMinConfidenceIsEightyPercent() {
        let rules = SecureFaceFaceGateRules()
        XCTAssertEqual(rules.minConfidence, 0.80, accuracy: 0.0001)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testChallengeThresholdDefaultsAreSeventyPercent() {
        let thresholds = SecureFaceChallengeThresholds()
        XCTAssertEqual(thresholds.blinkMinScore, 0.70, accuracy: 0.0001)
        XCTAssertEqual(thresholds.smileMinScore, 0.70, accuracy: 0.0001)
        XCTAssertEqual(thresholds.mouthOpenMinScore, 0.70, accuracy: 0.0001)
        XCTAssertEqual(thresholds.winkOppositeEyeMaxScore, 0.35, accuracy: 0.0001)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testDetectorConfigurationDefaultMinDetectionConfidenceIsEightyPercent() {
        let config = SecureFaceMediaPipeFaceDetector.Configuration()
        XCTAssertEqual(config.minDetectionConfidence, 0.80, accuracy: 0.0001)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testLandmarkerConfigurationDefaultMinFaceDetectionConfidenceIsEightyPercent() {
        let config = SecureFaceMediaPipeFaceLandmarker.Configuration()
        XCTAssertEqual(config.minFaceDetectionConfidence, 0.80, accuracy: 0.0001)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testLandmarkerCanInitializeWithoutMediaPipeUsingVisionFallback() throws {
#if canImport(MediaPipeTasksVision)
        throw XCTSkip("This environment links MediaPipeTasksVision.")
#else
        let config = SecureFaceMediaPipeFaceLandmarker.Configuration()
        XCTAssertNoThrow(try SecureFaceMediaPipeFaceLandmarker(configuration: config))
#endif
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testRandomEasySequenceReturnsTwoUniqueEasyChallenges() {
        let sequence = SecureFaceChallengeStep.randomEasySequence(count: 2)

        XCTAssertEqual(sequence.count, 2)
        XCTAssertTrue(sequence.allSatisfy { step in
            switch step.challenge {
            case .blinkBothEyes, .winkLeftEye, .winkRightEye, .smile, .openMouth:
                return true
            default:
                return false
            }
        })

        let challengeKeys = sequence.map { step -> String in
            switch step.challenge {
            case .blinkBothEyes:
                return "blinkBothEyes"
            case .winkLeftEye:
                return "winkLeftEye"
            case .winkRightEye:
                return "winkRightEye"
            case .smile:
                return "smile"
            case .openMouth:
                return "openMouth"
            case .turnHeadLeft:
                return "turnHeadLeft"
            case .turnHeadRight:
                return "turnHeadRight"
            case let .customBlendshape(name, minScore):
                return "customBlendshape-\(name)-\(minScore)"
            }
        }
        XCTAssertEqual(Set(challengeKeys).count, 2)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testLandmarkerConfigurationDefaultsToSingleRandomEasyChallenge() {
        let config = SecureFaceMediaPipeFaceLandmarker.Configuration()

        XCTAssertEqual(config.challengeSteps.count, 1)
        guard let step = config.challengeSteps.first else { return }
        XCTAssertEqual(step.holdDurationMilliseconds, 180)
        let isEasyChallenge: Bool
        switch step.challenge {
        case .blinkBothEyes, .winkLeftEye, .winkRightEye, .smile, .openMouth:
            isEasyChallenge = true
        default:
            isEasyChallenge = false
        }
        XCTAssertTrue(isEasyChallenge)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testLandmarkerConfigurationFallbacksToSingleRandomChallengeWhenEmptyArrayIsProvided() {
        let config = SecureFaceMediaPipeFaceLandmarker.Configuration(challengeSteps: [])

        XCTAssertEqual(config.challengeSteps.count, 1)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testResponsiveTwoStepSequenceUsesSmileThenBlink() {
        let sequence = SecureFaceChallengeStep.responsiveTwoStepSequence

        XCTAssertEqual(sequence.count, 2)
        guard sequence.count == 2 else { return }
        XCTAssertEqual(sequence[0].challenge, .smile)
        XCTAssertEqual(sequence[1].challenge, .blinkBothEyes)
        XCTAssertEqual(sequence[0].holdDurationMilliseconds, 180)
        XCTAssertEqual(sequence[1].holdDurationMilliseconds, 180)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testDetectorCanInitializeWhenMediaPipeFrameworkIsNotLinked() throws {
#if canImport(MediaPipeTasksVision)
        throw XCTSkip("This environment links MediaPipeTasksVision.")
#else
        let config = SecureFaceMediaPipeFaceDetector.Configuration()
        XCTAssertNoThrow(try SecureFaceMediaPipeFaceDetector(configuration: config))
#endif
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testChallengeEngineCompletesDefaultSequence() {
        let engine = SecureFaceChallengeEngine(
            steps: [
                .init(challenge: .blinkBothEyes, holdDurationMilliseconds: 100),
                .init(challenge: .smile, holdDurationMilliseconds: 100),
                .init(challenge: .openMouth, holdDurationMilliseconds: 100),
            ]
        )

        _ = engine.evaluate(
            .init(
                timestampInMilliseconds: 0,
                faceCount: 1,
                blendshapeScores: [
                    "eyeBlinkLeft": 0.9,
                    "eyeBlinkRight": 0.9
                ]
            )
        )

        let blinkDone = engine.evaluate(
            .init(
                timestampInMilliseconds: 120,
                faceCount: 1,
                blendshapeScores: [
                    "eyeBlinkLeft": 0.9,
                    "eyeBlinkRight": 0.9
                ]
            )
        )
        XCTAssertEqual(blinkDone.completedSteps, 1)

        _ = engine.evaluate(
            .init(
                timestampInMilliseconds: 220,
                faceCount: 1,
                blendshapeScores: [
                    "mouthSmileLeft": 0.9,
                    "mouthSmileRight": 0.8
                ]
            )
        )

        let smileDone = engine.evaluate(
            .init(
                timestampInMilliseconds: 330,
                faceCount: 1,
                blendshapeScores: [
                    "mouthSmileLeft": 0.9,
                    "mouthSmileRight": 0.8
                ]
            )
        )
        XCTAssertEqual(smileDone.completedSteps, 2)

        _ = engine.evaluate(
            .init(
                timestampInMilliseconds: 430,
                faceCount: 1,
                blendshapeScores: ["jawOpen": 0.9]
            )
        )

        let allDone = engine.evaluate(
            .init(
                timestampInMilliseconds: 550,
                faceCount: 1,
                blendshapeScores: ["jawOpen": 0.9]
            )
        )
        XCTAssertFalse(allDone.isCompleted)
        XCTAssertEqual(allDone.completedSteps, 3)

        let completedAfterDelay = engine.evaluate(
            .init(
                timestampInMilliseconds: 1_550,
                faceCount: 1,
                blendshapeScores: ["jawOpen": 0.9]
            )
        )
        XCTAssertTrue(completedAfterDelay.isCompleted)
        XCTAssertEqual(completedAfterDelay.completedSteps, 3)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testChallengeEngineResetsCurrentStepWhenFaceIsMissing() {
        let engine = SecureFaceChallengeEngine(
            steps: [.init(challenge: .blinkBothEyes, holdDurationMilliseconds: 200)]
        )

        _ = engine.evaluate(
            .init(
                timestampInMilliseconds: 0,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.9, "eyeBlinkRight": 0.9]
            )
        )

        let waiting = engine.evaluate(
            .init(
                timestampInMilliseconds: 120,
                faceCount: 0,
                blendshapeScores: [:]
            )
        )

        XCTAssertEqual(waiting.status, .waitingForSingleFace)
        XCTAssertEqual(waiting.stepProgress, 0)

        _ = engine.evaluate(
            .init(
                timestampInMilliseconds: 200,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.9, "eyeBlinkRight": 0.9]
            )
        )
        let completed = engine.evaluate(
            .init(
                timestampInMilliseconds: 420,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.9, "eyeBlinkRight": 0.9]
            )
        )
        XCTAssertFalse(completed.isCompleted)

        let completedAfterDelay = engine.evaluate(
            .init(
                timestampInMilliseconds: 1_420,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.9, "eyeBlinkRight": 0.9]
            )
        )
        XCTAssertTrue(completedAfterDelay.isCompleted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testChallengeEngineSupportsSingleEyeWinkChallenge() {
        let engine = SecureFaceChallengeEngine(
            steps: [.init(challenge: .winkLeftEye, holdDurationMilliseconds: 100)],
            thresholds: .init(blinkMinScore: 0.70, winkOppositeEyeMaxScore: 0.25)
        )

        let notSatisfied = engine.evaluate(
            .init(
                timestampInMilliseconds: 0,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.55, "eyeBlinkRight": 0.80]
            )
        )
        XCTAssertFalse(notSatisfied.isCurrentStepSatisfied)
        XCTAssertFalse(notSatisfied.isCompleted)

        _ = engine.evaluate(
            .init(
                timestampInMilliseconds: 100,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.10, "eyeBlinkRight": 0.92]
            )
        )
        let completed = engine.evaluate(
            .init(
                timestampInMilliseconds: 220,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.10, "eyeBlinkRight": 0.92]
            )
        )

        XCTAssertFalse(completed.isCompleted)

        let completedAfterDelay = engine.evaluate(
            .init(
                timestampInMilliseconds: 1_220,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.10, "eyeBlinkRight": 0.92]
            )
        )
        XCTAssertTrue(completedAfterDelay.isCompleted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testChallengeEngineSupportsRightEyeWinkChallenge() {
        let engine = SecureFaceChallengeEngine(
            steps: [.init(challenge: .winkRightEye, holdDurationMilliseconds: 100)],
            thresholds: .init(blinkMinScore: 0.70, winkOppositeEyeMaxScore: 0.25)
        )

        let notSatisfied = engine.evaluate(
            .init(
                timestampInMilliseconds: 0,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.80, "eyeBlinkRight": 0.55]
            )
        )
        XCTAssertFalse(notSatisfied.isCurrentStepSatisfied)
        XCTAssertFalse(notSatisfied.isCompleted)

        _ = engine.evaluate(
            .init(
                timestampInMilliseconds: 100,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.92, "eyeBlinkRight": 0.10]
            )
        )
        let completed = engine.evaluate(
            .init(
                timestampInMilliseconds: 220,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.92, "eyeBlinkRight": 0.10]
            )
        )

        XCTAssertFalse(completed.isCompleted)

        let completedAfterDelay = engine.evaluate(
            .init(
                timestampInMilliseconds: 1_220,
                faceCount: 1,
                blendshapeScores: ["eyeBlinkLeft": 0.92, "eyeBlinkRight": 0.10]
            )
        )
        XCTAssertTrue(completedAfterDelay.isCompleted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testChallengeEngineSupportsHeadTurnChallenges() {
        let engine = SecureFaceChallengeEngine(
            steps: [.init(challenge: .turnHeadLeft, holdDurationMilliseconds: 100)],
            thresholds: .init(headTurnYawMin: 0.15)
        )

        _ = engine.evaluate(
            .init(
                timestampInMilliseconds: 0,
                faceCount: 1,
                blendshapeScores: [:],
                yawScore: 0.25
            )
        )
        let completed = engine.evaluate(
            .init(
                timestampInMilliseconds: 120,
                faceCount: 1,
                blendshapeScores: [:],
                yawScore: 0.26
            )
        )

        XCTAssertFalse(completed.isCompleted)

        let completedAfterDelay = engine.evaluate(
            .init(
                timestampInMilliseconds: 1_120,
                faceCount: 1,
                blendshapeScores: [:],
                yawScore: 0.26
            )
        )
        XCTAssertTrue(completedAfterDelay.isCompleted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testChallengeEngineDoesNotAutoCompleteWhenNoStepsConfigured() {
        let engine = SecureFaceChallengeEngine(steps: [])

        let progress = engine.evaluate(
            .init(
                timestampInMilliseconds: 0,
                faceCount: 1,
                blendshapeScores: [:]
            )
        )

        XCTAssertFalse(progress.isCompleted)
        XCTAssertEqual(progress.totalSteps, 0)
        XCTAssertEqual(progress.stepProgress, 0, accuracy: 0.0001)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testAssessmentCompletionRequiresSingleFaceAndAtLeastOneConfiguredChallenge() {
        let completedWithNoChallenge = SecureFaceChallengeProgress(
            status: .completed,
            activeStepIndex: nil,
            completedSteps: 0,
            totalSteps: 0,
            stepProgress: 1,
            activeStep: nil,
            isCurrentStepSatisfied: true
        )
        let noChallengeAssessment = SecureFaceFaceLandmarkAssessment(
            timestampInMilliseconds: 100,
            faceCount: 1,
            firstFaceLandmarkCount: 1,
            blendshapeScores: [:],
            yawScore: 0,
            faceBoundingBoxNormalized: nil,
            challengeProgress: completedWithNoChallenge
        )
        XCTAssertFalse(noChallengeAssessment.isChallengeSequenceCompleted)

        let completedChallenge = SecureFaceChallengeProgress(
            status: .completed,
            activeStepIndex: nil,
            completedSteps: 1,
            totalSteps: 1,
            stepProgress: 1,
            activeStep: nil,
            isCurrentStepSatisfied: true
        )
        let noFaceAssessment = SecureFaceFaceLandmarkAssessment(
            timestampInMilliseconds: 100,
            faceCount: 0,
            firstFaceLandmarkCount: 0,
            blendshapeScores: [:],
            yawScore: 0,
            faceBoundingBoxNormalized: nil,
            challengeProgress: completedChallenge
        )
        XCTAssertFalse(noFaceAssessment.isChallengeSequenceCompleted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testFaceCropperReturnsBGRArrayWithExpectedShape() throws {
        let pixelBuffer = try makeSolidColorPixelBuffer(
            width: 32,
            height: 32,
            b: 10,
            g: 40,
            r: 90
        )
        let assessment = SecureFaceFaceLandmarkAssessment(
            timestampInMilliseconds: 100,
            faceCount: 1,
            firstFaceLandmarkCount: 478,
            blendshapeScores: [:],
            yawScore: 0,
            faceBoundingBoxNormalized: CGRect(x: 0.25, y: 0.25, width: 0.50, height: 0.50),
            challengeProgress: .init(
                status: .inProgress,
                activeStepIndex: 0,
                completedSteps: 0,
                totalSteps: 1,
                stepProgress: 0.3,
                activeStep: .init(challenge: .smile, holdDurationMilliseconds: 180),
                isCurrentStepSatisfied: false
            )
        )

        let cropper = SecureFaceFaceCropper()
        let bytes = try cropper.makeBGRFaceCrop(
            from: pixelBuffer,
            assessment: assessment,
            options: .init(outputSize: 160, paddingRatio: 0)
        )

        XCTAssertEqual(bytes.count, 160 * 160 * 3)
        XCTAssertEqual(bytes[0], 10)
        XCTAssertEqual(bytes[1], 40)
        XCTAssertEqual(bytes[2], 90)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testFaceCropperFailsWithoutBoundingBox() throws {
        let pixelBuffer = try makeSolidColorPixelBuffer(
            width: 16,
            height: 16,
            b: 1,
            g: 2,
            r: 3
        )
        let assessment = SecureFaceFaceLandmarkAssessment(
            timestampInMilliseconds: 100,
            faceCount: 1,
            firstFaceLandmarkCount: 0,
            blendshapeScores: [:],
            yawScore: 0,
            faceBoundingBoxNormalized: nil,
            challengeProgress: .init(
                status: .inProgress,
                activeStepIndex: 0,
                completedSteps: 0,
                totalSteps: 1,
                stepProgress: 0,
                activeStep: .init(challenge: .blinkBothEyes, holdDurationMilliseconds: 180),
                isCurrentStepSatisfied: false
            )
        )

        let cropper = SecureFaceFaceCropper()
        XCTAssertThrowsError(
            try cropper.makeBGRFaceCrop(from: pixelBuffer, assessment: assessment)
        ) { error in
            XCTAssertEqual(error as? SecureFaceFaceCropError, .missingFaceBoundingBox)
        }
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testIdentityConsistencyAcceptsSameFaceAcrossRandomSnapshotsAndFinalFrame() throws {
        let validator = makeIdentityValidator(minimumSnapshots: 3, maximumSnapshots: 3)

        for timestamp in 0...3 {
            let frame = try makePatternedPixelBuffer(width: 64, height: 64, seed: 11)
            validator.processFrame(
                pixelBuffer: frame,
                assessment: makeFaceAssessment(timestampInMilliseconds: timestamp)
            )
        }

        XCTAssertEqual(validator.capturedSnapshotCount, 3)
        XCTAssertTrue(validator.canRunFinalValidation)

        let finalFrame = try makePatternedPixelBuffer(width: 64, height: 64, seed: 11)
        let validation = try validator.validateFinalFrame(
            pixelBuffer: finalFrame,
            assessment: makeFaceAssessment(timestampInMilliseconds: 10)
        )

        XCTAssertEqual(validation.randomSnapshots.count, 3)
        XCTAssertEqual(validation.assessment.mode, .textureDescriptor)
        XCTAssertTrue(validation.assessment.isAccepted)
        XCTAssertEqual(validation.assessment.decision, .accepted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testIdentityConsistencyRejectsWhenFinalFrameLooksDifferent() throws {
        let configuration = SecureFaceIdentityConsistencyValidator.Configuration(
            minimumRandomSnapshots: 3,
            maximumRandomSnapshots: 3,
            randomSnapshotIntervalMilliseconds: 1...1,
            maxEmbeddingDistance: 0.05,
            cropOptions: .init(outputSize: 32, paddingRatio: 0)
        )

        let validator = SecureFaceIdentityConsistencyValidator(
            configuration: configuration,
            randomIntervalProvider: { $0.lowerBound }
        )

        for timestamp in 0...3 {
            let frame = try makePatternedPixelBuffer(width: 64, height: 64, seed: 22)
            validator.processFrame(
                pixelBuffer: frame,
                assessment: makeFaceAssessment(timestampInMilliseconds: timestamp)
            )
        }

        let finalFrame = try makePatternedPixelBuffer(width: 64, height: 64, seed: 99)
        let validation = try validator.validateFinalFrame(
            pixelBuffer: finalFrame,
            assessment: makeFaceAssessment(timestampInMilliseconds: 20)
        )

        switch validation.assessment.decision {
        case let .mismatch(maxDistance, threshold):
            XCTAssertGreaterThan(maxDistance, threshold)
        default:
            XCTFail("Expected mismatch decision when final frame is from a different person.")
        }
    }

    @available(iOS 15.0, macOS 10.15, *)
    func testIdentityConsistencyRequiresMinimumSnapshotsBeforeAccepting() throws {
        let validator = makeIdentityValidator(minimumSnapshots: 3, maximumSnapshots: 3)

        for timestamp in 0...2 {
            let frame = try makePatternedPixelBuffer(width: 64, height: 64, seed: 5)
            validator.processFrame(
                pixelBuffer: frame,
                assessment: makeFaceAssessment(timestampInMilliseconds: timestamp)
            )
        }

        XCTAssertEqual(validator.capturedSnapshotCount, 2)

        let finalFrame = try makePatternedPixelBuffer(width: 64, height: 64, seed: 5)
        let validation = try validator.validateFinalFrame(
            pixelBuffer: finalFrame,
            assessment: makeFaceAssessment(timestampInMilliseconds: 7)
        )

        XCTAssertEqual(
            validation.assessment.decision,
            .notEnoughSnapshots(required: 3, captured: 2)
        )
        XCTAssertFalse(validation.assessment.isAccepted)
    }

    @available(iOS 15.0, macOS 10.15, *)
    private func makeSecretStore() -> SecureFaceSecretStore {
        let unique = UUID().uuidString
        let configuration = SecureFaceSecretStore.Configuration(
            service: "com.secureface.sdk.tests.\(unique)",
            account: "registration.secret.\(unique)"
        )
        return SecureFaceSecretStore(configuration: configuration)
    }

    @available(iOS 15.0, macOS 10.15, *)
    private func makeSolidColorPixelBuffer(
        width: Int,
        height: Int,
        b: UInt8,
        g: UInt8,
        r: UInt8
    ) throws -> CVPixelBuffer {
        var pixelBuffer: CVPixelBuffer?
        let attributes: [NSString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]

        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &pixelBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        guard let pixelBuffer else {
            throw NSError(domain: "SecureFaceSDKTests", code: 1)
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw NSError(domain: "SecureFaceSDKTests", code: 2)
        }

        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        for y in 0..<height {
            let row = baseAddress
                .advanced(by: y * bytesPerRow)
                .assumingMemoryBound(to: UInt8.self)
            for x in 0..<width {
                let offset = x * 4
                row[offset] = b
                row[offset + 1] = g
                row[offset + 2] = r
                row[offset + 3] = 255
            }
        }

        return pixelBuffer
    }

    @available(iOS 15.0, macOS 10.15, *)
    private func makeIdentityValidator(
        minimumSnapshots: Int,
        maximumSnapshots: Int
    ) -> SecureFaceIdentityConsistencyValidator {
        let configuration = SecureFaceIdentityConsistencyValidator.Configuration(
            minimumRandomSnapshots: minimumSnapshots,
            maximumRandomSnapshots: maximumSnapshots,
            randomSnapshotIntervalMilliseconds: 1...1,
            maxEmbeddingDistance: 0.05,
            cropOptions: .init(outputSize: 32, paddingRatio: 0)
        )

        return SecureFaceIdentityConsistencyValidator(
            configuration: configuration,
            randomIntervalProvider: { $0.lowerBound }
        )
    }

    @available(iOS 15.0, macOS 10.15, *)
    private func makeFaceAssessment(
        timestampInMilliseconds: Int
    ) -> SecureFaceFaceLandmarkAssessment {
        SecureFaceFaceLandmarkAssessment(
            timestampInMilliseconds: timestampInMilliseconds,
            faceCount: 1,
            firstFaceLandmarkCount: 478,
            blendshapeScores: [:],
            yawScore: 0,
            faceBoundingBoxNormalized: CGRect(x: 0.20, y: 0.20, width: 0.60, height: 0.60),
            challengeProgress: .init(
                status: .inProgress,
                activeStepIndex: 0,
                completedSteps: 0,
                totalSteps: 1,
                stepProgress: 0.3,
                activeStep: .init(challenge: .smile, holdDurationMilliseconds: 180),
                isCurrentStepSatisfied: false
            )
        )
    }

    @available(iOS 15.0, macOS 10.15, *)
    private func makePatternedPixelBuffer(
        width: Int,
        height: Int,
        seed: Int
    ) throws -> CVPixelBuffer {
        var pixelBuffer: CVPixelBuffer?
        let attributes: [NSString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]

        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &pixelBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        guard let pixelBuffer else {
            throw NSError(domain: "SecureFaceSDKTests", code: 3)
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw NSError(domain: "SecureFaceSDKTests", code: 4)
        }

        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        for y in 0..<height {
            let row = baseAddress
                .advanced(by: y * bytesPerRow)
                .assumingMemoryBound(to: UInt8.self)
            for x in 0..<width {
                let offset = x * 4
                let b = UInt8((x * 7 + y * 13 + seed * 29) % 255)
                let g = UInt8((x * 3 + seed * 17 + y * 5) % 255)
                let r = UInt8((y * 9 + seed * 11 + x * 2) % 255)
                row[offset] = b
                row[offset + 1] = g
                row[offset + 2] = r
                row[offset + 3] = 255
            }
        }

        return pixelBuffer
    }
}

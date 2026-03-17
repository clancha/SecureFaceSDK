import Foundation

@available(iOS 15.0, macOS 10.15, *)
public enum SecureFaceChallenge: Equatable {
    case blinkBothEyes
    case winkLeftEye
    case winkRightEye
    case smile
    case openMouth
    case turnHeadLeft
    case turnHeadRight
    case customBlendshape(name: String, minScore: Float)
}

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceChallengeStep: Equatable {
    public var challenge: SecureFaceChallenge
    public var holdDurationMilliseconds: Int

    public init(
        challenge: SecureFaceChallenge,
        holdDurationMilliseconds: Int = 450
    ) {
        self.challenge = challenge
        self.holdDurationMilliseconds = max(1, holdDurationMilliseconds)
    }

    public static var defaultSequence: [SecureFaceChallengeStep] {
        [
            SecureFaceChallengeStep(challenge: .blinkBothEyes, holdDurationMilliseconds: 250),
            SecureFaceChallengeStep(challenge: .winkLeftEye, holdDurationMilliseconds: 220),
            SecureFaceChallengeStep(challenge: .turnHeadLeft, holdDurationMilliseconds: 400),
            SecureFaceChallengeStep(challenge: .turnHeadRight, holdDurationMilliseconds: 400),
            SecureFaceChallengeStep(challenge: .smile, holdDurationMilliseconds: 350),
            SecureFaceChallengeStep(challenge: .openMouth, holdDurationMilliseconds: 300),
        ]
    }

    public static var easySequencePool: [SecureFaceChallengeStep] {
        [
            SecureFaceChallengeStep(challenge: .blinkBothEyes, holdDurationMilliseconds: 180),
            SecureFaceChallengeStep(challenge: .winkLeftEye, holdDurationMilliseconds: 180),
            SecureFaceChallengeStep(challenge: .winkRightEye, holdDurationMilliseconds: 180),
            SecureFaceChallengeStep(challenge: .smile, holdDurationMilliseconds: 180),
            SecureFaceChallengeStep(challenge: .openMouth, holdDurationMilliseconds: 180),
        ]
    }

    public static var responsiveTwoStepSequence: [SecureFaceChallengeStep] {
        [
            SecureFaceChallengeStep(challenge: .smile, holdDurationMilliseconds: 180),
            SecureFaceChallengeStep(challenge: .blinkBothEyes, holdDurationMilliseconds: 180),
        ]
    }

    public static func randomEasySequence(count: Int = 2) -> [SecureFaceChallengeStep] {
        let pool = easySequencePool
        let clampedCount = min(max(1, count), pool.count)
        return Array(pool.shuffled().prefix(clampedCount))
    }

    public static func randomEasyChallenge() -> SecureFaceChallengeStep {
        randomEasySequence(count: 1)[0]
    }
}

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceChallengeThresholds: Equatable {
    public var blinkMinScore: Float
    public var smileMinScore: Float
    public var mouthOpenMinScore: Float
    public var headTurnYawMin: Float
    public var winkOppositeEyeMaxScore: Float

    public init(
        blinkMinScore: Float = 0.50,
        smileMinScore: Float = 0.70,
        mouthOpenMinScore: Float = 0.70,
        headTurnYawMin: Float = 0.18,
        winkOppositeEyeMaxScore: Float = 0.45
    ) {
        self.blinkMinScore = blinkMinScore
        self.smileMinScore = smileMinScore
        self.mouthOpenMinScore = mouthOpenMinScore
        self.headTurnYawMin = headTurnYawMin
        self.winkOppositeEyeMaxScore = winkOppositeEyeMaxScore
    }
}

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceChallengeFrameInput {
    public var timestampInMilliseconds: Int
    public var faceCount: Int
    public var blendshapeScores: [String: Float]
    public var yawScore: Float

    public init(
        timestampInMilliseconds: Int,
        faceCount: Int,
        blendshapeScores: [String: Float],
        yawScore: Float = 0
    ) {
        self.timestampInMilliseconds = timestampInMilliseconds
        self.faceCount = faceCount
        self.blendshapeScores = blendshapeScores
        self.yawScore = yawScore
    }
}

@available(iOS 15.0, macOS 10.15, *)
public enum SecureFaceChallengeStatus: Equatable {
    case waitingForSingleFace
    case inProgress
    case stepCompleted(SecureFaceChallenge)
    case completed
}

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceChallengeProgress: Equatable {
    public let status: SecureFaceChallengeStatus
    public let activeStepIndex: Int?
    public let completedSteps: Int
    public let totalSteps: Int
    public let stepProgress: Float
    public let activeStep: SecureFaceChallengeStep?
    public let isCurrentStepSatisfied: Bool

    public var isCompleted: Bool {
        status == .completed
    }
}

@available(iOS 15.0, macOS 10.15, *)
public final class SecureFaceChallengeEngine {
    public var steps: [SecureFaceChallengeStep] {
        didSet {
            reset()
        }
    }

    public var thresholds: SecureFaceChallengeThresholds

    private let completionDelayMilliseconds: Int
    private var currentStepIndex: Int = 0
    private var activeStepStartTimestamp: Int?
    private var completionPendingSinceTimestamp: Int?
    private var lastCompletedChallenge: SecureFaceChallenge?

    public init(
        steps: [SecureFaceChallengeStep],
        thresholds: SecureFaceChallengeThresholds = SecureFaceChallengeThresholds(),
        completionDelayMilliseconds: Int = 1_000
    ) {
        self.steps = steps
        self.thresholds = thresholds
        self.completionDelayMilliseconds = max(0, completionDelayMilliseconds)
    }

    public func reset() {
        currentStepIndex = 0
        activeStepStartTimestamp = nil
        completionPendingSinceTimestamp = nil
        lastCompletedChallenge = nil
    }

    public func evaluate(_ input: SecureFaceChallengeFrameInput) -> SecureFaceChallengeProgress {
        guard !steps.isEmpty else {
            return SecureFaceChallengeProgress(
                status: .inProgress,
                activeStepIndex: nil,
                completedSteps: 0,
                totalSteps: 0,
                stepProgress: 0,
                activeStep: nil,
                isCurrentStepSatisfied: false
            )
        }

        if input.faceCount != 1 {
            activeStepStartTimestamp = nil
            completionPendingSinceTimestamp = nil
            return makeProgress(
                status: .waitingForSingleFace,
                stepProgress: 0
            )
        }

        guard currentStepIndex < steps.count else {
            return makeCompletionProgress(timestampInMilliseconds: input.timestampInMilliseconds)
        }

        let activeStep = steps[currentStepIndex]
        let passesChallenge = evaluate(activeStep.challenge, with: input)

        guard passesChallenge else {
            activeStepStartTimestamp = nil
            return makeProgress(status: .inProgress, stepProgress: 0)
        }

        if activeStepStartTimestamp == nil {
            activeStepStartTimestamp = input.timestampInMilliseconds
        }

        let startedAt = activeStepStartTimestamp ?? input.timestampInMilliseconds
        let elapsed = max(0, input.timestampInMilliseconds - startedAt)
        let holdMs = max(1, activeStep.holdDurationMilliseconds)
        let stepProgress = min(1, Float(elapsed) / Float(holdMs))

        if elapsed < holdMs {
            return makeProgress(
                status: .inProgress,
                stepProgress: stepProgress,
                isCurrentStepSatisfied: true
            )
        }

        currentStepIndex += 1
        activeStepStartTimestamp = nil
        lastCompletedChallenge = activeStep.challenge

        if currentStepIndex >= steps.count {
            completionPendingSinceTimestamp = input.timestampInMilliseconds
            return makeCompletionProgress(timestampInMilliseconds: input.timestampInMilliseconds)
        }

        return SecureFaceChallengeProgress(
            status: .stepCompleted(activeStep.challenge),
            activeStepIndex: currentStepIndex,
            completedSteps: currentStepIndex,
            totalSteps: steps.count,
            stepProgress: 0,
            activeStep: steps[currentStepIndex],
            isCurrentStepSatisfied: true
        )
    }

    private func makeProgress(
        status: SecureFaceChallengeStatus,
        stepProgress: Float,
        isCurrentStepSatisfied: Bool = false
    ) -> SecureFaceChallengeProgress {
        let safeIndex = currentStepIndex < steps.count ? currentStepIndex : nil
        return SecureFaceChallengeProgress(
            status: status,
            activeStepIndex: safeIndex,
            completedSteps: min(currentStepIndex, steps.count),
            totalSteps: steps.count,
            stepProgress: max(0, min(1, stepProgress)),
            activeStep: safeIndex.map { steps[$0] },
            isCurrentStepSatisfied: isCurrentStepSatisfied
        )
    }

    private func makeCompletionProgress(
        timestampInMilliseconds: Int
    ) -> SecureFaceChallengeProgress {
        let startedAt = completionPendingSinceTimestamp ?? timestampInMilliseconds
        if completionPendingSinceTimestamp == nil {
            completionPendingSinceTimestamp = timestampInMilliseconds
        }

        let elapsed = max(0, timestampInMilliseconds - startedAt)
        if elapsed >= completionDelayMilliseconds {
            completionPendingSinceTimestamp = nil
            return SecureFaceChallengeProgress(
                status: .completed,
                activeStepIndex: nil,
                completedSteps: steps.count,
                totalSteps: steps.count,
                stepProgress: 1,
                activeStep: nil,
                isCurrentStepSatisfied: true
            )
        }

        let lastChallenge = lastCompletedChallenge ?? steps.last!.challenge
        return SecureFaceChallengeProgress(
            status: .stepCompleted(lastChallenge),
            activeStepIndex: nil,
            completedSteps: steps.count,
            totalSteps: steps.count,
            stepProgress: 1,
            activeStep: nil,
            isCurrentStepSatisfied: true
        )
    }

    private func evaluate(
        _ challenge: SecureFaceChallenge,
        with input: SecureFaceChallengeFrameInput
    ) -> Bool {
        let blendshapes = normalizedBlendshapes(from: input.blendshapeScores)

        switch challenge {
        case .blinkBothEyes:
            let leftBlink = blendshape("eyeBlinkLeft", in: blendshapes)
            let rightBlink = blendshape("eyeBlinkRight", in: blendshapes)
            return min(leftBlink, rightBlink) >= thresholds.blinkMinScore

        case .winkLeftEye:
            let leftBlink = blendshape("eyeBlinkLeft", in: blendshapes)
            let rightBlink = blendshape("eyeBlinkRight", in: blendshapes)
            return rightBlink >= thresholds.blinkMinScore &&
                leftBlink <= thresholds.winkOppositeEyeMaxScore

        case .winkRightEye:
            let leftBlink = blendshape("eyeBlinkLeft", in: blendshapes)
            let rightBlink = blendshape("eyeBlinkRight", in: blendshapes)
            return leftBlink >= thresholds.blinkMinScore &&
                rightBlink <= thresholds.winkOppositeEyeMaxScore

        case .smile:
            let leftSmile = blendshape("mouthSmileLeft", in: blendshapes)
            let rightSmile = blendshape("mouthSmileRight", in: blendshapes)
            return max(leftSmile, rightSmile) >= thresholds.smileMinScore

        case .openMouth:
            let jawOpen = blendshape("jawOpen", in: blendshapes)
            return jawOpen >= thresholds.mouthOpenMinScore

        case .turnHeadLeft:
            return input.yawScore >= thresholds.headTurnYawMin

        case .turnHeadRight:
            return input.yawScore <= -thresholds.headTurnYawMin

        case let .customBlendshape(name, minScore):
            return blendshape(name, in: blendshapes) >= minScore
        }
    }

    private func normalizedBlendshapes(from scores: [String: Float]) -> [String: Float] {
        var normalized: [String: Float] = [:]
        normalized.reserveCapacity(scores.count)
        for (key, value) in scores {
            normalized[key.lowercased()] = value
        }
        return normalized
    }

    private func blendshape(_ name: String, in scores: [String: Float]) -> Float {
        scores[name.lowercased()] ?? 0
    }
}

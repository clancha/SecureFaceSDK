import Foundation

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceFaceGateRules: Equatable {
    public var requiresSingleFace: Bool
    public var minConfidence: Float

    public init(
        requiresSingleFace: Bool = true,
        minConfidence: Float = 0.80
    ) {
        self.requiresSingleFace = requiresSingleFace
        self.minConfidence = minConfidence
    }
}

@available(iOS 15.0, macOS 10.15, *)
public enum SecureFaceFaceGateDecision: Equatable {
    case accepted
    case noFace
    case multipleFaces
    case lowConfidence
}

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceFaceAssessment: Equatable {
    public let timestampInMilliseconds: Int
    public let faceCount: Int
    public let bestConfidence: Float
    public let decision: SecureFaceFaceGateDecision
    public let rules: SecureFaceFaceGateRules

    public var isAccepted: Bool {
        decision == .accepted
    }

    public init(
        timestampInMilliseconds: Int,
        faceCount: Int,
        bestConfidence: Float,
        decision: SecureFaceFaceGateDecision,
        rules: SecureFaceFaceGateRules
    ) {
        self.timestampInMilliseconds = timestampInMilliseconds
        self.faceCount = faceCount
        self.bestConfidence = bestConfidence
        self.decision = decision
        self.rules = rules
    }
}

@available(iOS 15.0, macOS 10.15, *)
public enum SecureFaceFaceGateEvaluator {
    public static func evaluate(
        timestampInMilliseconds: Int,
        faceCount: Int,
        bestConfidence: Float,
        rules: SecureFaceFaceGateRules
    ) -> SecureFaceFaceAssessment {
        let decision: SecureFaceFaceGateDecision
        if faceCount <= 0 {
            decision = .noFace
        } else if rules.requiresSingleFace && faceCount > 1 {
            decision = .multipleFaces
        } else if bestConfidence < rules.minConfidence {
            decision = .lowConfidence
        } else {
            decision = .accepted
        }

        return SecureFaceFaceAssessment(
            timestampInMilliseconds: timestampInMilliseconds,
            faceCount: faceCount,
            bestConfidence: bestConfidence,
            decision: decision,
            rules: rules
        )
    }
}

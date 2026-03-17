#if canImport(UIKit)
import UIKit

@available(iOS 15.0, *)
public final class SecureFaceFaceChallengeOverlayView: UIView {
    private struct VisualModel {
        let message: String
        let accentColor: UIColor
        let currentStep: Int
        let totalSteps: Int
        let activeStepIndex: Int?
        let completedSteps: Int
    }

    private let progressLabel = UILabel()
    private let progressStack = UIStackView()
    private var progressSegments: [UIView] = []

    private let instructionLabel = UILabel()

    private var activeStepIdentity: String?
    private var lastProgressValue: Float = 0
    private var lastProgressTimestampMs: Int?
    private var failedAttemptsForCurrentStep = 0
    private var didSwapChallengeForCurrentStep = false

    private var lastCompletedSteps = 0
    private var didTriggerCompletedHaptic = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func apply(
        assessment: SecureFaceFaceLandmarkAssessment,
        landmarker: SecureFaceMediaPipeFaceLandmarker? = nil
    ) {
        handleStepSuccessFeedback(with: assessment)
        handleFailureRecoveryIfNeeded(assessment: assessment, landmarker: landmarker)

        let model = makeVisualModel(from: assessment)
        apply(model: model)
    }

    public func apply(error: Error) {
        apply(model: VisualModel(
            message: "No pudimos continuar",
            accentColor: .systemRed,
            currentStep: 1,
            totalSteps: 1,
            activeStepIndex: nil,
            completedSteps: 0
        ))
    }

    private func setupView() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
        isUserInteractionEnabled = false

        progressLabel.translatesAutoresizingMaskIntoConstraints = false
        progressLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .bold)
        progressLabel.textColor = UIColor.white.withAlphaComponent(0.92)
        progressLabel.textAlignment = .center
        progressLabel.text = "Paso 1/3"

        progressStack.translatesAutoresizingMaskIntoConstraints = false
        progressStack.axis = .horizontal
        progressStack.spacing = 8
        progressStack.distribution = .fillEqually

        instructionLabel.translatesAutoresizingMaskIntoConstraints = false
        instructionLabel.font = .systemFont(ofSize: 32, weight: .heavy)
        instructionLabel.textColor = .white
        instructionLabel.textAlignment = .center
        instructionLabel.numberOfLines = 2
        instructionLabel.text = "Coloca tu cara dentro del marco"

        addSubview(progressLabel)
        addSubview(progressStack)
        addSubview(instructionLabel)

        configureProgressSegments(total: 3)

        NSLayoutConstraint.activate([
            progressLabel.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 16),
            progressLabel.centerXAnchor.constraint(equalTo: centerXAnchor),

            progressStack.topAnchor.constraint(equalTo: progressLabel.bottomAnchor, constant: 10),
            progressStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 36),
            progressStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -36),
            progressStack.heightAnchor.constraint(equalToConstant: 8),

            instructionLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            instructionLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            instructionLabel.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 170)
        ])
    }

    private func makeVisualModel(from assessment: SecureFaceFaceLandmarkAssessment) -> VisualModel {
        let progress = assessment.challengeProgress
        let total = max(1, progress.totalSteps)

        if assessment.faceCount <= 0 {
            return VisualModel(
                message: "Coloca tu cara dentro del marco",
                accentColor: .white,
                currentStep: displayStep(progress: progress),
                totalSteps: total,
                activeStepIndex: progress.activeStepIndex,
                completedSteps: progress.completedSteps
            )
        }

        if assessment.faceCount > 1 {
            return VisualModel(
                message: "Deja solo un rostro en pantalla",
                accentColor: .systemYellow,
                currentStep: displayStep(progress: progress),
                totalSteps: total,
                activeStepIndex: progress.activeStepIndex,
                completedSteps: progress.completedSteps
            )
        }

        switch progress.status {
        case .waitingForSingleFace:
            return VisualModel(
                message: "Coloca tu cara dentro del marco",
                accentColor: .white,
                currentStep: displayStep(progress: progress),
                totalSteps: total,
                activeStepIndex: progress.activeStepIndex,
                completedSteps: progress.completedSteps
            )
        case .inProgress:
            return VisualModel(
                message: challengeInstruction(for: progress.activeStep?.challenge),
                accentColor: .white,
                currentStep: displayStep(progress: progress),
                totalSteps: total,
                activeStepIndex: progress.activeStepIndex,
                completedSteps: progress.completedSteps
            )
        case .stepCompleted:
            return VisualModel(
                message: "Perfecto",
                accentColor: .systemGreen,
                currentStep: displayStep(progress: progress),
                totalSteps: total,
                activeStepIndex: progress.activeStepIndex,
                completedSteps: progress.completedSteps
            )
        case .completed:
            return VisualModel(
                message: "Verificacion completada",
                accentColor: .systemGreen,
                currentStep: total,
                totalSteps: total,
                activeStepIndex: nil,
                completedSteps: total
            )
        }
    }

    private func apply(model: VisualModel) {
        progressLabel.text = "Paso \(model.currentStep)/\(model.totalSteps)"
        configureProgressSegments(total: model.totalSteps)
        updateProgressSegments(
            activeStepIndex: model.activeStepIndex,
            completedSteps: model.completedSteps,
            totalSteps: model.totalSteps,
            isCompleted: model.completedSteps >= model.totalSteps,
            accentColor: model.accentColor
        )

        instructionLabel.text = model.message
    }

    private func displayStep(progress: SecureFaceChallengeProgress) -> Int {
        if progress.totalSteps <= 0 {
            return 1
        }
        if progress.status == .completed {
            return progress.totalSteps
        }
        if let active = progress.activeStepIndex {
            return min(progress.totalSteps, max(1, active + 1))
        }
        return min(progress.totalSteps, max(1, progress.completedSteps + 1))
    }

    private func configureProgressSegments(total: Int) {
        let clampedTotal = max(1, min(total, 6))
        guard progressSegments.count != clampedTotal else { return }

        progressSegments.forEach { segment in
            progressStack.removeArrangedSubview(segment)
            segment.removeFromSuperview()
        }
        progressSegments.removeAll()

        for _ in 0..<clampedTotal {
            let view = UIView()
            view.translatesAutoresizingMaskIntoConstraints = false
            view.backgroundColor = UIColor.white.withAlphaComponent(0.22)
            view.layer.cornerRadius = 4
            view.layer.cornerCurve = .continuous
            progressStack.addArrangedSubview(view)
            progressSegments.append(view)
        }
    }

    private func updateProgressSegments(
        activeStepIndex: Int?,
        completedSteps: Int,
        totalSteps: Int,
        isCompleted: Bool,
        accentColor: UIColor
    ) {
        let clampedTotal = max(1, min(totalSteps, progressSegments.count))

        for index in 0..<progressSegments.count {
            guard index < clampedTotal else {
                progressSegments[index].backgroundColor = UIColor.white.withAlphaComponent(0.12)
                continue
            }

            if isCompleted || index < completedSteps {
                progressSegments[index].backgroundColor = UIColor.systemGreen
            } else if index == activeStepIndex {
                progressSegments[index].backgroundColor = accentColor
            } else {
                progressSegments[index].backgroundColor = UIColor.white.withAlphaComponent(0.24)
            }
        }
    }

    private func handleStepSuccessFeedback(with assessment: SecureFaceFaceLandmarkAssessment) {
        let progress = assessment.challengeProgress

        if progress.completedSteps < lastCompletedSteps {
            lastCompletedSteps = progress.completedSteps
            didTriggerCompletedHaptic = false
            return
        }

        if progress.completedSteps > lastCompletedSteps {
            lastCompletedSteps = progress.completedSteps
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
        }

        if progress.status == .completed {
            if !didTriggerCompletedHaptic {
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.success)
                didTriggerCompletedHaptic = true
            }
        } else {
            didTriggerCompletedHaptic = false
        }
    }

    private func handleFailureRecoveryIfNeeded(
        assessment: SecureFaceFaceLandmarkAssessment,
        landmarker: SecureFaceMediaPipeFaceLandmarker?
    ) {
        let progress = assessment.challengeProgress

        guard assessment.faceCount == 1, progress.status == .inProgress else {
            resetFailureTracking()
            return
        }

        let stepIdentity = makeStepIdentity(from: progress)
        if activeStepIdentity != stepIdentity {
            activeStepIdentity = stepIdentity
            lastProgressValue = progress.stepProgress
            lastProgressTimestampMs = assessment.timestampInMilliseconds
            failedAttemptsForCurrentStep = 0
            didSwapChallengeForCurrentStep = false
            return
        }

        let progressImproved = progress.stepProgress > (lastProgressValue + 0.05) || progress.isCurrentStepSatisfied
        if progressImproved {
            lastProgressValue = progress.stepProgress
            lastProgressTimestampMs = assessment.timestampInMilliseconds
            return
        }

        if lastProgressTimestampMs == nil {
            lastProgressTimestampMs = assessment.timestampInMilliseconds
            return
        }

        let elapsedWithoutProgress = assessment.timestampInMilliseconds - (lastProgressTimestampMs ?? assessment.timestampInMilliseconds)
        guard elapsedWithoutProgress >= 2_600 else { return }

        lastProgressTimestampMs = assessment.timestampInMilliseconds
        failedAttemptsForCurrentStep += 1

        guard let landmarker else { return }

        if failedAttemptsForCurrentStep == 2 && !didSwapChallengeForCurrentStep {
            let targetCount = max(1, min(3, progress.totalSteps > 0 ? progress.totalSteps : 3))
            landmarker.updateChallengeSteps(SecureFaceChallengeStep.randomEasySequence(count: targetCount))
            didSwapChallengeForCurrentStep = true
            failedAttemptsForCurrentStep = 0
            return
        }

        if failedAttemptsForCurrentStep >= 3 {
            landmarker.resetChallenges()
            failedAttemptsForCurrentStep = 0
            didSwapChallengeForCurrentStep = false
        }
    }

    private func resetFailureTracking() {
        activeStepIdentity = nil
        lastProgressValue = 0
        lastProgressTimestampMs = nil
        failedAttemptsForCurrentStep = 0
        didSwapChallengeForCurrentStep = false
    }

    private func makeStepIdentity(from progress: SecureFaceChallengeProgress) -> String {
        let index = progress.activeStepIndex ?? -1
        let name = challengeTitle(for: progress.activeStep?.challenge)
        return "\(index)-\(name)"
    }

    private func challengeInstruction(for challenge: SecureFaceChallenge?) -> String {
        guard let challenge else {
            return "Sigue la instruccion"
        }

        switch challenge {
        case .blinkBothEyes:
            return "Parpadea"
        case .winkLeftEye:
            return "Guina el ojo izquierdo"
        case .winkRightEye:
            return "Guina el ojo derecho"
        case .smile:
            return "Sonrie"
        case .openMouth:
            return "Abre la boca"
        case .turnHeadLeft:
            return "Gira a la izquierda"
        case .turnHeadRight:
            return "Gira a la derecha"
        case let .customBlendshape(name, _):
            switch name {
            case "sf_fallback_presencia":
                return "Manten la posicion"
            case "sf_fallback_mover_izquierda":
                return "Mueve a la izquierda"
            case "sf_fallback_mover_derecha":
                return "Mueve a la derecha"
            case "sf_fallback_acercar":
                return "Acercate"
            case "sf_fallback_alejar":
                return "Alejate"
            default:
                return "Sigue la instruccion"
            }
        }
    }

    private func challengeTitle(for challenge: SecureFaceChallenge?) -> String {
        guard let challenge else { return "none" }
        switch challenge {
        case .blinkBothEyes:
            return "blink"
        case .winkLeftEye:
            return "wink_left"
        case .winkRightEye:
            return "wink_right"
        case .smile:
            return "smile"
        case .openMouth:
            return "mouth"
        case .turnHeadLeft:
            return "left"
        case .turnHeadRight:
            return "right"
        case let .customBlendshape(name, _):
            return name
        }
    }
}

@available(iOS 15.0, *)
extension SecureFaceFaceChallengeOverlayView: SecureFaceMediaPipeFaceLandmarkerDelegate {
    public func secureFaceMediaPipeFaceLandmarker(
        _ landmarker: SecureFaceMediaPipeFaceLandmarker,
        didUpdate assessment: SecureFaceFaceLandmarkAssessment
    ) {
        apply(assessment: assessment, landmarker: landmarker)
    }

    public func secureFaceMediaPipeFaceLandmarker(
        _ landmarker: SecureFaceMediaPipeFaceLandmarker,
        didFail error: Error
    ) {
        apply(error: error)
    }
}
#endif

#if canImport(UIKit)
import UIKit

@available(iOS 15.0, *)
public final class SecureFaceFaceGateOverlayView: UIView {
    private let dimLayer = CAShapeLayer()
    private let focusStrokeLayer = CAShapeLayer()

    private var didTriggerAcceptedHaptic = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    required init?(coder: NSCoder) {
        nil
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        updateFocusLayers()
    }

    public func apply(assessment: SecureFaceFaceAssessment) {
        let strokeColor: UIColor
        switch assessment.decision {
        case .noFace:
            strokeColor = .white
        case .accepted:
            strokeColor = .systemGreen
        case .multipleFaces, .lowConfidence:
            strokeColor = .systemYellow
        }

        if assessment.decision == .accepted {
            if !didTriggerAcceptedHaptic {
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.success)
                didTriggerAcceptedHaptic = true
            }
        } else {
            didTriggerAcceptedHaptic = false
        }

        UIView.animate(withDuration: 0.20, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
            self.focusStrokeLayer.strokeColor = strokeColor.cgColor
            self.layoutIfNeeded()
        }
    }

    public func apply(error: Error) {
        UIView.animate(withDuration: 0.20, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
            self.focusStrokeLayer.strokeColor = UIColor.systemRed.cgColor
            self.layoutIfNeeded()
        }
    }

    private func setupView() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
        isUserInteractionEnabled = false

        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = UIColor.black.withAlphaComponent(0.58).cgColor
        layer.addSublayer(dimLayer)

        focusStrokeLayer.fillColor = UIColor.clear.cgColor
        focusStrokeLayer.strokeColor = UIColor.white.cgColor
        focusStrokeLayer.lineWidth = 2.0
        focusStrokeLayer.lineCap = .round
        layer.addSublayer(focusStrokeLayer)
    }

    private func updateFocusLayers() {
        let ovalRect = makeFocusRect(in: bounds)

        let cutoutPath = UIBezierPath(rect: bounds)
        cutoutPath.append(UIBezierPath(ovalIn: ovalRect))
        cutoutPath.usesEvenOddFillRule = true

        dimLayer.frame = bounds
        dimLayer.path = cutoutPath.cgPath

        focusStrokeLayer.frame = bounds
        focusStrokeLayer.path = UIBezierPath(ovalIn: ovalRect).cgPath
    }

    private func makeFocusRect(in bounds: CGRect) -> CGRect {
        let width = min(bounds.width * 0.74, 320)
        let height = width * 1.28
        let centerY = bounds.midY - 20
        return CGRect(
            x: bounds.midX - (width / 2),
            y: centerY - (height / 2),
            width: width,
            height: height
        ).integral
    }
}

@available(iOS 15.0, *)
extension SecureFaceFaceGateOverlayView: SecureFaceMediaPipeFaceDetectorDelegate {
    public func secureFaceMediaPipeDetector(
        _ detector: SecureFaceMediaPipeFaceDetector,
        didUpdate assessment: SecureFaceFaceAssessment
    ) {
        apply(assessment: assessment)
    }

    public func secureFaceMediaPipeDetector(
        _ detector: SecureFaceMediaPipeFaceDetector,
        didFail error: Error
    ) {
        apply(error: error)
    }
}
#endif

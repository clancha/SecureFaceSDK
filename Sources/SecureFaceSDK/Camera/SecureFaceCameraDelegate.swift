import AVFoundation

@available(iOS 15.0, macOS 10.15, *)
public protocol SecureFaceCameraDelegate: AnyObject {
    func secureFaceCamera(_ camera: SecureFaceCamera, didOutput sampleBuffer: CMSampleBuffer)
    func secureFaceCamera(_ camera: SecureFaceCamera, didOutput pixelBuffer: CVPixelBuffer)
    func secureFaceCamera(_ camera: SecureFaceCamera, didFail error: Error)
    func secureFaceCamera(_ camera: SecureFaceCamera, didChangeRunning isRunning: Bool)
}

@available(iOS 15.0, macOS 10.15, *)
public extension SecureFaceCameraDelegate {
    func secureFaceCamera(_ camera: SecureFaceCamera, didOutput pixelBuffer: CVPixelBuffer) {}
}

import Foundation

public enum SecureFaceError: Error, Equatable {
    case noCamera
    case cannotAddInput
    case cannotAddOutput
    case unauthorized
    case configurationFailed(reason: String)
    case invalidFrameRate(Int)
    case notConfigured
}

extension SecureFaceError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .noCamera:
            return "No front camera is available on this device."
        case .cannotAddInput:
            return "Unable to add camera input to session."
        case .cannotAddOutput:
            return "Unable to add video output to session."
        case .unauthorized:
            return "Camera permission is not authorized."
        case let .configurationFailed(reason):
            return "Camera configuration failed: \(reason)"
        case let .invalidFrameRate(fps):
            return "The requested FPS (\(fps)) is not supported."
        case .notConfigured:
            return "Camera must be configured before starting."
        }
    }
}

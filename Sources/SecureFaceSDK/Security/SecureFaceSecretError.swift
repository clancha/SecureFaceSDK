import Foundation
import Security

@available(iOS 15.0, macOS 10.15, *)
public enum SecureFaceSecretError: Error, Equatable {
    case invalidSecretLength(Int)
    case secretNotFound
    case randomGenerationFailed(OSStatus)
    case keychainFailure(operation: String, status: OSStatus)
    case malformedStoredSecret
}

@available(iOS 15.0, macOS 10.15, *)
extension SecureFaceSecretError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case let .invalidSecretLength(length):
            return "Secret length must be greater than zero. Got \(length)."
        case .secretNotFound:
            return "No registration secret exists in Keychain."
        case let .randomGenerationFailed(status):
            return "Unable to generate secure random bytes. OSStatus: \(status)."
        case let .keychainFailure(operation, status):
            return "Keychain operation '\(operation)' failed with OSStatus \(status)."
        case .malformedStoredSecret:
            return "Stored Keychain item does not contain a valid secret."
        }
    }
}

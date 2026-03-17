import Foundation
import Security

@available(iOS 15.0, macOS 10.15, *)
public final class SecureFaceSecretStore {
    public enum RegistrationStatus: Equatable {
        case created
        case existing
    }

    public struct Configuration {
        public var service: String
        public var account: String
        public var secretLength: Int
        public var accessibility: CFString

        public init(
            service: String = "com.secureface.sdk",
            account: String = "registration.secret",
            secretLength: Int = 32,
            accessibility: CFString = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ) {
            self.service = service
            self.account = account
            self.secretLength = secretLength
            self.accessibility = accessibility
        }
    }

    private let configuration: Configuration
    private let queue = DispatchQueue(label: "com.secureface.sdk.secretstore")

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    @discardableResult
    public func registerIfNeeded() throws -> RegistrationStatus {
        try queue.sync {
            if try loadSecretInternal() != nil {
                return .existing
            }

            let secret = try generateSecret()
            let status = saveSecret(secret, overwriteIfExists: false)
            if status == errSecDuplicateItem {
                return .existing
            }
            guard status == errSecSuccess else {
                throw SecureFaceSecretError.keychainFailure(operation: "add", status: status)
            }
            return .created
        }
    }

    public func secret() throws -> Data {
        try queue.sync {
            guard let value = try loadSecretInternal() else {
                throw SecureFaceSecretError.secretNotFound
            }
            return value
        }
    }

    @discardableResult
    public func rotateSecret() throws -> Data {
        try queue.sync {
            let newSecret = try generateSecret()
            let status = saveSecret(newSecret, overwriteIfExists: true)
            guard status == errSecSuccess else {
                throw SecureFaceSecretError.keychainFailure(operation: "update", status: status)
            }
            return newSecret
        }
    }

    public func deleteSecret() throws {
        try queue.sync {
            let status = SecItemDelete(baseQuery as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw SecureFaceSecretError.keychainFailure(operation: "delete", status: status)
            }
        }
    }

    public func hasSecret() throws -> Bool {
        try queue.sync {
            try loadSecretInternal() != nil
        }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: configuration.service,
            kSecAttrAccount as String: configuration.account
        ]
    }

    private func generateSecret() throws -> Data {
        guard configuration.secretLength > 0 else {
            throw SecureFaceSecretError.invalidSecretLength(configuration.secretLength)
        }

        var bytes = Data(count: configuration.secretLength)
        let status = bytes.withUnsafeMutableBytes { buffer in
            guard let baseAddress = buffer.baseAddress else {
                return errSecParam
            }
            return SecRandomCopyBytes(kSecRandomDefault, configuration.secretLength, baseAddress)
        }

        guard status == errSecSuccess else {
            throw SecureFaceSecretError.randomGenerationFailed(status)
        }
        return bytes
    }

    private func loadSecretInternal() throws -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw SecureFaceSecretError.keychainFailure(operation: "read", status: status)
        }
        guard let secret = result as? Data else {
            throw SecureFaceSecretError.malformedStoredSecret
        }
        return secret
    }

    private func saveSecret(_ secret: Data, overwriteIfExists: Bool) -> OSStatus {
        if overwriteIfExists {
            let updateStatus = SecItemUpdate(
                baseQuery as CFDictionary,
                [kSecValueData as String: secret] as CFDictionary
            )
            if updateStatus == errSecSuccess {
                return updateStatus
            }
            if updateStatus != errSecItemNotFound {
                return updateStatus
            }
        }

        var createQuery = baseQuery
        createQuery[kSecValueData as String] = secret
        createQuery[kSecAttrAccessible as String] = configuration.accessibility
        return SecItemAdd(createQuery as CFDictionary, nil)
    }
}

import CryptoKit
import Foundation
import Security

/// The 6-digit researcher passcode, kept in the Keychain as a salted SHA-256 hash.
/// It is set on first use (spec §8) and readable after the first unlock, on this device only.
nonisolated struct PasscodeStore: Sendable {
    var service = "wayfarer.researcher"
    var account = "passcode"

    static let length = 6

    var isSet: Bool { readItem() != nil }

    func set(_ code: String) throws {
        guard PasscodeStore.isValid(code) else { throw PasscodeError.invalid }
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard status == errSecSuccess else { throw PasscodeError.keychain(status) }
        let item = salt + PasscodeStore.hash(code, salt: salt)
        clear()
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: item,
        ]
        let result = SecItemAdd(add as CFDictionary, nil)
        guard result == errSecSuccess else { throw PasscodeError.keychain(result) }
    }

    func verify(_ code: String) -> Bool {
        guard let item = readItem(), item.count == 48 else { return false }
        let salt = item.prefix(16)
        return PasscodeStore.hash(code, salt: salt) == item.suffix(32)
    }

    func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func isValid(_ code: String) -> Bool {
        code.count == length && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private func readItem() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func hash(_ code: String, salt: Data) -> Data {
        Data(SHA256.hash(data: salt + Data(code.utf8)))
    }
}

nonisolated enum PasscodeError: Error {
    case invalid
    case keychain(OSStatus)
}

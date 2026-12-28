//
//  APIKeyStore.swift
//  wheelcmd
//
//  Secure Keychain storage for LLM provider API keys (command palette / AI search).
//

import Foundation
import Security

final class APIKeyStore {
    static let shared = APIKeyStore()

    // Reuse the app's existing Keychain service identifier (legacy name kept for
    // continuity with keys users already saved — do not change).
    private let service = "com.thingdash.smartwheel"

    private init() {}

    // MARK: - Public API keyed by provider

    func saveKey(_ key: String, for provider: LLMProvider) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return deleteFromKeychain(account: provider.keychainAccount)
        }
        return saveToKeychain(account: provider.keychainAccount, value: trimmed)
    }

    func key(for provider: LLMProvider) -> String? {
        loadFromKeychain(account: provider.keychainAccount)
    }

    func hasKey(for provider: LLMProvider) -> Bool {
        (key(for: provider)?.isEmpty == false)
    }

    @discardableResult
    func deleteKey(for provider: LLMProvider) -> Bool {
        deleteFromKeychain(account: provider.keychainAccount)
    }

    // MARK: - Keychain helpers

    private func saveToKeychain(account: String, value: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }

        deleteFromKeychain(account: account)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    private func loadFromKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }

    @discardableResult
    private func deleteFromKeychain(account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

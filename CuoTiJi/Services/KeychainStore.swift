import Foundation
import Security

/// API Key 只存 Keychain，不写 UserDefaults、不写代码。
enum KeychainStore {
    private static let service = "com.local.cuotiji"

    static func save(_ value: String, account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// 模型服务配置。地址和模型名不是机密，存 UserDefaults；Key 存 Keychain。
enum AISettings {
    static let apiKeyAccount = "llm_api_key"
    static let baseURLKey = "llm_base_url"
    static let modelKey = "llm_model"

    static let defaultBaseURL = "https://api.deepseek.com"
    static let defaultModel = "deepseek-flash"

    static var apiKey: String {
        get { KeychainStore.load(account: apiKeyAccount) ?? "" }
        set { KeychainStore.save(newValue.trimmingCharacters(in: .whitespacesAndNewlines), account: apiKeyAccount) }
    }

    static var clientConfig: LLMClient.Config {
        let d = UserDefaults.standard
        let urlString = d.string(forKey: baseURLKey).flatMap { $0.isEmpty ? nil : $0 } ?? defaultBaseURL
        let model = d.string(forKey: modelKey).flatMap { $0.isEmpty ? nil : $0 } ?? defaultModel
        return .init(baseURL: URL(string: urlString) ?? URL(string: defaultBaseURL)!,
                     model: model,
                     apiKey: apiKey)
    }

    static var client: LLMClient { LLMClient(config: clientConfig) }
}

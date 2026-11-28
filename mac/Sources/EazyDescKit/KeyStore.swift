import Foundation
import Security

/// Keeps the Claude API key in the login keychain.
///
/// The identifier "app.limner.mac", here and in Info.plist, is the app's first name. It stays,
/// because macOS ties the saved key and the permissions to it.
public enum KeyStore {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.limner.mac",
         kSecAttrAccount as String: "claude-api-key"]
    }

    public static func load() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public static func save(_ key: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrLabel as String] = "EazyDesc Claude API key"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

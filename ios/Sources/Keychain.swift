import Foundation
import Security

/// Holds the sync key. The password itself is never stored.
#if os(macOS)
/// On the Mac the key only opens the hub on this same Mac, whose cards are plain
/// files of this user anyway. The keychain would add nothing but a password
/// prompt after each update, because the app isn't signed with a certificate.
enum Keychain {
    static var syncKey: String? {
        get { Profile.defaults.string(forKey: "syncKey") }
        set { Profile.defaults.set(newValue, forKey: "syncKey") }
    }
}
#else
enum Keychain {
    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "engram.sync" + Profile.suffix,
        kSecAttrAccount: "key",
    ]

    static var syncKey: String? {
        get {
            var out: CFTypeRef?
            let read = query.merging([kSecReturnData: true]) { $1 }
            guard SecItemCopyMatching(read as CFDictionary, &out) == errSecSuccess,
                  let data = out as? Data else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue else { return }
            let add = query.merging([
                kSecValueData: Data(newValue.utf8),
                kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ]) { $1 }
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}
#endif

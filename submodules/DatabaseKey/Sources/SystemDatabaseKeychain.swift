import Foundation
import Security

public enum DatabaseKeychainAddResult: Equatable {
    case added
    case duplicate
    case failed(status: Int32)
}

/// The keychain item that holds the database key.
public protocol DatabaseKeychain: AnyObject {
    func read() -> DatabaseKeychainRead
    func add(_ bytes: Data) -> DatabaseKeychainAddResult
    /// Returns an OSStatus.
    func update(_ bytes: Data) -> Int32
}

/// The real item: a generic password in the app group's access group, available after the first unlock, never synchronized.
/// Needs the app's entitlements, so it is compiled but not unit-tested; every rule is tested through a fake.
public final class SystemDatabaseKeychain: DatabaseKeychain {
    /// nil without the app group: the item is then in the app's default access group.
    private let accessGroup: String?
    private let service: String

    public init(baseAppBundleId: String) {
        if WeckAppContainer.privateUrl(baseAppBundleId: baseAppBundleId) != nil {
            // Apps signed with one certificate can share the default access group, so the name carries the app's own id.
            self.accessGroup = nil
            self.service = "org.telegram.database-key.v1.\(baseAppBundleId)"
        } else {
            self.accessGroup = "group.\(baseAppBundleId)"
            self.service = "org.telegram.database-key.v1"
        }
    }

    private func query() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: self.service,
            kSecAttrAccount as String: "database-key",
            kSecAttrSynchronizable as String: false
        ]
        if let accessGroup = self.accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    public func read() -> DatabaseKeychainRead {
        var query = self.query()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess {
            if let data = result as? Data {
                return .found(data)
            } else {
                return .failed(status: errSecInternalError)
            }
        } else if status == errSecItemNotFound {
            return .notFound
        } else {
            return .failed(status: status)
        }
    }

    public func add(_ bytes: Data) -> DatabaseKeychainAddResult {
        var query = self.query()
        query[kSecValueData as String] = bytes
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecSuccess {
            return .added
        } else if status == errSecDuplicateItem {
            return .duplicate
        } else {
            return .failed(status: status)
        }
    }

    public func update(_ bytes: Data) -> Int32 {
        let attributes: [String: Any] = [
            kSecValueData as String: bytes
        ]
        return SecItemUpdate(self.query() as CFDictionary, attributes as CFDictionary)
    }
}

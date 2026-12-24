import Foundation
import Security
import Postbox
import SwiftSignalKit
import NetworkPrimitives

/// Whether the chats the user hid are shown now, and the secret word that shows them.
/// This only hides chats in the interface: their messages stay in the database as they were.
/// The word itself is not kept, only its salted hash, in the device's keychain.
public final class WeckHiddenChats {
    public static let shared = WeckHiddenChats()

    public static let minimumWordLength: Int = 4

    private static let saltLength: Int = 16
    private static let iterations: Int32 = 50000

    private let lock = NSLock()
    private var isUnlockedValue: Bool = false
    private let isUnlockedPromise = ValuePromise<Bool>(false, ignoreRepeated: true)

    private init() {
    }

    public var isUnlocked: Bool {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.isUnlockedValue
    }

    var isUnlockedSignal: Signal<Bool, NoError> {
        return self.isUnlockedPromise.get()
    }

    public func setIsUnlocked(_ value: Bool) {
        self.lock.lock()
        self.isUnlockedValue = value
        self.lock.unlock()

        self.isUnlockedPromise.set(value)
    }

    /// The chats to leave out now: none while they are shown.
    public func currentlyHiddenPeerIds(accountPeerId: EnginePeer.Id) -> Set<EnginePeer.Id> {
        if self.isUnlocked {
            return Set()
        }
        return WeckRuntimeSettings.shared.settings(accountPeerId: accountPeerId).hiddenPeerIds
    }

    public func hasWord(accountPeerId: EnginePeer.Id) -> Bool {
        return self.readRecord(accountPeerId: accountPeerId) != nil
    }

    /// False when the word is too short or the keychain refused it.
    public func setWord(_ word: String, accountPeerId: EnginePeer.Id) -> Bool {
        let word = normalizedWord(word)
        if word.count < WeckHiddenChats.minimumWordLength {
            return false
        }

        var salt = Data(count: WeckHiddenChats.saltLength)
        let randomStatus = salt.withUnsafeMutableBytes { buffer -> Int32 in
            guard let baseAddress = buffer.baseAddress else {
                return errSecParam
            }
            return SecRandomCopyBytes(kSecRandomDefault, buffer.count, baseAddress)
        }
        guard randomStatus == errSecSuccess, let hash = MTPBKDF2(Data(word.utf8), salt, WeckHiddenChats.iterations) else {
            return false
        }

        let query = self.keychainQuery(accountPeerId: accountPeerId)
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = salt + hash
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Shows the hidden chats if the text is the secret word. Answers off the main thread.
    public func unlockIfWord(_ text: String, accountPeerId: EnginePeer.Id) -> Signal<Bool, NoError> {
        return Signal { subscriber in
            var matches = false
            let word = normalizedWord(text)
            if word.count >= WeckHiddenChats.minimumWordLength && !self.currentlyHiddenPeerIds(accountPeerId: accountPeerId).isEmpty {
                matches = self.isWord(word, accountPeerId: accountPeerId)
            }
            if matches {
                self.setIsUnlocked(true)
            }
            subscriber.putNext(matches)
            subscriber.putCompletion()
            return EmptyDisposable
        }
        |> runOn(Queue.concurrentDefaultQueue())
    }

    private func isWord(_ normalizedWord: String, accountPeerId: EnginePeer.Id) -> Bool {
        guard let record = self.readRecord(accountPeerId: accountPeerId) else {
            return false
        }
        let salt = Data(record.prefix(WeckHiddenChats.saltLength))
        let expectedHash = Data(record.dropFirst(WeckHiddenChats.saltLength))
        guard let hash = MTPBKDF2(Data(normalizedWord.utf8), salt, WeckHiddenChats.iterations) else {
            return false
        }
        return hash == expectedHash
    }

    private func readRecord(accountPeerId: EnginePeer.Id) -> Data? {
        var query = self.keychainQuery(accountPeerId: accountPeerId)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data, data.count > WeckHiddenChats.saltLength else {
            return nil
        }
        return data
    }

    private func keychainQuery(accountPeerId: EnginePeer.Id) -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "weckgram.hidden-chats",
            kSecAttrAccount as String: "\(accountPeerId.toInt64())"
        ]
    }
}

private func normalizedWord(_ word: String) -> String {
    return word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping
}

public extension TelegramEngine.Preferences {
    /// The chats to leave out now; changes when one is hidden or returned and when they are shown or hidden again.
    func weckHiddenPeerIds() -> Signal<Set<EnginePeer.Id>, NoError> {
        return combineLatest(self.weckSettings(), WeckHiddenChats.shared.isUnlockedSignal)
        |> map { settings, isUnlocked -> Set<EnginePeer.Id> in
            return isUnlocked ? Set() : settings.hiddenPeerIds
        }
        |> distinctUntilChanged
    }

    func weckHiddenChatsAreShown() -> Signal<Bool, NoError> {
        return WeckHiddenChats.shared.isUnlockedSignal
    }

    /// Repeats the signal's latest value when the hidden chats change, so that a list reading
    /// `WeckHiddenChats.currentlyHiddenPeerIds` is built again.
    func weckRepeatingOnHiddenChats<T>(_ signal: Signal<T, NoError>) -> Signal<T, NoError> {
        return combineLatest(signal, self.weckHiddenPeerIds())
        |> map { value, _ -> T in
            return value
        }
    }
}

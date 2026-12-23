import Foundation
import Postbox
import SwiftSignalKit

/// Weckgram's own settings, stored per account in the account's preferences.
/// To add one: a property, its default, a line in `init(from:)` and a line in `encode(to:)`.
public struct WeckSettings: Codable, Equatable {
    public var showMessageSeconds: Bool
    public var showPeerIds: Bool

    public static var defaultSettings: WeckSettings {
        return WeckSettings(showMessageSeconds: false, showPeerIds: false)
    }

    public init(showMessageSeconds: Bool, showPeerIds: Bool) {
        self.showMessageSeconds = showMessageSeconds
        self.showPeerIds = showPeerIds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        let defaults = WeckSettings.defaultSettings

        func flag(_ key: StringCodingKey, _ defaultValue: Bool) throws -> Bool {
            guard let value = try container.decodeIfPresent(Int32.self, forKey: key) else {
                return defaultValue
            }
            return value != 0
        }

        self.showMessageSeconds = try flag("showMessageSeconds", defaults.showMessageSeconds)
        self.showPeerIds = try flag("showPeerIds", defaults.showPeerIds)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode((self.showMessageSeconds ? 1 : 0) as Int32, forKey: "showMessageSeconds")
        try container.encode((self.showPeerIds ? 1 : 0) as Int32, forKey: "showPeerIds")
    }
}

/// Far above Telegram's own preference keys, so that a new upstream key does not collide with it.
let weckSettingsPreferencesKey: ValueBoxKey = {
    let key = ValueBoxKey(length: 4)
    key.setInt32(0, value: 900001)
    return key
}()

func weckSettingsSignal(postbox: Postbox) -> Signal<WeckSettings, NoError> {
    return postbox.preferencesView(keys: [weckSettingsPreferencesKey])
    |> map { view -> WeckSettings in
        return view.values[weckSettingsPreferencesKey]?.get(WeckSettings.self) ?? WeckSettings.defaultSettings
    }
    |> distinctUntilChanged
}

/// The settings of every running account in memory, for code that cannot wait for a signal (message layout).
public final class WeckRuntimeSettings {
    public static let shared = WeckRuntimeSettings()

    private let lock = NSLock()
    private var settingsByAccount: [PeerId: WeckSettings] = [:]

    private init() {
    }

    public func settings(accountPeerId: EnginePeer.Id) -> WeckSettings {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.settingsByAccount[accountPeerId] ?? WeckSettings.defaultSettings
    }

    func update(accountPeerId: PeerId, settings: WeckSettings) {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        self.settingsByAccount[accountPeerId] = settings
    }
}

import Foundation
import SwiftSignalKit
import Postbox

public typealias EnginePreferencesEntry = PreferencesEntry

public extension TelegramEngine {
    final class Preferences {
        private let account: Account

        init(account: Account) {
            self.account = account
        }

        public func update(id: ValueBoxKey, _ f: @escaping (PreferencesEntry?) -> PreferencesEntry?) -> Signal<Never, NoError> {
            return self.account.postbox.transaction { transaction -> Void in
                transaction.updatePreferencesEntry(key: id, { entry in
                    return f(entry)
                })
            }
            |> ignoreValues
        }

        /// For Weckgram's own preferences, whose code is in `Sources/Weck`.
        var weckPostbox: Postbox {
            return self.account.postbox
        }

        public func weckSettings() -> Signal<WeckSettings, NoError> {
            // Whoever rereads `WeckRuntimeSettings` on this signal must find the new values there.
            let accountPeerId = self.account.peerId
            return weckSettingsSignal(postbox: self.account.postbox)
            |> beforeNext { settings in
                WeckRuntimeSettings.shared.update(accountPeerId: accountPeerId, settings: settings)
            }
        }

        public func updateWeckSettings(_ f: @escaping (inout WeckSettings) -> Void) -> Signal<Never, NoError> {
            return self.update(id: weckSettingsPreferencesKey, { entry in
                var settings = entry?.get(WeckSettings.self) ?? WeckSettings.defaultSettings
                f(&settings)
                return PreferencesEntry(settings)
            })
        }
    }
}

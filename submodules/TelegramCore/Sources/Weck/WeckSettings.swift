import Foundation
import Postbox
import SwiftSignalKit

/// Weckgram's own settings, stored per account in the account's preferences.
/// To add one: a property, a line in `init(from:)` and a line in `encode(to:)`.
public struct WeckSettings: Codable, Equatable {
    public var showMessageSeconds: Bool = false
    public var showPeerIds: Bool = false
    public var hideContactsTab: Bool = false
    public var tabBarIconsOnly: Bool = false
    public var hideStories: Bool = false
    public var hideAllChatsFolder: Bool = false
    public var hidePremiumStatuses: Bool = false
    public var disableDeleteSwipe: Bool = false
    public var disableArchiveSwipe: Bool = false
    public var disableMuteSwipe: Bool = false
    public var disablePinSwipe: Bool = false
    public var disableReadSwipe: Bool = false
    public var hideBubbleTails: Bool = false
    public var disableColoredReplies: Bool = false
    public var confirmCalls: Bool = false
    public var messageNotesEnabled: Bool = false
    public var onDeviceTranslation: Bool = false
    public var keywordFilterEnabled: Bool = false
    public var keywordRules: [WeckKeywordRule] = []
    public var keepDeletedMessages: Bool = false
    public var keepDeletedMessagesInGroups: Bool = false
    public var keepDeletedMessagesInChannels: Bool = false
    public var keepEditHistory: Bool = false
    public var profileLogEnabled: Bool = false
    public var profileLogAllContacts: Bool = false
    /// How long deleted messages are kept, 0 for no limit.
    public var keptMessagesDays: Int32 = 30
    public var profileLogPeerIds: Set<EnginePeer.Id> = Set()
    /// Read it through `WeckHiddenChats`, which knows whether the hidden chats are shown now.
    public var hiddenPeerIds: Set<EnginePeer.Id> = Set()

    public static var defaultSettings: WeckSettings {
        return WeckSettings()
    }

    public init() {
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)

        func flag(_ key: StringCodingKey, _ defaultValue: Bool) throws -> Bool {
            guard let value = try container.decodeIfPresent(Int32.self, forKey: key) else {
                return defaultValue
            }
            return value != 0
        }

        let defaults = WeckSettings.defaultSettings
        self.showMessageSeconds = try flag("showMessageSeconds", defaults.showMessageSeconds)
        self.showPeerIds = try flag("showPeerIds", defaults.showPeerIds)
        self.hideContactsTab = try flag("hideContactsTab", defaults.hideContactsTab)
        self.tabBarIconsOnly = try flag("tabBarIconsOnly", defaults.tabBarIconsOnly)
        self.hideStories = try flag("hideStories", defaults.hideStories)
        self.hideAllChatsFolder = try flag("hideAllChatsFolder", defaults.hideAllChatsFolder)
        self.hidePremiumStatuses = try flag("hidePremiumStatuses", defaults.hidePremiumStatuses)
        self.disableDeleteSwipe = try flag("disableDeleteSwipe", defaults.disableDeleteSwipe)
        self.disableArchiveSwipe = try flag("disableArchiveSwipe", defaults.disableArchiveSwipe)
        self.disableMuteSwipe = try flag("disableMuteSwipe", defaults.disableMuteSwipe)
        self.disablePinSwipe = try flag("disablePinSwipe", defaults.disablePinSwipe)
        self.disableReadSwipe = try flag("disableReadSwipe", defaults.disableReadSwipe)
        self.hideBubbleTails = try flag("hideBubbleTails", defaults.hideBubbleTails)
        self.disableColoredReplies = try flag("disableColoredReplies", defaults.disableColoredReplies)
        self.confirmCalls = try flag("confirmCalls", defaults.confirmCalls)
        self.messageNotesEnabled = try flag("messageNotesEnabled", defaults.messageNotesEnabled)
        self.onDeviceTranslation = try flag("onDeviceTranslation", defaults.onDeviceTranslation)
        self.keywordFilterEnabled = try flag("keywordFilterEnabled", defaults.keywordFilterEnabled)
        self.keepDeletedMessages = try flag("keepDeletedMessages", defaults.keepDeletedMessages)
        self.keepDeletedMessagesInGroups = try flag("keepDeletedMessagesInGroups", defaults.keepDeletedMessagesInGroups)
        self.keepDeletedMessagesInChannels = try flag("keepDeletedMessagesInChannels", defaults.keepDeletedMessagesInChannels)
        self.keepEditHistory = try flag("keepEditHistory", defaults.keepEditHistory)
        self.profileLogEnabled = try flag("profileLogEnabled", defaults.profileLogEnabled)
        self.profileLogAllContacts = try flag("profileLogAllContacts", defaults.profileLogAllContacts)
        self.keptMessagesDays = try container.decodeIfPresent(Int32.self, forKey: "keptMessagesDays") ?? defaults.keptMessagesDays
        self.profileLogPeerIds = Set((try container.decodeIfPresent([Int64].self, forKey: "profileLogPeerIds") ?? []).map(PeerId.init))
        self.keywordRules = try container.decodeIfPresent([WeckKeywordRule].self, forKey: "keywordRules") ?? []
        self.hiddenPeerIds = Set((try container.decodeIfPresent([Int64].self, forKey: "hiddenPeerIds") ?? []).map(PeerId.init))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)

        func encode(_ value: Bool, _ key: StringCodingKey) throws {
            try container.encode((value ? 1 : 0) as Int32, forKey: key)
        }

        try encode(self.showMessageSeconds, "showMessageSeconds")
        try encode(self.showPeerIds, "showPeerIds")
        try encode(self.hideContactsTab, "hideContactsTab")
        try encode(self.tabBarIconsOnly, "tabBarIconsOnly")
        try encode(self.hideStories, "hideStories")
        try encode(self.hideAllChatsFolder, "hideAllChatsFolder")
        try encode(self.hidePremiumStatuses, "hidePremiumStatuses")
        try encode(self.disableDeleteSwipe, "disableDeleteSwipe")
        try encode(self.disableArchiveSwipe, "disableArchiveSwipe")
        try encode(self.disableMuteSwipe, "disableMuteSwipe")
        try encode(self.disablePinSwipe, "disablePinSwipe")
        try encode(self.disableReadSwipe, "disableReadSwipe")
        try encode(self.hideBubbleTails, "hideBubbleTails")
        try encode(self.disableColoredReplies, "disableColoredReplies")
        try encode(self.confirmCalls, "confirmCalls")
        try encode(self.messageNotesEnabled, "messageNotesEnabled")
        try encode(self.onDeviceTranslation, "onDeviceTranslation")
        try encode(self.keywordFilterEnabled, "keywordFilterEnabled")
        try encode(self.keepDeletedMessages, "keepDeletedMessages")
        try encode(self.keepDeletedMessagesInGroups, "keepDeletedMessagesInGroups")
        try encode(self.keepDeletedMessagesInChannels, "keepDeletedMessagesInChannels")
        try encode(self.keepEditHistory, "keepEditHistory")
        try encode(self.profileLogEnabled, "profileLogEnabled")
        try encode(self.profileLogAllContacts, "profileLogAllContacts")
        try container.encode(self.keptMessagesDays, forKey: "keptMessagesDays")
        try container.encode(self.profileLogPeerIds.map { $0.toInt64() }.sorted(), forKey: "profileLogPeerIds")
        try container.encode(self.keywordRules, forKey: "keywordRules")
        try container.encode(self.hiddenPeerIds.map { $0.toInt64() }.sorted(), forKey: "hiddenPeerIds")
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

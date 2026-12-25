import Foundation
import Postbox
import SwiftSignalKit

public enum WeckProfileChangeKind: Int32 {
    case name = 0
    case username = 1
    case about = 2
    case photo = 3
    case phone = 4
}

/// A change in someone's profile. Empty values mean there was or is nothing to see: removed or hidden by privacy.
/// For a photo a value is "1" when there is one: the pictures themselves are not kept.
public struct WeckProfileChange: Codable, Equatable {
    public let peerId: EnginePeer.Id
    /// The person's name when the change was noticed.
    public let title: String
    public let kind: WeckProfileChangeKind
    public let timestamp: Int32
    public let oldValue: String
    public let newValue: String

    init(peerId: PeerId, title: String, kind: WeckProfileChangeKind, timestamp: Int32, oldValue: String, newValue: String) {
        self.peerId = peerId
        self.title = title
        self.kind = kind
        self.timestamp = timestamp
        self.oldValue = oldValue
        self.newValue = newValue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        self.peerId = PeerId(try container.decode(Int64.self, forKey: "peerId"))
        self.title = try container.decode(String.self, forKey: "title")
        self.kind = WeckProfileChangeKind(rawValue: try container.decode(Int32.self, forKey: "kind")) ?? .name
        self.timestamp = try container.decode(Int32.self, forKey: "timestamp")
        self.oldValue = try container.decode(String.self, forKey: "oldValue")
        self.newValue = try container.decode(String.self, forKey: "newValue")
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode(self.peerId.toInt64(), forKey: "peerId")
        try container.encode(self.title, forKey: "title")
        try container.encode(self.kind.rawValue, forKey: "kind")
        try container.encode(self.timestamp, forKey: "timestamp")
        try container.encode(self.oldValue, forKey: "oldValue")
        try container.encode(self.newValue, forKey: "newValue")
    }
}

private struct WeckProfileChanges: Codable, Equatable {
    var changes: [WeckProfileChange]

    init(changes: [WeckProfileChange]) {
        self.changes = changes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        self.changes = try container.decode([WeckProfileChange].self, forKey: "changes")
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode(self.changes, forKey: "changes")
    }
}

private let weckMaxProfileChangeCount: Int = 500

private let weckProfileChangesPreferencesKey: ValueBoxKey = {
    let key = ValueBoxKey(length: 4)
    key.setInt32(0, value: 900003)
    return key
}()

private struct WeckProfileValues {
    let kind: WeckProfileChangeKind
    let old: String
    let new: String
}

private func weckFullName(_ user: TelegramUser) -> String {
    return [user.firstName ?? "", user.lastName ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
}

private func weckRecord(transaction: Transaction, user: TelegramUser, values: [WeckProfileValues]) {
    let settings = weckSettings(transaction: transaction)
    if !settings.profileLogEnabled {
        return
    }
    if !settings.profileLogPeerIds.contains(user.id) && !(settings.profileLogAllContacts && transaction.isPeerContact(peerId: user.id)) {
        return
    }
    let timestamp = Int32(Date().timeIntervalSince1970)
    let title = weckFullName(user)
    transaction.updatePreferencesEntry(key: weckProfileChangesPreferencesKey, { entry in
        var changes = entry?.get(WeckProfileChanges.self)?.changes ?? []
        for value in values {
            changes.insert(WeckProfileChange(peerId: user.id, title: title, kind: value.kind, timestamp: timestamp, oldValue: value.old, newValue: value.new), at: 0)
        }
        return PreferencesEntry(WeckProfileChanges(changes: Array(changes.prefix(weckMaxProfileChangeCount))))
    })
}

private func weckHasFullProfile(_ user: TelegramUser) -> Bool {
    if let accessHash = user.accessHash, case .personal = accessHash {
        return true
    } else {
        return false
    }
}

/// Called for every stored user that is written again, so it reads the settings only after finding a change.
func weckRecordProfileChanges(transaction: Transaction, previous: TelegramUser, updated: TelegramUser) {
    // The short copies the server attaches to messages lack fields, which is not a change.
    if !weckHasFullProfile(previous) || !weckHasFullProfile(updated) {
        return
    }
    var values: [WeckProfileValues] = []

    let previousName = weckFullName(previous)
    let updatedName = weckFullName(updated)
    if previousName != updatedName {
        values.append(WeckProfileValues(kind: .name, old: previousName, new: updatedName))
    }
    let previousUsername = previous.addressName ?? ""
    let updatedUsername = updated.addressName ?? ""
    if previousUsername != updatedUsername {
        values.append(WeckProfileValues(kind: .username, old: previousUsername, new: updatedUsername))
    }
    let previousPhone = previous.phone ?? ""
    let updatedPhone = updated.phone ?? ""
    if previousPhone != updatedPhone {
        values.append(WeckProfileValues(kind: .phone, old: previousPhone, new: updatedPhone))
    }
    if previous.photo.first?.resource.id != updated.photo.first?.resource.id {
        values.append(WeckProfileValues(kind: .photo, old: previous.photo.isEmpty ? "" : "1", new: updated.photo.isEmpty ? "" : "1"))
    }

    if !values.isEmpty {
        weckRecord(transaction: transaction, user: updated, values: values)
    }
}

func weckRecordAboutChange(transaction: Transaction, peerId: PeerId, previous: CachedUserData, about: String?) {
    // The full profile was not received before, so what it said is not known.
    if case .unknown = previous.photo {
        return
    }
    let previousAbout = previous.about ?? ""
    let updatedAbout = about ?? ""
    if previousAbout == updatedAbout {
        return
    }
    guard let user = transaction.getPeer(peerId) as? TelegramUser else {
        return
    }
    weckRecord(transaction: transaction, user: user, values: [WeckProfileValues(kind: .about, old: previousAbout, new: updatedAbout)])
}

public extension TelegramEngine.Preferences {
    /// Latest first.
    func weckProfileChanges() -> Signal<[WeckProfileChange], NoError> {
        return self.weckPostbox.preferencesView(keys: [weckProfileChangesPreferencesKey])
        |> map { view -> [WeckProfileChange] in
            return view.values[weckProfileChangesPreferencesKey]?.get(WeckProfileChanges.self)?.changes ?? []
        }
        |> distinctUntilChanged
    }

    func clearWeckProfileChanges() -> Signal<Never, NoError> {
        return self.update(id: weckProfileChangesPreferencesKey, { _ in
            return PreferencesEntry(WeckProfileChanges(changes: []))
        })
    }
}

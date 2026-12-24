import Foundation
import Postbox
import SwiftSignalKit

public enum WeckNoteColor: Int32, CaseIterable {
    case none = 0
    case red = 1
    case yellow = 2
    case green = 3
    case blue = 4
}

/// The user's own note about a message, kept on this device only.
public struct WeckMessageNote: Codable, Equatable {
    public let messageId: EngineMessage.Id
    public let threadId: Int64?
    public let chatTitle: String
    /// The beginning of the message's text.
    public let preview: String
    public var text: String
    public var color: WeckNoteColor
    public var reminderTimestamp: Int32?
    public var updatedAt: Int32

    public init(messageId: EngineMessage.Id, threadId: Int64?, chatTitle: String, preview: String) {
        self.messageId = messageId
        self.threadId = threadId
        self.chatTitle = chatTitle
        self.preview = preview
        self.text = ""
        self.color = .none
        self.reminderTimestamp = nil
        self.updatedAt = 0
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        self.messageId = EngineMessage.Id(
            peerId: PeerId(try container.decode(Int64.self, forKey: "peerId")),
            namespace: try container.decode(Int32.self, forKey: "namespace"),
            id: try container.decode(Int32.self, forKey: "id")
        )
        self.threadId = try container.decodeIfPresent(Int64.self, forKey: "threadId")
        self.chatTitle = try container.decode(String.self, forKey: "chatTitle")
        self.preview = try container.decode(String.self, forKey: "preview")
        self.text = try container.decode(String.self, forKey: "text")
        self.color = WeckNoteColor(rawValue: try container.decode(Int32.self, forKey: "color")) ?? .none
        self.reminderTimestamp = try container.decodeIfPresent(Int32.self, forKey: "reminderTimestamp")
        self.updatedAt = try container.decode(Int32.self, forKey: "updatedAt")
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode(self.messageId.peerId.toInt64(), forKey: "peerId")
        try container.encode(self.messageId.namespace, forKey: "namespace")
        try container.encode(self.messageId.id, forKey: "id")
        try container.encodeIfPresent(self.threadId, forKey: "threadId")
        try container.encode(self.chatTitle, forKey: "chatTitle")
        try container.encode(self.preview, forKey: "preview")
        try container.encode(self.text, forKey: "text")
        try container.encode(self.color.rawValue, forKey: "color")
        try container.encodeIfPresent(self.reminderTimestamp, forKey: "reminderTimestamp")
        try container.encode(self.updatedAt, forKey: "updatedAt")
    }
}

private struct WeckMessageNotes: Codable, Equatable {
    var notes: [WeckMessageNote]

    init(notes: [WeckMessageNote]) {
        self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        self.notes = try container.decode([WeckMessageNote].self, forKey: "notes")
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode(self.notes, forKey: "notes")
    }
}

private let weckMessageNotesPreferencesKey: ValueBoxKey = {
    let key = ValueBoxKey(length: 4)
    key.setInt32(0, value: 900002)
    return key
}()

public extension TelegramEngine.Preferences {
    static let weckMaxNoteCount: Int = 500
    /// iOS keeps 64 pending notifications for the whole app.
    static let weckMaxReminderCount: Int = 24

    /// Latest changed first.
    func weckMessageNotes() -> Signal<[WeckMessageNote], NoError> {
        return weckMessageNotesSignal(postbox: self.weckPostbox)
    }

    /// `f` gets the message's note, nil if there is none; leaving it nil deletes the note.
    func updateWeckMessageNote(messageId: EngineMessage.Id, _ f: @escaping (inout WeckMessageNote?) -> Void) -> Signal<Never, NoError> {
        return self.update(id: weckMessageNotesPreferencesKey, { entry in
            var notes = entry?.get(WeckMessageNotes.self)?.notes ?? []
            var note = notes.first(where: { $0.messageId == messageId })
            f(&note)
            notes.removeAll(where: { $0.messageId == messageId })
            if var note {
                note.updatedAt = Int32(Date().timeIntervalSince1970)
                notes.insert(note, at: 0)
            }
            return PreferencesEntry(WeckMessageNotes(notes: notes))
        })
    }
}

private func weckMessageNotesSignal(postbox: Postbox) -> Signal<[WeckMessageNote], NoError> {
    return postbox.preferencesView(keys: [weckMessageNotesPreferencesKey])
    |> map { view -> [WeckMessageNote] in
        return view.values[weckMessageNotesPreferencesKey]?.get(WeckMessageNotes.self)?.notes ?? []
    }
    |> distinctUntilChanged
}

import Foundation
import Postbox
import SwiftSignalKit

/// The index of kept deleted messages by deletion time. Telegram's own tags are 0 and 1.
private let weckDeletedMessagesTag: UInt16 = 900

/// Marks a message that was deleted on the server and is kept on this device.
public class WeckDeletedMessageAttribute: MessageAttribute {
    /// When this device learned of the deletion.
    public let timestamp: Int32

    public var automaticTimestampBasedAttribute: (UInt16, Int32)? {
        return (weckDeletedMessagesTag, self.timestamp)
    }

    public init(timestamp: Int32) {
        self.timestamp = timestamp
    }

    required public init(decoder: PostboxDecoder) {
        self.timestamp = decoder.decodeInt32ForKey("t", orElse: 0)
    }

    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt32(self.timestamp, forKey: "t")
    }
}

/// A message as it was before an edit.
public struct WeckMessageVersion: PostboxCoding, Equatable {
    /// When this version was sent, or when an edit made it.
    public let timestamp: Int32
    public let text: String
    /// The edit replaced the photo, video or file of this version.
    public let isMediaReplaced: Bool

    public init(timestamp: Int32, text: String, isMediaReplaced: Bool) {
        self.timestamp = timestamp
        self.text = text
        self.isMediaReplaced = isMediaReplaced
    }

    public init(decoder: PostboxDecoder) {
        self.timestamp = decoder.decodeInt32ForKey("t", orElse: 0)
        self.text = decoder.decodeStringForKey("x", orElse: "")
        self.isMediaReplaced = decoder.decodeInt32ForKey("m", orElse: 0) != 0
    }

    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt32(self.timestamp, forKey: "t")
        encoder.encodeString(self.text, forKey: "x")
        encoder.encodeInt32(self.isMediaReplaced ? 1 : 0, forKey: "m")
    }
}

/// The versions a message had before its edits, oldest first.
public class WeckEditHistoryMessageAttribute: MessageAttribute {
    /// The versions are stored in the message, and some bots edit one message many times.
    static let maxVersionCount: Int = 20

    public let versions: [WeckMessageVersion]

    public init(versions: [WeckMessageVersion]) {
        self.versions = versions
    }

    required public init(decoder: PostboxDecoder) {
        self.versions = decoder.decodeObjectArrayWithDecoderForKey("v")
    }

    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeObjectArray(self.versions, forKey: "v")
    }
}

/// The server's copy of a message carries none of Weckgram's attributes: called for every update of a stored message.
func weckMergeMessageAttributes(previous: [MessageAttribute], updated: inout [MessageAttribute]) {
    for attribute in previous {
        if attribute is WeckDeletedMessageAttribute {
            if !updated.contains(where: { $0 is WeckDeletedMessageAttribute }) {
                updated.append(attribute)
            }
        } else if attribute is WeckEditHistoryMessageAttribute {
            if !updated.contains(where: { $0 is WeckEditHistoryMessageAttribute }) {
                updated.append(attribute)
            }
        }
    }
}

func weckSettings(transaction: Transaction) -> WeckSettings {
    return transaction.getPreferencesEntry(key: weckSettingsPreferencesKey)?.get(WeckSettings.self) ?? WeckSettings.defaultSettings
}

private func weckCanKeep(_ message: Message) -> Bool {
    if message.id.namespace != Namespaces.Message.Cloud || message.id.peerId.namespace == Namespaces.Peer.SecretChat {
        return false
    }
    // Messages with a timer are meant to disappear.
    if message.attributes.contains(where: { $0 is AutoremoveTimeoutMessageAttribute || $0 is AutoclearTimeoutMessageAttribute }) {
        return false
    }
    return !message.media.contains(where: { $0 is TelegramMediaAction || $0 is TelegramMediaExpiredContent })
}

private func weckKeepsDeletedMessages(transaction: Transaction, settings: WeckSettings, peerId: PeerId) -> Bool {
    switch peerId.namespace {
    case Namespaces.Peer.CloudUser:
        return settings.keepDeletedMessages
    case Namespaces.Peer.CloudGroup:
        return settings.keepDeletedMessagesInGroups
    case Namespaces.Peer.CloudChannel:
        guard let channel = transaction.getPeer(peerId) as? TelegramChannel else {
            return false
        }
        if case .broadcast = channel.info {
            return settings.keepDeletedMessagesInChannels
        } else {
            return settings.keepDeletedMessagesInGroups
        }
    default:
        return false
    }
}

/// Takes ids of messages that the server no longer has. Marks the ones the user wants to keep
/// and returns the others, which the caller deletes. Not for deletions the user makes on this device.
func weckMessageIdsToDelete(transaction: Transaction, ids: [MessageId]) -> [MessageId] {
    if ids.isEmpty {
        return ids
    }
    let settings = weckSettings(transaction: transaction)
    var keepsByPeer: [PeerId: Bool] = [:]

    return ids.filter { id in
        guard let message = transaction.getMessage(id) else {
            return true
        }
        // Kept before: it stays until its time is over, also when the setting is off by now.
        if message.attributes.contains(where: { $0 is WeckDeletedMessageAttribute }) {
            return false
        }
        let keeps: Bool
        if let value = keepsByPeer[id.peerId] {
            keeps = value
        } else {
            keeps = weckKeepsDeletedMessages(transaction: transaction, settings: settings, peerId: id.peerId)
            keepsByPeer[id.peerId] = keeps
        }
        if !keeps || !weckCanKeep(message) {
            return true
        }
        transaction.updateMessage(id, update: { currentMessage in
            var storeForwardInfo: StoreMessageForwardInfo?
            if let forwardInfo = currentMessage.forwardInfo {
                storeForwardInfo = StoreMessageForwardInfo(authorId: forwardInfo.author?.id, sourceId: forwardInfo.source?.id, sourceMessageId: forwardInfo.sourceMessageId, date: forwardInfo.date, authorSignature: forwardInfo.authorSignature, psaType: forwardInfo.psaType, flags: forwardInfo.flags)
            }
            var attributes = currentMessage.attributes
            attributes.append(WeckDeletedMessageAttribute(timestamp: Int32(Date().timeIntervalSince1970)))
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: attributes, media: currentMessage.media))
        })
        return false
    }
}

/// `weckMessageIdsToDelete` for private chats and basic groups, whose deletions come without the chat.
func weckGlobalMessageIdsToDelete(transaction: Transaction, ids: [Int32]) -> [Int32] {
    let storedIds = transaction.messageIdsForGlobalIds(ids)
    let keptIds = Set(storedIds).subtracting(weckMessageIdsToDelete(transaction: transaction, ids: storedIds))
    if keptIds.isEmpty {
        return ids
    }
    let keptGlobalIds = Set(keptIds.map { $0.id })
    return ids.filter { !keptGlobalIds.contains($0) }
}

private func weckReplaceableMediaIds(_ media: [Media]) -> [MediaId] {
    return media.compactMap { media -> MediaId? in
        if media is TelegramMediaImage || media is TelegramMediaFile {
            return media.id
        } else {
            return nil
        }
    }
}

/// `updated`, the edited copy of `previous`, with `previous` added to its history.
func weckRecordingEdit(transaction: Transaction, previous: Message, updated: StoreMessage) -> StoreMessage {
    let isMediaReplaced = weckReplaceableMediaIds(previous.media) != weckReplaceableMediaIds(updated.media)
    if previous.text == updated.text && !isMediaReplaced {
        return updated
    }
    if !weckCanKeep(previous) || !weckSettings(transaction: transaction).keepEditHistory {
        return updated
    }

    var timestamp = previous.timestamp
    var versions: [WeckMessageVersion] = []
    for attribute in previous.attributes {
        if let attribute = attribute as? EditedMessageAttribute {
            timestamp = attribute.date
        } else if let attribute = attribute as? WeckEditHistoryMessageAttribute {
            versions = attribute.versions
        }
    }
    versions.append(WeckMessageVersion(timestamp: timestamp, text: previous.text, isMediaReplaced: isMediaReplaced))
    if versions.count > WeckEditHistoryMessageAttribute.maxVersionCount {
        // The first version, as it was sent, always stays.
        versions.remove(at: 1)
    }

    var attributes = updated.attributes
    attributes.removeAll(where: { $0 is WeckEditHistoryMessageAttribute })
    attributes.append(WeckEditHistoryMessageAttribute(versions: versions))
    return updated.withUpdatedAttributes(attributes)
}

/// Deletes the kept messages whose deletion was noticed at `maxTimestamp` or earlier.
private func weckDeleteKeptMessagesByTime(postbox: Postbox, maxTimestamp: Int32) -> Signal<Never, NoError> {
    let batchSize = 200
    return postbox.transaction { transaction -> Bool in
        let ids = transaction.weckTimestampBasedMessageIds(tag: weckDeletedMessagesTag, maxTimestamp: maxTimestamp, limit: batchSize)
        let storedIds = ids.filter { transaction.messageExists(id: $0) }
        if !storedIds.isEmpty {
            deleteStoredMessagesAsReceivedDeletion(transaction: transaction, mediaBox: postbox.mediaBox, ids: storedIds)
        }
        for id in ids {
            transaction.clearTimestampBasedAttribute(id: id, tag: weckDeletedMessagesTag)
        }
        return ids.count == batchSize
    }
    |> mapToSignal { hasMore -> Signal<Never, NoError> in
        if hasMore {
            return weckDeleteKeptMessagesByTime(postbox: postbox, maxTimestamp: maxTimestamp)
        } else {
            return .complete()
        }
    }
}

/// Deletes kept messages older than the user's limit: at the start, when the limit changes and every six hours.
func weckManagedKeptMessagesCleanup(postbox: Postbox) -> Signal<Never, NoError> {
    return weckSettingsSignal(postbox: postbox)
    |> map { settings -> Int32 in
        return settings.keptMessagesDays
    }
    |> distinctUntilChanged
    |> mapToSignal { days -> Signal<Signal<Never, NoError>, NoError> in
        if days <= 0 {
            return .single(.complete())
        }
        let cleanup: Signal<Never, NoError> = Signal<Never, NoError> { subscriber in
            let maxTimestamp = Int32(Date().timeIntervalSince1970) - days * 24 * 60 * 60
            return weckDeleteKeptMessagesByTime(postbox: postbox, maxTimestamp: maxTimestamp).start(completed: {
                subscriber.putCompletion()
            })
        }
        let pause: Signal<Never, NoError> = Signal<Never, NoError>.complete()
        |> suspendAwareDelay(6.0 * 60.0 * 60.0, queue: Queue.concurrentDefaultQueue())
        return .single(cleanup |> then(pause) |> restart)
    }
    |> switchToLatest
}

public extension TelegramEngine.Preferences {
    /// Deletes every kept message of the account from this device.
    func weckDeleteAllKeptMessages() -> Signal<Never, NoError> {
        return weckDeleteKeptMessagesByTime(postbox: self.weckPostbox, maxTimestamp: Int32.max)
    }

    /// Deletes messages the server no longer has from this device only.
    func weckDeleteKeptMessages(ids: [EngineMessage.Id]) -> Signal<Never, NoError> {
        let postbox = self.weckPostbox
        return postbox.transaction { transaction -> Void in
            let keptIds = ids.filter { id in
                return transaction.getMessage(id)?.attributes.contains(where: { $0 is WeckDeletedMessageAttribute }) ?? false
            }
            if !keptIds.isEmpty {
                deleteStoredMessagesAsReceivedDeletion(transaction: transaction, mediaBox: postbox.mediaBox, ids: keptIds)
            }
        }
        |> ignoreValues
    }
}

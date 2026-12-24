import Foundation
import TelegramCore

/// The archive row names its chats and shows the latest message: leaves the hidden chats out of both.
func weckGroupItems(_ groupItems: [EngineChatList.GroupItem], without hiddenPeerIds: Set<EnginePeer.Id>) -> [EngineChatList.GroupItem] {
    if hiddenPeerIds.isEmpty {
        return groupItems
    }
    return groupItems.compactMap { groupItem -> EngineChatList.GroupItem? in
        let items = groupItem.items.filter { !hiddenPeerIds.contains($0.peer.peerId) }
        if items.isEmpty && !groupItem.items.isEmpty {
            return nil
        }
        var topMessage = groupItem.topMessage
        if let message = topMessage, hiddenPeerIds.contains(message.id.peerId) {
            topMessage = nil
        }
        return EngineChatList.GroupItem(id: groupItem.id, topMessage: topMessage, items: items, unreadCount: groupItem.unreadCount)
    }
}

func weckSearchEntries(_ entries: [ChatListSearchEntry], without hiddenPeerIds: Set<EnginePeer.Id>) -> [ChatListSearchEntry] {
    if hiddenPeerIds.isEmpty {
        return entries
    }
    return entries.filter { entry in
        switch entry {
        case let .recentlySearchedPeer(peer, _, _, _, _, _, _, _, _, _, _):
            return !hiddenPeerIds.contains(peer.id)
        case let .localPeer(peer, _, _, _, _, _, _, _, _, _, _, _, _):
            return !hiddenPeerIds.contains(peer.id)
        case let .globalPeer(peer, _, _, _, _, _, _, _, _, _, _):
            return !hiddenPeerIds.contains(peer.peer.id)
        case let .message(message, _, _, _, _, _, _, _, _, _, _, _, _, _, _):
            return !hiddenPeerIds.contains(message.id.peerId)
        default:
            return true
        }
    }
}

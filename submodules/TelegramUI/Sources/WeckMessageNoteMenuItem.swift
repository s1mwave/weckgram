import Foundation
import UIKit
import SwiftSignalKit
import Display
import ContextUI
import AccountContext
import TelegramCore
import TelegramPresentationData
import LocalizedPeerData
import SettingsUI
import AppBundle
import ChatControllerInteraction

/// Nil where a note makes no sense: messages that are not on the server and secret or self-destructing ones.
func weckMessageNoteMenuItem(context: AccountContext, message: EngineRawMessage, controllerInteraction: ChatControllerInteraction) -> ContextMenuItem? {
    if !WeckRuntimeSettings.shared.settings(accountPeerId: context.account.peerId).messageNotesEnabled {
        return nil
    }
    if message.id.namespace != Namespaces.Message.Cloud || message.id.peerId.namespace == Namespaces.Peer.SecretChat {
        return nil
    }
    if message.attributes.contains(where: { $0 is AutoremoveTimeoutMessageAttribute || $0 is AutoclearTimeoutMessageAttribute }) {
        return nil
    }

    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let isRussian = presentationData.strings.baseLanguageCode == "ru"

    return .action(ContextMenuActionItem(text: isRussian ? "Заметка и напоминание" : "Note and Reminder", icon: { theme in
        return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Pencil"), color: theme.actionSheet.primaryTextColor)
    }, action: { _, f in
        f(.default)

        let chatTitle: String
        if message.id.peerId == context.account.peerId {
            chatTitle = presentationData.strings.DialogList_SavedMessages
        } else {
            chatTitle = message.peers[message.id.peerId].flatMap { EnginePeer($0).displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) } ?? ""
        }
        weckPresentMessageNoteActions(context: context, messageId: message.id, threadId: message.threadId, chatTitle: chatTitle, messageText: message.text, openMessage: nil, present: { controller, arguments in
            controllerInteraction.presentController(controller, arguments)
        })
    }))
}

import Foundation
import UIKit
import SwiftSignalKit
import Display
import ContextUI
import AccountContext
import TelegramCore
import TelegramPresentationData
import SettingsUI
import AppBundle
import ChatControllerInteraction

/// "Edit History" for a message with earlier versions, "Erase" for one kept after its deletion.
func weckKeptMessageMenuItems(context: AccountContext, message: EngineRawMessage, controllerInteraction: ChatControllerInteraction) -> [ContextMenuItem] {
    let isRussian = context.sharedContext.currentPresentationData.with({ $0 }).strings.baseLanguageCode == "ru"

    var versions: [WeckMessageVersion] = []
    var isDeleted = false
    var timestamp = message.timestamp
    for attribute in message.attributes {
        if let attribute = attribute as? WeckEditHistoryMessageAttribute {
            versions = attribute.versions
        } else if attribute is WeckDeletedMessageAttribute {
            isDeleted = true
        } else if let attribute = attribute as? EditedMessageAttribute {
            timestamp = attribute.date
        }
    }

    var items: [ContextMenuItem] = []
    if !versions.isEmpty {
        let text = message.text
        let currentTimestamp = timestamp
        let currentVersions = versions
        items.append(.action(ContextMenuActionItem(text: isRussian ? "История правок" : "Edit History", icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Time"), color: theme.actionSheet.primaryTextColor)
        }, action: { _, f in
            f(.default)
            controllerInteraction.navigationController()?.pushViewController(weckEditHistoryController(context: context, versions: currentVersions, currentText: text, currentTimestamp: currentTimestamp))
        })))
    }
    if isDeleted {
        let messageId = message.id
        items.append(.action(ContextMenuActionItem(text: isRussian ? "Стереть с устройства" : "Erase from This Device", textColor: .destructive, icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Delete"), color: theme.actionSheet.destructiveActionTextColor)
        }, action: { _, f in
            f(.default)
            let _ = context.engine.preferences.weckDeleteKeptMessages(ids: [messageId]).startStandalone()
        })))
    }
    return items
}

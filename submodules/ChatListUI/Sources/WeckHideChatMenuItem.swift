import Foundation
import UIKit
import SwiftSignalKit
import Display
import ContextUI
import AccountContext
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import AppBundle

func weckHideChatMenuItem(context: AccountContext, peerId: EnginePeer.Id, present: @escaping (ViewController) -> Void) -> ContextMenuItem {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let isRussian = presentationData.strings.baseLanguageCode == "ru"
    let accountPeerId = context.account.peerId
    let isHidden = WeckRuntimeSettings.shared.settings(accountPeerId: accountPeerId).hiddenPeerIds.contains(peerId)

    let title: String
    if isHidden {
        title = isRussian ? "Больше не скрывать" : "Stop Hiding"
    } else {
        title = isRussian ? "Скрыть чат" : "Hide Chat"
    }
    return .action(ContextMenuActionItem(text: title, icon: { theme in
        return generateTintedImage(image: UIImage(bundleImageName: isHidden ? "Chat/Context Menu/Eye" : "Chat/Context Menu/EyeLocked"), color: theme.contextMenu.primaryColor)
    }, action: { _, f in
        f(.default)

        if !isHidden && !WeckHiddenChats.shared.hasWord(accountPeerId: accountPeerId) {
            present(textAlertController(context: context, title: nil, text: isRussian ? "Сначала задайте секретное слово: Настройки → Weckgram → Скрытые чаты. Без него скрытый чат не вернуть на экран." : "Set a secret word first: Settings → Weckgram → Hidden Chats. A hidden chat cannot be shown without it.", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
            return
        }
        let _ = context.engine.preferences.updateWeckSettings({ settings in
            if isHidden {
                settings.hiddenPeerIds.remove(peerId)
            } else {
                settings.hiddenPeerIds.insert(peerId)
            }
        }).startStandalone()
    }))
}

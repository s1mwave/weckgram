import Foundation
import UIKit
import Display
import TelegramCore

extension AuthorizedApplicationContext {
    /// Hides the hidden chats again and leaves one that is open.
    func weckHideChatsAgain() {
        WeckHiddenChats.shared.setIsUnlocked(false)

        let hiddenPeerIds = WeckHiddenChats.shared.currentlyHiddenPeerIds(accountPeerId: self.context.account.peerId)
        if hiddenPeerIds.isEmpty {
            return
        }
        let showsHiddenChat = self.rootController.viewControllers.contains(where: { controller in
            if let peerId = (controller as? ChatControllerImpl)?.chatLocation.peerId {
                return hiddenPeerIds.contains(peerId)
            }
            return false
        })
        if showsHiddenChat {
            self.rootController.popToRoot(animated: false)
        }
    }
}

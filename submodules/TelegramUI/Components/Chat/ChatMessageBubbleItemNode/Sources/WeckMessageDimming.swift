import Foundation
import UIKit
import TelegramCore
import AccountContext
import ChatMessageItem

/// Dims other people's messages that the user's keyword filter matches.
func weckMessageAlpha(item: ChatMessageItem) -> CGFloat {
    let accountPeerId = item.context.account.peerId
    let settings = WeckRuntimeSettings.shared.settings(accountPeerId: accountPeerId)
    if !settings.keywordFilterEnabled || settings.keywordRules.isEmpty {
        return 1.0
    }
    for (message, _) in item.content {
        if message.effectivelyIncoming(accountPeerId) && settings.keywordFilterMatches(message.text) {
            return 0.25
        }
    }
    return 1.0
}

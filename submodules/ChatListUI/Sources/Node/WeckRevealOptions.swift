import Foundation
import ItemListUI
import TelegramCore

/// A row's swipe actions without the ones turned off in Weckgram's settings.
func weckVisibleRevealOptions(_ options: [ItemListRevealOption], settings: WeckSettings) -> [ItemListRevealOption] {
    return options.filter { option in
        guard let key = RevealOptionKey(rawValue: option.key) else {
            return true
        }
        switch key {
        case .delete:
            return !settings.disableDeleteSwipe
        case .archive, .unarchive:
            return !settings.disableArchiveSwipe
        case .mute, .unmute:
            return !settings.disableMuteSwipe
        case .pin, .unpin:
            return !settings.disablePinSwipe
        case .toggleMarkedUnread:
            return !settings.disableReadSwipe
        case .group, .ungroup, .hide, .unhide, .hidePsa, .open, .close, .edit:
            return true
        }
    }
}

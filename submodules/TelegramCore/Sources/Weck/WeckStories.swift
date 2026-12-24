import Foundation
import SwiftSignalKit

public extension TelegramEngine.Messages {
    /// `storySubscriptions` for the chat list's strip: empty while stories are hidden in Weckgram's settings.
    func weckVisibleStorySubscriptions(isHidden: Bool) -> Signal<EngineStorySubscriptions, NoError> {
        let hideStories = weckSettingsSignal(postbox: self.account.postbox)
        |> map { settings -> Bool in
            return settings.hideStories
        }
        |> distinctUntilChanged
        let subscriptions = self.storySubscriptions(isHidden: isHidden)
        return hideStories
        |> mapToSignal { hideStories -> Signal<EngineStorySubscriptions, NoError> in
            if hideStories {
                return .single(EngineStorySubscriptions(accountItem: nil, items: [], hasMoreToken: nil))
            }
            return subscriptions
        }
    }
}

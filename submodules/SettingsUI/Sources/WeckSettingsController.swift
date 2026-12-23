import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext

private final class WeckSettingsArguments {
    let update: (@escaping (inout WeckSettings) -> Void) -> Void

    init(update: @escaping (@escaping (inout WeckSettings) -> Void) -> Void) {
        self.update = update
    }
}

private struct WeckStrings {
    let isRussian: Bool

    var messagesHeader: String { return self.isRussian ? "СООБЩЕНИЯ" : "MESSAGES" }
    var seconds: String { return self.isRussian ? "Секунды во времени" : "Seconds in Message Time" }
    var secondsFooter: String { return self.isRussian ? "Открытый чат обновится после повторного входа." : "Reopen a chat to see the change." }
    var profilesHeader: String { return self.isRussian ? "ПРОФИЛИ" : "PROFILES" }
    var peerIds: String { return self.isRussian ? "Показывать ID" : "Show IDs" }
    var peerIdsFooter: String { return self.isRussian ? "ID пользователей, групп и каналов в профиле. Нажмите на ID, чтобы скопировать." : "IDs of users, groups and channels in their profiles. Tap an ID to copy it." }
}

private enum WeckSettingsSection: Int32 {
    case messages
    case profiles
}

private enum WeckSettingsEntry: ItemListNodeEntry {
    case messagesHeader(String)
    case seconds(String, Bool)
    case secondsFooter(String)
    case profilesHeader(String)
    case peerIds(String, Bool)
    case peerIdsFooter(String)

    var section: ItemListSectionId {
        switch self {
        case .messagesHeader, .seconds, .secondsFooter:
            return WeckSettingsSection.messages.rawValue
        case .profilesHeader, .peerIds, .peerIdsFooter:
            return WeckSettingsSection.profiles.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .messagesHeader:
            return 0
        case .seconds:
            return 1
        case .secondsFooter:
            return 2
        case .profilesHeader:
            return 3
        case .peerIds:
            return 4
        case .peerIdsFooter:
            return 5
        }
    }

    static func <(lhs: WeckSettingsEntry, rhs: WeckSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! WeckSettingsArguments
        switch self {
        case let .messagesHeader(text), let .profilesHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .secondsFooter(text), let .peerIdsFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .seconds(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.update { $0.showMessageSeconds = value }
            })
        case let .peerIds(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.update { $0.showPeerIds = value }
            })
        }
    }
}

private func weckSettingsEntries(settings: WeckSettings, strings: WeckStrings) -> [WeckSettingsEntry] {
    return [
        .messagesHeader(strings.messagesHeader),
        .seconds(strings.seconds, settings.showMessageSeconds),
        .secondsFooter(strings.secondsFooter),
        .profilesHeader(strings.profilesHeader),
        .peerIds(strings.peerIds, settings.showPeerIds),
        .peerIdsFooter(strings.peerIdsFooter)
    ]
}

public func weckSettingsController(context: AccountContext) -> ViewController {
    let arguments = WeckSettingsArguments(update: { f in
        let _ = context.engine.preferences.updateWeckSettings(f).startStandalone()
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        context.engine.preferences.weckSettings()
    )
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = WeckStrings(isRussian: presentationData.strings.baseLanguageCode == "ru")
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Weckgram"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: weckSettingsEntries(settings: settings, strings: strings), style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}

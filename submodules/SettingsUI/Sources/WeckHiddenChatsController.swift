import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import LocalizedPeerData
import ItemListUI
import PresentationDataUtils
import AccountContext
import PromptUI

private final class WeckHiddenChatsArguments {
    let setWord: () -> Void
    let hideAgain: () -> Void
    let open: (EnginePeer.Id, String) -> Void

    init(setWord: @escaping () -> Void, hideAgain: @escaping () -> Void, open: @escaping (EnginePeer.Id, String) -> Void) {
        self.setWord = setWord
        self.hideAgain = hideAgain
        self.open = open
    }
}

private enum WeckHiddenChatsEntry: ItemListNodeEntry {
    case setWord(String)
    case setWordFooter(String)
    case hideAgain(String)
    case chat(index: Int32, peerId: EnginePeer.Id, title: String)

    var section: ItemListSectionId {
        switch self {
        case .setWord, .setWordFooter:
            return 0
        case .hideAgain, .chat:
            return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .setWord:
            return 0
        case .setWordFooter:
            return 1
        case .hideAgain:
            return 2
        case let .chat(index, _, _):
            return 3 + index
        }
    }

    static func <(lhs: WeckHiddenChatsEntry, rhs: WeckHiddenChatsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! WeckHiddenChatsArguments
        switch self {
        case let .setWord(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.setWord()
            })
        case let .setWordFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .hideAgain(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.hideAgain()
            })
        case let .chat(_, peerId, title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.open(peerId, title)
            })
        }
    }
}

func weckHiddenChatsController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    let hasWord = ValuePromise<Bool>(WeckHiddenChats.shared.hasWord(accountPeerId: accountPeerId), ignoreRepeated: true)
    let isUnlocked = context.engine.preferences.weckHiddenChatsAreShown()

    var presentImpl: ((ViewController, Any?) -> Void)?

    let showAlert: (String) -> Void = { text in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentImpl?(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), nil)
    }

    let arguments = WeckHiddenChatsArguments(setWord: {
        let isRussian = context.sharedContext.currentPresentationData.with({ $0 }).strings.baseLanguageCode == "ru"
        // Otherwise anyone holding the phone could replace the word and see the chats.
        if WeckHiddenChats.shared.hasWord(accountPeerId: accountPeerId) && !WeckHiddenChats.shared.currentlyHiddenPeerIds(accountPeerId: accountPeerId).isEmpty {
            showAlert(isRussian ? "Сначала покажите скрытые чаты: наберите нынешнее слово в поиске по чатам." : "Show the hidden chats first: type the current word in the chat search.")
            return
        }
        presentImpl?(promptController(context: context, text: isRussian ? "Секретное слово" : "Secret Word", titleFont: .bold, subtitle: isRussian ? "Не короче \(WeckHiddenChats.minimumWordLength) символов. Восстановить его нельзя." : "At least \(WeckHiddenChats.minimumWordLength) characters. It cannot be recovered.", value: nil, characterLimit: 64, apply: { value in
            guard let value else {
                return
            }
            if value.trimmingCharacters(in: .whitespacesAndNewlines).count < WeckHiddenChats.minimumWordLength {
                Queue.mainQueue().after(0.3, {
                    showAlert(isRussian ? "Слово слишком короткое, оно не сохранено." : "The word is too short and was not saved.")
                })
            } else if WeckHiddenChats.shared.setWord(value, accountPeerId: accountPeerId) {
                hasWord.set(true)
            } else {
                hasWord.set(WeckHiddenChats.shared.hasWord(accountPeerId: accountPeerId))
                Queue.mainQueue().after(0.3, {
                    showAlert(isRussian ? "Не удалось сохранить слово на этом устройстве." : "The word could not be saved on this device.")
                })
            }
        }), nil)
    }, hideAgain: {
        WeckHiddenChats.shared.setIsUnlocked(false)
    }, open: { peerId, title in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let isRussian = presentationData.strings.baseLanguageCode == "ru"
        let actionSheet = ActionSheetController(presentationData: presentationData)
        let dismiss: () -> Void = { [weak actionSheet] in
            actionSheet?.dismissAnimated()
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: title, parseMarkdown: false),
                ActionSheetButtonItem(title: isRussian ? "Больше не скрывать" : "Stop Hiding", action: {
                    dismiss()
                    let _ = context.engine.preferences.updateWeckSettings({ settings in
                        settings.hiddenPeerIds.remove(peerId)
                    }).startStandalone()
                })
            ]),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, font: .bold, action: {
                    dismiss()
                })
            ])
        ])
        presentImpl?(actionSheet, ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
    })

    let hiddenPeers: Signal<[EnginePeer], NoError> = context.engine.preferences.weckSettings()
    |> map { settings -> Set<EnginePeer.Id> in
        return settings.hiddenPeerIds
    }
    |> distinctUntilChanged
    |> mapToSignal { peerIds -> Signal<[EnginePeer], NoError> in
        return context.engine.data.get(EngineDataMap(
            peerIds.sorted().map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:))
        ))
        |> map { peers -> [EnginePeer] in
            return peerIds.sorted().compactMap { peerId -> EnginePeer? in
                return peers[peerId].flatMap { $0 }
            }
        }
    }

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        hiddenPeers,
        isUnlocked,
        hasWord.get()
    )
    |> map { presentationData, hiddenPeers, isUnlocked, hasWord -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let isRussian = presentationData.strings.baseLanguageCode == "ru"

        var entries: [WeckHiddenChatsEntry] = []
        if hasWord {
            entries.append(.setWord(isRussian ? "Сменить секретное слово" : "Change Secret Word"))
        } else {
            entries.append(.setWord(isRussian ? "Задать секретное слово" : "Set Secret Word"))
        }
        entries.append(.setWordFooter(isRussian ? "1. Задайте слово.\n2. Удерживайте чат в списке и выберите «Скрыть чат».\n3. Чтобы увидеть скрытые чаты, наберите слово в поиске по чатам. Они спрячутся снова, когда вы свернёте приложение.\n\nНе берите пароль от другого сервиса: пока вы набираете слово, поиск отправляет введённое в Telegram.\n\nЧаты исчезают из списка, папок, поиска и меню «Поделиться», но не шифруются. Уведомления от них приходят как обычно, поэтому выключите их в самом чате. В счётчиках, контактах, звонках и историях эти люди остаются." : "1. Set the word.\n2. Hold a chat in the list and choose Hide Chat.\n3. To see hidden chats, type the word in the chat search. They hide again when you leave the app.\n\nDo not use a password from another service: while you type the word, search sends the text to Telegram.\n\nChats disappear from the list, folders, search and the share menu but are not encrypted. Their notifications still arrive, so mute them in the chat itself. These people stay in counters, contacts, calls and stories."))
        if isUnlocked {
            entries.append(.hideAgain(isRussian ? "Спрятать сейчас" : "Hide Now"))
            for peer in hiddenPeers {
                entries.append(.chat(index: Int32(entries.count), peerId: peer.id, title: peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)))
            }
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(isRussian ? "Скрытые чаты" : "Hidden Chats"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] c, arguments in
        controller?.present(c, in: .window(.root), with: arguments)
    }
    return controller
}

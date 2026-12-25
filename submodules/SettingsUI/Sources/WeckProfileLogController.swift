import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import LocalizedPeerData
import PhoneNumberFormat
import TextFormat
import ItemListUI
import PresentationDataUtils
import AccountContext

private final class WeckProfileLogArguments {
    let update: (@escaping (inout WeckSettings) -> Void) -> Void
    let addPeer: () -> Void
    let openPeer: (EnginePeer.Id, String) -> Void
    let clear: () -> Void

    init(update: @escaping (@escaping (inout WeckSettings) -> Void) -> Void, addPeer: @escaping () -> Void, openPeer: @escaping (EnginePeer.Id, String) -> Void, clear: @escaping () -> Void) {
        self.update = update
        self.addPeer = addPeer
        self.openPeer = openPeer
        self.clear = clear
    }
}

private enum WeckProfileLogEntry: ItemListNodeEntry {
    case toggle(id: Int32, title: String, value: Bool, key: WritableKeyPath<WeckSettings, Bool>)
    case settingsFooter(id: Int32, text: String)
    case peersHeader(id: Int32, text: String)
    case addPeer(id: Int32, title: String)
    case peer(id: Int32, peerId: EnginePeer.Id, title: String)
    case changesHeader(id: Int32, text: String)
    case change(id: Int32, text: String)
    case changesFooter(id: Int32, text: String)
    case clear(id: Int32, title: String)

    var section: ItemListSectionId {
        switch self {
        case .toggle, .settingsFooter:
            return 0
        case .peersHeader, .addPeer, .peer:
            return 1
        case .changesHeader, .change, .changesFooter:
            return 2
        case .clear:
            return 3
        }
    }

    var stableId: Int32 {
        switch self {
        case let .toggle(id, _, _, _), let .settingsFooter(id, _), let .peersHeader(id, _), let .addPeer(id, _), let .peer(id, _, _), let .changesHeader(id, _), let .change(id, _), let .changesFooter(id, _), let .clear(id, _):
            return id
        }
    }

    static func <(lhs: WeckProfileLogEntry, rhs: WeckProfileLogEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! WeckProfileLogArguments
        switch self {
        case let .toggle(_, title, value, key):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.update { settings in
                    settings[keyPath: key] = value
                }
            })
        case let .settingsFooter(_, text), let .changesFooter(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .peersHeader(_, text), let .changesHeader(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .addPeer(_, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.addPeer()
            })
        case let .peer(_, peerId, title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openPeer(peerId, title)
            })
        case let .change(_, text):
            let enabledEntityTypes: EnabledEntityTypes = []
            return ItemListMultilineTextItem(presentationData: presentationData, text: text, enabledEntityTypes: enabledEntityTypes, sectionId: self.section, style: .blocks, longTapAction: {
                UIPasteboard.general.string = text
            })
        case let .clear(_, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.clear()
            })
        }
    }
}

private func weckProfileChangeText(_ change: WeckProfileChange, presentationData: PresentationData, isRussian: Bool) -> String {
    let date = stringForMediumDate(timestamp: change.timestamp, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat)
    let header = "\(change.title), \(date)"

    func value(_ value: String) -> String {
        if value.isEmpty {
            return isRussian ? "нет" : "none"
        }
        switch change.kind {
        case .username:
            return "@\(value)"
        case .phone:
            return formatPhoneNumber(value)
        case .name, .about, .photo:
            return value
        }
    }

    let title: String
    switch change.kind {
    case .photo:
        let text: String
        if change.newValue.isEmpty {
            text = isRussian ? "Фото убрано или скрыто" : "Photo removed or hidden"
        } else if change.oldValue.isEmpty {
            text = isRussian ? "Появилось фото" : "Photo added"
        } else {
            text = isRussian ? "Новое фото" : "New photo"
        }
        return "\(header)\n\(text)"
    case .name:
        title = isRussian ? "Имя" : "Name"
    case .username:
        title = isRussian ? "Имя пользователя" : "Username"
    case .about:
        title = isRussian ? "О себе" : "Bio"
    case .phone:
        title = isRussian ? "Телефон" : "Phone"
    }
    return "\(header)\n\(title): \(value(change.oldValue)) → \(value(change.newValue))"
}

func weckProfileLogController(context: AccountContext) -> ViewController {
    var presentImpl: ((ViewController, Any?) -> Void)?
    var pushImpl: ((ViewController) -> Void)?

    let showSheet: (String, String, @escaping () -> Void) -> Void = { title, button, action in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let actionSheet = ActionSheetController(presentationData: presentationData)
        let dismiss: () -> Void = { [weak actionSheet] in
            actionSheet?.dismissAnimated()
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: title, parseMarkdown: false),
                ActionSheetButtonItem(title: button, color: .destructive, action: {
                    dismiss()
                    action()
                })
            ]),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, font: .bold, action: {
                    dismiss()
                })
            ])
        ])
        presentImpl?(actionSheet, ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
    }

    let arguments = WeckProfileLogArguments(update: { f in
        let _ = context.engine.preferences.updateWeckSettings(f).startStandalone()
    }, addPeer: {
        let isRussian = context.sharedContext.currentPresentationData.with({ $0 }).strings.baseLanguageCode == "ru"
        let filter: ChatListNodePeersFilter = [.onlyPrivateChats, .excludeSecretChats, .excludeSavedMessages, .excludeRecent, .doNotSearchMessages, .removeSearchHeader]
        let controller = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: filter, title: isRussian ? "Кого отслеживать" : "Whom to Follow"))
        controller.peerSelected = { [weak controller] peer, _ in
            let peerId = peer.id
            if peerId.namespace == Namespaces.Peer.CloudUser {
                let _ = context.engine.preferences.updateWeckSettings({ settings in
                    settings.profileLogPeerIds.insert(peerId)
                }).startStandalone()
            }
            controller?.dismiss()
        }
        pushImpl?(controller)
    }, openPeer: { peerId, title in
        let isRussian = context.sharedContext.currentPresentationData.with({ $0 }).strings.baseLanguageCode == "ru"
        showSheet(title, isRussian ? "Больше не отслеживать" : "Stop Following", {
            let _ = context.engine.preferences.updateWeckSettings({ settings in
                settings.profileLogPeerIds.remove(peerId)
            }).startStandalone()
        })
    }, clear: {
        let isRussian = context.sharedContext.currentPresentationData.with({ $0 }).strings.baseLanguageCode == "ru"
        showSheet(isRussian ? "Все записи журнала сотрутся с этого устройства. Вернуть их нельзя." : "The whole log will be erased from this device. It cannot be restored.", isRussian ? "Очистить журнал" : "Clear Log", {
            let _ = context.engine.preferences.clearWeckProfileChanges().startStandalone()
        })
    })

    let peers: Signal<[EnginePeer], NoError> = context.engine.preferences.weckSettings()
    |> map { settings -> Set<EnginePeer.Id> in
        return settings.profileLogPeerIds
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
        context.engine.preferences.weckSettings(),
        peers,
        context.engine.preferences.weckProfileChanges(),
        context.engine.preferences.weckHiddenPeerIds()
    )
    |> map { presentationData, settings, peers, changes, hiddenPeerIds -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let isRussian = presentationData.strings.baseLanguageCode == "ru"

        var entries: [WeckProfileLogEntry] = []
        func nextId() -> Int32 {
            return Int32(entries.count)
        }

        entries.append(.toggle(id: nextId(), title: isRussian ? "Вести журнал" : "Keep a Log", value: settings.profileLogEnabled, key: \.profileLogEnabled))
        if settings.profileLogEnabled {
            entries.append(.toggle(id: nextId(), title: isRussian ? "Все контакты" : "All Contacts", value: settings.profileLogAllContacts, key: \.profileLogAllContacts))
        }
        entries.append(.settingsFooter(id: nextId(), text: isRussian ? "Записываются изменения имени, имени пользователя, телефона, фото и раздела «О себе». Weckgram ничего не спрашивает у Telegram дополнительно: изменение попадёт в журнал, когда приложение получит свежий профиль. «О себе» обновляется, когда вы открываете профиль.\n\nУ контактов видно имя, которое записали вы. Сами фото не сохраняются. Журнал хранится только на этом устройстве." : "Records changes of the name, username, phone, photo and bio. Weckgram sends Telegram no extra requests: a change is logged when the app receives a fresh profile. The bio updates when you open the profile.\n\nFor contacts you see the name you gave them. The photos themselves are not kept. The log stays on this device."))

        if settings.profileLogEnabled {
            entries.append(.peersHeader(id: nextId(), text: isRussian ? "ОТДЕЛЬНЫЕ ЛЮДИ" : "SELECTED PEOPLE"))
            entries.append(.addPeer(id: nextId(), title: isRussian ? "Добавить человека" : "Add a Person"))
            for peer in peers {
                if hiddenPeerIds.contains(peer.id) {
                    continue
                }
                entries.append(.peer(id: nextId(), peerId: peer.id, title: peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)))
            }
        }

        entries.append(.changesHeader(id: nextId(), text: isRussian ? "ЖУРНАЛ" : "LOG"))
        let visibleChanges = changes.filter { !hiddenPeerIds.contains($0.peerId) }
        if visibleChanges.isEmpty {
            entries.append(.changesFooter(id: nextId(), text: isRussian ? "Изменений пока нет." : "No changes yet."))
        } else {
            for change in visibleChanges {
                entries.append(.change(id: nextId(), text: weckProfileChangeText(change, presentationData: presentationData, isRussian: isRussian)))
            }
            entries.append(.clear(id: nextId(), title: isRussian ? "Очистить журнал" : "Clear Log"))
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(isRussian ? "Журнал профилей" : "Profile Log"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] c, arguments in
        controller?.present(c, in: .window(.root), with: arguments)
    }
    pushImpl = { [weak controller] c in
        controller?.push(c)
    }
    return controller
}

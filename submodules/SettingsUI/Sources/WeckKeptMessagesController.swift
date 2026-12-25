import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import TextFormat
import ItemListUI
import PresentationDataUtils
import AccountContext

private final class WeckKeptMessagesArguments {
    let update: (@escaping (inout WeckSettings) -> Void) -> Void
    let selectPeriod: () -> Void
    let deleteAll: () -> Void

    init(update: @escaping (@escaping (inout WeckSettings) -> Void) -> Void, selectPeriod: @escaping () -> Void, deleteAll: @escaping () -> Void) {
        self.update = update
        self.selectPeriod = selectPeriod
        self.deleteAll = deleteAll
    }
}

/// `id` is the row's place in the list, which never changes.
private enum WeckKeptMessagesEntry: ItemListNodeEntry {
    case header(id: Int32, section: Int32, text: String)
    case toggle(id: Int32, section: Int32, title: String, value: Bool, key: WritableKeyPath<WeckSettings, Bool>)
    case period(id: Int32, section: Int32, title: String, label: String)
    case deleteAll(id: Int32, section: Int32, title: String)
    case footer(id: Int32, section: Int32, text: String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .toggle(_, section, _, _, _), let .period(_, section, _, _), let .deleteAll(_, section, _), let .footer(_, section, _):
            return section
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .toggle(id, _, _, _, _), let .period(id, _, _, _), let .deleteAll(id, _, _), let .footer(id, _, _):
            return id
        }
    }

    static func <(lhs: WeckKeptMessagesEntry, rhs: WeckKeptMessagesEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! WeckKeptMessagesArguments
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(_, _, title, value, key):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.update { settings in
                    settings[keyPath: key] = value
                }
            })
        case let .period(_, _, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.selectPeriod()
            })
        case let .deleteAll(_, _, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.deleteAll()
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func weckPeriodTitle(days: Int32, isRussian: Bool) -> String {
    switch days {
    case 7:
        return isRussian ? "7 дней" : "7 days"
    case 30:
        return isRussian ? "30 дней" : "30 days"
    case 90:
        return isRussian ? "90 дней" : "90 days"
    default:
        return isRussian ? "Всегда" : "Forever"
    }
}

func weckKeptMessagesController(context: AccountContext) -> ViewController {
    var presentImpl: ((ViewController, Any?) -> Void)?

    let showSheet: (String, [(title: String, isDestructive: Bool, action: () -> Void)]) -> Void = { title, buttons in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let actionSheet = ActionSheetController(presentationData: presentationData)
        let dismiss: () -> Void = { [weak actionSheet] in
            actionSheet?.dismissAnimated()
        }
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: title, parseMarkdown: false)]
        for button in buttons {
            items.append(ActionSheetButtonItem(title: button.title, color: button.isDestructive ? .destructive : .accent, action: {
                dismiss()
                button.action()
            }))
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, font: .bold, action: {
                    dismiss()
                })
            ])
        ])
        presentImpl?(actionSheet, ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
    }

    let arguments = WeckKeptMessagesArguments(update: { f in
        let _ = context.engine.preferences.updateWeckSettings(f).startStandalone()
    }, selectPeriod: {
        let isRussian = context.sharedContext.currentPresentationData.with({ $0 }).strings.baseLanguageCode == "ru"
        let periods: [Int32] = [7, 30, 90, 0]
        showSheet(isRussian ? "Более старые удалённые сообщения сразу сотрутся с этого устройства." : "Older deleted messages are erased from this device at once.", periods.map { days in
            return (title: weckPeriodTitle(days: days, isRussian: isRussian), isDestructive: false, action: {
                let _ = context.engine.preferences.updateWeckSettings({ settings in
                    settings.keptMessagesDays = days
                }).startStandalone()
            })
        })
    }, deleteAll: {
        let isRussian = context.sharedContext.currentPresentationData.with({ $0 }).strings.baseLanguageCode == "ru"
        showSheet(isRussian ? "Все сохранённые удалённые сообщения сотрутся с этого устройства. Вернуть их нельзя." : "All kept deleted messages will be erased from this device. They cannot be restored.", [
            (title: isRussian ? "Стереть всё" : "Erase All", isDestructive: true, action: {
                let _ = context.engine.preferences.weckDeleteAllKeptMessages().startStandalone()
            })
        ])
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        context.engine.preferences.weckSettings()
    )
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let isRussian = presentationData.strings.baseLanguageCode == "ru"

        let entries: [WeckKeptMessagesEntry] = [
            .header(id: 0, section: 0, text: isRussian ? "СОХРАНЯТЬ УДАЛЁННЫЕ СООБЩЕНИЯ" : "KEEP DELETED MESSAGES"),
            .toggle(id: 1, section: 0, title: isRussian ? "В личных чатах" : "In Private Chats", value: settings.keepDeletedMessages, key: \.keepDeletedMessages),
            .toggle(id: 2, section: 0, title: isRussian ? "В группах" : "In Groups", value: settings.keepDeletedMessagesInGroups, key: \.keepDeletedMessagesInGroups),
            .toggle(id: 3, section: 0, title: isRussian ? "В каналах" : "In Channels", value: settings.keepDeletedMessagesInChannels, key: \.keepDeletedMessagesInChannels),
            .footer(id: 4, section: 0, text: isRussian ? "Если собеседник удалит сообщение, оно останется у вас с пометкой «удалено». Сохраняются только сообщения, которые уже загрузились на это устройство. Фото и видео останутся, если вы успели их открыть или скачать.\n\nТо, что вы удаляете на этом устройстве, удаляется по-настоящему. Удалённое вами на другом устройстве здесь останется с пометкой. Секретные чаты и сообщения с таймером не сохраняются." : "If someone deletes a message, it stays here marked as deleted. Only messages already loaded on this device are kept. Photos and videos stay if you opened or downloaded them.\n\nWhat you delete on this device is really deleted. What you delete on another device stays here with the mark. Secret chats and messages with a timer are not kept."),
            .period(id: 5, section: 1, title: isRussian ? "Срок хранения" : "Keep For", label: weckPeriodTitle(days: settings.keptMessagesDays, isRussian: isRussian)),
            .deleteAll(id: 6, section: 1, title: isRussian ? "Стереть сохранённые" : "Erase Kept Messages"),
            .footer(id: 7, section: 1, text: isRussian ? "Одно сообщение можно стереть из меню по долгому нажатию." : "To erase one message, hold it and use the menu."),
            .header(id: 8, section: 2, text: isRussian ? "ПРАВКИ" : "EDITS"),
            .toggle(id: 9, section: 2, title: isRussian ? "История правок" : "Edit History", value: settings.keepEditHistory, key: \.keepEditHistory),
            .footer(id: 10, section: 2, text: isRussian ? "Прежний текст изменённых сообщений. Чтобы увидеть его, удерживайте сообщение и выберите «История правок». Правки, сделанные до загрузки сообщения на это устройство, не видны. Прежние фото и видео не сохраняются." : "The earlier text of edited messages. To see it, hold a message and choose Edit History. Edits made before the message loaded on this device are not shown. Earlier photos and videos are not kept.")
        ]

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(isRussian ? "Удалённые и правки" : "Deleted and Edited"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] c, arguments in
        controller?.present(c, in: .window(.root), with: arguments)
    }
    return controller
}

private enum WeckEditHistoryEntry: ItemListNodeEntry {
    case header(index: Int32, text: String)
    case version(index: Int32, text: String)
    case footer(index: Int32, text: String)

    /// Every version is a section of its own: three rows at most.
    var section: ItemListSectionId {
        return self.stableId / 3
    }

    var stableId: Int32 {
        switch self {
        case let .header(index, _):
            return index * 3
        case let .version(index, _):
            return index * 3 + 1
        case let .footer(index, _):
            return index * 3 + 2
        }
    }

    static func <(lhs: WeckEditHistoryEntry, rhs: WeckEditHistoryEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        switch self {
        case let .header(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .version(_, text):
            let enabledEntityTypes: EnabledEntityTypes = []
            return ItemListMultilineTextItem(presentationData: presentationData, text: text, enabledEntityTypes: enabledEntityTypes, sectionId: self.section, style: .blocks, longTapAction: {
                UIPasteboard.general.string = text
            })
        case let .footer(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// `versions` are the earlier ones, oldest first; `currentText` is what the message says now.
public func weckEditHistoryController(context: AccountContext, versions: [WeckMessageVersion], currentText: String, currentTimestamp: Int32) -> ViewController {
    let signal = context.sharedContext.presentationData
    |> deliverOnMainQueue
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let isRussian = presentationData.strings.baseLanguageCode == "ru"

        func date(_ timestamp: Int32) -> String {
            return stringForMediumDate(timestamp: timestamp, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat)
        }
        func displayText(_ text: String) -> String {
            return text.isEmpty ? (isRussian ? "Без текста" : "No text") : text
        }

        var entries: [WeckEditHistoryEntry] = []
        entries.append(.header(index: 0, text: (isRussian ? "СЕЙЧАС, " : "NOW, ") + date(currentTimestamp)))
        entries.append(.version(index: 0, text: displayText(currentText)))
        var index: Int32 = 1
        for version in versions.reversed() {
            entries.append(.header(index: index, text: date(version.timestamp)))
            entries.append(.version(index: index, text: displayText(version.text)))
            if version.isMediaReplaced {
                entries.append(.footer(index: index, text: isRussian ? "При следующей правке заменили фото, видео или файл." : "The next edit replaced the photo, video or file."))
            }
            index += 1
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(isRussian ? "История правок" : "Edit History"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, Void()))
    }

    return ItemListController(context: context, state: signal)
}

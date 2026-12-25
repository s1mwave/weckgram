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
    let selectFont: (WeckFontDesign) -> Void
    let openScreen: (WeckSettingsScreen) -> Void

    init(update: @escaping (@escaping (inout WeckSettings) -> Void) -> Void, selectFont: @escaping (WeckFontDesign) -> Void, openScreen: @escaping (WeckSettingsScreen) -> Void) {
        self.update = update
        self.selectFont = selectFont
        self.openScreen = openScreen
    }
}

private enum WeckSettingsScreen: Equatable {
    case notes
    case keywordFilter
    case hiddenChats
    case keptMessages
    case profileLog
}

private enum WeckSettingsSection: Int32 {
    case notes
    case filters
    case translation
    case tabs
    case chatList
    case swipes
    case messages
    case font
    case calls
    case profiles
}

/// `id` is the row's place in the list, which never changes.
private enum WeckSettingsEntry: ItemListNodeEntry {
    case header(id: Int32, section: WeckSettingsSection, text: String)
    case toggle(id: Int32, section: WeckSettingsSection, title: String, value: Bool, key: WritableKeyPath<WeckSettings, Bool>)
    case font(id: Int32, section: WeckSettingsSection, title: String, design: WeckFontDesign, isSelected: Bool)
    case screen(id: Int32, section: WeckSettingsSection, title: String, label: String, screen: WeckSettingsScreen)
    case footer(id: Int32, section: WeckSettingsSection, text: String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .toggle(_, section, _, _, _), let .font(_, section, _, _, _), let .screen(_, section, _, _, _), let .footer(_, section, _):
            return section.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _), let .toggle(id, _, _, _, _), let .font(id, _, _, _, _), let .screen(id, _, _, _, _), let .footer(id, _, _):
            return id
        }
    }

    static func <(lhs: WeckSettingsEntry, rhs: WeckSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! WeckSettingsArguments
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(_, _, title, value, key):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.update { settings in
                    settings[keyPath: key] = value
                }
            })
        case let .font(_, _, title, design, isSelected):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: title, style: .left, checked: isSelected, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.selectFont(design)
            })
        case let .screen(_, _, title, label, screen):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openScreen(screen)
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func weckSettingsEntries(settings: WeckSettings, fontDesign: WeckFontDesign, isRussian: Bool) -> [WeckSettingsEntry] {
    var entries: [WeckSettingsEntry] = []

    func text(_ russian: String, _ english: String) -> String {
        return isRussian ? russian : english
    }
    func header(_ section: WeckSettingsSection, _ russian: String, _ english: String) {
        entries.append(.header(id: Int32(entries.count), section: section, text: text(russian, english)))
    }
    func toggle(_ section: WeckSettingsSection, _ key: WritableKeyPath<WeckSettings, Bool>, _ russian: String, _ english: String) {
        entries.append(.toggle(id: Int32(entries.count), section: section, title: text(russian, english), value: settings[keyPath: key], key: key))
    }
    func font(_ design: WeckFontDesign, _ russian: String, _ english: String) {
        entries.append(.font(id: Int32(entries.count), section: .font, title: text(russian, english), design: design, isSelected: design == fontDesign))
    }
    func screen(_ section: WeckSettingsSection, _ screen: WeckSettingsScreen, _ russian: String, _ english: String, label: String = "") {
        entries.append(.screen(id: Int32(entries.count), section: section, title: text(russian, english), label: label, screen: screen))
    }
    func footer(_ section: WeckSettingsSection, _ russian: String, _ english: String) {
        entries.append(.footer(id: Int32(entries.count), section: section, text: text(russian, english)))
    }

    header(.notes, "ЗАМЕТКИ К СООБЩЕНИЯМ", "MESSAGE NOTES")
    toggle(.notes, \.messageNotesEnabled, "Заметки и напоминания", "Notes and Reminders")
    screen(.notes, .notes, "Мои заметки", "My Notes")
    footer(.notes, "Удерживайте сообщение и выберите «Заметка и напоминание». Заметки видны только вам и хранятся на этом устройстве.", "Hold a message and choose Note and Reminder. Only you see the notes. They are kept on this device.")

    header(.filters, "ЧАТЫ И СЛОВА", "CHATS AND WORDS")
    screen(.filters, .keywordFilter, "Фильтр по словам", "Keyword Filter", label: settings.keywordFilterEnabled ? text("Вкл.", "On") : text("Выкл.", "Off"))
    screen(.filters, .hiddenChats, "Скрытые чаты", "Hidden Chats")
    screen(.filters, .keptMessages, "Удалённые и правки", "Deleted and Edited")
    screen(.filters, .profileLog, "Журнал профилей", "Profile Log", label: settings.profileLogEnabled ? text("Вкл.", "On") : text("Выкл.", "Off"))

    header(.translation, "ПЕРЕВОД", "TRANSLATION")
    toggle(.translation, \.onDeviceTranslation, "Переводить на устройстве", "Translate on This Device")
    footer(.translation, "Нужна iOS 18. Текст переводит система Apple, а не сервер Telegram. iPhone может предложить скачать язык. Опросы, расшифровки голосовых и сообщения с особой вёрсткой по-прежнему переводит Telegram.", "Requires iOS 18. Apple's system translates text instead of Telegram's server. iPhone may offer to download a language. Telegram still translates polls, voice transcriptions and richly formatted messages.")

    header(.tabs, "ВКЛАДКИ", "TABS")
    toggle(.tabs, \.hideContactsTab, "Скрыть «Контакты»", "Hide Contacts")
    toggle(.tabs, \.tabBarIconsOnly, "Только значки", "Icons Only")
    footer(.tabs, "Скрытые контакты открываются из настроек.", "Hidden contacts open from Settings.")

    header(.chatList, "СПИСОК ЧАТОВ", "CHAT LIST")
    toggle(.chatList, \.hideStories, "Скрыть истории", "Hide Stories")
    toggle(.chatList, \.hideAllChatsFolder, "Скрыть папку «Все чаты»", "Hide All Chats Folder")
    toggle(.chatList, \.hidePremiumStatuses, "Скрыть эмодзи-статусы и звёзды Premium", "Hide Emoji Statuses and Premium Stars")
    footer(.chatList, "«Все чаты» скрываются, только если папок две или больше. Архив находится в этой папке: чтобы открыть его, покажите её снова.", "All Chats is hidden only with two or more folders. The archive is in that folder: show it again to open the archive.")

    header(.swipes, "УБРАТЬ ИЗ СВАЙПА ПО ЧАТУ", "REMOVE FROM CHAT SWIPES")
    toggle(.swipes, \.disableDeleteSwipe, "Удалить", "Delete")
    toggle(.swipes, \.disableArchiveSwipe, "В архив", "Archive")
    toggle(.swipes, \.disableMuteSwipe, "Звук", "Mute")
    toggle(.swipes, \.disablePinSwipe, "Закрепить", "Pin")
    toggle(.swipes, \.disableReadSwipe, "Прочитано", "Read")
    footer(.swipes, "Строки списка обновятся после прокрутки или перезапуска. Все действия остаются в меню по долгому нажатию.", "Rows update after scrolling or a restart. Every action stays in the long-press menu.")

    header(.messages, "СООБЩЕНИЯ", "MESSAGES")
    toggle(.messages, \.showMessageSeconds, "Секунды во времени", "Seconds in Message Time")
    toggle(.messages, \.hideBubbleTails, "Убрать хвостики", "Hide Bubble Tails")
    toggle(.messages, \.disableColoredReplies, "Ответы без цвета автора", "Replies Without Author Colors")
    footer(.messages, "Открытый чат обновится после повторного входа.", "Reopen a chat to see the change.")

    header(.font, "ШРИФТ", "FONT")
    font(.system, "Обычный", "Default")
    font(.round, "Скруглённый", "Rounded")
    font(.serif, "С засечками", "Serif")
    font(.monospace, "Моноширинный", "Monospaced")
    footer(.font, "Общий для всех аккаунтов. Применится после перезапуска приложения.", "Shared by all accounts. Applies after restarting the app.")

    header(.calls, "ЗВОНКИ", "CALLS")
    toggle(.calls, \.confirmCalls, "Спрашивать перед звонком", "Confirm Before Calling")

    header(.profiles, "ПРОФИЛИ", "PROFILES")
    toggle(.profiles, \.showPeerIds, "Показывать ID", "Show IDs")
    footer(.profiles, "ID пользователей, групп и каналов в профиле. Нажмите на ID, чтобы скопировать.", "IDs of users, groups and channels in their profiles. Tap an ID to copy it.")

    return entries
}

public func weckSettingsController(context: AccountContext) -> ViewController {
    let fontDesign = ValuePromise<WeckFontDesign>(WeckFontDesign.saved, ignoreRepeated: true)

    var pushImpl: ((ViewController) -> Void)?

    let arguments = WeckSettingsArguments(update: { f in
        let _ = context.engine.preferences.updateWeckSettings(f).startStandalone()
    }, selectFont: { design in
        WeckFontDesign.saved = design
        fontDesign.set(design)
    }, openScreen: { screen in
        switch screen {
        case .notes:
            pushImpl?(weckNotesController(context: context))
        case .keywordFilter:
            pushImpl?(weckKeywordFilterController(context: context))
        case .hiddenChats:
            pushImpl?(weckHiddenChatsController(context: context))
        case .keptMessages:
            pushImpl?(weckKeptMessagesController(context: context))
        case .profileLog:
            pushImpl?(weckProfileLogController(context: context))
        }
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        context.engine.preferences.weckSettings(),
        fontDesign.get()
    )
    |> map { presentationData, settings, fontDesign -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let isRussian = presentationData.strings.baseLanguageCode == "ru"
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Weckgram"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: weckSettingsEntries(settings: settings, fontDesign: fontDesign, isRussian: isRussian), style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushImpl = { [weak controller] c in
        controller?.push(c)
    }
    return controller
}

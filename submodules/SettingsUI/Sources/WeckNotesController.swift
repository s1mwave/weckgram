import Foundation
import UIKit
import UserNotifications
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import ItemListUI
import PresentationDataUtils
import AccountContext
import PromptUI
import ChatScheduleTimeController

private let weckNotePreviewLength = 200

private func weckColorMark(_ color: WeckNoteColor) -> String {
    switch color {
    case .none:
        return ""
    case .red:
        return "🔴"
    case .yellow:
        return "🟡"
    case .green:
        return "🟢"
    case .blue:
        return "🔵"
    }
}

private func weckShowAlert(context: AccountContext, text: String, present: (ViewController, Any?) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    present(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), nil)
}

/// The sheet that writes a note about a message or sets a reminder to return to it.
/// `openMessage` adds a button that opens the message, for places outside its chat.
public func weckPresentMessageNoteActions(context: AccountContext, messageId: EngineMessage.Id, threadId: Int64?, chatTitle: String, messageText: String, openMessage: (() -> Void)?, present: @escaping (ViewController, Any?) -> Void) {
    let _ = (context.engine.preferences.weckMessageNotes()
    |> take(1)
    |> deliverOnMainQueue).startStandalone(next: { notes in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let isRussian = presentationData.strings.baseLanguageCode == "ru"
        func text(_ russian: String, _ english: String) -> String {
            return isRussian ? russian : english
        }

        let currentNote = notes.first(where: { $0.messageId == messageId })
        let now = Int32(Date().timeIntervalSince1970)

        let update: (@escaping (inout WeckMessageNote) -> Void) -> Void = { f in
            if currentNote == nil && notes.count >= TelegramEngine.Preferences.weckMaxNoteCount {
                weckShowAlert(context: context, text: text("Заметок уже \(notes.count). Удалите ненужные: Настройки → Weckgram → Мои заметки.", "There are already \(notes.count) notes. Delete some in Settings → Weckgram → My Notes."), present: present)
                return
            }
            let _ = context.engine.preferences.updateWeckMessageNote(messageId: messageId, { note in
                var updatedNote = note ?? WeckMessageNote(messageId: messageId, threadId: threadId, chatTitle: chatTitle, preview: String(messageText.prefix(weckNotePreviewLength)))
                f(&updatedNote)
                let isEmpty = updatedNote.text.isEmpty && updatedNote.reminderTimestamp == nil && updatedNote.color == .none
                note = isEmpty ? nil : updatedNote
            }).startStandalone()
        }

        let setReminder: (Int32) -> Void = { timestamp in
            let otherReminderCount = notes.filter { note in
                if let reminderTimestamp = note.reminderTimestamp, note.messageId != messageId {
                    return reminderTimestamp > now
                }
                return false
            }.count
            if otherReminderCount >= TelegramEngine.Preferences.weckMaxReminderCount {
                weckShowAlert(context: context, text: text("Одновременно можно держать не больше \(TelegramEngine.Preferences.weckMaxReminderCount) напоминаний.", "You can keep up to \(TelegramEngine.Preferences.weckMaxReminderCount) reminders at a time."), present: present)
                return
            }
            update { note in
                note.reminderTimestamp = timestamp
            }
            UNUserNotificationCenter.current().getNotificationSettings(completionHandler: { settings in
                if settings.authorizationStatus == .denied {
                    Queue.mainQueue().async {
                        weckShowAlert(context: context, text: text("Уведомления выключены в настройках iPhone, поэтому напоминание не придёт. Время останется в списке заметок.", "Notifications are off in iPhone Settings, so the reminder will not arrive. Its time stays in the list of notes."), present: present)
                    }
                }
            })
        }

        let actionSheet = ActionSheetController(presentationData: presentationData)
        let dismiss: () -> Void = { [weak actionSheet] in
            actionSheet?.dismissAnimated()
        }

        var items: [ActionSheetItem] = []
        if let currentNote, !currentNote.text.isEmpty {
            items.append(ActionSheetTextItem(title: currentNote.text, parseMarkdown: false))
        }
        if let openMessage {
            items.append(ActionSheetButtonItem(title: text("Открыть сообщение", "Open Message"), action: {
                dismiss()
                openMessage()
            }))
        }
        items.append(ActionSheetButtonItem(title: (currentNote?.text ?? "").isEmpty ? text("Написать заметку", "Write a Note") : text("Изменить заметку", "Edit Note"), action: {
            dismiss()
            present(promptController(context: context, text: text("Заметка", "Note"), titleFont: .bold, subtitle: text("Видна только вам и хранится на этом устройстве.", "Only you see it. It is kept on this device."), value: currentNote?.text, characterLimit: 1000, apply: { value in
                guard let value else {
                    return
                }
                let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedValue.isEmpty {
                    return
                }
                update { note in
                    note.text = trimmedValue
                }
            }), nil)
        }))

        items.append(ActionSheetButtonItem(title: text("Напомнить через час", "Remind in an Hour"), action: {
            dismiss()
            setReminder(now + 60 * 60)
        }))
        let calendar = Calendar.current
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()), let tomorrowMorning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) {
            items.append(ActionSheetButtonItem(title: text("Напомнить завтра в 9:00", "Remind Tomorrow at 9:00"), action: {
                dismiss()
                setReminder(Int32(tomorrowMorning.timeIntervalSince1970))
            }))
        }
        items.append(ActionSheetButtonItem(title: text("Выбрать время…", "Choose Time…"), action: {
            dismiss()
            present(ChatScheduleTimeScreen(context: context, mode: .reminders, currentTime: nil, isDark: presentationData.theme.overallDarkAppearance, completion: { result in
                setReminder(result.time)
            }), nil)
        }))
        if currentNote?.reminderTimestamp != nil {
            items.append(ActionSheetButtonItem(title: text("Убрать напоминание", "Remove Reminder"), action: {
                dismiss()
                update { note in
                    note.reminderTimestamp = nil
                }
            }))
        }

        items.append(ActionSheetButtonItem(title: text("Цветная метка", "Color Label"), action: {
            dismiss()

            let colorSheet = ActionSheetController(presentationData: presentationData)
            let colorItems = WeckNoteColor.allCases.map { color -> ActionSheetItem in
                let title: String
                switch color {
                case .none:
                    title = text("Без метки", "No Label")
                case .red:
                    title = text("Красная", "Red")
                case .yellow:
                    title = text("Жёлтая", "Yellow")
                case .green:
                    title = text("Зелёная", "Green")
                case .blue:
                    title = text("Синяя", "Blue")
                }
                let mark = weckColorMark(color)
                return ActionSheetButtonItem(title: mark.isEmpty ? title : "\(mark) \(title)", action: { [weak colorSheet] in
                    colorSheet?.dismissAnimated()
                    update { note in
                        note.color = color
                    }
                })
            }
            colorSheet.setItemGroups([
                ActionSheetItemGroup(items: colorItems),
                ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, font: .bold, action: { [weak colorSheet] in
                        colorSheet?.dismissAnimated()
                    })
                ])
            ])
            present(colorSheet, ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
        }))

        if currentNote != nil {
            items.append(ActionSheetButtonItem(title: text("Удалить заметку", "Delete Note"), color: .destructive, action: {
                dismiss()
                let _ = context.engine.preferences.updateWeckMessageNote(messageId: messageId, { note in
                    note = nil
                }).startStandalone()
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
        present(actionSheet, ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
    })
}

private final class WeckNotesArguments {
    let open: (WeckMessageNote) -> Void

    init(open: @escaping (WeckMessageNote) -> Void) {
        self.open = open
    }
}

private enum WeckNotesEntry: ItemListNodeEntry {
    case note(index: Int32, note: WeckMessageNote, reminder: String)
    case footer(index: Int32, text: String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case let .note(index, _, _), let .footer(index, _):
            return index
        }
    }

    static func <(lhs: WeckNotesEntry, rhs: WeckNotesEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! WeckNotesArguments
        switch self {
        case let .note(_, note, reminder):
            let mark = weckColorMark(note.color)
            let title = mark.isEmpty ? note.chatTitle : "\(mark) \(note.chatTitle)"
            let detail = note.text.isEmpty ? note.preview : note.text
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: reminder, additionalDetailLabel: detail.isEmpty ? nil : detail, sectionId: self.section, style: .blocks, action: {
                arguments.open(note)
            })
        case let .footer(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

func weckNotesController(context: AccountContext) -> ViewController {
    var presentImpl: ((ViewController, Any?) -> Void)?
    var navigationControllerImpl: (() -> NavigationController?)?

    let openMessage: (WeckMessageNote) -> Void = { note in
        guard let navigationController = navigationControllerImpl?() else {
            return
        }
        let peerId = note.messageId.peerId
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        |> deliverOnMainQueue).startStandalone(next: { peer in
            guard let peer else {
                return
            }
            if let threadId = note.threadId, case let .channel(channel) = peer, channel.isForumOrMonoForum {
                let _ = context.sharedContext.navigateToForumThread(context: context, peerId: peerId, threadId: threadId, messageId: note.messageId, navigationController: navigationController, activateInput: nil, scrollToEndIfExists: false, keepStack: .always, animated: true).startStandalone()
            } else {
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: .message(id: .id(note.messageId), highlight: ChatControllerSubject.MessageHighlight(quote: nil), timecode: nil, setupReply: false), keepStack: .always))
            }
        })
    }

    let arguments = WeckNotesArguments(open: { note in
        weckPresentMessageNoteActions(context: context, messageId: note.messageId, threadId: note.threadId, chatTitle: note.chatTitle, messageText: note.preview, openMessage: {
            openMessage(note)
        }, present: { controller, arguments in
            presentImpl?(controller, arguments)
        })
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        context.engine.preferences.weckMessageNotes(),
        context.engine.preferences.weckHiddenPeerIds()
    )
    |> map { presentationData, notes, hiddenPeerIds -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let isRussian = presentationData.strings.baseLanguageCode == "ru"

        var entries: [WeckNotesEntry] = []
        for note in notes {
            if hiddenPeerIds.contains(note.messageId.peerId) {
                continue
            }
            let reminder = note.reminderTimestamp.flatMap { stringForMediumDate(timestamp: $0, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat) } ?? ""
            entries.append(.note(index: Int32(entries.count), note: note, reminder: reminder))
        }
        if entries.isEmpty {
            entries.append(.footer(index: 0, text: isRussian ? "Заметок пока нет. Удерживайте сообщение в чате и выберите «Заметка и напоминание»." : "No notes yet. Hold a message in a chat and choose Note and Reminder."))
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(isRussian ? "Мои заметки" : "My Notes"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] c, arguments in
        controller?.present(c, in: .window(.root), with: arguments)
    }
    navigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    return controller
}

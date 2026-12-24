import Foundation
import UserNotifications
import SwiftSignalKit
import TelegramCore
import AccountContext

let weckReminderUserInfoKey = "weckReminder"

/// Keeps the account's pending local notifications the same as the reminders in its notes.
final class WeckReminderScheduler {
    private let disposable = MetaDisposable()

    init(context: AccountContext) {
        let accountId = context.account.id.int64
        self.disposable.set((combineLatest(context.engine.preferences.weckMessageNotes(), context.sharedContext.presentationData
        |> map { presentationData -> Bool in
            return presentationData.strings.baseLanguageCode == "ru"
        }
        |> distinctUntilChanged)
        |> deliverOnMainQueue).start(next: { notes, isRussian in
            updateReminders(notes: notes, accountId: accountId, isRussian: isRussian)
        }))
    }

    deinit {
        self.disposable.dispose()
    }
}

private func updateReminders(notes: [WeckMessageNote], accountId: Int64, isRussian: Bool) {
    let identifierPrefix = "weck-reminder-\(accountId)-"
    let now = Int32(Date().timeIntervalSince1970)

    var requests: [UNNotificationRequest] = []
    for note in notes {
        guard let timestamp = note.reminderTimestamp, timestamp > now else {
            continue
        }

        // The lock screen shows it, so neither the chat nor the text is named.
        let content = UNMutableNotificationContent()
        content.title = "Weckgram"
        content.body = isRussian ? "Вы хотели вернуться к сообщению" : "You wanted to return to a message"
        content.sound = .default
        // The category whose notifications open at their message.
        content.categoryIdentifier = "c"
        var userInfo: [String: Any] = [
            weckReminderUserInfoKey: true,
            "accountId": accountId,
            "peerId": note.messageId.peerId.toInt64(),
            "messageId.namespace": note.messageId.namespace,
            "messageId.id": note.messageId.id
        ]
        if let threadId = note.threadId {
            userInfo["threadId"] = threadId
        }
        content.userInfo = userInfo

        let identifier = "\(identifierPrefix)\(note.messageId.peerId.toInt64())-\(note.messageId.id)-\(timestamp)"
        requests.append(UNNotificationRequest(identifier: identifier, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(timestamp - now), repeats: false)))
    }

    let notificationCenter = UNUserNotificationCenter.current()
    let identifiers = Set(requests.map(\.identifier))
    notificationCenter.getPendingNotificationRequests(completionHandler: { pendingRequests in
        let staleIdentifiers = pendingRequests.map(\.identifier).filter { $0.hasPrefix(identifierPrefix) && !identifiers.contains($0) }
        if !staleIdentifiers.isEmpty {
            notificationCenter.removePendingNotificationRequests(withIdentifiers: staleIdentifiers)
        }
        for request in requests {
            notificationCenter.add(request, withCompletionHandler: nil)
        }
    })
}

import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import PromptUI

private final class WeckKeywordFilterArguments {
    let setIsEnabled: (Bool) -> Void
    let add: () -> Void
    let open: (WeckKeywordRule) -> Void

    init(setIsEnabled: @escaping (Bool) -> Void, add: @escaping () -> Void, open: @escaping (WeckKeywordRule) -> Void) {
        self.setIsEnabled = setIsEnabled
        self.add = add
        self.open = open
    }
}

private enum WeckKeywordFilterEntry: ItemListNodeEntry {
    case enabled(title: String, value: Bool)
    case enabledFooter(String)
    case add(String)
    case rule(index: Int32, rule: WeckKeywordRule, label: String)

    var section: ItemListSectionId {
        switch self {
        case .enabled, .enabledFooter:
            return 0
        case .add, .rule:
            return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .enabled:
            return 0
        case .enabledFooter:
            return 1
        case .add:
            return 2
        case let .rule(index, _, _):
            return 3 + index
        }
    }

    static func <(lhs: WeckKeywordFilterEntry, rhs: WeckKeywordFilterEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! WeckKeywordFilterArguments
        switch self {
        case let .enabled(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.setIsEnabled(value)
            })
        case let .enabledFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .add(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.add()
            })
        case let .rule(_, rule, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: rule.text, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.open(rule)
            })
        }
    }
}

func weckKeywordFilterController(context: AccountContext) -> ViewController {
    var presentImpl: ((ViewController, Any?) -> Void)?

    let isRussianLanguage: () -> Bool = {
        return context.sharedContext.currentPresentationData.with({ $0 }).strings.baseLanguageCode == "ru"
    }

    let arguments = WeckKeywordFilterArguments(setIsEnabled: { value in
        let _ = context.engine.preferences.updateWeckSettings({ $0.keywordFilterEnabled = value }).startStandalone()
    }, add: {
        let isRussian = isRussianLanguage()
        presentImpl?(promptController(context: context, text: isRussian ? "Слово или фраза" : "Word or Phrase", titleFont: .bold, value: nil, characterLimit: 100, apply: { value in
            guard let value else {
                return
            }
            let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedValue.isEmpty {
                return
            }
            let id = Int64.random(in: 1 ... Int64.max)
            let _ = context.engine.preferences.updateWeckSettings({ settings in
                if settings.keywordRules.count >= WeckSettings.maxKeywordRuleCount || settings.keywordRules.contains(where: { $0.text.lowercased() == trimmedValue.lowercased() }) {
                    return
                }
                settings.keywordRules.append(WeckKeywordRule(id: id, text: trimmedValue, wholeWord: true))
                settings.keywordFilterEnabled = true
            }).startStandalone()
        }), nil)
    }, open: { rule in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let isRussian = isRussianLanguage()
        let actionSheet = ActionSheetController(presentationData: presentationData)
        let dismiss: () -> Void = { [weak actionSheet] in
            actionSheet?.dismissAnimated()
        }
        let wholeWordTitle: String
        if rule.wholeWord {
            wholeWordTitle = isRussian ? "Искать и внутри слов" : "Match Inside Words Too"
        } else {
            wholeWordTitle = isRussian ? "Искать только целиком" : "Match Whole Words Only"
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: rule.text, parseMarkdown: false),
                ActionSheetButtonItem(title: wholeWordTitle, action: {
                    dismiss()
                    let _ = context.engine.preferences.updateWeckSettings({ settings in
                        if let index = settings.keywordRules.firstIndex(where: { $0.id == rule.id }) {
                            settings.keywordRules[index].wholeWord = !rule.wholeWord
                        }
                    }).startStandalone()
                }),
                ActionSheetButtonItem(title: presentationData.strings.Common_Delete, color: .destructive, action: {
                    dismiss()
                    let _ = context.engine.preferences.updateWeckSettings({ settings in
                        settings.keywordRules.removeAll(where: { $0.id == rule.id })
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

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        context.engine.preferences.weckSettings()
    )
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let isRussian = presentationData.strings.baseLanguageCode == "ru"

        var entries: [WeckKeywordFilterEntry] = []
        entries.append(.enabled(title: isRussian ? "Приглушать сообщения" : "Dim Messages", value: settings.keywordFilterEnabled))
        entries.append(.enabledFooter(isRussian ? "Чужие сообщения с этими словами станут полупрозрачными, но не исчезнут. Удерживайте сообщение, чтобы прочитать его. Открытый чат обновится после повторного входа." : "Other people's messages with these words become translucent but do not disappear. Hold a message to read it. Reopen a chat to see the change."))
        entries.append(.add(isRussian ? "Добавить слово или фразу" : "Add a Word or Phrase"))
        for rule in settings.keywordRules {
            let label: String
            if rule.wholeWord {
                label = isRussian ? "целиком" : "whole word"
            } else {
                label = isRussian ? "внутри слов" : "inside words"
            }
            entries.append(.rule(index: Int32(entries.count), rule: rule, label: label))
        }

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(isRussian ? "Фильтр по словам" : "Keyword Filter"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] c, arguments in
        controller?.present(c, in: .window(.root), with: arguments)
    }
    return controller
}

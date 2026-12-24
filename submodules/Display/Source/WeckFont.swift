import Foundation

/// The interface's font design, one for the whole app. Fonts are kept in constants all over the app, so a new
/// choice applies at the next launch.
public enum WeckFontDesign: Int, CaseIterable {
    case system = 0
    case round = 1
    case serif = 2
    case monospace = 3

    private static let defaultsKey = "weckFontDesign"

    /// The saved choice.
    public static var saved: WeckFontDesign {
        get {
            return WeckFontDesign(rawValue: UserDefaults.standard.integer(forKey: self.defaultsKey)) ?? .system
        }
        set(value) {
            UserDefaults.standard.set(value.rawValue, forKey: self.defaultsKey)
        }
    }
}

extension Font {
    /// The design this launch draws `.regular` with.
    static let weckInterfaceDesign: Design = {
        switch WeckFontDesign.saved {
        case .system:
            return .regular
        case .round:
            return .round
        case .serif:
            return .serif
        case .monospace:
            return .monospace
        }
    }()
}

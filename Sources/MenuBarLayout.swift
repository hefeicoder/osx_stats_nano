import Foundation

enum MenuBarLayout: String, CaseIterable {
    case compactRings, miniBars, oneIcon, classic

    var title: String {
        switch self {
        case .compactRings: return "Compact rings"
        case .miniBars: return "Mini bars"
        case .oneIcon: return "One icon"
        case .classic: return "Classic"
        }
    }

    var spacing: CGFloat {
        switch self {
        case .compactRings: return 4
        case .miniBars, .oneIcon: return 3
        case .classic: return 8
        }
    }

    var shortRates: Bool { self == .compactRings || self == .miniBars }

    // Store a stable identifier, independent of display names and the user's YAML.
    private static let key = "menuBarLayout"

    static func load(from defaults: UserDefaults) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .compactRings
    }

    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.key)
    }
}

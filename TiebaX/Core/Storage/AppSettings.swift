import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system = "跟随系统"
    case light = "浅色"
    case dark = "深色"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var appearance: AppearanceMode {
        didSet { defaults.set(appearance.rawValue, forKey: appearanceKey) }
    }

    @Published var hideVideoPosts: Bool {
        didSet { defaults.set(hideVideoPosts, forKey: hideVideoKey) }
    }

    private let defaults: UserDefaults
    private let appearanceKey = "tiebax.settings.appearance"
    private let hideVideoKey = "tiebax.settings.hideVideo"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = AppearanceMode(rawValue: defaults.string(forKey: appearanceKey) ?? "") ?? .system
        hideVideoPosts = defaults.bool(forKey: hideVideoKey)
    }

    func hides(_ thread: ThreadSummary) -> Bool {
        hideVideoPosts && (thread.isVideo || thread.media.contains { $0.kind == .video })
    }
}

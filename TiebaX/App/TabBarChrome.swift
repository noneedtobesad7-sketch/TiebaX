import SwiftUI

@MainActor
final class TabBarChrome: ObservableObject {
    @Published var collapsed = false
    private var lastOffset: CGFloat?

    func noteScroll(offset: CGFloat) {
        defer { lastOffset = offset }
        guard let lastOffset else { return }
        let delta = offset - lastOffset
        if offset < 12 {
            expand()
            return
        }
        if delta > 10 {
            collapse()
        } else if delta < -10 {
            expand()
        }
    }

    func collapse() {
        guard !collapsed else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            collapsed = true
        }
    }

    func expand() {
        guard collapsed else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            collapsed = false
        }
    }

    func reset() {
        lastOffset = nil
        expand()
    }
}

private struct SelectedTabKey: EnvironmentKey {
    static let defaultValue: AppTab = .home
}

private struct TabBarScrollKey: EnvironmentKey {
    static let defaultValue: TabBarChrome? = nil
}

extension EnvironmentValues {
    var selectedTab: AppTab {
        get { self[SelectedTabKey.self] }
        set { self[SelectedTabKey.self] = newValue }
    }
}

extension EnvironmentValues {
    var tabBarChrome: TabBarChrome? {
        get { self[TabBarScrollKey.self] }
        set { self[TabBarScrollKey.self] = newValue }
    }
}

extension View {
    func tracksTabBarScroll() -> some View {
        modifier(TabBarScrollTracker())
    }
}

private struct TabBarScrollTracker: ViewModifier {
    @Environment(\.tabBarChrome) private var chrome

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: Int.self) { geometry in
            Int(((geometry.contentOffset.y + geometry.contentInsets.top) / 8).rounded(.towardZero))
        } action: { _, band in
            chrome?.noteScroll(offset: CGFloat(band * 8))
        }
    }
}

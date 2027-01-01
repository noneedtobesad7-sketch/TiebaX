import SwiftUI

@MainActor
final class HeaderCollapseState: ObservableObject {
    @Published var hidden = false
    @Published var height: CGFloat = 52
    private var lastOffset: CGFloat?

    func note(offset: CGFloat, forceVisible: Bool = false) {
        defer { lastOffset = offset }
        if forceVisible || offset <= 4 {
            show()
            return
        }
        guard let lastOffset else { return }
        let delta = offset - lastOffset
        if delta > 8 {
            hide()
        } else if delta < -6 {
            show()
        }
    }

    func show() {
        guard hidden else { return }
        withAnimation(.easeOut(duration: 0.22)) { hidden = false }
    }

    func hide() {
        guard !hidden else { return }
        withAnimation(.easeOut(duration: 0.22)) { hidden = true }
    }

    func reset() {
        lastOffset = nil
        show()
    }
}

struct CollapsingChrome<Header: View, Content: View>: View {
    @ObservedObject var state: HeaderCollapseState
    var forceVisible: Bool = false
    @ViewBuilder var header: () -> Header
    @ViewBuilder var content: () -> Content

    var body: some View {
        let collapsed = state.hidden && !forceVisible
        VStack(spacing: 0) {
            header()
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: HeaderHeightKey.self, value: proxy.size.height)
                    }
                )
                .offset(y: collapsed ? -state.height : 0)
                .frame(height: collapsed ? 0 : nil, alignment: .top)
                .clipped()
                .opacity(collapsed ? 0 : 1)
                .allowsHitTesting(!collapsed)
            content()
        }
        .onPreferenceChange(HeaderHeightKey.self) { height in
            if height > 1 { state.height = height }
        }
        .overlay(alignment: .top) {
            if collapsed {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .frame(height: 12)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func tracksHeaderScroll(_ state: HeaderCollapseState, forceVisible: Bool = false) -> some View {
        onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            state.note(offset: offset, forceVisible: forceVisible)
        }
    }
}

private struct HeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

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
        if delta >= 8 {
            hide()
        } else if delta <= -6 {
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
            if height > 1, abs(state.height - height) > 0.5 { state.height = height }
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
        onScrollGeometryChange(for: HeaderScrollBand.self) { geometry in
            HeaderScrollBand(offset: geometry.contentOffset.y + geometry.contentInsets.top, forceVisible: forceVisible)
        } action: { _, band in
            state.note(offset: band.offset, forceVisible: band.forceVisible)
        }
    }
}

/// Coarse scroll sample. The header only hears about movement after it crosses a band.
struct HeaderScrollBand: Equatable {
    var band: Int
    var forceVisible: Bool

    init(offset: CGFloat, forceVisible: Bool) {
        self.band = Int((offset / 8).rounded(.towardZero))
        self.forceVisible = forceVisible || offset <= 4
    }

    var offset: CGFloat { CGFloat(band * 8) }
}

private struct HeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

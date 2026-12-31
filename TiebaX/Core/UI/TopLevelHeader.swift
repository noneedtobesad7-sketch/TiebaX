import SwiftUI

struct TopLevelHeader<Trailing: View>: View {
    let title: String
    @Binding var drawerOpen: Bool
    @ViewBuilder var trailing: () -> Trailing

    init(title: String, drawerOpen: Binding<Bool>, @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title
        self._drawerOpen = drawerOpen
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                drawerOpen = true
            } label: {
                AccountAvatar(size: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开侧栏")
            .accessibilityIdentifier("openDrawer")
            Spacer(minLength: 8)
            trailing()
            Text(title)
                .font(.headline)
                .accessibilityIdentifier("topTitle-\(title)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }
}

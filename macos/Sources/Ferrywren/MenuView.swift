import SwiftUI

/// The small window behind the menu bar icon.
struct MenuView: View {
    @ObservedObject var store: Store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 10) {
            header
            ModePicker(store: store)
            MessageBar(store: store)
            HStack(spacing: 8) {
                SearchField(text: $store.search)
                IconButton(icon: "speedometer", help: "Test all", active: !store.testing.isEmpty) {
                    Task { await store.test(store.nodes.map(\.tag)) }
                }
                IconButton(icon: "bolt.fill", help: "Connect to the fastest server") {
                    Task { await store.connectFastest() }
                }
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(store.visibleNodes) { ServerRow(store: store, node: $0, compact: true) }
                }
            }
            .frame(height: min(max(CGFloat(store.visibleNodes.count) * 41, 60), 300))

            HStack(spacing: 8) {
                PillButton(title: "Open Ferrywren", icon: "macwindow") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                IconButton(icon: "shield.lefthalf.filled", help: store.adBlock ? "Ad blocking is on" : "Ad blocking is off", active: store.adBlock) {
                    Task { await store.setAdBlock(!store.adBlock) }
                }
                IconButton(icon: "gearshape.fill", help: "Settings") {
                    openWindow(id: "prefs")
                    NSApp.activate(ignoringOtherApps: true)
                }
                IconButton(icon: "xmark", help: "Quit Ferrywren") { NSApp.terminate(nil) }
            }
        }
        .padding(12)
        .frame(width: 330)
        .background(Theme.background)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        let (flag, name) = flagAndName(store.current?.tag ?? "No server")
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle().fill(store.status.color).frame(width: 7, height: 7)
                    Text(store.status.title).font(.system(size: 15, weight: .bold, design: .rounded))
                }
                Text("\(flag)  \(name)").font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
                if store.status == .on {
                    HStack(spacing: 10) {
                        Label(speed(store.down), systemImage: "arrow.down").foregroundStyle(Theme.sky)
                        Label(speed(store.up), systemImage: "arrow.up").foregroundStyle(Theme.violet)
                    }
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                }
            }
            Spacer()
            PowerButton(store: store, size: 48).padding(10)
        }
        .padding(.leading, 14).padding(.vertical, 6).padding(.trailing, 8)
        .background(LinearGradient(colors: [store.status.color.opacity(store.status == .off ? 0.06 : 0.22), .clear],
                                   startPoint: .trailing, endPoint: .leading))
        .panel(16)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

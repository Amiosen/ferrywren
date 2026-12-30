import SwiftUI

struct MainView: View {
    @ObservedObject var store: Store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            header
            MessageBar(store: store).padding(.horizontal, 16).padding(.bottom, 8)
            ConnectView(store: store)
        }
        .background(Theme.background)
        .ignoresSafeArea(edges: .top)
        .sheet(isPresented: $store.adding) { AddView(store: store) }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 24, height: 24)
            Text("Ferrywren").font(.system(size: 14, weight: .bold, design: .rounded))
            Spacer()
            IconButton(icon: "gearshape.fill", help: "Settings, rules and activity (⌘,)", size: 30) {
                openWindow(id: "prefs")
            }
        }
        .padding(.leading, 82).padding(.trailing, 14)
        .frame(height: 50)
    }
}

struct ConnectView: View {
    @ObservedObject var store: Store

    var body: some View {
        HStack(spacing: 14) {
            servers.frame(width: 360).panel()
            hero.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RadialGradient(colors: [store.status.color.opacity(store.status == .off ? 0.05 : 0.17), .clear],
                                   center: .init(x: 0.5, y: 0.3), startRadius: 0, endRadius: 360))
                .panel()
        }
        .padding([.horizontal, .bottom], 14)
    }

    private var servers: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                SearchField(text: $store.search)
                IconButton(icon: "plus", help: "Add servers") { store.adding = true }
            }
            if !store.profiles.isEmpty {
                fastest
                HStack(spacing: 6) {
                    Text(store.testing.isEmpty
                         ? (store.nodes.count == 1 ? "1 server" : "\(store.nodes.count) servers")
                         : "Testing \(store.testTotal - store.testing.count) of \(store.testTotal)…")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.dim)
                    Spacer()
                    IconButton(icon: "arrow.up.arrow.down", help: "Sort by latency", active: store.sortByLatency, size: 24) {
                        store.sortByLatency.toggle()
                    }
                    IconButton(icon: "speedometer", help: "Test all", active: !store.testing.isEmpty, size: 24) {
                        Task { await store.test(store.nodes.map(\.tag)) }
                    }
                }
                .padding(.leading, 4)
            }
            ScrollView {
                LazyVStack(spacing: 2, pinnedViews: .sectionHeaders) {
                    let favorites = store.filtered(store.nodes.filter { store.favorites.contains($0.tag) })
                    if !favorites.isEmpty {
                        Section {
                            ForEach(favorites) { ServerRow(store: store, node: $0).id("fav-\($0.tag)") }
                        } header: {
                            header { Label("Favorites", systemImage: "star.fill").foregroundStyle(Theme.amber) }
                        }
                    }
                    ForEach(store.groups, id: \.profile.id) { group in
                        let open = !store.collapsed.contains(group.profile.id) || !store.search.isEmpty
                        Section {
                            if open {
                                ForEach(store.filtered(group.nodes)) { ServerRow(store: store, node: $0) }
                            }
                        } header: {
                            groupHeader(group.profile, nodes: group.nodes, open: open)
                        }
                    }
                }
            }
            .overlay {
                if store.profiles.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "tray").font(.system(size: 30)).foregroundStyle(Theme.dim)
                        Text("No servers yet").font(.headline)
                        PillButton(title: "Add servers", icon: "plus", prominent: true) { store.adding = true }
                    }
                }
            }
        }
        .padding(10)
    }

    private var fastest: some View {
        Hovering { over in
            Button {
                Task { await store.connectFastest() }
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: "bolt.fill").foregroundStyle(Theme.background)
                        .frame(width: 34, height: 30).background(Theme.accent, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fastest server").font(.system(size: 13, weight: .semibold))
                        Text("Test all and use the best one").font(.system(size: 10)).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.dim)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .panel(12, fill: over ? Color.white.opacity(0.09) : Theme.raised)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .disabled(!store.testing.isEmpty)
    }

    private func header<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 6, content: content)
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 6).frame(height: 30)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface)
    }

    private func groupHeader(_ profile: Profile, nodes: [Node], open: Bool) -> some View {
        header {
            Button {
                if open { store.collapsed.insert(profile.id) } else { store.collapsed.remove(profile.id) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .heavy))
                        .rotationEffect(.degrees(open ? 90 : 0)).foregroundStyle(Theme.dim).frame(width: 10)
                    Text(profile.name).lineLimit(1)
                    Text("\(nodes.count)").foregroundStyle(Theme.dim)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if profile.url != nil {
                IconButton(icon: "arrow.clockwise", help: "Update subscription", size: 22) { Task { await store.refresh(profile.id) } }
                    .disabled(store.busy)
            }
            Menu {
                Button("Test these servers") { Task { await store.test(nodes.map(\.tag)) } }
                Menu("Remove \(profile.name)") {
                    Button("Remove \(nodes.count) servers", role: .destructive) { Task { await store.remove(profile.id) } }
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Subscription options")
        }
    }

    private var hero: some View {
        let (flag, name) = flagAndName(store.current?.tag ?? "")
        return VStack(spacing: 0) {
            Spacer(minLength: 24)
            PowerButton(store: store, size: 116)
            Spacer().frame(height: 48)
            Text(store.status.title).font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(store.status == .off ? .white : store.status.color)
            Group {
                if store.status == .on {
                    Text(store.connectedAt, style: .timer).monospacedDigit()
                } else {
                    Text("Press the button to connect")
                }
            }
            .font(.system(size: 12)).foregroundStyle(Theme.dim).padding(.top, 2)

            if let node = store.current {
                HStack(spacing: 10) {
                    Text(flag).font(.system(size: 22))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(node.type.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.dim)
                    }
                    Signal(ms: store.latency[node.tag], testing: store.testing.contains(node.tag))
                    IconButton(icon: "speedometer", help: "Test this server", size: 28) { Task { await store.test([node.tag]) } }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .panel(14, fill: Theme.raised)
                .padding(.top, 18)
            }
            Spacer(minLength: 18)
            ModePicker(store: store).padding(.bottom, 10)
            traffic
            HStack {
                Image(systemName: "shield.lefthalf.filled").foregroundStyle(store.adBlock ? Theme.mint : Theme.dim)
                Text("Ad blocking").font(.system(size: 13, weight: .medium))
                Spacer()
                Toggle("Ad blocking", isOn: Binding(get: { store.adBlock }, set: { on in Task { await store.setAdBlock(on) } }))
                    .toggleStyle(.switch).tint(Theme.mint).labelsHidden().controlSize(.small)
                    .disabled(store.adRules.isEmpty)
            }
            .padding(.horizontal, 14).frame(height: 44)
            .panel(14, fill: Theme.raised)
            .padding(.top, 10)
        }
        .padding(16)
    }

    private var traffic: some View {
        ZStack(alignment: .top) {
            Sparkline(values: store.history, closed: true)
                .fill(LinearGradient(colors: [Theme.sky.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom))
                .padding(.top, 46)
            Sparkline(values: store.history).stroke(Theme.accent, lineWidth: 1.5).padding(.top, 46)
            HStack {
                meter("Download", speed(store.down), "arrow.down", Theme.sky)
                Spacer()
                meter("Upload", speed(store.up), "arrow.up", Theme.violet)
            }
            .padding(14)
        }
        .frame(height: 104)
        .panel(14, fill: Theme.raised)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func meter(_ title: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
                .frame(width: 26, height: 26).background(color.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 10)).foregroundStyle(Theme.dim)
                Text(value).font(.system(size: 14, weight: .semibold).monospacedDigit())
            }
        }
    }
}

struct AddView: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add servers").font(.system(size: 20, weight: .bold, design: .rounded))
            Text("Paste a subscription URL, share links (vless, vmess, trojan, ss, hysteria2, tuic) or sing-box JSON.")
                .font(.system(size: 12)).foregroundStyle(Theme.dim)
            TextEditor(text: $store.draft)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8).frame(height: 130).panel(12, fill: Theme.raised)
            TextField("Name (optional)", text: $store.draftName)
                .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 34).panel(10, fill: Theme.raised)
            MessageBar(store: store)
            HStack {
                if store.busy { ProgressView().controlSize(.small) }
                Spacer()
                PillButton(title: "Cancel", icon: "xmark") { store.adding = false }.keyboardShortcut(.cancelAction)
                PillButton(title: "Add", icon: "plus", prominent: true) { Task { await store.addDraft() } }
                    .disabled(store.busy || store.draft.isEmpty)
                    .opacity(store.draft.isEmpty ? 0.5 : 1)
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(Theme.surface)
    }
}

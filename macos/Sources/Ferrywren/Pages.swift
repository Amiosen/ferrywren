import SwiftUI

struct RulesView: View {
    @ObservedObject var store: Store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                heading("COUNTRY PRESET")
                HStack(spacing: 8) {
                    ForEach(Store.regions, id: \.0) { code, title in
                        PillButton(title: title, icon: store.region == code ? "checkmark" : "globe", prominent: store.region == code) {
                            store.region = code
                            Task { await store.applyChanges() }
                        }
                    }
                }
                HStack {
                    heading("MY RULES  ·  CHECKED FIRST")
                    Spacer()
                    PillButton(title: "New rule", icon: "plus", prominent: true) { store.edit(CustomRule()) }
                }
                if store.custom.isEmpty {
                    row {
                        Text("Send your own domains, IPs or apps through the server, directly, or block them.")
                            .font(.system(size: 12)).foregroundStyle(Theme.dim)
                        Spacer()
                    }
                }
                ForEach(store.custom) { rule in
                    row {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Text(rule.values.joined(separator: ", ")).font(.system(size: 11)).foregroundStyle(Theme.dim).lineLimit(1)
                        }
                        Spacer()
                        OutboundTag(outbound: rule.outbound)
                        IconButton(icon: "pencil", help: "Edit", size: 26) { store.edit(rule) }
                        IconButton(icon: "trash", help: "Delete", size: 26) { Task { await store.deleteRule(rule.id) } }
                        toggle(rule.name, Binding(get: { rule.enabled }, set: { on in
                            if let index = store.custom.firstIndex(where: { $0.id == rule.id }) { store.custom[index].enabled = on }
                            Task { await store.applyChanges() }
                        }))
                    }
                }
                heading("RULES  ·  TOP FIRST, THE REST GOES THROUGH THE SERVER")
                ForEach(store.rules) { rule in
                    row {
                        Text(rule.name).font(.system(size: 13, weight: .medium))
                        Spacer()
                        OutboundTag(outbound: rule.outbound)
                        toggle(rule.name, Binding(get: { store.isOn(rule) }, set: { on in Task { await store.set(rule, on) } }))
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .bold)).kerning(1).foregroundStyle(Theme.dim).padding(.top, 6)
    }

    private func row<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 10, content: content).padding(.horizontal, 14).padding(.vertical, 9).panel(12)
    }

    private func toggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn).toggleStyle(.switch).tint(Theme.mint).labelsHidden().controlSize(.small)
    }
}

final class ActivityModel: ObservableObject {
    @Published var connections: [Connection] = []
    @Published var log: [String] = []
    @Published var showLog = false
}

struct ActivityView: View {
    @ObservedObject var store: Store
    @StateObject private var model = ActivityModel()

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                PillButton(title: "Connections (\(model.connections.count))", icon: "arrow.left.arrow.right", prominent: !model.showLog) { model.showLog = false }
                PillButton(title: "Log", icon: "text.alignleft", prominent: model.showLog) { model.showLog = true }
                Spacer()
            }
            ScrollView {
                if model.showLog {
                    Text(model.log.joined(separator: "\n"))
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(model.connections) { connection in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(connection.host).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                    Text(connection.rule).font(.system(size: 10)).foregroundStyle(Theme.dim).lineLimit(1)
                                }
                                Spacer()
                                Text(connection.route).font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(connection.route == "direct" ? Theme.sky : Theme.mint).lineLimit(1)
                                Text(ByteCountFormatter.string(fromByteCount: Int64(connection.bytes), countStyle: .binary))
                                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.dim)
                                    .frame(width: 70, alignment: .trailing)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            Divider().overlay(Theme.stroke)
                        }
                    }
                }
            }
            .defaultScrollAnchor(model.showLog ? .bottom : .top)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .panel()
        }
        .padding([.horizontal, .bottom], 14)
        // Polls only while this page is on screen.
        .task {
            while !Task.isCancelled {
                model.connections = await store.connections()
                model.log = store.core.logLines
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }
}


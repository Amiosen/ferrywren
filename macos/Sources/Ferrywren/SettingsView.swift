import ServiceManagement
import SwiftUI

struct RuleEditor: View {
    @ObservedObject var store: Store

    private static let kinds = [("domain_suffix", "Domain"), ("domain_keyword", "Keyword"), ("ip_cidr", "IP / CIDR"),
                                ("process_name", "App"), ("list", "Ready list")]
    private static let hints = [
        "domain_suffix": "One per line: example.com (includes its subdomains)",
        "domain_keyword": "Any domain containing these words: google",
        "ip_cidr": "1.2.3.4 or 10.0.0.0/8. Matches connections made to an IP, not to a name.",
        "process_name": "Process name as in Activity Monitor, one per line: Telegram",
        "list": "geosite:instagram, geosite:youtube, geoip:ir, acl:Claude",
    ]

    var body: some View {
        let rule = store.editingRule ?? CustomRule()
        VStack(alignment: .leading, spacing: 12) {
            Text("Routing rule").font(.system(size: 20, weight: .bold, design: .rounded))
            TextField("Name (optional)", text: Binding(get: { rule.name }, set: { store.editingRule?.name = $0 }))
                .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 34).panel(10, fill: Theme.raised)
            chips(Self.kinds, selected: rule.kind) { store.editingRule?.kind = $0; store.ruleError = nil }
            Text(Self.hints[rule.kind] ?? "").font(.system(size: 11)).foregroundStyle(Theme.dim)
            TextEditor(text: $store.ruleText)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8).frame(height: 110).panel(12, fill: Theme.raised)
            Text("Then send it").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.dim)
            chips([("proxy", "Through server"), ("direct", "Direct"), ("block", "Block")], selected: rule.outbound) {
                store.editingRule?.outbound = $0
            }
            if let error = store.ruleError {
                Text(error).font(.system(size: 12)).foregroundStyle(Theme.coral)
            }
            HStack {
                Spacer()
                PillButton(title: "Cancel", icon: "xmark") { store.editingRule = nil }.keyboardShortcut(.cancelAction)
                PillButton(title: "Save", icon: "checkmark", prominent: true) { Task { await store.saveRule() } }
            }
        }
        .padding(20)
        .frame(width: 540)
        .background(Theme.surface)
    }

    private func chips(_ options: [(String, String)], selected: String, pick: @escaping (String) -> Void) -> some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.0) { value, title in
                PillButton(title: title, icon: selected == value ? "checkmark" : "circle", prominent: selected == value) { pick(value) }
            }
        }
    }
}

/// Edits are held here until "Apply", so typing a port does not restart the core on every key.
final class SettingsDraft: ObservableObject {
    @Published var value: Settings?
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
}

enum PrefsPage: String, CaseIterable, Identifiable {
    case general = "General", rules = "Rules", network = "Network", activity = "Activity"
    var id: Self { self }
    var icon: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .rules: "arrow.triangle.branch"
        case .network: "network"
        case .activity: "waveform.path.ecg"
        }
    }
}

/// The second window: everything that is set once and left alone.
struct PrefsView: View {
    @ObservedObject var store: Store
    @StateObject private var draft = SettingsDraft()

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(PrefsPage.allCases) { page in
                    let active = store.prefsPage == page
                    Button { store.prefsPage = page } label: {
                        Label(page.rawValue, systemImage: page.icon)
                            .font(.system(size: 13, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? .white : Theme.dim)
                            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                            .background(active ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(.horizontal, 10).padding(.top, 48)
            .frame(width: 180)
            .background(Theme.surface)

            VStack(spacing: 0) {
                MessageBar(store: store).padding(.horizontal, 16).padding(.bottom, 8)
                switch store.prefsPage {
                case .general, .network: SettingsView(store: store, draft: draft, network: store.prefsPage == .network)
                case .rules: RulesView(store: store)
                case .activity: ActivityView(store: store)
                }
                if let value = draft.value, value != store.settings { unsaved(value) }
            }
            .padding(.top, 36)
        }
        .background(Theme.background)
        .ignoresSafeArea(edges: .top)
        .sheet(isPresented: Binding(get: { store.editingRule != nil }, set: { if !$0 { store.editingRule = nil } })) {
            RuleEditor(store: store)
        }
    }

    private func unsaved(_ value: Settings) -> some View {
        HStack {
            Text("Unsaved changes").font(.system(size: 12)).foregroundStyle(Theme.dim)
            Spacer()
            PillButton(title: "Discard", icon: "xmark") { draft.value = nil }
            PillButton(title: "Apply", icon: "checkmark", prominent: true) { apply(value) }
        }
        .padding(14)
        .background(Theme.surface)
    }

    private func apply(_ value: Settings) {
        guard (1024...65535).contains(value.proxyPort), ![19090, 19091].contains(value.proxyPort) else {
            store.message = "Port must be between 1024 and 65535, and not 19090 or 19091."
            return
        }
        guard (500...30_000).contains(value.testTimeout), value.testURL.hasPrefix("http") else {
            store.message = "Use an http(s) test URL and a timeout from 500 to 30000 ms."
            return
        }
        store.settings = value
        draft.value = nil
        Task { await store.applyChanges() }
    }
}

struct SettingsView: View {
    @ObservedObject var store: Store
    @ObservedObject var draft: SettingsDraft
    let network: Bool

    private var settings: Settings { draft.value ?? store.settings }
    private func binding<T>(_ path: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { settings[keyPath: path] }, set: { value in
            var next = settings
            next[keyPath: path] = value
            draft.value = next
        })
    }

    var body: some View {
        Form {
            if network {
                Section("DNS") {
                    TextField("DNS for direct connections", text: binding(\.directDNS), prompt: Text("System, or 1.1.1.1, or https://…/dns-query"))
                    Toggle("IPv4 only", isOn: binding(\.ipv4Only))
                }
                Section("Anti-censorship") {
                    Toggle("TLS fragment", isOn: binding(\.fragment))
                    Picker("Multiplex", selection: binding(\.multiplex)) {
                        Text("Off").tag("")
                        ForEach(["h2mux", "smux", "yamux"], id: \.self) { Text($0).tag($0) }
                    }
                    Text("Multiplex only works if the server supports it.").font(.caption).foregroundStyle(Theme.dim)
                }
                Section("Testing and logs") {
                    TextField("Latency test URL", text: binding(\.testURL))
                    TextField("Timeout (ms)", value: binding(\.testTimeout), format: .number.grouping(.never))
                    Picker("Log level", selection: binding(\.logLevel)) {
                        ForEach(["error", "warn", "info", "debug"], id: \.self) { Text($0).tag($0) }
                    }
                }
            } else {
                Section("General") {
                    Toggle("Launch at login", isOn: Binding(get: { draft.launchAtLogin }, set: setLaunchAtLogin))
                    Toggle("Connect when the app opens", isOn: binding(\.connectOnLaunch))
                    Toggle("Update subscriptions daily", isOn: binding(\.autoUpdate))
                }
                Section("Local proxy") {
                    Toggle("Set as macOS system proxy (not used in TUN mode)", isOn: Binding(get: { store.systemProxy }, set: { on in
                        store.systemProxy = on
                        Task { await store.applyChanges() }
                    }))
                    TextField("Port (HTTP and SOCKS)", value: binding(\.proxyPort), format: .number.grouping(.never))
                    Toggle("Allow other devices on your network", isOn: binding(\.allowLAN))
                    if settings.allowLAN {
                        Text("Anyone on the same network can use your connection; there is no password.")
                            .font(.caption).foregroundStyle(Theme.amber)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .tint(Theme.mint)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            store.message = "Could not change launch at login: \(error.localizedDescription)"
        }
        draft.launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

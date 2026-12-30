import Foundation

struct Node: Codable, Hashable, Identifiable {
    var tag: String
    var type: String
    var server: String
    var config: String
    var id: String { tag }
}

struct Profile: Codable, Identifiable {
    var id = UUID()
    var name: String
    var url: String?
    var nodes: [Node]
}

struct PresetRule: Decodable, Identifiable {
    let name: String
    let outbound: String
    let enabled: Bool
    var id: String { name }
    enum CodingKeys: String, CodingKey { case name, outbound, enabled = "switch" }
}

struct Connection: Identifiable {
    let id: String
    let host: String
    let route: String
    let rule: String
    let bytes: Int
}

struct CustomRule: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var kind = "domain_suffix"
    var values: [String] = []
    var outbound = "direct"
    var enabled = true
}

/// Advanced options. Missing keys keep their default, so old files still load.
struct Settings: Codable, Equatable {
    var proxyPort = 17890
    var allowLAN = false
    var directDNS = ""
    var ipv4Only = false
    var fragment = false
    var multiplex = ""
    var logLevel = "info"
    var testURL = "https://www.gstatic.com/generate_204"
    var testTimeout = 5000
    var connectOnLaunch = false
    var autoUpdate = false
    var tun = false

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws {
            value = try c.decodeIfPresent(T.self, forKey: key) ?? value
        }
        try read(.proxyPort, &proxyPort); try read(.allowLAN, &allowLAN); try read(.directDNS, &directDNS)
        try read(.ipv4Only, &ipv4Only); try read(.fragment, &fragment); try read(.multiplex, &multiplex)
        try read(.logLevel, &logLevel); try read(.testURL, &testURL); try read(.testTimeout, &testTimeout)
        try read(.connectOnLaunch, &connectOnLaunch); try read(.autoUpdate, &autoUpdate); try read(.tun, &tun)
    }
}

private struct Saved: Codable {
    var profiles: [Profile] = []
    var selected = ""
    var region = ""
    var toggles: [String: Bool] = [:]
    var systemProxy = true
    var custom: [CustomRule]? // optional: absent in files from 0.1
    var settings: Settings?
    var updated: Date?
    var favorites: [String]?
}

enum Status { case off, connecting, on }

@MainActor
final class Store: ObservableObject {
    static let regions = [("ir", "Iran"), ("cn", "China"), ("ru", "Russia"), ("default", "Other")]

    @Published var profiles: [Profile] = [] { didSet { nodes = Self.unique(profiles); save() } }
    /// All servers, with names made unique across subscriptions. Cached: every row reads it.
    private(set) var nodes: [Node] = []
    @Published var favorites: [String] = [] { didSet { save() } }
    @Published var collapsed: Set<UUID> = []
    @Published var prefsPage = PrefsPage.general
    @Published var testTotal = 0
    @Published var selected = "" { didSet { save() } }
    @Published var region = "default" { didSet { save(); loadRules() } }
    @Published var toggles: [String: Bool] = [:] { didSet { save() } }
    @Published var systemProxy = true { didSet { save() } }

    @Published var status = Status.off
    @Published var connectedAt = Date()
    @Published var latency: [String: Int] = [:] // ms, 0 = failed
    @Published var testing: Set<String> = []
    @Published var up = 0
    @Published var down = 0
    @Published var history: [Int] = Array(repeating: 0, count: 60)
    @Published var rules: [PresetRule] = []
    @Published var custom: [CustomRule] = [] { didSet { save() } }
    @Published var settings = Settings() { didSet { save() } }
    private var updated = Date.distantPast
    @Published var editingRule: CustomRule?
    @Published var ruleText = ""
    @Published var ruleError: String?
    @Published var message: String?

    // UI state (no @State: its macro needs Xcode).
    @Published var search = ""
    @Published var sortByLatency = false
    @Published var adding = false
    @Published var draftName = ""
    @Published var draft = ""
    @Published var busy = false

    let core = Core(name: "core", apiPort: 19090)
    private let tester = Core(name: "tester", apiPort: 19091)
    private var traffic: Task<Void, Never>?
    private var loaded = false
    private var file: URL { Paths.home.appendingPathComponent("state.json") }

    init() {
        var saved = Saved()
        if let data = try? Data(contentsOf: file) {
            if let decoded = try? JSONDecoder().decode(Saved.self, from: data) {
                saved = decoded
            } else { // keep what we cannot read instead of overwriting it
                try? data.write(to: file.appendingPathExtension("bad"))
            }
        }
        profiles = saved.profiles
        nodes = Self.unique(saved.profiles)
        favorites = saved.favorites ?? []
        selected = saved.selected
        region = saved.region.isEmpty ? Self.guessRegion() : saved.region
        toggles = saved.toggles
        systemProxy = saved.systemProxy
        custom = saved.custom ?? []
        settings = saved.settings ?? Settings()
        updated = saved.updated ?? .distantPast
        loaded = true
        loadRules()
        core.onExit = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.message = "The core stopped unexpectedly. See Settings → Activity."
                self.disconnected()
                await clearSystemProxy(port: self.settings.proxyPort)
            }
        }
        Task {
            await core.stopLeftover()
            await tester.stopLeftover()
            await clearSystemProxy(port: settings.proxyPort)
            if settings.connectOnLaunch, !nodes.isEmpty { await connect() }
            while !Task.isCancelled {
                if settings.autoUpdate, Date().timeIntervalSince(updated) > 86_400 { await updateAll() }
                try? await Task.sleep(nanoseconds: 3_600_000_000_000)
            }
        }
    }

    private static func guessRegion() -> String {
        if TimeZone.current.identifier == "Asia/Tehran" { return "ir" }
        let code = Locale.current.region?.identifier.lowercased() ?? ""
        return regions.contains { $0.0 == code } ? code : "default"
    }

    private func save() {
        guard loaded else { return }
        let saved = Saved(profiles: profiles, selected: selected, region: region, toggles: toggles, systemProxy: systemProxy,
                          custom: custom, settings: settings, updated: updated, favorites: favorites)
        do {
            try JSONEncoder().encode(saved).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            message = "Could not save: \(error.localizedDescription)"
        }
    }

    // MARK: servers

    private static func unique(_ profiles: [Profile]) -> [Node] {
        var seen: [String: Int] = [:]
        return profiles.flatMap(\.nodes).map { node in
            var node = node
            let count = (seen[node.tag] ?? 0) + 1
            seen[node.tag] = count
            if count > 1 { node.tag += " (\(count))" }
            return node
        }
    }

    var visibleNodes: [Node] { filtered(nodes) }

    /// Applies the search box and sort order to a list of servers.
    func filtered(_ nodes: [Node]) -> [Node] {
        var list = nodes
        if !search.isEmpty { list = list.filter { $0.tag.localizedCaseInsensitiveContains(search) } }
        if sortByLatency {
            func rank(_ n: Node) -> Int { let ms = latency[n.tag] ?? 0; return ms > 0 ? ms : .max }
            list.sort { rank($0) < rank($1) }
        }
        return list
    }

    /// Each subscription with its slice of `nodes`.
    var groups: [(profile: Profile, nodes: [Node])] {
        var start = 0
        return profiles.map { profile in
            defer { start += profile.nodes.count }
            return (profile, Array(nodes[start..<start + profile.nodes.count]))
        }
    }

    func toggleFavorite(_ tag: String) {
        if let index = favorites.firstIndex(of: tag) { favorites.remove(at: index) } else { favorites.append(tag) }
    }

    var current: Node? { nodes.first { $0.tag == selected } ?? nodes.first }

    private func parse(_ content: Data) async throws -> [Node] {
        struct Parsed: Decodable { let nodes: [Node]; let skipped: Int }
        let output = try await Tool.run(Paths.helper, ["parse"], input: content)
        let parsed = try JSONDecoder().decode(Parsed.self, from: output)
        if parsed.nodes.isEmpty {
            throw Failure("No supported servers found. Use a subscription link, share links or sing-box JSON (Clash YAML is not supported yet).")
        }
        if parsed.skipped > 0 { message = "\(parsed.skipped) unsupported entries were skipped." }
        return parsed.nodes
    }

    private func download(_ url: String) async throws -> Data {
        guard let url = URL(string: url) else { throw Failure("Invalid URL.") }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Ferrywren/0.1", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let status = (response as? HTTPURLResponse)?.statusCode, status >= 300 {
            throw Failure("The subscription server answered \(status).")
        }
        return data
    }

    func addDraft() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let isURL = (text.hasPrefix("https://") || text.hasPrefix("http://")) && !text.contains("\n")
        busy = true
        defer { busy = false }
        do {
            let nodes = try await parse(isURL ? download(text) : Data(text.utf8))
            let fallback = isURL ? (URL(string: text)?.host ?? "Subscription") : "Manual"
            profiles.append(Profile(name: draftName.isEmpty ? fallback : draftName, url: isURL ? text : nil, nodes: nodes))
            draft = ""
            draftName = ""
            adding = false
            await applyChanges()
        } catch {
            message = error.localizedDescription
        }
    }

    func refresh(_ id: UUID) async {
        guard let url = profiles.first(where: { $0.id == id })?.url else { return }
        busy = true
        defer { busy = false }
        do {
            let nodes = try await parse(download(url))
            guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
            profiles[index].nodes = nodes
            await applyChanges()
        } catch {
            message = error.localizedDescription
        }
    }

    func updateAll() async {
        updated = Date()
        for profile in profiles where profile.url != nil { await refresh(profile.id) }
        save()
    }

    func remove(_ id: UUID) async {
        profiles.removeAll { $0.id == id }
        await applyChanges()
    }

    // MARK: connection

    private func request(proxyPort: Int) -> [String: Any] {
        let configs = nodes.map { node -> String in
            guard var object = try? JSONSerialization.jsonObject(with: Data(node.config.utf8)) as? [String: Any] else { return node.config }
            object["tag"] = node.tag
            let data = try? JSONSerialization.data(withJSONObject: object)
            return data.map { String(decoding: $0, as: UTF8.self) } ?? node.config
        }
        return ["nodes": configs, "selected": selected, "region": region, "toggles": toggles,
                "dataDir": Paths.data.path, "proxyPort": proxyPort, "systemProxy": systemProxy,
                "custom": custom.filter(\.enabled).map { ["kind": $0.kind, "values": $0.values, "outbound": $0.outbound] },
                "allowLAN": settings.allowLAN, "directDNS": settings.directDNS, "ipv4Only": settings.ipv4Only,
                "fragment": settings.fragment, "multiplex": settings.multiplex, "logLevel": settings.logLevel,
                "tun": settings.tun]
    }

    func toggleConnection() async {
        if status == .off { await connect() } else if status == .on { disconnect() }
    }

    func connect() async {
        guard !nodes.isEmpty else {
            message = "Add a server first."
            return
        }
        if selected.isEmpty || !nodes.contains(where: { $0.tag == selected }) { selected = nodes[0].tag }
        status = .connecting
        message = nil
        do {
            try await core.start(request: request(proxyPort: settings.proxyPort), asRoot: settings.tun)
            status = .on
            connectedAt = Date()
            watchTraffic()
        } catch {
            message = error.localizedDescription
            disconnected()
            await clearSystemProxy(port: settings.proxyPort)
        }
    }

    func disconnect() {
        core.stop()
        disconnected()
    }

    private func disconnected() {
        traffic?.cancel()
        status = .off
        up = 0
        down = 0
        history = Array(repeating: 0, count: 60)
    }

    func setTUN(_ on: Bool) async {
        guard on != settings.tun else { return }
        settings.tun = on
        await applyChanges()
    }

    /// Restarts a live connection so new servers or rules take effect.
    func applyChanges() async {
        if status == .on { await connect() }
    }

    func select(_ tag: String) async {
        selected = tag
        guard status == .on else { return }
        do {
            try await core.call("proxies/proxy", method: "PUT", body: ["name": tag])
        } catch {
            message = error.localizedDescription
        }
    }

    func shutdown() {
        core.stop()
        tester.stop()
    }

    private func watchTraffic() {
        traffic?.cancel()
        traffic = Task { [weak self] in
            guard let core = self?.core, let lines = try? await core.lines("traffic") else { return }
            do {
                for try await line in lines {
                    guard let self, let sample = try? JSONDecoder().decode([String: Int].self, from: Data(line.utf8)) else { continue }
                    self.up = sample["up"] ?? 0
                    self.down = sample["down"] ?? 0
                    self.history = self.history.dropFirst() + [self.down]
                }
            } catch {}
        }
    }

    func connections() async -> [Connection] {
        guard status == .on, let data = try? await core.call("connections"),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = object["connections"] as? [[String: Any]] else { return [] }
        return items.map { item in
            let meta = item["metadata"] as? [String: Any] ?? [:]
            let host = (meta["host"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? meta["destinationIP"] as? String ?? "?"
            return Connection(id: item["id"] as? String ?? UUID().uuidString,
                              host: "\(host):\(meta["destinationPort"] as? String ?? "")",
                              route: (item["chains"] as? [String])?.first ?? "",
                              rule: item["rule"] as? String ?? "",
                              bytes: (item["upload"] as? Int ?? 0) + (item["download"] as? Int ?? 0))
        }.sorted { $0.bytes > $1.bytes }
    }

    // MARK: latency

    func test(_ tags: [String]) async {
        guard !tags.isEmpty, testing.isEmpty else { return }
        testing = Set(tags)
        testTotal = tags.count
        defer { testing = [] }
        var engine = core
        if status != .on {
            do {
                try await tester.start(request: request(proxyPort: 0))
                engine = tester
            } catch {
                message = error.localizedDescription
                return
            }
        }
        defer { if engine === tester { tester.stop() } }
        let target = Core.escape(settings.testURL)
        let timeout = settings.testTimeout
        await withTaskGroup(of: (String, Int).self) { group in
            var waiting = tags.makeIterator()
            func next() {
                guard let tag = waiting.next() else { return }
                group.addTask { [engine] in
                    let data = try? await engine.call("proxies/\(Core.escape(tag))/delay?timeout=\(timeout)&url=\(target)")
                    let result = data.flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) }
                    return (tag, result?["delay"] ?? 0)
                }
            }
            for _ in 0..<12 { next() }
            for await (tag, ms) in group {
                latency[tag] = ms
                testing.remove(tag)
                next()
            }
        }
    }

    func connectFastest() async {
        await test(nodes.map(\.tag))
        guard let best = latency.filter({ $0.value > 0 }).min(by: { $0.value < $1.value })?.key else {
            message = "No server answered the test."
            return
        }
        await select(best)
        if status == .off { await connect() }
    }

    // MARK: rules

    func edit(_ rule: CustomRule) {
        ruleText = rule.values.joined(separator: "\n")
        ruleError = nil
        editingRule = rule
    }

    /// Cleans what the user typed; throws on anything sing-box would refuse.
    private func values(_ text: String, kind: String) throws -> [String] {
        let separators: CharacterSet = kind == "process_name" ? .newlines : CharacterSet(charactersIn: ", \n\t")
        let entries = text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if entries.isEmpty { throw Failure("Enter at least one value.") }
        return try entries.map { entry in
            switch kind {
            case "domain_suffix":
                // Accept a pasted URL or "*.example.com".
                var host = URL(string: entry.contains("://") ? entry : "x://\(entry)")?.host ?? entry
                if host.hasPrefix("*.") { host.removeFirst(2) }
                return host.lowercased()
            case "ip_cidr":
                let parts = entry.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
                var v4 = in_addr(), v6 = in6_addr()
                let isV4 = inet_pton(AF_INET, parts[0], &v4) == 1
                let isV6 = inet_pton(AF_INET6, parts[0], &v6) == 1
                let bits = parts.count == 2 ? Int(parts[1]) : (isV4 ? 32 : 128)
                guard parts.count <= 2, isV4 || isV6, let bits, (0...(isV4 ? 32 : 128)).contains(bits) else {
                    throw Failure("\"\(entry)\" is not an IP address or range.")
                }
                return entry
            case "list":
                let parts = entry.split(separator: ":").map(String.init)
                let file = Paths.data.appendingPathComponent("rules/\(parts.first ?? "")/\(parts.last ?? "").srs")
                guard parts.count == 2, !entry.contains("/"), FileManager.default.fileExists(atPath: file.path) else {
                    throw Failure("No list named \"\(entry)\". Examples: geosite:instagram, geoip:ir")
                }
                return entry
            default:
                return entry
            }
        }
    }

    func saveRule() async {
        guard var rule = editingRule else { return }
        do {
            rule.values = try values(ruleText, kind: rule.kind)
        } catch {
            ruleError = error.localizedDescription
            return
        }
        if rule.name.isEmpty { rule.name = rule.values[0] }
        if let index = custom.firstIndex(where: { $0.id == rule.id }) { custom[index] = rule } else { custom.append(rule) }
        editingRule = nil
        await applyChanges()
    }

    func deleteRule(_ id: UUID) async {
        custom.removeAll { $0.id == id }
        await applyChanges()
    }

    private func loadRules() {
        struct File: Decodable { let rules: [PresetRule] }
        let url = Paths.data.appendingPathComponent("preset/\(region).json")
        rules = (try? JSONDecoder().decode(File.self, from: Data(contentsOf: url)))?.rules ?? []
    }

    func isOn(_ rule: PresetRule) -> Bool { toggles[rule.name] ?? rule.enabled }

    func set(_ rule: PresetRule, _ on: Bool) async {
        toggles[rule.name] = on
        await applyChanges()
    }

    var adRules: [PresetRule] { rules.filter { $0.name.localizedCaseInsensitiveContains("adblock") } }
    var adBlock: Bool { adRules.contains(where: isOn) }

    func setAdBlock(_ on: Bool) async {
        for rule in adRules { toggles[rule.name] = on }
        await applyChanges()
    }
}

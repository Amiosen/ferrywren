import Foundation

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Where the bundled tools and the user's files live.
enum Paths {
    static let resources = Bundle.main.resourceURL!
    static let core = resources.appendingPathComponent("sing-box")
    static let helper = resources.appendingPathComponent("fwcore")
    static let data = resources.appendingPathComponent("data")
    static let home: URL = {
        let url = ProcessInfo.processInfo.environment["FERRYWREN_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Ferrywren")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return url
    }()
}

enum Tool {
    /// Runs a program to completion, feeding it input and returning its stdout.
    static func run(_ executable: URL, _ arguments: [String], input: Data = Data()) async throws -> Data {
        try await Task.detached {
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stderr
            try process.run()
            DispatchQueue.global().async {
                try? stdin.fileHandleForWriting.write(contentsOf: input)
                try? stdin.fileHandleForWriting.close()
            }
            var errors = Data()
            let group = DispatchGroup()
            DispatchQueue.global().async(group: group) { errors = stderr.fileHandleForReading.readDataToEndOfFile() }
            let output = stdout.fileHandleForReading.readDataToEndOfFile()
            group.wait()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw Failure(String(decoding: errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return output
        }.value
    }
}

/// One running sing-box process and its local control API.
final class Core {
    let apiPort: Int
    private let name: String
    private let secret = UUID().uuidString
    private var process: Process?
    private var log: [String] = []
    private let lock = NSLock()
    var onExit: (() -> Void)?
    /// Set while the core runs as root; holds its log and a "done" marker.
    private var rootDir: URL?
    private var rootWatch: Task<Void, Never>?
    private var stopFile: URL { Paths.home.appendingPathComponent("\(name).stop") }

    init(name: String, apiPort: Int) {
        self.name = name
        self.apiPort = apiPort
    }

    var isRunning: Bool { rootDir.map { !Self.finished($0) } ?? process?.isRunning ?? false }
    var logLines: [String] {
        guard let rootDir else { return lock.withLock { log } }
        guard let handle = try? FileHandle(forReadingFrom: rootDir.appendingPathComponent("core.log")) else { return [] }
        defer { try? handle.close() }
        let end = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: end > 60_000 ? end - 60_000 : 0)
        let text = String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
        return text.split(separator: "\n").suffix(500).map(String.init)
    }

    private static func finished(_ dir: URL) -> Bool {
        FileManager.default.fileExists(atPath: dir.appendingPathComponent("done").path)
    }

    private static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Runs as root after the user types their password. It lives only while
    /// the app does, and everything it writes stays in a root-owned directory,
    /// so nothing the user's own processes control is written to as root.
    private func rootScript(config: URL) -> String {
        """
        set -e
        rm -rf /var/run/ferrywren.*
        d=$(mktemp -d /var/run/ferrywren.XXXXXX)
        chmod 755 "$d"
        (umask 077; /usr/bin/sudo -u '#\(getuid())' /bin/cat \(Self.quote(config.path)) > "$d/config.json")
        (
          \(Self.quote(Paths.core.path)) run --disable-color -c "$d/config.json" -D "$d" > "$d/core.log" 2>&1 &
          core=$!
          while kill -0 $core && kill -0 \(getpid()) && [ ! -e \(Self.quote(stopFile.path)) ]; do sleep 0.3; done
          kill $core || true
          wait $core || true
          rm -f "$d/config.json"
          touch "$d/done"
        ) > /dev/null 2>&1 &
        echo "$d"
        """
    }

    private func startAsRoot(config: URL) async throws {
        try? FileManager.default.removeItem(at: stopFile)
        let output: Data
        do {
            output = try await Tool.run(URL(fileURLWithPath: "/usr/bin/osascript"), [
                "-e", "on run argv",
                "-e", "do shell script (item 1 of argv) with prompt \"Ferrywren needs your password to turn on TUN mode.\" with administrator privileges",
                "-e", "end run", rootScript(config: config),
            ])
        } catch {
            if error.localizedDescription.contains("-128") { throw Failure("TUN was cancelled: no password entered.") }
            throw error
        }
        let dir = URL(fileURLWithPath: String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        rootDir = dir
        rootWatch = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if !Task.isCancelled, Self.finished(dir) { self?.onExit?(); return }
            }
        }
    }

    private var pidFile: URL { Paths.home.appendingPathComponent("\(name).pid") }

    func start(request: [String: Any], asRoot: Bool = false) async throws {
        stop()
        rootDir = nil
        var request = request
        request["apiPort"] = apiPort
        request["secret"] = secret
        let config = try await Tool.run(Paths.helper, ["config"], input: JSONSerialization.data(withJSONObject: request))
        let file = Paths.home.appendingPathComponent("\(name).json")
        try config.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)

        if asRoot {
            try await startAsRoot(config: file)
        } else {
            try spawn(config: file)
        }

        for _ in 0..<100 {
            if !isRunning { break }
            if (try? await call("version")) != nil { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let reason = logLines.last(where: { $0.contains("FATAL") }) ?? logLines.last ?? "no output"
        rootWatch?.cancel()
        stop()
        throw Failure("The core did not start: \(reason)")
    }

    private func spawn(config file: URL) throws {
        let process = Process()
        process.executableURL = Paths.core
        process.arguments = ["run", "--disable-color", "-c", file.path, "-D", Paths.home.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            self?.append(String(decoding: data, as: UTF8.self))
        }
        process.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async {
                guard let self, self.process === ended else { return } // stopped on purpose
                self.process = nil
                self.onExit?()
            }
        }
        lock.withLock { log = [] }
        try process.run()
        self.process = process
        try? "\(process.processIdentifier)".write(to: pidFile, atomically: true, encoding: .utf8)
    }

    /// SIGTERM lets sing-box restore the system proxy before it exits.
    func stop() {
        rootWatch?.cancel()
        if let dir = rootDir, !Self.finished(dir) {
            // We cannot signal a root process; its script watches for this file.
            FileManager.default.createFile(atPath: stopFile.path, contents: nil)
            for _ in 0..<50 where !Self.finished(dir) { usleep(100_000) }
        }
        guard let running = process else { return }
        process = nil
        running.terminate()
        running.waitUntilExit()
        try? FileManager.default.removeItem(at: pidFile)
    }

    /// Ends a core left behind by an app that crashed or was force-quit.
    func stopLeftover() async {
        guard let text = try? String(contentsOf: pidFile, encoding: .utf8), let pid = Int32(text),
              let command = try? await Tool.run(URL(fileURLWithPath: "/bin/ps"), ["-p", "\(pid)", "-o", "command="]),
              String(decoding: command, as: UTF8.self).contains("\(name).json")
        else { return }
        kill(pid, SIGTERM)
        try? await Task.sleep(nanoseconds: 500_000_000)
    }

    private func append(_ text: String) {
        lock.withLock {
            log += text.split(separator: "\n").map(String.init)
            if log.count > 500 { log.removeFirst(log.count - 500) }
        }
    }

    // MARK: control API

    func request(_ path: String, method: String = "GET", body: [String: String]? = nil) -> URLRequest {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(apiPort)/\(path)")!)
        request.httpMethod = method
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        if let body { request.httpBody = try? JSONEncoder().encode(body) }
        request.timeoutInterval = 10
        return request
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:] // never through a proxy, ours included
        configuration.httpMaximumConnectionsPerHost = 16
        return URLSession(configuration: configuration)
    }()

    @discardableResult
    func call(_ path: String, method: String = "GET", body: [String: String]? = nil) async throws -> Data {
        let (data, response) = try await Self.session.data(for: request(path, method: method, body: body))
        guard let status = (response as? HTTPURLResponse)?.statusCode, status < 300 else {
            throw Failure("Core request failed: \(path)")
        }
        return data
    }

    func lines(_ path: String) async throws -> AsyncLineSequence<URLSession.AsyncBytes> {
        var streaming = request(path)
        streaming.timeoutInterval = 3600
        return try await Self.session.bytes(for: streaming).0.lines
    }

    static func escape(_ component: String) -> String {
        component.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? component
    }
}

/// Turns off a system proxy that still points at us, so a crash never leaves the Mac offline.
func clearSystemProxy(port: Int) async {
    let tool = URL(fileURLWithPath: "/usr/sbin/networksetup")
    guard let list = try? await Tool.run(tool, ["-listallnetworkservices"]) else { return }
    for service in String(decoding: list, as: UTF8.self).split(separator: "\n").dropFirst().map(String.init)
    where !service.hasPrefix("*") {
        for kind in ["webproxy", "securewebproxy", "socksfirewallproxy"] {
            guard let data = try? await Tool.run(tool, ["-get\(kind)", service]) else { continue }
            let text = String(decoding: data, as: UTF8.self)
            if text.contains("Enabled: Yes"), text.contains("Server: 127.0.0.1"), text.contains("Port: \(port)\n") {
                _ = try? await Tool.run(tool, ["-set\(kind)state", service, "off"])
            }
        }
    }
}

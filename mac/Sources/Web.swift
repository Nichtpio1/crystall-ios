import AppKit
import CryptoKit
import ServiceManagement

/// Downloads that are only kept if their checksum is right.
enum Web {
    static let session: URLSession = {
        let how = URLSessionConfiguration.ephemeral
        how.httpAdditionalHeaders = ["User-Agent": "Crystall-for-Mac"]
        how.timeoutIntervalForRequest = 30
        return URLSession(configuration: how)
    }()

    static func json<T: Decodable>(_ type: T.Type, _ url: URL) async throws -> T {
        var ask = URLRequest(url: url)
        ask.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, answer) = try await session.data(for: ask)
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw PadError.said("The server answered with an error. Try again later.") }
        return try JSONDecoder().decode(type, from: data)
    }

    private final class Watch: NSObject, URLSessionTaskDelegate {
        let moved: @Sendable (Double) -> Void
        var look: NSKeyValueObservation?
        init(_ moved: @escaping @Sendable (Double) -> Void) { self.moved = moved }
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) { look = task.progress.observe(\.fractionCompleted) { [moved] now, _ in moved(now.fractionCompleted) } }
    }

    static func get(_ url: URL, to: URL, size: Int, sha512: String? = nil, sha256: String? = nil, moved: @escaping @Sendable (Double) -> Void) async throws {
        let (part, answer) = try await session.download(from: url, delegate: Watch(moved))
        defer { try? FileManager.default.removeItem(at: part) }
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw PadError.said("The download did not work. Try again later.") }
        let data = try Data(contentsOf: part, options: .mappedIfSafe)
        func text<D: Sequence>(_ hash: D) -> String where D.Element == UInt8 { hash.map { String(format: "%02x", $0) }.joined() }
        let right = sha512.map { text(SHA512.hash(data: data)) == $0.lowercased() } ?? sha256.map { text(SHA256.hash(data: data)) == $0.lowercased() } ?? false
        guard data.count == size, right else { throw PadError.said("The download is not complete or was changed. Try again in a few minutes.") }
        try? FileManager.default.removeItem(at: to)
        try FileManager.default.copyItem(at: part, to: to)
    }
}

/// Finds mods and packs on modrinth.com that fit a version on the iPad.
enum Modrinth {
    struct Project: Decodable, Identifiable {
        var project_id: String, slug: String?, title: String, description: String, icon_url: String?, downloads: Int
        var id: String { project_id }
        var icon: URL? { icon_url.flatMap { $0.hasPrefix("https://cdn.modrinth.com/") ? URL(string: $0) : nil } }
    }
    private struct Hits: Decodable { var hits: [Project] }
    private struct Version: Decodable {
        struct File: Decodable { var filename: String, url: String, primary: Bool, size: Int, hashes: [String: String] }
        struct Need: Decodable { var project_id: String?, version_id: String?, dependency_type: String }
        var id: String, version_type: String, files: [File], dependencies: [Need]?
    }
    private struct Slug: Decodable { var slug: String }
    struct Pick { var project: String, slug: String, file: String, url: URL, sha512: String, size: Int }

    private static func match(_ text: String, _ pattern: String) -> [String]? {
        guard let m = try! NSRegularExpression(pattern: pattern).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
    /// "fabric-loader-0.18.1-1.21.11" is 1.21.11 with fabric. No loader: no mods.
    static func read(_ version: String) -> (minecraft: String, loader: String?) {
        if let f = match(version, #"^(fabric|quilt)-loader-[^-]+-(.+)$"#) { return (f[1], f[0]) }
        if let g = match(version, #"^(1\.\d+(?:\.\d+)?|\d\d\.\d+(?:\.\d+)?)-forge"#) { return (g[0], "forge") }
        if let n = match(version, #"^neoforge-(\d+)\.(\d+)\.(\d+)"#), let a = Int(n[0]) {
            if a >= 26 { return (n[2] == "0" ? "\(a).\(n[1])" : "\(a).\(n[1]).\(n[2])", "neoforge") }
            return (n[1] == "0" ? "1.\(a)" : "1.\(a).\(n[1])", "neoforge")
        }
        // Cleanroom ("1.12.2-Cleanroom-0.6.13-alpha", "Cleanroom-0.7.20-alpha") runs Forge's mods for 1.12.2
        if version.range(of: "cleanroom", options: .caseInsensitive) != nil { return ("1.12.2", "forge") }
        return (version, nil)
    }

    private static func ask<T: Decodable>(_ type: T.Type, _ path: String, _ what: [String: String] = [:]) async throws -> T {
        var url = URLComponents(string: "https://api.modrinth.com/v2/")!
        url.path += path
        if !what.isEmpty { url.queryItems = what.map { URLQueryItem(name: $0.key, value: $0.value) } }
        // A plus stands for a space there
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return try await Web.json(type, url.url!)
    }
    private static func list(_ all: [String]) -> String { String(decoding: try! JSONEncoder().encode(all), as: UTF8.self) }

    static func search(_ words: String, _ kind: String, _ version: String) async throws -> [Project] {
        let fits = read(version)
        var facets = [["project_type:" + (kind == "mods" ? "mod" : kind == "resourcepacks" ? "resourcepack" : "shader")], ["versions:" + fits.minecraft]]
        if kind == "mods", let loader = fits.loader { facets.append(["categories:" + loader]) }
        return try await ask(Hits.self, "search", ["limit": "30", "query": words, "index": words.isEmpty ? "downloads" : "relevance", "facets": String(decoding: try JSONEncoder().encode(facets), as: UTF8.self)]).hits
    }

    /// The newest fitting file and everything it needs that is not there yet.
    static func pick(_ project: Project, _ kind: String, _ version: String, there: [String]) async throws -> [Pick] {
        var picks: [Pick] = []
        try await add(&picks, project.id, project.slug ?? "", nil, kind, version, there, 0)
        return picks
    }
    private static func plain(_ name: String) -> String { name.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }

    private static func add(_ picks: inout [Pick], _ id: String, _ slug: String, _ exact: String?, _ kind: String, _ version: String, _ there: [String], _ depth: Int) async throws {
        if picks.contains(where: { $0.project == id }) || depth > 4 { return }
        let fits = read(version)
        var filter = ["game_versions": list([fits.minecraft])]
        if kind == "mods", let loader = fits.loader { filter["loaders"] = list([loader]) }
        let all = try await ask([Version].self, "project/\(id)/version", filter)
        guard let one = all.first(where: { $0.id == exact }) ?? all.first(where: { $0.version_type == "release" }) ?? all.first else { throw PadError.said("\(slug.isEmpty ? "Something it needs" : slug) has no version for \(fits.minecraft)\(fits.loader.map { " with " + $0 } ?? "").") }
        guard let file = one.files.first(where: \.primary) ?? one.files.first else { throw PadError.said("Modrinth has no file for this.") }
        guard file.url.hasPrefix("https://cdn.modrinth.com/"), let url = URL(string: file.url), Files.safe(file.filename) == file.filename, file.filename.count <= 200, ["jar", "zip"].contains((file.filename as NSString).pathExtension.lowercased()), let sha = file.hashes["sha512"]
        else { throw PadError.said("Modrinth gave a file that does not belong here.") }
        picks.append(Pick(project: id, slug: slug, file: file.filename, url: url, sha512: sha, size: file.size))
        guard kind == "mods" else { return }
        for need in one.dependencies ?? [] where need.dependency_type == "required" {
            guard let wanted = need.project_id, !wanted.isEmpty, !picks.contains(where: { $0.project == wanted }) else { continue }
            let short = try await ask(Slug.self, "project/\(wanted)").slug
            // Two versions of the same thing stop some loaders
            if !short.isEmpty, there.contains(where: { plain($0).hasPrefix(plain(short)) }) { continue }
            try await add(&picks, wanted, short, need.version_id, kind, version, there, depth + 1)
        }
    }
}

/// Looks for a newer version once a day and installs it when the player says so.
@MainActor final class Updater: ObservableObject {
    struct Offer: Codable, Equatable { var version: String, sha256: String, size: Int }
    static let shared = Updater(), place = "https://github.com/Nichtpio1/crystall-ios/releases/download/mac/"
    nonisolated static let mine = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    @Published private(set) var ready: Offer?
    @Published private(set) var part: Double?
    private var following = false

    nonisolated static func newer(_ there: String, than mine: String) -> Bool { there.range(of: #"^\d+(\.\d+)+$"#, options: .regularExpression) != nil && there.compare(mine, options: .numeric) == .orderedDescending }

    func look() async -> String {
        guard let one = try? await Web.json(Offer.self, URL(string: Updater.place + "mac.json")!) else { return "Could not look for updates. Is this Mac online?" }
        ready = one.sha256.count == 64 && one.size > 0 && Updater.newer(one.version, than: Updater.mine) ? one : nil
        return ready.map { "Version \($0.version) is ready." } ?? "You have the newest version."
    }
    func follow() {
        guard !following else { return }
        following = true
        Task { while true { if Session.shared.settings.lookForUpdates { _ = await look() }; try? await Task.sleep(for: .seconds(86400)) } }
    }

    func install() async {
        guard let update = ready, part == nil else { return }
        let app = Bundle.main.bundleURL, session = Session.shared
        guard !app.path.contains("/AppTranslocation/"), FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else { session.say("Move Crystall into Applications first, then it can update itself."); return }
        part = 0
        defer { part = nil }
        do {
            let room = try Files.temporary()
            defer { try? FileManager.default.removeItem(at: room) }
            let zip = room.appendingPathComponent("Crystall-Mac.zip")
            try await Web.get(URL(string: Updater.place + "Crystall-Mac.zip")!, to: zip, size: update.size, sha256: update.sha256) { value in Task { @MainActor in if self.part != nil { self.part = value } } }
            let fresh = room.appendingPathComponent("Crystall.app")
            try await Pad.on(.global(qos: .userInitiated)) {
                try Files.ditto(["-x", "-k", zip.path, room.path])
                try Files.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", fresh.path], "The update is damaged. Try again later.")
            }
            guard Bundle(url: fresh)?.bundleIdentifier == Bundle.main.bundleIdentifier else { throw PadError.said("The update is damaged. Try again later.") }
            _ = try FileManager.default.replaceItemAt(app, withItemAt: fresh)
            // Opens the new one as soon as this one is gone
            let next = Process()
            next.executableURL = URL(fileURLWithPath: "/bin/sh")
            next.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"", "sh", "\(ProcessInfo.processInfo.processIdentifier)", app.path]
            try next.run()
            NSApp.terminate(nil)
        } catch { session.say("The update did not work: \(error.localizedDescription)") }
    }
}

/// Opening when the player signs in to the Mac.
@MainActor enum Login {
    static var on: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set { do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {} }
    }
}

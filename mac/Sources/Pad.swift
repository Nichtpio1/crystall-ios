import Foundation

struct PadInfo: Codable, Equatable {
    var name: String, model: String, version: String, battery: Double, charging: Bool, free: Double, game: String?, streamable: Bool, java: Bool?, platform: String?
    /// Crystall for Android: it shows no game on a Mac yet, and does not answer while one runs
    var android: Bool { platform == "android" }
}
struct Instance: Codable, Hashable, Identifiable {
    var key: String, name: String, version: String, folder: String, worlds: Double, mods: Double
    var id: String { key }
}
struct Game: Codable, Hashable, Identifiable { var id: String, title: String, steam: String? }
struct Library: Codable, Equatable { var instances: [Instance], games: [Game] }
struct World: Codable, Hashable, Identifiable {
    var folder: String, name: String, date: Double, size: Double
    var id: String { folder }
}
struct Shot: Codable, Hashable, Identifiable {
    var instance: String, file: String, date: Double, size: Double
    var id: String { instance + "|" + file }
}
/// A mod, resource pack or shader pack.
struct AddOn: Codable, Hashable, Identifiable {
    var file: String, size: Double, on: Bool
    var id: String { file }
}
/// A computer that may use the iPad, or one it blocked.
struct Computer: Codable, Hashable, Identifiable { var id: String, name: String, seen: Double, me: Bool, on: Bool, blocked: Bool }
struct Computers: Codable { var day: Bool, pcs: [Computer] }

enum PadError: LocalizedError, Equatable {
    case said(String), notPaired, gone, stopped
    var errorDescription: String? {
        switch self {
        case .said(let text): return text
        case .notPaired: return "This Mac was removed on the device, or the pairing ended. Remove the device in Settings and pair again."
        case .gone: return "The device did not answer. Is Crystall open on it?"
        case .stopped: return "Stopped."
        }
    }
}

/// A copy or a stream that can be stopped from outside.
final class Stopper: @unchecked Sendable {
    private let lock = NSLock()
    private var link: MacLink?
    private var over = false
    var stopped: Bool { lock.withLock { over } }
    func hold(_ one: MacLink) -> Bool { lock.withLock { if !over { link = one }; return !over } }
    func stop() { let one: MacLink? = lock.withLock { over = true; return link }; one?.close() }
}

/// A paired iPad. Questions share one connection; every transfer and the stream have their own.
final class Pad: @unchecked Sendable {
    let address: String, port: UInt16, me: Data, key: Data
    static let myName = Host.current().localizedName ?? "Mac"
    private let asking = DispatchQueue(label: "crystall.ask", qos: .userInitiated)
    private static let moving = DispatchQueue(label: "crystall.move", qos: .userInitiated, attributes: .concurrent)
    private var link: MacLink?

    init(address: String, port: UInt16, me: Data, key: Data) { (self.address, self.port, self.me, self.key) = (address, port, me, key) }

    static func on<T>(_ queue: DispatchQueue, _ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in queue.async { done.resume(with: Result { try work() }) } }
    }

    func open() throws -> MacLink {
        var unknown: ObjCBool = false
        guard let one = MacLink.open(address, port: port, me: me, key: key, name: Pad.myName, notPaired: &unknown) else { throw unknown.boolValue ? PadError.notPaired : PadError.gone }
        return one
    }

    /// Shows the code through the callback and waits until the player typed it on the iPad.
    static func pair(address: String, port: UInt16, me: Data, stop: Stopper, code: @escaping (String) -> Void) async throws -> (peer: Data, key: Data) {
        try await on(moving) {
            var unknown: ObjCBool = false
            guard let link = MacLink.open(address, port: port, me: me, key: nil, name: myName, notPaired: &unknown) else { throw PadError.gone }
            defer { link.close() }
            guard stop.hold(link) else { throw PadError.stopped }
            code(link.code)
            guard link.ask(["do": "pair", "name": myName]) != nil else { throw stop.stopped ? PadError.stopped : link.problem.map { PadError.said($0) } ?? PadError.gone }
            return (link.identity, link.pairKey)
        }
    }

    private func raw(_ what: [String: Any]) async throws -> Data {
        try await Pad.on(asking) {
            var fresh = false
            while true {
                if self.link == nil { self.link = try self.open(); fresh = true }
                if let answer = self.link!.ask(what) { return answer }
                if let problem = self.link!.problem { throw PadError.said(problem) }
                // An old connection ends when the iPad sleeps: once more with a new one
                self.link!.close()
                self.link = nil
                if fresh { throw PadError.gone }
            }
        }
    }

    private func json<T: Decodable>(_ type: T.Type, _ what: [String: Any]) async throws -> T {
        do { return try JSONDecoder().decode(type, from: try await raw(what)) } catch is DecodingError { throw PadError.said("The device's answer was not understood. Is Crystall up to date on both?") }
    }
    private func tell(_ what: [String: Any]) async throws { _ = try await raw(what) }

    func state() async throws -> PadInfo { try await json(PadInfo.self, ["do": "state"]) }
    func library() async throws -> Library { try await json(Library.self, ["do": "library"]) }
    func worlds(_ version: String) async throws -> [World] { try await json([World].self, ["do": "worlds", "instance": version]) }
    func shots() async throws -> [Shot] { try await json([Shot].self, ["do": "shots"]) }
    func addOns(_ version: String, _ kind: String) async throws -> [AddOn] { try await json([AddOn].self, ["do": "list", "instance": version, "kind": kind]) }
    func computers() async throws -> Computers { try await json(Computers.self, ["do": "pcs"]) }
    func forget(_ id: String? = nil) async throws { try await tell(id == nil ? ["do": "forget"] : ["do": "forget", "id": id!]) }
    func block(_ id: String, _ on: Bool) async throws { try await tell(["do": on ? "block" : "unblock", "id": id]) }
    func day(_ on: Bool) async throws { try await tell(["do": "day", "on": on]) }
    func turn(_ version: String, _ file: String, _ on: Bool) async throws { try await tell(["do": "switch", "instance": version, "kind": "mods", "file": file, "on": on]) }
    func remove(_ version: String, _ kind: String, _ file: String) async throws { try await tell(["do": "remove", "instance": version, "kind": kind, "file": file]) }
    func play(_ version: String, world: String? = nil) async throws { try await tell(world == nil ? ["do": "play", "instance": version] : ["do": "play", "instance": version, "world": world!]) }
    func play(game: String, width: Int, height: Int) async throws { try await tell(["do": "play", "game": game, "gameWidth": width, "gameHeight": height]) }
    func log(before: Bool) async throws -> String { String(decoding: try await raw(["do": "log", "before": before]), as: UTF8.self) }
    func picture(_ version: String, _ kind: String, _ file: String, width: Int) async throws -> Data? {
        let data = try await raw(["do": "picture", "instance": version, "kind": kind, "file": file, "width": width])
        return data.isEmpty ? nil : data
    }

    private func transfer(_ stop: Stopper, _ work: @escaping (MacLink) throws -> String?) async throws -> String {
        try await Pad.on(Pad.moving) {
            let link = try self.open()
            defer { link.close() }
            guard stop.hold(link) else { throw PadError.stopped }
            if let name = try work(link) { return name }
            throw stop.stopped ? PadError.stopped : link.problem.map { PadError.said($0) } ?? PadError.gone
        }
    }

    /// Gets a file, or a world as a zip. Never leaves half a file behind.
    func get(_ version: String, _ kind: String, _ file: String, size: Double, to: URL, stop: Stopper = Stopper(), progress: @escaping (Double) -> Void = { _ in }) async throws {
        let room = try Files.temporary()
        defer { try? FileManager.default.removeItem(at: room) }
        let name = try await transfer(stop) { $0.get(kind, file: file, of: version, into: room.path) { bytes in progress(size > 0 ? min(Double(bytes) / size, 1) : 0) } }
        try await Pad.on(Pad.moving) {
            var made = room.appendingPathComponent(name)
            if kind == "world" {
                let zip = room.appendingPathComponent("crystall.zip")
                try Files.ditto(["-c", "-k", "--norsrc", "--noextattr", "--keepParent", made.path, zip.path])
                made = zip
            }
            guard !stop.stopped else { throw PadError.stopped }
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            // First beside its place: that may be another disk
            let part = to.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).part")
            defer { try? FileManager.default.removeItem(at: part) }
            try FileManager.default.moveItem(at: made, to: part)
            guard rename(part.path, to.path) == 0 else { throw PadError.said("The file could not be written.") }
        }
    }

    /// Sends a mod or pack, or a world (a zip or a folder). Returns the name it has on the iPad.
    func put(_ version: String, _ kind: String, _ from: URL, stop: Stopper = Stopper(), progress: @escaping (Double) -> Void = { _ in }) async throws -> String {
        var path = from, room: URL?
        defer { if let room { try? FileManager.default.removeItem(at: room) } }
        if kind == "world" {
            if !Files.isFolder(from) {
                room = try Files.temporary()
                let into = room!.appendingPathComponent(from.deletingPathExtension().lastPathComponent)
                try await Pad.on(Pad.moving) { try Files.ditto(["-x", "-k", "--norsrc", from.path, into.path]) }
                guard let level = Files.all(into).filter({ $0.lastPathComponent == "level.dat" }).min(by: { $0.pathComponents.count < $1.pathComponents.count })
                else { throw PadError.said("There is no level.dat in this zip, so it is not a Minecraft Java world.") }
                path = level.deletingLastPathComponent()
            }
            guard FileManager.default.fileExists(atPath: path.appendingPathComponent("level.dat").path) else { throw PadError.said("There is no level.dat in this folder, so it is not a Minecraft Java world.") }
        }
        let files = kind == "world" ? Files.all(path) : [path], send = path
        let size = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        return try await transfer(stop) { $0.put(kind, path: send.path, size: UInt64(size), into: version) { bytes in progress(size > 0 ? min(Double(bytes) / Double(size), 1) : 1) } }
    }

    func close() { asking.async { self.link?.close(); self.link = nil } }
}

enum Files {
    static func temporary() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("crystall-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    static func isFolder(_ url: URL) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) && folder.boolValue
    }
    static func all(_ folder: URL) -> [URL] {
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return [] }
        return walk.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true && $0.lastPathComponent != "session.lock" }
    }
    /// Apple's own tool for zips.
    static func ditto(_ what: [String]) throws { try run("/usr/bin/ditto", what, "The zip file could not be read or written.") }
    static func run(_ tool: String, _ what: [String], _ problem: String) throws {
        let one = Process()
        one.executableURL = URL(fileURLWithPath: tool)
        one.arguments = what
        one.standardError = FileHandle.nullDevice
        one.standardOutput = FileHandle.nullDevice
        try one.run()
        one.waitUntilExit()
        if one.terminationStatus != 0 { throw PadError.said(problem) }
    }
    static func safe(_ name: String) -> String {
        let plain = String(name.map { "/:\\\0\n".contains($0) ? "_" : $0 }).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return plain.isEmpty ? "_" : plain
    }
}

/// Finds iPads and iPhones with Crystall open.
@MainActor final class Finder: NSObject, ObservableObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    struct Found: Identifiable, Equatable {
        var name: String, address: String, port: UInt16
        var id: String { name }
    }
    @Published private(set) var found: [Found] = []
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private var searching = false

    func start() {
        // The pictures made while it is built: without macOS' question about the network in front of the window
        guard !searching, ProcessInfo.processInfo.environment["CRYSTALL_STILL"] == nil else { return }
        searching = true
        browser.delegate = self
        browser.searchForServices(ofType: "_crystall._tcp.", inDomain: "")
    }
    func stop() { searching = false; browser.stop(); services.forEach { $0.stop() }; services = []; found = [] }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 10)
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        services.removeAll { $0 == service }
        found.removeAll { $0.name == service.name }
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) { searching = false }
    func netServiceDidResolveAddress(_ service: NetService) {
        for data in service.addresses ?? [] {
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let good = data.withUnsafeBytes { raw -> Bool in
                guard let at = raw.baseAddress?.assumingMemoryBound(to: sockaddr.self), at.pointee.sa_family == sa_family_t(AF_INET) else { return false }
                return getnameinfo(at, socklen_t(data.count), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0
            }
            let address = String(cString: text)
            guard good, !address.hasPrefix("127."), service.port > 0 else { continue }
            found.removeAll { $0.name == service.name }
            found.append(Found(name: service.name, address: address, port: UInt16(service.port)))
            return
        }
    }
}

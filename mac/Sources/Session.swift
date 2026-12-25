import AppKit
import SwiftUI

/// The iPad this app belongs to: keeps in touch with it and tells the pages when something changed.
@MainActor final class Session: ObservableObject {
    static let shared = Session()
    @Published var settings = Settings.load() { didSet { if settings != oldValue { settings.save() } } }
    @Published private(set) var paired: PairedPad?
    @Published private(set) var info: PadInfo?
    @Published private(set) var library: Library?
    @Published private(set) var problem: String?
    /// A short note at the bottom of the window
    @Published private(set) var note: String?
    @Published var page: Page = .home
    /// The version chosen on the Worlds and Mods pages
    @Published var chosen: String?
    private(set) var pad: Pad?
    private var round = 0, following: Task<Void, Never>?, noteTask: Task<Void, Never>?, waiting: Task<Void, Never>?

    init() {
        if let name = ProcessInfo.processInfo.environment["CRYSTALL_PAGE"], let page = Page(rawValue: name) { self.page = page }
        choose(settings.pads.first { $0.id == settings.last } ?? settings.pads.first)
    }

    func say(_ text: String) {
        withAnimation(.snappy) { note = text }
        noteTask?.cancel()
        noteTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { withAnimation(.snappy) { note = nil } }
        }
    }

    func choose(_ one: PairedPad?) {
        round += 1
        pad?.close()
        (paired, pad, info, library, problem) = (one, nil, nil, nil, nil)
        Pictures.shared.clear()
        following?.cancel()
        waiting?.cancel()
        guard let one else { return }
        if settings.last != one.id { settings.last = one.id }
        let mine = round
        following = Task { await follow(mine) }
    }

    func add(_ one: PairedPad) {
        settings.pads.removeAll { $0.id == one.id }
        settings.pads.append(one)
        choose(one)
    }

    /// Asks again right away, for example after starting a game.
    func refresh() { waiting?.cancel() }

    private func follow(_ mine: Int) async {
        let finder = Finder()
        // Places that were tried in vain since the last time it worked
        var tried = Set<String>(), other: (address: String, port: UInt16)?
        while mine == round, var one = paired {
            if let other { (one.address, one.port) = other }
            do {
                let now = pad ?? Pad(address: one.address, port: one.port, me: settings.me, key: one.key)
                pad = now
                let state = try await now.state()
                guard mine == round else { return }
                // After a game there may be other worlds and screenshots
                let fresh = library == nil || info?.game != nil && state.game == nil
                if info != state { info = state }
                if problem != nil { problem = nil }
                finder.stop()
                if state.name != one.name || other != nil { one.name = state.name; keep(one) }
                (tried, other) = ([], nil)
                if fresh { let all = try await now.library(); guard mine == round else { return }; library = all }
                AutoBackup.look()
            } catch {
                guard mine == round else { return }
                if info != nil { info = nil }
                if library != nil { library = nil }
                pad?.close()
                pad = nil
                let forgotten = error as? PadError == .notPaired
                // Its address may be another one today, and another iPad, which does not know this Mac, may have the old one
                tried.insert("\(one.address):\(one.port)")
                finder.start()
                try? await Task.sleep(for: .seconds(1.5))
                guard mine == round else { return }
                let new = finder.found.filter { !tried.contains("\($0.address):\($0.port)") }
                if let there = new.first(where: { $0.name == one.name }) ?? new.first(where: { settings.pads.count == 1 || $0.name.hasPrefix(one.name + " (") }) {
                    other = (there.address, there.port)
                    continue
                }
                let why = forgotten ? error.localizedDescription : nil
                if problem != why { problem = why }
                (tried, other) = ([], nil)
            }
            let seconds = info == nil ? 2 : 4
            let nap = Task { _ = try? await Task.sleep(for: .seconds(seconds)) }
            waiting = nap
            await nap.value
        }
        finder.stop()
    }

    private func keep(_ one: PairedPad) {
        paired = one
        if let i = settings.pads.firstIndex(where: { $0.id == one.id }) { settings.pads[i] = one }
    }

    func remove(_ one: PairedPad) async {
        let link = Pad(address: one.address, port: one.port, me: settings.me, key: one.key)
        var told = true
        do { try await link.forget() } catch { told = error as? PadError == .notPaired }
        link.close()
        settings.pads.removeAll { $0.id == one.id }
        if paired?.id == one.id { choose(settings.pads.first) }
        say(told ? "\(one.name) was removed." : "\(one.name) was removed here. It was not reached, so remove this Mac there too: Home, My computer.")
    }

    func reload() async { if let all = try? await pad?.library() { library = all } }

    /// Runs something with the iPad and says in plain words what went wrong.
    @discardableResult func attempt(_ what: (Pad) async throws -> Void) async -> Bool {
        guard let pad else { say("The device is not connected."); return false }
        do { try await what(pad); return true } catch {
            if error as? PadError != .stopped { say(error.localizedDescription) }
            return false
        }
    }
}

/// Small pictures from the iPad, fetched once.
@MainActor final class Pictures {
    static let shared = Pictures()
    private var known: [String: NSImage] = [:], work: [String: Task<NSImage?, Never>] = [:]
    func clear() { known = [:]; work = [:] }
    func get(_ version: String, _ kind: String, _ file: String, width: Int) async -> NSImage? {
        let name = "\(version)|\(kind)|\(file)|\(width)"
        if let image = known[name] { return image }
        if let task = work[name] { return await task.value }
        guard let pad = Session.shared.pad else { return nil }
        let task = Task<NSImage?, Never> { ((try? await pad.picture(version, kind, file, width: width)) ?? nil).flatMap { NSImage(data: $0) } }
        work[name] = task
        let image = await task.value
        work[name] = nil
        if let image { known[name] = image }
        return image
    }
}

/// Copies every world that was played since the last time, at most once a day, while no game runs. The newest 7 stay.
@MainActor enum AutoBackup {
    private static var works = false, next = Date.distantPast, device: Data?

    /// At once, for example when it was just switched on.
    static func now() { next = .distantPast; look() }
    static func look() {
        let s = Session.shared
        // Looking through all worlds is work for the iPad: only now and then, and after a game
        if s.info?.game != nil { next = .distantPast; return }
        if device != s.paired?.id { (device, next) = (s.paired?.id, .distantPast) }
        guard !works, next < .now, s.settings.dailyBackup, let library = s.library, let info = s.info, info.game == nil, let device = s.paired, let pad = s.pad else { return }
        works = true
        Task {
            var count = 0, seen = Set<String>(), whole = false // versions may share a folder
            all: do {
              for version in library.instances where version.worlds > 0 {
                guard let worlds = try? await pad.worlds(version.key) else { break all }
                for world in worlds {
                    guard s.paired?.id == device.id, s.info != nil, s.info?.game == nil, s.settings.dailyBackup else { break all }
                    guard seen.insert("\(version.folder)|\(world.folder)|\(world.date)|\(world.size)").inserted else { continue }
                    let id = "\(device.id.base64EncodedString())|\(version.key)|\(world.folder)", now = Date().timeIntervalSince1970
                    if let last = s.settings.backedUp[id], last.world >= world.date || now - last.at < 20 * 3600 { continue }
                    let home = URL(fileURLWithPath: s.settings.backups).appendingPathComponent("Automatic/\(Files.safe(version.name))/\(Files.safe(world.folder))")
                    do { try await pad.get(version.key, "world", world.folder, size: world.size, to: home.appendingPathComponent(Words.stamp + ".zip")) } catch {
                        if error as? PadError != .gone, error as? PadError != .notPaired { s.say("The daily backup did not work: \(error.localizedDescription)") }
                        break all
                    }
                    s.settings.backedUp[id] = Copied(world: world.date, at: now)
                    count += 1
                    thin(home)
                }
              }
              whole = true
            }
            works = false
            next = Date(timeIntervalSinceNow: whole ? 3600 : 600)
            if count > 0 { s.say("\(Words.many(count, "world")) backed up by itself.") }
        }
    }

    /// Only files with a name as given above are ever deleted.
    static func thin(_ home: URL, keep: Int = 7) {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []).filter { $0.range(of: #"^\d{4}-\d\d-\d\d \d\d-\d\d-\d\d\.zip$"#, options: .regularExpression) != nil }
        for old in names.sorted(by: >).dropFirst(keep) { try? FileManager.default.removeItem(at: home.appendingPathComponent(old)) }
    }
}

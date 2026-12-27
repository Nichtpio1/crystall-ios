import AppKit
import CryptoKit
import SwiftUI

/// A Minecraft on this Mac that Crystall Metal can go into.
struct Place: Identifiable, Equatable, Sendable {
    var name: String, from: String, minecraft: String, mods: URL
    /// A folder the player chose, not one that was found
    var chosen = false
    var id: String { mods.path + "|" + minecraft }
}
struct ChosenFolder: Codable, Equatable { var path: String, minecraft: String }

/// The mod for Minecraft on this Mac: .github/workflows/metal.yml puts it on GitHub.
enum Metal {
    struct Offer: Decodable, Equatable, Sendable {
        struct File: Decodable, Equatable, Sendable { var name: String, sha256: String, size: Int }
        var files: [String: File]
    }
    static let place = "https://github.com/Nichtpio1/crystall-ios/releases/download/metal-mac/"
    static let versions = ["26.4.1", "26.4", "26.3", "26.2", "26.1.2", "26.1.1", "26.1", "1.21.11", "1.21.10", "1.21.9", "1.21.8", "1.21.7", "1.21.6"]
    static let start = "Crystall-Metal-Mac-"
    /// It draws the game itself: these would do the same a second time, and Minecraft does not start with both
    private static let others: Set<String> = ["sodium", "iris", "vulkanmod", "nvidium", "metalrender"]

    /// One file is enough for versions that only fix something
    static func build(_ minecraft: String) -> String { minecraft.hasPrefix("26.") ? minecraft.split(separator: ".").prefix(2).joined(separator: ".") : ["1.21.9": "1.21.10", "1.21.7": "1.21.8", "1.21.6": "1.21.8"][minecraft] ?? minecraft }

    static func offer() async throws -> Offer {
        let offer = try await Web.json(Offer.self, URL(string: place + "metal.json")!)
        guard offer.files.values.allSatisfy({ $0.name.hasPrefix(start) && $0.name.hasSuffix(".jar") && Files.safe($0.name) == $0.name && $0.sha256.count == 64 && $0.size > 0 }) else { throw PadError.said("The list of downloads is damaged. Try again later.") }
        return offer
    }

    /// Looks where Minecraft's own launcher and Prism Launcher keep their games.
    static func find(_ support: URL, _ chosen: [ChosenFolder]) -> [Place] {
        var all: [Place] = []
        let own = support.appendingPathComponent("minecraft")
        let there = Set((names(own.appendingPathComponent("versions"))).compactMap { name -> String? in let v = Modrinth.read(name); return v.loader == "fabric" ? v.minecraft : nil })
        for v in versions where there.contains(v) { all.append(Place(name: "Fabric \(v)", from: "Minecraft Launcher", minecraft: v, mods: own.appendingPathComponent("mods"))) }
        let prism = support.appendingPathComponent("PrismLauncher/instances")
        for name in names(prism).sorted() {
            let one = prism.appendingPathComponent(name)
            guard let v = pack(one), versions.contains(v) else { continue }
            // Older ones of its instances call the folder .minecraft
            let game = ["minecraft", ".minecraft"].map { one.appendingPathComponent($0) }.first(where: Files.isFolder) ?? one.appendingPathComponent("minecraft")
            all.append(Place(name: name, from: "Prism Launcher, \(v)", minecraft: v, mods: game.appendingPathComponent("mods")))
        }
        for one in chosen where versions.contains(one.minecraft) {
            let mods = URL(fileURLWithPath: one.path)
            guard Files.isFolder(mods), !all.contains(where: { $0.mods.path == mods.path }) else { continue }
            all.append(Place(name: mods.deletingLastPathComponent().lastPathComponent, from: "Minecraft \(one.minecraft)", minecraft: one.minecraft, mods: mods, chosen: true))
        }
        return all
    }
    private static func names(_ folder: URL) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }
    /// The version of a Prism instance, if it has Fabric
    private static func pack(_ instance: URL) -> String? {
        struct Pack: Decodable { struct Part: Decodable { var uid: String, version: String? }; var components: [Part] }
        guard let data = try? Data(contentsOf: instance.appendingPathComponent("mmc-pack.json")), let pack = try? JSONDecoder().decode(Pack.self, from: data),
              pack.components.contains(where: { $0.uid == "net.fabricmc.fabric-loader" }) else { return nil }
        return pack.components.first { $0.uid == "net.minecraft" }?.version
    }

    static func installed(_ place: Place) -> URL? { names(place.mods).first { $0.hasPrefix(start) && $0.hasSuffix(".jar") }.map { place.mods.appendingPathComponent($0) } }
    static func isNewest(_ file: URL, _ offer: Offer.File) -> Bool {
        guard let data = try? Data(contentsOf: file) else { return false }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == offer.sha256.lowercased()
    }

    /// The mods that have to be off: those that draw the game too, and those that need one of them.
    static func inTheWay(_ mods: URL) -> [String] {
        let all = names(mods).filter { $0.hasSuffix(".jar") && !$0.hasPrefix(start) }.sorted().map { (file: $0, about: about(mods.appendingPathComponent($0))) }
        var gone = others, off: [String] = []
        // What needs a mod that is off is off too, and so on
        while let next = all.first(where: { one in !off.contains(one.file) && (gone.contains(one.about.id) || !gone.isDisjoint(with: one.about.needs)) }) {
            off.append(next.file)
            gone.insert(next.about.id)
        }
        return off
    }
    private static func about(_ jar: URL) -> (id: String, needs: Set<String>) {
        let one = Process(), out = Pipe()
        one.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        one.arguments = ["-p", jar.path, "fabric.mod.json"]
        one.standardOutput = out
        one.standardError = FileHandle.nullDevice
        guard (try? one.run()) != nil else { return ("", []) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        one.waitUntilExit()
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            // Some have line breaks where none may be: then the name has to do
            let name = jar.lastPathComponent.lowercased()
            return (others.first { name.hasPrefix($0) } ?? "", [])
        }
        return (json["id"] as? String ?? "", Set((json["depends"] as? [String: Any] ?? [:]).keys))
    }

    /// Switches mods off or on again, the way Prism Launcher does it; gives back those it changed.
    static func turn(_ mods: URL, _ files: [String], on: Bool) -> [String] {
        files.filter { name in
            let a = mods.appendingPathComponent(name), b = mods.appendingPathComponent(name + ".disabled")
            return (try? FileManager.default.moveItem(at: on ? b : a, to: on ? a : b)) != nil
        }
    }
}

struct MetalPage: View {
    @ObservedObject private var session = Session.shared
    @State private var places: [Place]?
    @State private var offer: Metal.Offer?
    @State private var problem: String?
    @State private var old: Set<String> = []
    @State private var busy: String?
    @State private var asking: Asking?
    @State private var folder: URL?

    private struct Asking { var place: Place, off: [String] }

    private static let support: URL = {
        if let other = ProcessInfo.processInfo.environment["CRYSTALL_SUPPORT"], !other.isEmpty { return URL(fileURLWithPath: other) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }()

    var body: some View {
        List {
            // Rows of their own: a header shows only one line
            VStack(alignment: .leading, spacing: 6) {
                Text("Minecraft on this Mac, drawn with Metal").font(.title2.bold())
                Text("Crystall Metal replaces OpenGL in Minecraft: Java Edition and runs shader packs such as BSL, Complementary and MakeUp. In the game they are under Options, Video Settings, Shader Packs. Minecraft 26.4 runs with Metal too, but has no shader packs yet.").foregroundStyle(.secondary)
                if let problem { Text(problem).foregroundStyle(.red) }
            }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 10).listRowSeparator(.hidden)
            Group {
                ForEach(places ?? []) { row($0) }
                if places?.isEmpty == true {
                    Text("No Minecraft \(Metal.versions.last!) to \(Metal.versions[0]) with Fabric was found on this Mac. Install Fabric for one of these versions first, or choose the mods folder of another launcher.").foregroundStyle(.secondary).padding(.vertical, 8)
                }
            }
            Text("This is a beta. It was tested on Macs at GitHub, not yet by a person on their own Mac. Back up your worlds first.").font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.vertical, 8).listRowSeparator(.hidden)
        }
        .listStyle(.inset)
        .overlay { if places == nil { ProgressView() } }
        .navigationTitle("Metal for Minecraft")
        .toolbar {
            ToolbarItem { Button("Choose a mods folder", systemImage: "folder.badge.plus") { folder = Ask.files("Choose the mods folder of a Minecraft with Fabric", folders: true, types: []).first }.help("Choose the mods folder of another launcher") }
        }
        .task { await load() }
        .confirmationDialog("Some mods have to be off", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { one in
            Button("Switch them off and install") { Task { await install(one.place, one.off) } }
        } message: { one in Text("Crystall Metal draws the game itself and cannot run together with:\n\(one.off.joined(separator: "\n"))\n\nThey stay in the folder and are switched on again when you remove Crystall Metal.") }
        .confirmationDialog("Which version of Minecraft is it?", isPresented: Binding(get: { folder != nil }, set: { if !$0 { folder = nil } }), presenting: folder) { url in
            ForEach(Metal.versions, id: \.self) { v in Button(v) { session.settings.metalFolders.removeAll { $0.path == url.path }; session.settings.metalFolders.append(ChosenFolder(path: url.path, minecraft: v)); Task { await load() } } }
        } message: { url in Text(url.path) }
    }

    private func row(_ place: Place) -> some View {
        let file = Metal.installed(place), update = old.contains(place.id)
        return Row(title: place.name, more: file == nil ? place.from : "\(place.from) · \(update ? "a newer Crystall Metal is ready" : "Crystall Metal is installed")") {
            Image(systemName: file == nil ? "cube" : "cube.fill").font(.title3).frame(width: 34).accessibilityHidden(true)
        } buttons: {
            if busy == place.id { ProgressView().controlSize(.small) }
            if file == nil && place.chosen { Button("Forget", systemImage: "xmark") { session.settings.metalFolders.removeAll { $0.path == place.mods.path }; Task { await load() } }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Take this folder off the list") }
            if file != nil { Button("Remove") { remove(place) }.glassButton().disabled(busy != nil) }
            if file == nil || update { Button(update ? "Update" : "Install") { ask(place) }.glassButton(prominent: true).disabled(busy != nil || offer == nil) }
        }
    }

    private func load() async {
        let chosen = session.settings.metalFolders
        places = await Task.detached { Metal.find(MetalPage.support, chosen) }.value
        do { if offer == nil { offer = try await Metal.offer() }; problem = nil } catch { problem = "The download list could not be loaded. Is this Mac online?" }
        guard let offer, let places else { return }
        old = await Task.detached { Set(places.filter { p in if let file = Metal.installed(p), let new = offer.files[Metal.build(p.minecraft)] { !Metal.isNewest(file, new) } else { false } }.map(\.id)) }.value
    }

    private func ask(_ place: Place) {
        busy = place.id
        Task {
            let off = await Task.detached { Metal.inTheWay(place.mods) }.value
            if off.isEmpty { await install(place, []) } else { busy = nil; asking = Asking(place: place, off: off) }
        }
    }

    private func install(_ place: Place, _ off: [String]) async {
        guard let file = offer?.files[Metal.build(place.minecraft)] else { busy = nil; session.say("There is no Crystall Metal for \(place.minecraft)."); return }
        busy = place.id
        defer { busy = nil }
        do {
            let room = try Files.temporary()
            defer { try? FileManager.default.removeItem(at: room) }
            let part = room.appendingPathComponent(file.name)
            try await Web.get(URL(string: Metal.place + file.name)!, to: part, size: file.size, sha256: file.sha256) { _ in }
            try FileManager.default.createDirectory(at: place.mods, withIntermediateDirectories: true)
            if let before = Metal.installed(place) { try FileManager.default.removeItem(at: before) }
            try FileManager.default.copyItem(at: part, to: place.mods.appendingPathComponent(file.name))
            // Only now: a download that fails changes nothing
            let done = Metal.turn(place.mods, off, on: false)
            if !done.isEmpty { session.settings.metalOff[place.mods.path] = (session.settings.metalOff[place.mods.path] ?? []) + done }
            session.say("Crystall Metal is in \(place.name). Start Minecraft again if it is open.")
        } catch { session.say("It could not be installed: \(error.localizedDescription)") }
        await load()
    }

    private func remove(_ place: Place) {
        do {
            if let file = Metal.installed(place) { try FileManager.default.removeItem(at: file) }
            _ = Metal.turn(place.mods, session.settings.metalOff.removeValue(forKey: place.mods.path) ?? [], on: true)
            session.say("Crystall Metal is out of \(place.name).")
        } catch { session.say(error.localizedDescription) }
        Task { await load() }
    }
}

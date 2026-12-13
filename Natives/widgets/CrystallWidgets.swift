// Crystall's Home Screen widgets (iOS 17 and newer), in the style of LiveContainer's App Status:
// - "Play": set up with Edit Widget (game directory, then instance, then a world or server if
//   wanted); shows the instance's icon and starts it with a tap.
// - "Quick Play": no setup; the instances of the game directory in use, as icons to tap.
// Built by scripts/app_intents.sh ("widgets") into Crystall.app/PlugIns/CrystallWidgets.appex.
// What can be chosen comes from widgets.json and the icons/ folder, which Crystall writes into the
// app group it shares with this extension (CrystallShortcuts.m, exportForWidgets). Tapping opens a
// crystall://play link (profile, dir, world or server).

import AppIntents
import Foundation
import SwiftUI
import UIKit
import WidgetKit

private let separator: Character = "\u{1E}"

private func splitID(_ id: String) -> [String] {
    id.split(separator: separator, omittingEmptySubsequences: false).map { String($0) }
}

private func joinID(_ parts: [String]) -> String {
    parts.joined(separator: String(separator))
}

// What the widget did, for Crystall's "Widget check.txt" (CrystallShortcuts.m): widget-log.txt in
// the shared folder, the last 40 lines
enum WidgetLog {
    static func note(_ event: String) {
        var name = ""
        var shared: URL? = nil
        for group in SharedData.groupNames() {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
                name = group
                shared = url
                break
            }
        }
        guard let folder = shared else { return }
        let file = folder.appendingPathComponent("widget-log.txt")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "\(stamp) \(event) [\(Bundle.main.bundleIdentifier ?? "?"), group \(name), \(ProcessInfo.processInfo.operatingSystemVersionString)]"
        var lines = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").map { String($0) }
        lines.append(line)
        let kept = lines.suffix(40).joined(separator: "\n") + "\n"
        try? kept.write(to: file, atomically: true, encoding: .utf8)
    }
}

// widgets.json: every game directory with its instances, their worlds and servers
struct SharedData: Decodable {
    struct Server: Decodable {
        var name: String?
        var address: String?
    }
    struct Instance: Decodable {
        var key: String
        var name: String?
        var version: String?
        var icon: String?
        var worlds: [String]?
        var servers: [Server]?
    }
    struct Directory: Decodable {
        var name: String
        var current: Bool?
        var instances: [Instance]?
    }

    var dirs: [Directory]?

    var directories: [Directory] { dirs ?? [] }

    // The game directory in use (or the first one)
    var currentDirectory: Directory? {
        directories.first { $0.current == true } ?? directories.first
    }

    func instance(dir: String, key: String) -> Instance? {
        directories.first { $0.name == dir }?.instances?.first { $0.key == key }
    }

    static func load() -> SharedData {
        for folder in groupFolders() {
            if let data = try? Data(contentsOf: folder.appendingPathComponent("widgets.json")),
               let shared = try? JSONDecoder().decode(SharedData.self, from: data) {
                return shared
            }
        }
        return SharedData(dirs: [])
    }

    static func icon(_ name: String?) -> UIImage? {
        guard let name = name, !name.isEmpty, !name.contains("/") else { return nil }
        for folder in groupFolders() {
            let file = folder.appendingPathComponent("icons").appendingPathComponent(name)
            if let image = UIImage(contentsOfFile: file.path) { return image }
        }
        return nil
    }

    // SideStore renames the app group on install (and says so in ALTAppGroups): every name it may have
    static func groupFolders() -> [URL] {
        groupNames().compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    }

    static func groupNames() -> [String] {
        var names: [String] = []
        if let renamed = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            names += renamed
        }
        // com.crystall.ios[.TEAM].widgets -> group.com.crystall.ios[.TEAM]
        if let id = Bundle.main.bundleIdentifier, let dot = id.lastIndex(of: ".") {
            names.append("group." + String(id[..<dot]))
        }
        names.append("group.com.crystall.ios")
        return names
    }
}

// "fabric-loader-0.20.1-1.21.11" -> "Fabric 1.21.11", "1.20.1-forge-47.2.0" -> "Forge 1.20.1"
func shortVersion(_ version: String) -> String {
    let lower = version.lowercased()
    let parts = version.split(separator: "-").map { String($0) }
    let numbers = parts.filter { part in
        let pieces = part.split(separator: ".")
        return pieces.count >= 2 && pieces.allSatisfy { piece in !piece.isEmpty && piece.allSatisfy { $0.isNumber } }
    }
    let loaders: [(String, String, Bool)] = [("neoforge", "NeoForge", true), ("fabric", "Fabric", true), ("quilt", "Quilt", true), ("forge", "Forge", false)]
    for (loader, title, last) in loaders {
        if lower.contains(loader) {
            guard let minecraft = last ? numbers.last : numbers.first else { return title }
            return "\(title) \(minecraft)"
        }
    }
    return version
}

// MARK: - What Edit Widget offers

struct GameDirectory: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Game Directory"
    static var defaultQuery = GameDirectoryQuery()

    var id: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)", image: DisplayRepresentation.Image(systemName: "folder.fill"))
    }
}

struct GameDirectoryQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [GameDirectory] {
        identifiers.map { GameDirectory(id: $0) }
    }

    func suggestedEntities() async throws -> [GameDirectory] {
        let shared = SharedData.load()
        WidgetLog.note("listed \(shared.directories.count) game directories")
        var names = shared.directories.map { $0.name }
        // The one in use first
        if let current = shared.currentDirectory?.name, let index = names.firstIndex(of: current) {
            names.remove(at: index)
            names.insert(current, at: 0)
        }
        return names.map { GameDirectory(id: $0) }
    }
}

// An instance: "<dir><sep><key>"
struct GameInstance: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Instance"
    static var defaultQuery = GameInstanceQuery()

    var id: String
    var name: String = ""
    var version: String = ""

    var directory: String { splitID(id).first ?? "" }
    var key: String { splitID(id).count > 1 ? splitID(id)[1] : "" }

    static func make(dir: String, item: SharedData.Instance) -> GameInstance {
        GameInstance(id: joinID([dir, item.key]), name: item.name ?? item.key, version: item.version ?? "")
    }

    var displayRepresentation: DisplayRepresentation {
        let title = name.isEmpty ? key : name
        let detail = version.isEmpty ? directory : "\(shortVersion(version)) · \(directory)"
        return DisplayRepresentation(title: "\(title)", subtitle: "\(detail)", image: DisplayRepresentation.Image(systemName: "cube.fill"))
    }
}

struct GameInstanceQuery: EntityQuery {
    @IntentParameterDependency<PlayConfiguration>(\.$directory)
    var configuration

    func entities(for identifiers: [String]) async throws -> [GameInstance] {
        let shared = SharedData.load()
        return identifiers.map { id in
            let parts = splitID(id)
            if parts.count > 1, let item = shared.instance(dir: parts[0], key: parts[1]) {
                return GameInstance.make(dir: parts[0], item: item)
            }
            return GameInstance(id: id)
        }
    }

    func suggestedEntities() async throws -> [GameInstance] {
        let chosen: GameDirectory? = configuration?.directory
        let shared = SharedData.load()
        var out: [GameInstance] = []
        for dir in shared.directories {
            if let wanted = chosen?.id, wanted != dir.name { continue }
            out += (dir.instances ?? []).map { GameInstance.make(dir: dir.name, item: $0) }
        }
        WidgetLog.note("listed \(out.count) instances (game directory: \(chosen?.id ?? "any"))")
        return out
    }
}

// Where the instance starts: a world ("w", dir, key, folder) or a server ("s", dir, key, address, name)
struct StartPlace: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "World or Server"
    static var defaultQuery = StartPlaceQuery()

    var id: String

    private var parts: [String] { splitID(id) }
    var kind: String { parts.first ?? "w" }
    var directory: String { parts.count > 1 ? parts[1] : "" }
    var key: String { parts.count > 2 ? parts[2] : "" }
    var world: String? { kind == "w" && parts.count > 3 ? parts[3] : nil }
    var address: String? { kind == "s" && parts.count > 3 ? parts[3] : nil }

    var title: String {
        if kind == "s" {
            if parts.count > 4, !parts[4].isEmpty { return parts[4] }
            return address ?? ""
        }
        return world ?? ""
    }

    var displayRepresentation: DisplayRepresentation {
        let detail = kind == "s" ? "Server · \(address ?? "")" : "World"
        let symbol = kind == "s" ? "server.rack" : "globe.europe.africa.fill"
        return DisplayRepresentation(title: "\(title)", subtitle: "\(detail)", image: DisplayRepresentation.Image(systemName: symbol))
    }
}

struct StartPlaceQuery: EntityQuery {
    @IntentParameterDependency<PlayConfiguration>(\.$instance)
    var configuration

    func entities(for identifiers: [String]) async throws -> [StartPlace] {
        identifiers.map { StartPlace(id: $0) }
    }

    func suggestedEntities() async throws -> [StartPlace] {
        let chosen: GameInstance? = configuration?.instance
        guard let instance = chosen,
              let item = SharedData.load().instance(dir: instance.directory, key: instance.key) else { return [] }
        var out = (item.worlds ?? []).map { StartPlace(id: joinID(["w", instance.directory, instance.key, $0])) }
        out += (item.servers ?? []).compactMap { server -> StartPlace? in
            guard let address = server.address, !address.isEmpty else { return nil }
            return StartPlace(id: joinID(["s", instance.directory, instance.key, address, server.name ?? ""]))
        }
        return out
    }
}

struct PlayConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Play"
    static var description = IntentDescription("Starts an instance with a tap. Pick the game directory first, then the instance, and a world or server to start in if you like.")

    @Parameter(title: "Game Directory")
    var directory: GameDirectory?

    @Parameter(title: "Instance")
    var instance: GameInstance?

    @Parameter(title: "Start In")
    var start: StartPlace?
}

// MARK: - What a widget shows

struct ShownInstance {
    var directory: String
    var key: String
    var title: String
    var version: String
    var icon: UIImage?
    var worlds: [String]
    var start: StartPlace?

    static func from(dir: String, item: SharedData.Instance, start: StartPlace? = nil) -> ShownInstance {
        ShownInstance(directory: dir, key: item.key, title: item.name ?? item.key, version: item.version ?? "",
                      icon: SharedData.icon(item.icon), worlds: item.worlds ?? [], start: start)
    }

    static let sample = ShownInstance(directory: "default", key: "Crystall", title: "Crystall", version: "1.21.11",
                                      icon: nil, worlds: ["New World"], start: nil)

    func link(world: String? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = "crystall"
        components.host = "play"
        var items = [URLQueryItem(name: "profile", value: key)]
        if !directory.isEmpty { items.append(URLQueryItem(name: "dir", value: directory)) }
        if let world = world ?? start?.world {
            items.append(URLQueryItem(name: "world", value: world))
        } else if let address = start?.address {
            items.append(URLQueryItem(name: "server", value: address))
        }
        components.queryItems = items
        return components.url
    }

    // The small line under the name: what a tap starts
    var caption: String {
        if start?.kind == "s" { return "Server" }
        if start?.world != nil { return "World" }
        return "Version"
    }

    var value: String {
        if let start = start { return start.title }
        return version.isEmpty ? "Play" : shortVersion(version)
    }

    var symbol: String {
        if start?.kind == "s" { return "server.rack" }
        if start?.world != nil { return "globe.europe.africa.fill" }
        return "gamecontroller.fill"
    }
}

struct PlayEntry: TimelineEntry {
    let date: Date
    let shown: ShownInstance?
}

struct PlayProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PlayEntry {
        return PlayEntry(date: Date(), shown: ShownInstance.sample)
    }

    // What the widget was set up with; not set up yet: the first instance of the chosen (or used) directory
    private func resolve(_ configuration: PlayConfiguration) -> ShownInstance? {
        let shared = SharedData.load()
        if let instance = configuration.instance {
            var start = configuration.start
            // A world of another instance (the instance was changed afterwards): not used
            if let place = start, place.directory != instance.directory || place.key != instance.key {
                start = nil
            }
            if let item = shared.instance(dir: instance.directory, key: instance.key) {
                return ShownInstance.from(dir: instance.directory, item: item, start: start)
            }
            return ShownInstance(directory: instance.directory, key: instance.key, title: instance.name.isEmpty ? instance.key : instance.name,
                                 version: instance.version, icon: nil, worlds: [], start: start)
        }
        if let place = configuration.start, let item = shared.instance(dir: place.directory, key: place.key) {
            return ShownInstance.from(dir: place.directory, item: item, start: place)
        }
        var directory = shared.currentDirectory
        if let chosen = configuration.directory, let found = shared.directories.first(where: { $0.name == chosen.id }) {
            directory = found
        }
        guard let dir = directory, let first = dir.instances?.first else { return nil }
        return ShownInstance.from(dir: dir.name, item: first)
    }

    func snapshot(for configuration: PlayConfiguration, in context: Context) async -> PlayEntry {
        WidgetLog.note("snapshot")
        return PlayEntry(date: Date(), shown: resolve(configuration) ?? ShownInstance.sample)
    }

    func timeline(for configuration: PlayConfiguration, in context: Context) async -> Timeline<PlayEntry> {
        WidgetLog.note("timeline")
        return Timeline(entries: [PlayEntry(date: Date(), shown: resolve(configuration))], policy: .never)
    }
}

// MARK: - Look

private let lavender = Color(red: 0.86, green: 0.76, blue: 1.0)

struct CrystallBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.62, green: 0.30, blue: 0.86), Color(red: 0.40, green: 0.15, blue: 0.66)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color.white.opacity(0.22), Color.clear], center: .topLeading, startRadius: 4, endRadius: 190)
        }
    }
}

struct InstanceIcon: View {
    var image: UIImage?
    var size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        return ZStack {
            shape.fill(Color.black.opacity(0.28))
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
            } else {
                Image(systemName: "cube.fill")
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(lavender)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.stroke(Color.white.opacity(0.22), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.25), radius: 4, y: 2)
    }
}

struct PlayRing: View {
    var size: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.9), lineWidth: 2.5)
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.38, weight: .bold))
                .offset(x: size * 0.04)
        }
        .frame(width: size, height: size)
    }
}

// The App Status style block: icon, NAME, caption, value and the play ring
struct InstanceBlock: View {
    var shown: ShownInstance

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                InstanceIcon(image: shown.icon, size: 50)
                Spacer(minLength: 4)
                Image(systemName: shown.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .opacity(0.7)
            }
            Spacer(minLength: 6)
            Text(shown.title.uppercased())
                .font(.system(size: 12, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 3)
            HStack(alignment: .bottom, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(shown.caption)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(lavender.opacity(0.8))
                        .lineLimit(1)
                    Text(shown.value)
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }
                Spacer(minLength: 0)
                PlayRing(size: 30)
            }
        }
        .foregroundStyle(.white)
    }
}

struct EmptyBlock: View {
    var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            InstanceIcon(image: nil, size: 50)
            Spacer(minLength: 0)
            Text("CRYSTALL")
                .font(.system(size: 12, weight: .heavy))
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .opacity(0.75)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PlayWidgetView: View {
    var entry: PlayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let shown = entry.shown {
            if family == .systemMedium {
                HStack(spacing: 14) {
                    InstanceBlock(shown: shown)
                        .frame(maxWidth: 150)
                    WorldList(shown: shown)
                }
                .widgetURL(shown.link())
            } else {
                InstanceBlock(shown: shown)
                    .widgetURL(shown.link())
            }
        } else {
            EmptyBlock(text: "Open Crystall once, then Edit Widget")
        }
    }
}

// The medium widget's right side: the instance's newest worlds, each a button
struct WorldList: View {
    var shown: ShownInstance

    var body: some View {
        let worlds = Array(shown.worlds.prefix(3))
        return VStack(alignment: .leading, spacing: 6) {
            Text(worlds.isEmpty ? "No worlds yet" : "Worlds")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(lavender.opacity(0.8))
            ForEach(worlds, id: \.self) { world in
                Link(destination: shown.link(world: world) ?? URL(string: "crystall://")!) {
                    HStack(spacing: 8) {
                        Image(systemName: "globe.europe.africa.fill")
                            .font(.system(size: 13))
                            .frame(width: 18)
                        Text(world)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "play.fill")
                            .font(.system(size: 10, weight: .bold))
                            .opacity(0.8)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PlayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "CrystallPlay", intent: PlayConfiguration.self, provider: PlayProvider()) { entry in
            PlayWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    CrystallBackground()
                }
        }
        .configurationDisplayName("Play")
        .description("Starts an instance with a tap. Touch and hold, then Edit Widget to pick the game directory, instance and world.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Quick Play: no setup

struct QuickEntry: TimelineEntry {
    let date: Date
    let instances: [ShownInstance]
}

struct QuickProvider: TimelineProvider {
    private func entry() -> QuickEntry {
        let shared = SharedData.load()
        guard let dir = shared.currentDirectory else { return QuickEntry(date: Date(), instances: []) }
        let list = (dir.instances ?? []).prefix(4).map { ShownInstance.from(dir: dir.name, item: $0) }
        return QuickEntry(date: Date(), instances: Array(list))
    }

    func placeholder(in context: Context) -> QuickEntry {
        return QuickEntry(date: Date(), instances: [ShownInstance.sample])
    }

    func getSnapshot(in context: Context, completion: @escaping (QuickEntry) -> Void) {
        WidgetLog.note("quick snapshot")
        let found = entry()
        completion(found.instances.isEmpty ? QuickEntry(date: Date(), instances: [ShownInstance.sample]) : found)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickEntry>) -> Void) {
        WidgetLog.note("quick timeline")
        completion(Timeline(entries: [entry()], policy: .never))
    }
}

struct QuickTile: View {
    var shown: ShownInstance

    var body: some View {
        Link(destination: shown.link() ?? URL(string: "crystall://")!) {
            VStack(spacing: 6) {
                InstanceIcon(image: shown.icon, size: 56)
                Text(shown.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct QuickWidgetView: View {
    var entry: QuickEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if entry.instances.isEmpty {
            EmptyBlock(text: "Open Crystall once")
        } else if family == .systemMedium {
            HStack(alignment: .top, spacing: 10) {
                ForEach(entry.instances.indices, id: \.self) { index in
                    QuickTile(shown: entry.instances[index])
                }
            }
            .foregroundStyle(.white)
            .frame(maxHeight: .infinity)
        } else {
            InstanceBlock(shown: entry.instances[0])
                .widgetURL(entry.instances[0].link())
        }
    }
}

struct QuickWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CrystallQuick", provider: QuickProvider()) { entry in
            QuickWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    CrystallBackground()
                }
        }
        .configurationDisplayName("Quick Play")
        .description("The instances of the game directory in use: tap one to play.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Crash log

// Crash messages (Swift runtime errors, uncaught exceptions, signals) go into widget-crash.txt in
// the shared folder, which Crystall copies into "Widget check.txt"
private var crashFile: Int32 = -1

private func writeCrash(_ text: String) {
    guard crashFile >= 0 else { return }
    let bytes = Array(text.utf8)
    _ = bytes.withUnsafeBufferPointer { write(crashFile, $0.baseAddress, $0.count) }
}

enum CrashWatch {
    static func start() {
        guard let folder = SharedData.groupFolders().first else { return }
        let path = folder.appendingPathComponent("widget-crash.txt").path
        crashFile = open(path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        guard crashFile >= 0 else { return }
        writeCrash("\n--- widget started \(ISO8601DateFormatter().string(from: Date()))\n")
        // Swift's "Fatal error: ..." lines are written to stderr
        dup2(crashFile, STDERR_FILENO)
        NSSetUncaughtExceptionHandler { exception in
            writeCrash("uncaught exception \(exception.name.rawValue): \(exception.reason ?? "")\n")
            writeCrash(exception.callStackSymbols.prefix(25).joined(separator: "\n") + "\n")
        }
        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE] {
            signal(sig) { number in
                writeCrash("crashed with signal \(number)\n")
                writeCrash(Thread.callStackSymbols.prefix(25).joined(separator: "\n") + "\n")
                signal(number, SIG_DFL)
                raise(number)
            }
        }
    }
}

@main
struct CrystallWidgetBundle: WidgetBundle {
    init() {
        CrashWatch.start()
        WidgetLog.note("started")
    }

    var body: some Widget {
        PlayWidget()
        QuickWidget()
    }
}

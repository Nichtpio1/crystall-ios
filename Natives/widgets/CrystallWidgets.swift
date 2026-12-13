// Crystall's Home Screen widget (iOS 17 and newer): starts an instance, opens a world or joins a
// server, whichever it was set up with (touch and hold the widget, then Edit Widget).
// Built by scripts/app_intents.sh ("widgets") into Crystall.app/PlugIns/CrystallWidgets.appex.
// What can be chosen comes from widgets.json, which Crystall writes into the app group it shares
// with this extension (CrystallShortcuts.m, exportForWidgets). Tapping opens a crystall://play link.

import AppIntents
import Foundation
import SwiftUI
import WidgetKit

private let separator: Character = "\u{1E}"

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

// widgets.json
struct SharedData: Decodable {
    struct Instance: Decodable {
        var name: String
        var version: String?
    }
    struct World: Decodable {
        var instance: String
        var folder: String
    }
    struct Server: Decodable {
        var instance: String
        var name: String
        var address: String
    }

    var instances: [Instance]
    var worlds: [World]
    var servers: [Server]

    static let empty = SharedData(instances: [], worlds: [], servers: [])

    static func load() -> SharedData {
        for folder in groupFolders() {
            if let data = try? Data(contentsOf: folder.appendingPathComponent("widgets.json")),
               let shared = try? JSONDecoder().decode(SharedData.self, from: data) {
                return shared
            }
        }
        return empty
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

// An instance ("i", name), a world ("w", instance, folder) or a server ("s", instance, address, name)
struct PlayTarget: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Instance, world or server"
    static var defaultQuery = PlayTargetQuery()

    var id: String

    static func make(_ parts: [String]) -> PlayTarget {
        PlayTarget(id: parts.joined(separator: String(separator)))
    }

    var parts: [String] {
        id.split(separator: separator, omittingEmptySubsequences: false).map { String($0) }
    }

    var kind: String { parts.first ?? "i" }
    var instance: String { parts.count > 1 ? parts[1] : "" }

    var title: String {
        switch kind {
        case "w":
            return parts.count > 2 ? parts[2] : instance
        case "s":
            if parts.count > 3, !parts[3].isEmpty { return parts[3] }
            return parts.count > 2 ? parts[2] : instance
        default:
            return instance
        }
    }

    var subtitle: String {
        switch kind {
        case "w": return "World · \(instance)"
        case "s": return "Server · \(instance)"
        default: return "Instance"
        }
    }

    var symbol: String {
        switch kind {
        case "w": return "globe.europe.africa.fill"
        case "s": return "server.rack"
        default: return "cube.fill"
        }
    }

    var link: URL? {
        var components = URLComponents()
        components.scheme = "crystall"
        components.host = "play"
        var items = [URLQueryItem(name: "profile", value: instance)]
        if kind == "w", parts.count > 2 { items.append(URLQueryItem(name: "world", value: parts[2])) }
        if kind == "s", parts.count > 2 { items.append(URLQueryItem(name: "server", value: parts[2])) }
        components.queryItems = items
        return components.url
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)", image: DisplayRepresentation.Image(systemName: symbol))
    }
}

struct PlayTargetQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [PlayTarget] {
        identifiers.map { PlayTarget(id: $0) }
    }

    func suggestedEntities() async throws -> [PlayTarget] {
        let shared = SharedData.load()
        WidgetLog.note("listed \(shared.instances.count) instances, \(shared.worlds.count) worlds, \(shared.servers.count) servers to choose from")
        var targets = shared.instances.map { PlayTarget.make(["i", $0.name]) }
        targets += shared.worlds.map { PlayTarget.make(["w", $0.instance, $0.folder]) }
        targets += shared.servers.map { PlayTarget.make(["s", $0.instance, $0.address, $0.name]) }
        return targets
    }
}

struct PlayConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Play"
    static var description = IntentDescription("Starts an instance, opens a world or joins a server.")

    @Parameter(title: "Play")
    var target: PlayTarget?
}

struct PlayEntry: TimelineEntry {
    let date: Date
    let target: PlayTarget?
}

struct PlayProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PlayEntry {
        WidgetLog.note("placeholder")
        return PlayEntry(date: Date(), target: PlayTarget.make(["i", "Crystall"]))
    }

    // Not set up yet: the first instance
    private func target(for configuration: PlayConfiguration) -> PlayTarget? {
        if let chosen = configuration.target { return chosen }
        return SharedData.load().instances.first.map { PlayTarget.make(["i", $0.name]) }
    }

    func snapshot(for configuration: PlayConfiguration, in context: Context) async -> PlayEntry {
        WidgetLog.note("snapshot")
        return PlayEntry(date: Date(), target: target(for: configuration))
    }

    func timeline(for configuration: PlayConfiguration, in context: Context) async -> Timeline<PlayEntry> {
        WidgetLog.note("timeline")
        return Timeline(entries: [PlayEntry(date: Date(), target: target(for: configuration))], policy: .never)
    }
}

struct PlayWidgetView: View {
    var entry: PlayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                Image(systemName: entry.target?.symbol ?? "cube.fill")
                    .font(.system(size: 26, weight: .semibold))
                Spacer()
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Color(red: 0.83, green: 0.68, blue: 0.96))
            }
            Spacer(minLength: 0)
            Text(entry.target?.title ?? "Crystall")
                .font(family == .systemSmall ? Font.headline : Font.title3.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(entry.target?.subtitle ?? "Open Crystall once")
                .font(.caption)
                .opacity(0.72)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .widgetURL(entry.target?.link)
    }
}

private func crystallBackground() -> LinearGradient {
    LinearGradient(colors: [Color(red: 0.35, green: 0.16, blue: 0.55), Color(red: 0.07, green: 0.04, blue: 0.13)],
                   startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct PlayWidget: Widget {
    var body: some WidgetConfiguration {
        let _ = WidgetLog.note("describing the Play widget")
        return AppIntentConfiguration(kind: "CrystallPlay", intent: PlayConfiguration.self, provider: PlayProvider()) { entry in
            PlayWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    crystallBackground()
                }
        }
        .configurationDisplayName("Play")
        .description("Starts an instance, opens a world or joins a server.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// The widget without setup: the first instances and newest worlds, each a button
struct QuickEntry: TimelineEntry {
    let date: Date
    let targets: [PlayTarget]
}

struct QuickProvider: TimelineProvider {
    private func entry() -> QuickEntry {
        let shared = SharedData.load()
        var targets = shared.instances.prefix(2).map { PlayTarget.make(["i", $0.name]) }
        targets += shared.worlds.prefix(4 - targets.count).map { PlayTarget.make(["w", $0.instance, $0.folder]) }
        return QuickEntry(date: Date(), targets: targets)
    }

    func placeholder(in context: Context) -> QuickEntry {
        WidgetLog.note("quick placeholder")
        return QuickEntry(date: Date(), targets: [PlayTarget.make(["i", "Crystall"])])
    }

    func getSnapshot(in context: Context, completion: @escaping (QuickEntry) -> Void) {
        WidgetLog.note("quick snapshot")
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickEntry>) -> Void) {
        WidgetLog.note("quick timeline")
        completion(Timeline(entries: [entry()], policy: .never))
    }
}

struct QuickWidgetView: View {
    var entry: QuickEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let shown = Array(entry.targets.prefix(family == .systemSmall ? 1 : 4))
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "cube.fill")
                    .font(.system(size: 15, weight: .semibold))
                Text("Crystall")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            .opacity(0.8)
            if shown.isEmpty {
                Spacer(minLength: 0)
                Text("Open Crystall once")
                    .font(.headline)
            }
            ForEach(shown, id: \.id) { target in
                Link(destination: target.link ?? URL(string: "crystall://")!) {
                    HStack(spacing: 8) {
                        Image(systemName: target.symbol)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(target.title)
                                .font(.system(size: 14, weight: .semibold))
                                .lineLimit(1)
                            Text(target.subtitle)
                                .font(.system(size: 11))
                                .opacity(0.7)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "play.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(red: 0.83, green: 0.68, blue: 0.96))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .widgetURL(shown.first?.link)
    }
}

struct QuickWidget: Widget {
    var body: some WidgetConfiguration {
        let _ = WidgetLog.note("describing the Quick Play widget")
        return StaticConfiguration(kind: "CrystallQuick", provider: QuickProvider()) { entry in
            QuickWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    crystallBackground()
                }
        }
        .configurationDisplayName("Quick Play")
        .description("Your instances and newest worlds: tap one to play.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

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

// Crystall's actions in the Shortcuts app (App Intents): "Play Instance", "Open World" and
// "Join Server", with the instances, worlds and servers offered as a list, like an App Store app's.
// Each can be narrowed to a game directory first; then only its instances, worlds or servers show.
// Built by scripts/app_intents.sh outside of CMake and linked into the Crystall binary;
// the Shortcuts app finds them through Crystall.app/Metadata.appintents.
// Only for Crystall installed as an app: inside LiveContainer, iOS only sees LiveContainer.

import AppIntents
import Foundation
import WidgetKit

private let worldSeparator: Character = "\u{1E}"

// Ids hold the game directory too: "<dir><sep><instance>", "<dir><sep><instance><sep><world>",
// "<dir><sep><instance><sep><address><sep><name>". Shortcuts saved before game directories (one
// part less) still work: they use the game directory that is in use.
private func idParts(_ id: String) -> [String] {
    id.split(separator: worldSeparator, omittingEmptySubsequences: false).map { String($0) }
}

private func joinID(_ parts: [String]) -> String {
    parts.joined(separator: String(worldSeparator))
}

// A game directory: Documents/instances/<name>
@available(iOS 17.0, *)
struct CrystallDirectory: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Game Directory"
    static var defaultQuery = CrystallDirectoryQuery()

    var id: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)", image: DisplayRepresentation.Image(systemName: "folder.fill"))
    }
}

@available(iOS 17.0, *)
struct CrystallDirectoryQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [CrystallDirectory] {
        identifiers.map { CrystallDirectory(id: $0) }
    }

    func suggestedEntities() async throws -> [CrystallDirectory] {
        let names = await MainActor.run { CrystallIntentDirectoryNames() }
        return names.map { CrystallDirectory(id: $0) }
    }
}

@available(iOS 17.0, *)
struct CrystallInstance: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Instance"
    static var defaultQuery = CrystallInstanceQuery()

    var id: String
    var name: String = ""
    var version: String = ""

    var directory: String { idParts(id).count > 1 ? idParts(id)[0] : "" }
    var key: String { idParts(id).last ?? "" }

    var displayRepresentation: DisplayRepresentation {
        let title = name.isEmpty ? key : name
        let place = directory.isEmpty ? version : (version.isEmpty ? directory : "\(version) · \(directory)")
        return DisplayRepresentation(title: "\(title)", subtitle: "\(place)", image: DisplayRepresentation.Image(systemName: "cube.fill"))
    }
}

@available(iOS 17.0, *)
struct CrystallInstanceQuery: EntityQuery {
    @IntentParameterDependency<PlayInstanceIntent>(\.$directory)
    var playIntent

    static func all() async -> [CrystallInstance] {
        let items = await MainActor.run { CrystallIntentAllInstances() }
        return items.compactMap { item in
            item.count == 4 ? CrystallInstance(id: joinID([item[0], item[1]]), name: item[2], version: item[3]) : nil
        }
    }

    func entities(for identifiers: [String]) async throws -> [CrystallInstance] {
        let known = await Self.all()
        return identifiers.map { id in known.first { $0.id == id } ?? CrystallInstance(id: id) }
    }

    func suggestedEntities() async throws -> [CrystallInstance] {
        let chosen: CrystallDirectory? = playIntent?.directory
        let all = await Self.all()
        guard let dir = chosen?.id else { return all }
        return all.filter { $0.directory == dir }
    }
}

// A world of an instance
@available(iOS 17.0, *)
struct CrystallWorld: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "World"
    static var defaultQuery = CrystallWorldQuery()

    var id: String

    private var parts: [String] { idParts(id) }
    var directory: String { parts.count > 2 ? parts[0] : "" }
    var instance: String { parts.count > 2 ? parts[1] : (parts.first ?? "") }
    var folder: String { parts.count > 1 ? parts[parts.count - 1] : "" }

    var displayRepresentation: DisplayRepresentation {
        let place = directory.isEmpty ? instance : "\(instance) · \(directory)"
        return DisplayRepresentation(title: "\(folder)", subtitle: "\(place)", image: DisplayRepresentation.Image(systemName: "globe.europe.africa.fill"))
    }
}

@available(iOS 17.0, *)
struct CrystallWorldQuery: EntityQuery {
    @IntentParameterDependency<OpenWorldIntent>(\.$directory)
    var worldIntent

    func entities(for identifiers: [String]) async throws -> [CrystallWorld] {
        identifiers.map { CrystallWorld(id: $0) }
    }

    func suggestedEntities() async throws -> [CrystallWorld] {
        let chosen: CrystallDirectory? = worldIntent?.directory
        let items = await MainActor.run { CrystallIntentAllWorlds() }
        let worlds = items.compactMap { item in item.count == 3 ? CrystallWorld(id: joinID(item)) : nil }
        guard let dir = chosen?.id else { return worlds }
        return worlds.filter { $0.directory == dir }
    }
}

// A server from an instance's multiplayer list
@available(iOS 17.0, *)
struct CrystallServer: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Server"
    static var defaultQuery = CrystallServerQuery()

    var id: String

    private var parts: [String] { idParts(id) }
    // Before game directories: instance, address, name
    private var offset: Int { parts.count > 3 ? 1 : 0 }
    var directory: String { offset == 1 ? parts[0] : "" }
    var instance: String { parts.count > offset ? parts[offset] : "" }
    var address: String { parts.count > offset + 1 ? parts[offset + 1] : "" }
    var name: String { parts.count > offset + 2 && !parts[offset + 2].isEmpty ? parts[offset + 2] : address }

    var displayRepresentation: DisplayRepresentation {
        let place = directory.isEmpty ? instance : "\(instance) · \(directory)"
        return DisplayRepresentation(title: "\(name)", subtitle: "\(address) · \(place)", image: DisplayRepresentation.Image(systemName: "server.rack"))
    }
}

@available(iOS 17.0, *)
struct CrystallServerQuery: EntityQuery {
    @IntentParameterDependency<JoinServerIntent>(\.$directory)
    var joinIntent

    func entities(for identifiers: [String]) async throws -> [CrystallServer] {
        identifiers.map { CrystallServer(id: $0) }
    }

    func suggestedEntities() async throws -> [CrystallServer] {
        let chosen: CrystallDirectory? = joinIntent?.directory
        let items = await MainActor.run { CrystallIntentAllServers() }
        let servers = items.compactMap { item in item.count == 4 ? CrystallServer(id: joinID(item)) : nil }
        guard let dir = chosen?.id else { return servers }
        return servers.filter { $0.directory == dir }
    }
}

@available(iOS 17.0, *)
struct PlayInstanceIntent: AppIntent {
    static var title: LocalizedStringResource = "Play Instance"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Game Directory")
    var directory: CrystallDirectory?

    @Parameter(title: "Instance")
    var instance: CrystallInstance

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$instance) from \(\.$directory)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        CrystallIntentStart(instance.directory, instance.key, nil, nil)
        return .result()
    }
}

@available(iOS 17.0, *)
struct OpenWorldIntent: AppIntent {
    static var title: LocalizedStringResource = "Open World"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Game Directory")
    var directory: CrystallDirectory?

    @Parameter(title: "World")
    var world: CrystallWorld

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$world) from \(\.$directory)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        CrystallIntentStart(world.directory, world.instance, world.folder, nil)
        return .result()
    }
}

@available(iOS 17.0, *)
struct JoinServerIntent: AppIntent {
    static var title: LocalizedStringResource = "Join Server"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Game Directory")
    var directory: CrystallDirectory?

    @Parameter(title: "Server")
    var server: CrystallServer

    static var parameterSummary: some ParameterSummary {
        Summary("Join \(\.$server) from \(\.$directory)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        CrystallIntentStart(server.directory, server.instance, nil, server.address)
        return .result()
    }
}

// Lets the launcher (Objective-C) refresh the Home Screen widgets after it shared new data
@objc(CrystallWidgetReloader)
final class CrystallWidgetReloader: NSObject {
    @objc static func reload() {
        if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

// Ready-made tiles in the Shortcuts app's Crystall section (and Siri / Spotlight)
@available(iOS 17.0, *)
struct CrystallAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayInstanceIntent(),
            phrases: ["Play \(.applicationName)", "Start a game in \(.applicationName)"],
            shortTitle: "Play Instance",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: OpenWorldIntent(),
            phrases: ["Open a world in \(.applicationName)"],
            shortTitle: "Open World",
            systemImageName: "globe.europe.africa.fill"
        )
        AppShortcut(
            intent: JoinServerIntent(),
            phrases: ["Join a server in \(.applicationName)"],
            shortTitle: "Join Server",
            systemImageName: "server.rack"
        )
    }
}

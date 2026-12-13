// Crystall's actions in the Shortcuts app (App Intents): "Play Instance", "Open World" and
// "Join Server", with the instances, worlds and servers offered as a list, like an App Store app's.
// Built by scripts/app_intents.sh outside of CMake and linked into the Crystall binary;
// the Shortcuts app finds them through Crystall.app/Metadata.appintents.
// Only for Crystall installed as an app: inside LiveContainer, iOS only sees LiveContainer.

import AppIntents
import Foundation
import WidgetKit

private let worldSeparator: Character = "\u{1E}"

@available(iOS 16.0, *)
struct CrystallInstance: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Instance"
    static var defaultQuery = CrystallInstanceQuery()

    var id: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)")
    }
}

@available(iOS 16.0, *)
struct CrystallInstanceQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [CrystallInstance] {
        identifiers.map { CrystallInstance(id: $0) }
    }

    func suggestedEntities() async throws -> [CrystallInstance] {
        let names = await MainActor.run { CrystallIntentInstanceNames() }
        return names.map { CrystallInstance(id: $0) }
    }
}

// A world of an instance: the id is "<instance><separator><world folder>"
@available(iOS 16.0, *)
struct CrystallWorld: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "World"
    static var defaultQuery = CrystallWorldQuery()

    var id: String

    var instance: String {
        let parts = id.split(separator: worldSeparator, maxSplits: 1, omittingEmptySubsequences: false)
        return parts.isEmpty ? "" : String(parts[0])
    }

    var folder: String {
        let parts = id.split(separator: worldSeparator, maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count > 1 ? String(parts[1]) : ""
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(folder)", subtitle: "\(instance)")
    }
}

@available(iOS 16.0, *)
struct CrystallWorldQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [CrystallWorld] {
        identifiers.map { CrystallWorld(id: $0) }
    }

    func suggestedEntities() async throws -> [CrystallWorld] {
        let worlds = await MainActor.run { CrystallIntentWorlds() }
        return worlds.compactMap { pair in
            pair.count == 2 ? CrystallWorld(id: pair[0] + String(worldSeparator) + pair[1]) : nil
        }
    }
}

// A server from an instance's multiplayer list: the id is "<instance><sep><address><sep><name>"
@available(iOS 16.0, *)
struct CrystallServer: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Server"
    static var defaultQuery = CrystallServerQuery()

    var id: String

    private var parts: [String] {
        id.split(separator: worldSeparator, maxSplits: 2, omittingEmptySubsequences: false).map { String($0) }
    }

    var instance: String { parts.first ?? "" }
    var address: String { parts.count > 1 ? parts[1] : "" }
    var name: String { parts.count > 2 && !parts[2].isEmpty ? parts[2] : address }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(address) · \(instance)")
    }
}

@available(iOS 16.0, *)
struct CrystallServerQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [CrystallServer] {
        identifiers.map { CrystallServer(id: $0) }
    }

    func suggestedEntities() async throws -> [CrystallServer] {
        let servers = await MainActor.run { CrystallIntentServers() }
        return servers.compactMap { item in
            item.count == 3 ? CrystallServer(id: item.joined(separator: String(worldSeparator))) : nil
        }
    }
}

@available(iOS 16.0, *)
struct PlayInstanceIntent: AppIntent {
    static var title: LocalizedStringResource = "Play Instance"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Instance")
    var instance: CrystallInstance

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$instance)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        CrystallIntentPlay(instance.id, nil)
        return .result()
    }
}

@available(iOS 16.0, *)
struct OpenWorldIntent: AppIntent {
    static var title: LocalizedStringResource = "Open World"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "World")
    var world: CrystallWorld

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$world)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        CrystallIntentPlay(world.instance, world.folder)
        return .result()
    }
}

@available(iOS 16.0, *)
struct JoinServerIntent: AppIntent {
    static var title: LocalizedStringResource = "Join Server"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Server")
    var server: CrystallServer

    static var parameterSummary: some ParameterSummary {
        Summary("Join \(\.$server)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        CrystallIntentJoin(server.instance, server.address)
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

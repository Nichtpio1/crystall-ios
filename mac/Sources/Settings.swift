import AppKit

struct PairedPad: Codable, Identifiable, Equatable {
    var id: Data, name: String, address: String, port: UInt16, key: Data
}
struct Copied: Codable, Equatable { var world: Double, at: Double }

/// What the app remembers, in ~/Library/Application Support/Crystall. The file is only for this user: it holds the pairing keys.
/// Not in the keychain: that asks for a password after every update of an app without Apple's paid signature.
struct Settings: Codable, Equatable {
    var me = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
    var pads: [PairedPad] = []
    var last: Data?

    var height = 1200, framerate = 60, megabits = 15.0
    /// 0: this Mac, 1: the iPad, 2: both
    var sound = 0, volume = 100.0
    var stats = true, fullScreen = false, dark = false
    /// 0: as on the iPad, 1: this screen's shape at 720 lines, 2: this screen's size
    var gameSize = 1
    var mouseSpeed = 100.0, keepSeconds = 30
    var clips = Settings.home(.moviesDirectory, "Crystall"), pictures = Settings.home(.picturesDirectory, "Crystall"), backups = Settings.home(.documentDirectory, "Crystall Backups")
    var lookForUpdates = true, stay = false, dailyBackup = false
    var backedUp: [String: Copied] = [:]
    /// Minecraft on this Mac: folders that were chosen, and the mods that are off because of Crystall Metal
    var metalFolders: [ChosenFolder] = [], metalOff: [String: [String]] = [:]

    static func home(_ kind: FileManager.SearchPathDirectory, _ name: String) -> String {
        (FileManager.default.urls(for: kind, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser).appendingPathComponent(name).path
    }
    static let folder: URL = {
        if let other = ProcessInfo.processInfo.environment["CRYSTALL_DATA"], !other.isEmpty { return URL(fileURLWithPath: other) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Crystall")
    }()
    private static var file: URL { folder.appendingPathComponent("settings.json") }

    static func load() -> Settings {
        guard let data = try? Data(contentsOf: file) else { return Settings() }
        if let good = try? JSONDecoder().decode(Settings.self, from: data) { return good }
        // A newer version added something: keep what is there and fill in the rest
        guard var all = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings()))) as? [String: Any],
              let old = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return Settings() }
        all.merge(old) { $1 }
        return (try? JSONSerialization.data(withJSONObject: all)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }
    func save() {
        try? FileManager.default.createDirectory(at: Settings.folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(self) else { return }
        let part = Settings.folder.appendingPathComponent("settings.part")
        guard FileManager.default.createFile(atPath: part.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        _ = rename(part.path, Settings.file.path)
    }

    /// What the game should draw, in pixels; zeros: its own choice. The stream shows at most 1920 x 1200.
    @MainActor var gamePixels: (width: Int, height: Int) {
        guard gameSize != 0, let screen = NSScreen.main else { return (0, 0) }
        let width = screen.frame.width * screen.backingScaleFactor, height = screen.frame.height * screen.backingScaleFactor
        guard width > 1, height > 1, height <= width else { return (0, 0) }
        var scale = gameSize == 1 ? 720 / height : min(1, 1920 / width, 1200 / height)
        if width * scale > 1920 { scale = 1920 / width }
        return (Int((width * scale / 8).rounded()) * 8, Int((height * scale / 8).rounded()) * 8)
    }
}

enum Words {
    static func symbol(_ device: String) -> String {
        let name = device.lowercased()
        return name.contains("iphone") ? "iphone" : name.contains("ipad") ? "ipad" : "candybarphone"
    }
    static func size(_ bytes: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
    static func when(_ unix: Double) -> String {
        let at = Date(timeIntervalSince1970: unix), day = Calendar.current
        let clock = at.formatted(date: .omitted, time: .shortened)
        if day.isDateInToday(at) { return "today, " + clock }
        if day.isDateInYesterday(at) { return "yesterday, " + clock }
        let days = day.dateComponents([.day], from: at, to: .now).day ?? 99
        return (1..<7).contains(days) ? "\(max(days, 2)) days ago" : at.formatted(date: .abbreviated, time: .omitted)
    }
    static func many(_ count: Int, _ one: String) -> String { count == 1 ? "1 \(one)" : "\(count) \(one)s" }
    static var stamp: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return f.string(from: .now)
    }
}

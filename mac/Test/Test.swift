// The Mac app's own code against Crystall's (Natives/pclink/test_link), run by mac/test.sh:  test <port> <folder of the iPad>
import AVFoundation
import AppKit

@main struct Test {
    nonisolated(unsafe) static var bad = 0
    static func check(_ ok: Bool, _ what: String) { print((ok ? "ok      " : "FAILED  ") + what); if !ok { bad += 1 } }
    static func fails(_ what: String, _ job: () async throws -> Void) async { do { try await job(); check(false, what) } catch { check(true, "\(what): \(error.localizedDescription)") } }

    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        do { try await run() } catch { check(false, "stopped: \(error.localizedDescription)") }
        print(bad == 0 ? "All fine" : "\(bad) failed")
        exit(bad == 0 ? 0 : 1)
    }

    static func run() async throws {
        let port = UInt16(CommandLine.arguments[1])!, root = URL(fileURLWithPath: CommandLine.arguments[2]), me = Data((0..<16).map { _ in UInt8.random(in: 0...255) }), room = try Files.temporary()
        func pair(_ typed: @escaping (String) -> String) async throws -> (peer: Data, key: Data) {
            try await Pad.pair(address: "127.0.0.1", port: port, me: me, stop: Stopper()) { try? typed($0).write(to: root.appendingPathComponent("typed"), atomically: true, encoding: .utf8) }
        }
        await fails("a wrong code is refused") { _ = try await pair { $0 == "000000" ? "000001" : "000000" } }
        await fails("an unknown Mac is refused") { _ = try await Pad(address: "127.0.0.1", port: port, me: me, key: Data(count: 32)).state() }
        let (peer, key) = try await pair { $0 }
        check(peer.count == 16 && key.count == 32, "the right code pairs")
        await fails("a wrong key is refused") { var other = key; other[3] ^= 1; _ = try await Pad(address: "127.0.0.1", port: port, me: me, key: other).state() }

        let pad = Pad(address: "127.0.0.1", port: port, me: me, key: key), info = try await pad.state(), library = try await pad.library()
        check(!info.name.isEmpty && info.free > 0, "state: \(info)")
        check(library.instances.count == 2 && library.games.count == 3, "library: \(library)")
        let one = library.instances[0].key, worlds = try await pad.worlds(one), shots = try await pad.shots()
        check(worlds.count == 1 && worlds[0].size > 300_000, "worlds: \(worlds)")
        check(shots.count == 1, "screenshots: \(shots)")
        let small = try await pad.picture(one, "shot", shots[0].file, width: 200)
        check(small.flatMap { NSImage(data: $0) } != nil, "a small screenshot")

        let zip = room.appendingPathComponent("world.zip"), last = Box(0.0)
        try await pad.get(one, "world", worlds[0].folder, size: worlds[0].size, to: zip) { last.value = $0 }
        try Files.ditto(["-x", "-k", zip.path, room.appendingPathComponent("out").path])
        let there = root.appendingPathComponent("one/saves/\(worlds[0].folder)/region/r.0.0.mca"), here = room.appendingPathComponent("out/\(worlds[0].folder)/region/r.0.0.mca")
        check(try Data(contentsOf: there) == Data(contentsOf: here), "a world comes over whole")
        check(last.value > 0.99, "progress reaches the end: \(last.value)")
        let sent = try await pad.put(one, "world", zip)
        check(sent.hasSuffix(" (2)"), "the same world goes back beside it: \(sent)")
        check(try await pad.worlds(one).count == 2, "and is there")
        let folder = room.appendingPathComponent("Second")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        await fails("a folder without a world is refused") { _ = try await pad.put(one, "world", folder) }
        try Data("x".utf8).write(to: folder.appendingPathComponent("level.dat"))
        check(try await pad.put(one, "world", folder) == "Second", "a folder goes over too")

        let mod = room.appendingPathComponent("big.jar"), bytes = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try bytes.write(to: mod)
        _ = try await pad.put(one, "mods", mod)
        check(try Data(contentsOf: root.appendingPathComponent("one/mods/big.jar")) == bytes, "a mod goes over whole")
        try await pad.turn(one, "big.jar", false)
        check(try await pad.addOns(one, "mods").first { $0.file == "big.jar" }?.on == false, "a mod is switched off")
        try await pad.remove(one, "mods", "big.jar")
        check(try await !pad.addOns(one, "mods").contains { $0.file == "big.jar" }, "and removed")
        await fails("a file that is not there") { try await pad.get(one, "mods", "none.jar", size: 1, to: room.appendingPathComponent("none")) }
        let stop = Stopper()
        stop.stop()
        await fails("a stopped copy") { _ = try await pad.put(one, "mods", mod, stop: stop) }
        check(try await pad.computers().pcs.contains { $0.me }, "this Mac is in the list of computers")
        check(LogView.clean("x --accessToken eyJhbGciOiJIUzI1NiJ9.abcdefghijklmnop y") == "x --accessToken (removed) y", "secrets are taken out of a log")

        // ---- The stream
        let stream = try await PadStream.open(pad, ["width": 1280, "height": 720, "framerate": 60, "kilobits": 6000, "sound": true, "both": false, "anew": 2, "dark": false, "gameWidth": 0, "gameHeight": 0])
        let decoder = Decoder(), recorder = Recorder(), pictures = Box(0), sound = Box(0), size = Box(""), ages = Box([Int64]()), why = Box("-"), broken = Box(0), came = Box([Int64: Int64]()), work = Box([Int64]())
        decoder.sample = { recorder.video($0, key: $1, at: CMSampleBufferGetPresentationTimeStamp($0).value) }
        decoder.broken = { broken.value += 1; stream.keyframe() }
        decoder.picture = { image, time in
            pictures.value += 1
            size.value = "\(CVPixelBufferGetWidth(image)) x \(CVPixelBufferGetHeight(image))"
            if let age = stream.age(time) { ages.value.append(age) }
            if let from = came.value[time] { work.value.append(PadStream.now - from) }
        }
        stream.video = { came.value[$2] = PadStream.now; decoder.add($0, key: $1, time: $2, at: PadStream.now) }
        stream.audio = { sound.value += $0.count; recorder.audio(Data($0), at: PadStream.now) }
        stream.ended = { why.value = $0 ?? "closed" }
        stream.start()
        try await Task.sleep(for: .seconds(2))
        let movie = room.appendingPathComponent("record.mp4"), clip = room.appendingPathComponent("clip.mp4")
        recorder.start(movie)
        stream.keyframe()
        stream.key(0x57, true)
        stream.place(0.25, 0.75)
        stream.move(12, -7)
        stream.mouse(2, 0)
        stream.mouse(0x800, -120)
        stream.gamepad(0, [0, 0x10, 255, 0, 0, 0, 0, 0, 0, 0, 0x34, 0x12])
        stream.text("ä")
        try await Task.sleep(for: .seconds(4))
        let seen = pictures.value, heard = sound.value
        for (name, url, least) in [("recording", try await recorder.stop() ?? movie, 2.0), ("clip", try await recorder.saveLast(clip), 3.0)] {
            let asset = AVURLAsset(url: url), length = try await asset.load(.duration).seconds, tracks = try await asset.load(.tracks).map(\.mediaType.rawValue)
            check(length > least && length < 12 && tracks.count == 2, "\(name): \(String(format: "%.1f", length)) s, \(tracks)")
            let still = try await AVAssetImageGenerator(asset: asset).image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
            check(still.width > 100, "\(name) can be played: \(still.width) x \(still.height)")
        }
        stream.close()
        try await Task.sleep(for: .seconds(1))
        check(why.value == "closed", "the end: \(why.value)")
        // The Mac of the test is slow and has no chip for video: what counts there is that what it makes arrives, and how long this app needs
        let made = try String(contentsOf: root.appendingPathComponent("made"), encoding: .utf8).split(separator: " ").compactMap { Int($0) }
        let mean = { (all: [Int64]) in all.isEmpty ? -1 : all.reduce(0, +) / Int64(all.count) / 1000 }
        check(seen >= 40 && Double(seen) > Double(made[0]) * 0.5, "pictures: \(seen) of \(size.value), \(made[0]) made, \(came.value.count) came, \(broken.value) broken")
        check(Double(heard) > Double(made[1]) * 1920 * 0.6, "sound: \(String(format: "%.1f of %.1f", Double(heard) / 192000, Double(made[1]) / 100)) s made")
        check(!work.value.isEmpty && mean(work.value) < 100, "a picture is ready after \(mean(work.value)) ms, \(mean(ages.value)) ms after it was made")
        pad.close()

        // ---- Without an iPad
        check(Modrinth.read("fabric-loader-0.18.1-1.21.11") == ("1.21.11", "fabric") && Modrinth.read("1.20.1-forge-47.2.0") == ("1.20.1", "forge") && Modrinth.read("neoforge-21.1.200") == ("1.21.1", "neoforge")
            && Modrinth.read("neoforge-21.0.3-beta") == ("1.21", "neoforge") && Modrinth.read("neoforge-26.2.0.5") == ("26.2", "neoforge") && Modrinth.read("26.3").loader == nil
            && Modrinth.read("1.12.2-Cleanroom-0.6.13-alpha") == ("1.12.2", "forge") && Modrinth.read("Cleanroom-0.7.20-alpha") == ("1.12.2", "forge"), "versions are read")
        check(Updater.newer("0.1.30", than: "0.1.9") && !Updater.newer("0.1.9", than: "0.1.30") && !Updater.newer("0.1.9", than: "0.1.9") && !Updater.newer("x", than: "0.1"), "only newer versions are offered")
        check(GameView.virtualKey(13, "w") == 0x57 && GameView.virtualKey(6, "y") == 0x59 && GameView.virtualKey(18, "1") == 0x31 && GameView.virtualKey(49, " ") == 0x20, "keys")
        do {
            let hits = try await Modrinth.search("mod menu", "mods", "fabric-loader-0.18.1-1.21.11")
            let menu = hits.first { $0.slug == "modmenu" }
            check(menu != nil, "Modrinth finds Mod Menu: \(hits.count) hits")
            if let menu {
                let picks = try await Modrinth.pick(menu, "mods", "fabric-loader-0.18.1-1.21.11", there: [])
                check(picks.contains { $0.slug == "fabric-api" }, "with what it needs: \(picks.map(\.file))")
                check(try await !Modrinth.pick(menu, "mods", "fabric-loader-0.18.1-1.21.11", there: ["fabric-api-0.1.jar"]).contains { $0.slug == "fabric-api" }, "but not what is there already")
                let to = room.appendingPathComponent("got.jar")
                try await Web.get(picks[0].url, to: to, size: picks[0].size, sha512: picks[0].sha512) { _ in }
                check(try Data(contentsOf: to).count == picks[0].size, "it comes over whole")
                await fails("a changed file is refused") { try await Web.get(picks[0].url, to: room.appendingPathComponent("no"), size: picks[0].size, sha512: String(repeating: "0", count: 128)) { _ in } }
                check(!FileManager.default.fileExists(atPath: room.appendingPathComponent("no").path), "and not kept")
            }
        } catch is URLError { print("skipped Modrinth") }
        // Reports: a crash of this app is found, one of another app or an old one is not
        let crashes = room.appendingPathComponent("crashes")
        try FileManager.default.createDirectory(at: crashes, withIntermediateDirectories: true)
        for name in ["Crystall-2026-12-26-101010.ips", "CrystallOther-2026-12-26-101010.ips", "Crystall-2026-12-26-101010.hang"] { try Data().write(to: crashes.appendingPathComponent(name)) }
        check(Reports.newest(in: crashes, since: Date(timeIntervalSinceNow: -60))?.lastPathComponent == "Crystall-2026-12-26-101010.ips" && Reports.newest(in: crashes, since: Date(timeIntervalSinceNow: 60)) == nil, "a crash is noticed once")
        let phone = PadInfo(name: "Mine", model: "iPhone15,2", version: "1.0b119", battery: 1, charging: false, free: 1, game: nil, streamable: false, java: nil, platform: nil)
        let told = Reports.what(phone, "[main/INFO]: Loading Minecraft 1.21.11 with Fabric Loader 0.18.1")
        check(told["platform"] as? String == "iphone" && told["app"] as? String == "1.0b119" && told["version"] as? String == "1.21.11", "a report knows the device and the version")
        // ---- Minecraft on this Mac
        let support = room.appendingPathComponent("support"), prism = support.appendingPathComponent("PrismLauncher/instances"), files = FileManager.default
        for v in ["fabric-loader-0.18.1-1.21.11", "1.21.8", "fabric-loader-0.16.0-1.20.1"] { try files.createDirectory(at: support.appendingPathComponent("minecraft/versions/\(v)"), withIntermediateDirectories: true) }
        for (name, parts) in [("Mine", #"{"uid":"net.minecraft","version":"1.21.7"},{"uid":"net.fabricmc.fabric-loader","version":"0.18.1"}"#), ("Plain", #"{"uid":"net.minecraft","version":"1.21.11"}"#)] {
            try files.createDirectory(at: prism.appendingPathComponent(name + "/.minecraft/mods"), withIntermediateDirectories: true)
            try #"{"components":[\#(parts)],"formatVersion":1}"#.write(to: prism.appendingPathComponent(name + "/mmc-pack.json"), atomically: true, encoding: .utf8)
        }
        let places = Metal.find(support, [])
        check(places.map(\.minecraft) == ["1.21.11", "1.21.7"] && places.last?.mods.path.hasSuffix("Mine/.minecraft/mods") == true, "Minecraft with Fabric is found: \(places.map(\.name))")
        check(Metal.versions.map(Metal.build) == ["26.4", "26.4", "26.3", "26.2", "26.1", "26.1", "26.1", "1.21.11", "1.21.10", "1.21.10", "1.21.8", "1.21.8", "1.21.8"], "each version has its file")
        let mods = prism.appendingPathComponent("Mine/.minecraft/mods")
        for (name, json) in [("sodium-fabric-0.8", #"{"id":"sodium"}"#), ("extra", #"{"id":"sodium-extra","depends":{"sodium":">=0.6"}}"#), ("more", #"{"id":"more","depends":{"sodium-extra":"*"}}"#), ("lithium", #"{"id":"lithium","depends":{"minecraft":"*"}}"#), ("iris-1.10", "{\"id\":\"iris\",\"description\":\"two\nlines\"}")] {
            let one = room.appendingPathComponent("jar-" + name)
            try files.createDirectory(at: one, withIntermediateDirectories: true)
            try json.write(to: one.appendingPathComponent("fabric.mod.json"), atomically: true, encoding: .utf8)
            try Files.ditto(["-c", "-k", one.path, mods.appendingPathComponent(name + ".jar").path])
        }
        let off = Metal.inTheWay(mods)
        check(Set(off) == ["sodium-fabric-0.8.jar", "extra.jar", "more.jar", "iris-1.10.jar"], "mods in the way: \(off)")
        check(Metal.turn(mods, off, on: false).count == 4 && Metal.inTheWay(mods).isEmpty, "they can be switched off")
        check(Metal.turn(mods, off, on: true).count == 4 && Set(Metal.inTheWay(mods)) == Set(off), "and on again")
        var many = [Int64]()
        let home = room.appendingPathComponent("thin")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        for day in 10..<20 { many.append(Int64(day)); try Data().write(to: home.appendingPathComponent("2026-12-\(day) 10-00-00.zip")) }
        try Data().write(to: home.appendingPathComponent("mine.zip"))
        await AutoBackup.thin(home)
        let left = try FileManager.default.contentsOfDirectory(atPath: home.path)
        check(left.count == 8 && left.contains("mine.zip") && left.contains("2026-12-13 10-00-00.zip") && !left.contains("2026-12-12 10-00-00.zip"), "the newest 7 backups stay, other files too")
        try? FileManager.default.removeItem(at: room)
    }
}

final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var it: T
    init(_ it: T) { self.it = it }
    var value: T { get { lock.withLock { it } } set { lock.withLock { it = newValue } } }
}

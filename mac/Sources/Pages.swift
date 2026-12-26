import AppKit
import QuickLookThumbnailing
import SwiftUI

// ---- Home

struct HomePage: View {
    @ObservedObject private var session = Session.shared
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                sky
                VStack(alignment: .leading, spacing: 26) {
                    if let update = updater.ready { UpdateRow(update: update) }
                    if session.info != nil, let library = session.library {
                        if !library.games.isEmpty { part("Games", library.games.map(Entry.init)) }
                        if !library.instances.isEmpty { part("Minecraft: Java Edition", library.instances.map(Entry.init)) }
                    }
                }.padding(.horizontal, 24).padding(.bottom, 30)
            }
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle("Home")
        .toolbarTitleHidden()
    }

    private var sky: some View {
        Image(nsImage: Self.sky).resizable().scaledToFill()
            .frame(minWidth: 0, maxWidth: .infinity).frame(height: session.paired == nil ? 480 : 330).clipped()
            .underGlass()
            .overlay(alignment: .bottomLeading) { Group { if session.paired == nil { PairPanel() } else { now } }.padding(24) }
            .accessibilityElement(children: .contain)
    }
    private static let sky = Bundle.main.url(forResource: "sky", withExtension: "jpg").flatMap { NSImage(contentsOf: $0) } ?? NSImage()

    private var now: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let info = session.info {
                Text(info.game == nil ? "Connected to \(info.name)" : "Running on \(info.name)").font(.subheadline).foregroundStyle(.secondary)
                Text(info.game ?? "No game is running").font(.largeTitle.bold())
                Text(info.android ? "Start a version here to play it on the device. Crystall for Android cannot show its game on a Mac yet." : info.game == nil ? "Start one here or on the device, then play it on this Mac." : info.streamable ? "Picture, sound and your keyboard, mouse or controller are on this Mac." : "The game is still starting.").foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    if info.game != nil { Button { Play.show() } label: { Label("Play on this Mac", systemImage: "play.fill").padding(.horizontal, 6) }.glassButton(prominent: true).controlSize(.large).disabled(!info.streamable) }
                    Text("\(info.model) · \(Words.size(info.free)) free").font(.callout).foregroundStyle(.secondary)
                }.padding(.top, 6)
            } else {
                Text(session.paired?.name ?? "").font(.subheadline).foregroundStyle(.secondary)
                Text("Open Crystall on your device").font(.largeTitle.bold())
                Text(session.problem ?? "Both have to be in the same Wi-Fi, and the device has to be unlocked with Crystall on the screen. On Android, “My PC” on Crystall's start page has to be on. It connects by itself.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: 460, alignment: .leading)
        .padding(.horizontal, 26).padding(.vertical, 22)
        .glass(in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private struct Entry: Identifiable {
        var id: String, name: String, more: String, version: String?, game: String?, steam: String?
        init(_ g: Game) { (id, name, more, version, game, steam) = ("g" + g.id, g.title, "Steam version", nil, g.id, g.steam) }
        init(_ i: Instance) { (id, name, more, version, game, steam) = ("i" + i.key, i.name, i.version, i.key, nil, nil) }
    }

    private func part(_ title: String, _ all: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                ForEach(all) { one in tile(one) }
            }
        }
    }

    private func tile(_ one: Entry) -> some View {
        Row(title: one.name, more: one.more) {
            PadPicture(version: one.version ?? "", kind: "icon", file: "", symbol: one.game == nil ? "cube" : "gamecontroller").icon()
        } buttons: {
            if let steam = one.steam, !steam.isEmpty, steam.allSatisfy({ $0.isASCII && $0.isNumber }) {
                Menu { Button("Play without the device") { alone(one.name, steam) } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More for \(one.name)")
            }
            Button("Start") { start(one) }.glassButton().disabled(session.info?.game != nil).accessibilityLabel("Start \(one.name)")
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func start(_ one: Entry) {
        let size = session.settings.gamePixels
        Task {
            if await session.attempt({ pad in if let game = one.game { try await pad.play(game: game, width: size.width, height: size.height) } else { try await pad.play(one.version ?? "") } }) { session.say("\(one.name) is starting on your device." + (session.info?.android == true ? " It connects again when you are back in Crystall." : "")) }
            session.refresh()
        }
    }
    // Steam on the Mac says itself if a game is only for Windows
    private func alone(_ name: String, _ steam: String) {
        guard let url = URL(string: "steam://rungameid/\(steam)"), NSWorkspace.shared.urlForApplication(toOpen: url) != nil else { session.say("Steam is not installed on this Mac."); return }
        NSWorkspace.shared.open(url)
        session.say("Steam opens \(name). Close it on the device first, so the newest save is in the Steam Cloud. Not every game runs on a Mac.")
    }
}

extension View {
    @ViewBuilder func toolbarTitleHidden() -> some View { if #available(macOS 15, *) { toolbar(removing: .title).toolbarBackgroundVisibility(.hidden, for: .windowToolbar) } else { self } }
}

struct PairPanel: View {
    @ObservedObject private var session = Session.shared
    @StateObject private var finder = Finder()
    @State private var code: String?
    @State private var address = ""
    @State private var problem: String?
    @State private var busy = false
    @State private var stop = Stopper()
    var done: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let code {
                Text("Type this code on your device").font(.title2.bold())
                Text(code.count == 6 ? "\(code.prefix(3)) \(code.suffix(3))" : code).font(.system(size: 54, weight: .semibold, design: .rounded).monospacedDigit()).kerning(3).textSelection(.enabled)
                Text("The device asks for it once. After that both find each other by themselves.").foregroundStyle(.secondary)
                Button("Cancel") { stop.stop() }.glassButton()
            } else {
                Text("Connect your device").font(.title.bold())
                Text("Open Crystall on your iPhone, iPad or Android device. Both have to be in the same Wi-Fi. On Android, switch on “My PC” on Crystall's start page first.").foregroundStyle(.secondary)
                if finder.found.isEmpty {
                    HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Looking for devices…").foregroundStyle(.secondary) }.padding(.vertical, 8)
                }
                ForEach(finder.found) { one in
                    HStack(spacing: 12) {
                        Image(systemName: Words.symbol(one.name)).font(.title2)
                        VStack(alignment: .leading) { Text(one.name).font(.headline); Text(one.address).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Connect") { pair(one.name, one.address, one.port) }.glassButton(prominent: true).disabled(busy)
                    }
                }
                HStack {
                    TextField("Or its address, for example 192.168.1.20", text: $address).textFieldStyle(.roundedBorder).onSubmit(byAddress)
                    Button("Connect", action: byAddress).glassButton().disabled(busy || address.isEmpty)
                }
                if let problem { Text(problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .frame(maxWidth: 440, alignment: .leading)
        .padding(28)
        .glass(in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .onAppear { finder.start() }
        .onDisappear { finder.stop(); stop.stop() }
        .task {
            // For the pictures that are made of the app while it is built
            guard let test = ProcessInfo.processInfo.environment["CRYSTALL_PAIR"] else { return }
            address = test
            try? await Task.sleep(for: .seconds(4))
            byAddress()
        }
    }

    private func byAddress() {
        let parts = address.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard let first = parts.first else { return }
        pair("Device", String(first), parts.count > 1 ? UInt16(parts[1]) ?? 51515 : 51515)
    }

    private func pair(_ name: String, _ address: String, _ port: UInt16) {
        guard !busy else { return }
        (busy, problem, stop) = (true, nil, Stopper())
        let me = session.settings.me
        Task {
            do {
                let key = try await Pad.pair(address: address, port: port, me: me, stop: stop) { text in Task { @MainActor in withAnimation(.smooth) { code = text } } }
                session.add(PairedPad(id: key.peer, name: name, address: address, port: port, key: key.key))
                done()
            } catch { if error as? PadError != .stopped { problem = error.localizedDescription } }
            withAnimation(.smooth) { code = nil }
            busy = false
        }
    }
}

// ---- Worlds

struct WorldsPage: View {
    @ObservedObject private var session = Session.shared
    @State private var worlds: [World]?
    @State private var over = false

    var body: some View {
        Group {
            if let version = session.version, session.info != nil {
                List {
                    if let worlds {
                        ForEach(worlds) { world in row(version, world) }
                    }
                }
                .listStyle(.inset)
                .overlay {
                    if worlds == nil { ProgressView() }
                    else if worlds!.isEmpty { ContentUnavailableView("No worlds yet", systemImage: "globe.europe.africa", description: Text("Drop a world here, as a zip or its folder, to send it to your device.")) }
                    if over { dropHint("Drop to send it to \(version.name)") }
                }
                .dropDestination(for: URL.self) { urls, _ in Task { await add(version, urls) }; return true } isTargeted: { over = $0 }
                .task(id: "\(version.key)|\(session.info?.game ?? "")") { worlds = nil; await load(version) }
            } else { Missing(what: "Your worlds") }
        }
        .navigationTitle("Worlds")
        .toolbar {
            if let version = session.version, session.info != nil {
                ToolbarItem { VersionPicker() }
                ToolbarItemGroup {
                    Button("Add a world", systemImage: "plus") { Task { await add(version, Ask.files("Choose a world: its zip or its folder", folders: true, types: ["zip"])) } }.help("Add a world")
                    Button("Back up all", systemImage: "externaldrive.badge.plus") { Task { await backUp(version, worlds ?? []) } }.help("Back up all worlds").disabled(worlds?.isEmpty != false)
                    Button("Show backups", systemImage: "folder") { open(folder: session.settings.backups) }.help("Show the backups")
                }
            }
        }
    }

    private func row(_ version: Instance, _ world: World) -> some View {
        Row(title: world.name.isEmpty ? world.folder : world.name, more: "\(Words.when(world.date)) · \(Words.size(world.size))") {
            PadPicture(version: version.key, kind: "world", file: world.folder, symbol: "globe.europe.africa").icon()
        } buttons: {
            Button("Back up") { Task { await backUp(version, [world]) } }.glassButton()
            Button("Play") { play(version, world) }.glassButton(prominent: true).disabled(session.info?.game != nil)
            Menu { Button("Save as…") { saveAs(version, world) } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More for \(world.name)")
        }
    }

    private func load(_ version: Instance) async { await session.attempt { let all = try await $0.worlds(version.key); if session.version == version { worlds = all } } }

    private func play(_ version: Instance, _ world: World) {
        Task { if await session.attempt({ try await $0.play(version.key, world: world.folder) }) { session.say("\(world.name) is starting on your device.") }; session.refresh() }
    }
    private func backUp(_ version: Instance, _ all: [World]) async {
        let folder = URL(fileURLWithPath: session.settings.backups).appendingPathComponent(Files.safe(version.name))
        if await Work.shared.run("Backing up", { pad, stop, moved in
            for world in all {
                Work.shared.now("Backing up \(world.name)")
                try await pad.get(version.key, "world", world.folder, size: world.size, to: folder.appendingPathComponent("\(Files.safe(world.folder)) \(Words.stamp).zip"), stop: stop, progress: moved)
            }
        }) { session.say(all.count == 1 ? "\(all[0].name) is backed up." : "\(Words.many(all.count, "world")) backed up.") }
    }
    private func saveAs(_ version: Instance, _ world: World) {
        guard let to = Ask.save(Files.safe(world.folder) + ".zip") else { return }
        Task { if await Work.shared.run("Saving \(world.name)", { try await $0.get(version.key, "world", world.folder, size: world.size, to: to, stop: $1, progress: $2) }) { session.say("\(world.name) is saved.") } }
    }
    private func add(_ version: Instance, _ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        if await Work.shared.run("Sending", { pad, stop, moved in
            for url in urls { Work.shared.now("Sending \(url.lastPathComponent)"); _ = try await pad.put(version.key, "world", url, stop: stop, progress: moved) }
        }) { session.say(urls.count == 1 ? "The world is on your device." : "The worlds are on your device.") }
        await load(version)
        await session.reload()
    }
}

@MainActor func open(folder: String) {
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    NSWorkspace.shared.open(URL(fileURLWithPath: folder))
}
@MainActor func dropHint(_ text: String) -> some View {
    Label(text, systemImage: "arrow.down.doc").font(.title3.weight(.medium)).padding(28).glass(in: RoundedRectangle(cornerRadius: 26, style: .continuous)).allowsHitTesting(false)
}

// ---- Mods

enum Kind: String, CaseIterable, Identifiable {
    case mods, resourcepacks, shaderpacks
    var id: String { rawValue }
    var title: String { self == .mods ? "Mods" : self == .resourcepacks ? "Resource packs" : "Shader packs" }
    var symbol: String { self == .mods ? "shippingbox" : self == .resourcepacks ? "paintpalette" : "sun.max" }
    var ends: [String] { self == .mods ? ["jar"] : ["zip"] }
}

struct ModsPage: View {
    @ObservedObject private var session = Session.shared
    @State private var kind = Kind.mods
    @State private var all: [AddOn]?
    @State private var removing: AddOn?
    @State private var over = false

    var body: some View {
        Group {
            if let version = session.version, session.info != nil {
                List {
                    ForEach(all ?? []) { one in row(version, one) }
                }
                .listStyle(.inset)
                .overlay {
                    if all == nil { ProgressView() }
                    else if all!.isEmpty {
                        ContentUnavailableView { Label("Nothing here yet", systemImage: kind.symbol) } description: { Text("Drop files here to send them to your device, or find some on Modrinth.") } actions: { Button("Get mods") { session.page = .get }.glassButton(prominent: true) }
                    }
                    if over { dropHint("Drop to add it to \(version.name)") }
                }
                .dropDestination(for: URL.self) { urls, _ in Task { await add(version, urls) }; return true } isTargeted: { over = $0 }
                .task(id: version.key + kind.rawValue) { all = nil; await load(version) }
                .confirmationDialog("Remove \(removing?.file ?? "") from the device?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { one in
                    Button("Remove", role: .destructive) { Task { await session.attempt { try await $0.remove(version.key, kind.rawValue, one.file) }; await load(version) } }
                } message: { _ in Text("The file is deleted there.") }
            } else { Missing(what: "Mods, resource packs and shader packs") }
        }
        .navigationTitle("Mods and packs")
        .toolbar {
            if let version = session.version, session.info != nil {
                ToolbarItem { Picker("Kind", selection: $kind) { ForEach(Kind.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented) }
                ToolbarItem { VersionPicker() }
                ToolbarItem { Button("Add files", systemImage: "plus") { Task { await add(version, Ask.files("Choose files for \(version.name)", folders: false, types: kind.ends)) } }.help("Add files") }
            }
        }
    }

    private func row(_ version: Instance, _ one: AddOn) -> some View {
        Row(title: one.file, more: Words.size(one.size)) {
            Image(systemName: kind.symbol).font(.title3).foregroundStyle(one.on ? .primary : .tertiary).frame(width: 34).accessibilityHidden(true)
        } buttons: {
            if kind == .mods { Toggle("Use \(one.file)", isOn: Binding(get: { one.on }, set: { turn(version, one, $0) })).labelsHidden().toggleStyle(.switch) }
            Button("Remove", systemImage: "trash") { removing = one }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Remove from the device").accessibilityLabel("Remove \(one.file)")
        }
    }

    private func load(_ version: Instance) async {
        let kind = kind
        await session.attempt { let now = try await $0.addOns(version.key, kind.rawValue); if session.version == version, self.kind == kind { all = now } }
    }
    private func turn(_ version: Instance, _ one: AddOn, _ on: Bool) {
        if let i = all?.firstIndex(of: one) { all?[i].on = on }
        Task { await session.attempt { try await $0.turn(version.key, one.file, on) }; await load(version) }
    }
    private func add(_ version: Instance, _ urls: [URL]) async {
        let kind = kind, good = urls.filter { kind.ends.contains($0.pathExtension.lowercased()) }
        guard !good.isEmpty else { if !urls.isEmpty { session.say("\(kind.title) are .\(kind.ends[0]) files.") }; return }
        if await Work.shared.run("Sending", { pad, stop, moved in
            for url in good { Work.shared.now("Sending \(url.lastPathComponent)"); _ = try await pad.put(version.key, kind.rawValue, url, stop: stop, progress: moved) }
        }) { session.say(good.count == 1 ? "\(good[0].lastPathComponent) is on your device." : "\(good.count) files are on your device.") }
        await load(version)
        await session.reload()
    }
}

// ---- Get mods

struct GetPage: View {
    @ObservedObject private var session = Session.shared
    @State private var kind = Kind.mods
    @State private var words = ""
    @State private var hits: [Modrinth.Project]?
    @State private var problem: String?
    @State private var sent: Set<String> = []

    var body: some View {
        Group {
            if let version = session.version, session.info != nil {
                let fits = Modrinth.read(version.version)
                List {
                    ForEach(hits ?? []) { one in row(version, one) }
                }
                .listStyle(.inset)
                .overlay {
                    if kind == .mods && fits.loader == nil { ContentUnavailableView("No mod loader", systemImage: "shippingbox", description: Text("\(version.name) has no Fabric, Quilt, Forge or NeoForge, so mods don't load in it. Choose another version at the top, or install Fabric in Crystall on the device.")) }
                    else if let problem { ContentUnavailableView("Modrinth did not answer", systemImage: "wifi.exclamationmark", description: Text(problem)) }
                    else if hits == nil { ProgressView() }
                    else if hits!.isEmpty { ContentUnavailableView.search(text: words) }
                }
                .task(id: "\(version.key)|\(kind.rawValue)|\(words)") { await search(version, fits) }
                .searchable(text: $words, prompt: "Search Modrinth")
            } else { Missing(what: "Mods that fit your versions") }
        }
        .navigationTitle("Get mods")
        .toolbar {
            if session.version != nil, session.info != nil {
                ToolbarItem { Picker("Kind", selection: $kind) { ForEach(Kind.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented) }
                ToolbarItem { VersionPicker() }
            }
        }
    }

    private func row(_ version: Instance, _ one: Modrinth.Project) -> some View {
        Row(title: one.title, more: one.description) {
            AsyncImage(url: one.icon) { $0.resizable().scaledToFill() } placeholder: { ZStack { Rectangle().fill(.quaternary); Image(systemName: kind.symbol).foregroundStyle(.secondary) } }
                .frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous)).accessibilityHidden(true)
        } buttons: {
            Text(one.downloads.formatted(.number.notation(.compactName))).font(.caption).foregroundStyle(.secondary).help("Downloads").accessibilityLabel("\(one.downloads) downloads")
            if sent.contains(one.id + version.key) { Label("Sent", systemImage: "checkmark").foregroundStyle(.secondary) }
            else { Button("Send to device") { Task { await send(one, version) } }.glassButton().accessibilityLabel("Send \(one.title) to the device") }
        }
    }

    private func search(_ version: Instance, _ fits: (minecraft: String, loader: String?)) async {
        (hits, problem) = (nil, nil)
        guard kind != .mods || fits.loader != nil else { hits = []; return }
        if !words.isEmpty { try? await Task.sleep(for: .seconds(0.35)) }
        guard !Task.isCancelled else { return }
        do { let found = try await Modrinth.search(words, kind.rawValue, version.version); if !Task.isCancelled { hits = found } }
        catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }

    private func send(_ one: Modrinth.Project, _ version: Instance) async {
        let kind = kind
        var names: [String] = []
        if await Work.shared.run("Getting \(one.title)", { pad, stop, moved in
            let there = try await pad.addOns(version.key, kind.rawValue).map(\.file)
            // What it needs goes first: a mod alone would not start
            let picks = Array(try await Modrinth.pick(one, kind.rawValue, version.version, there: there).filter { !there.contains($0.file) }.reversed())
            let room = try Files.temporary()
            defer { try? FileManager.default.removeItem(at: room) }
            for pick in picks {
                Work.shared.now("Sending \(pick.file)")
                let file = room.appendingPathComponent(pick.file)
                try await Web.get(pick.url, to: file, size: pick.size, sha512: pick.sha512) { moved($0 * 0.5) }
                if stop.stopped { throw PadError.stopped }
                _ = try await pad.put(version.key, kind.rawValue, file, stop: stop) { moved(0.5 + $0 * 0.5) }
                names.append(pick.file)
            }
        }) {
            sent.insert(one.id + version.key)
            session.say(names.isEmpty ? "\(one.title) is already in \(version.name)." : names.count == 1 ? "\(one.title) is on your device." : "\(one.title) and \(Words.many(names.count - 1, "file")) it needs are on your device.")
            await session.reload()
        }
    }
}

// ---- Screenshots

struct ShotsPage: View {
    @ObservedObject private var session = Session.shared
    @State private var here = false
    @State private var shots: [Shot]?
    @State private var files: [URL] = []
    @State private var big: Shot?

    var body: some View {
        Group {
            if here { local } else if session.info != nil { pad } else { Missing(what: "Screenshots from your device") }
        }
        .navigationTitle("Screenshots")
        .toolbar {
            ToolbarItem { Picker("Where", selection: $here) { Text("On the device").tag(false); Text("On this Mac").tag(true) }.pickerStyle(.segmented) }
            ToolbarItem { Button("Show the folder", systemImage: "folder") { open(folder: session.settings.pictures) }.help("Show the folder with saved screenshots") }
        }
        .sheet(item: $big) { one in ShotView(shot: one) { save(one) } }
    }

    private var pad: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16)], spacing: 16) {
                ForEach(shots ?? []) { one in tile(one) }
            }.padding(24)
        }
        .overlay {
            if shots == nil { ProgressView() } else if shots!.isEmpty { ContentUnavailableView("No screenshots yet", systemImage: "photo.on.rectangle", description: Text("Take one in Minecraft on your device and it appears here.")) }
        }
        .task(id: "\(session.paired?.id.base64EncodedString() ?? "")|\(session.info?.game ?? "")") { await session.attempt { shots = try await $0.shots().sorted { $0.date > $1.date } } }
    }

    private func tile(_ one: Shot) -> some View {
        Button { big = one } label: {
            VStack(alignment: .leading, spacing: 6) {
                Color.clear.aspectRatio(16 / 10, contentMode: .fit).overlay { PadPicture(version: one.instance, kind: "shot", file: one.file, symbol: "photo", width: 480) }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(Words.when(one.date)).font(.callout)
                Text("\(session.library?.instances.first { $0.key == one.instance }?.name ?? one.instance) · \(Words.size(one.size))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Save to this Mac") { save(one) } }
        .accessibilityLabel("Screenshot, \(Words.when(one.date))")
    }

    private var local: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16)], spacing: 16) {
                ForEach(files, id: \.self) { url in tile(url) }
            }.padding(24)
        }
        .overlay { if files.isEmpty { ContentUnavailableView("Nothing saved yet", systemImage: "photo.on.rectangle", description: Text("Saved screenshots, clips and recordings appear here.")) } }
        .onAppear { files = saved() }
    }

    /** The newest first */
    private func saved() -> [URL] {
        let key = URLResourceKey.contentModificationDateKey
        var all: [(url: URL, date: Date)] = []
        for folder in Set([session.settings.pictures, session.settings.clips]) {
            let found = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: [key])
            for url in found ?? [] where ["png", "jpg", "mp4"].contains(url.pathExtension.lowercased()) {
                let date = (try? url.resourceValues(forKeys: [key]))?.contentModificationDate
                all.append((url: url, date: date ?? Date.distantPast))
            }
        }
        all.sort { $0.date > $1.date }
        return all.map { $0.url }
    }

    private func tile(_ url: URL) -> some View {
        Button { NSWorkspace.shared.open(url) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Color.clear.aspectRatio(16 / 10, contentMode: .fit).overlay { LocalPicture(url: url) }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(url.deletingPathExtension().lastPathComponent).font(.callout).lineLimit(1).truncationMode(.middle)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    }

    private func save(_ one: Shot) {
        let to = URL(fileURLWithPath: session.settings.pictures).appendingPathComponent(Files.safe(one.file))
        Task { if await Work.shared.run("Saving \(one.file)", { try await $0.get(one.instance, "shot", one.file, size: one.size, to: to, stop: $1, progress: $2) }) { session.say("Saved to \(to.deletingLastPathComponent().lastPathComponent)."); big = nil } }
    }
}

struct ShotView: View {
    var shot: Shot
    var save: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            Color.black
            if let image { Image(nsImage: image).resizable().scaledToFit() } else { ProgressView().controlSize(.large) }
        }
        .frame(width: 900, height: 600)
        .overlay(alignment: .bottom) {
            GlassGroup { HStack(spacing: 10) { Button("Save to this Mac", action: save).glassButton(prominent: true); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).glassButton() } }.controlSize(.large).padding(20)
        }
        .task { image = await Pictures.shared.get(shot.instance, "shot", shot.file, width: 1800) }
    }
}

struct LocalPicture: View {
    var url: URL
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            if url.pathExtension.lowercased() == "mp4" { Image(systemName: "play.fill").font(.title2).padding(14).glass(in: Circle()) }
        }
        .task {
            let ask = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 480, height: 300), scale: 1, representationTypes: .thumbnail)
            image = (try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: ask))?.nsImage
        }
    }
}

// ---- Streaming

struct StreamingPage: View {
    @ObservedObject private var session = Session.shared
    var body: some View {
        Form {
            picture
            sound
            controls
            clips
        }
        .formStyle(.grouped)
        .navigationTitle("Streaming")
    }
    @ViewBuilder private var picture: some View {
        Section("Picture") {
            Picker(selection: $session.settings.height) {
                Text("1200p (sharpest)").tag(1200); Text("1080p").tag(1080); Text("900p").tag(900); Text("720p (weak Wi-Fi)").tag(720); Text("540p").tag(540)
            } label: { Text("Resolution"); Text("Never more than the game draws on the device") }
            Picker("Pictures a second", selection: $session.settings.framerate) { Text("60 fps").tag(60); Text("30 fps (saves the device's battery)").tag(30) }
            slider("Quality", "More looks better and needs better Wi-Fi", $session.settings.megabits, 3...40, 1, "Mbit/s")
            Picker(selection: $session.settings.gameSize) { Text("This screen's shape, fast").tag(1); Text("This screen's resolution").tag(2); Text("As on the device").tag(0) } label: { Text("Size of the game"); Text("For games you start from this Mac. Minecraft Java: while the device is black") }
            Toggle(isOn: $session.settings.dark) { Text("Black screen on the device"); Text("Only this Mac shows the game; the device stays cooler") }
            Toggle(isOn: $session.settings.fullScreen) { Text("Start in full screen"); Text("⌘F switches any time") }
            Toggle("Show speed and delay", isOn: $session.settings.stats)
        }
    }
    @ViewBuilder private var sound: some View {
        Section("Sound") {
            Picker("Play the sound on", selection: $session.settings.sound) { Text("This Mac").tag(0); Text("The device").tag(1); Text("Both").tag(2) }
            slider("Volume", nil, $session.settings.volume, 0...100, 1, "%")
        }
    }
    @ViewBuilder private var controls: some View {
        Section {
            slider("Mouse speed", "While looking around in the game", $session.settings.mouseSpeed, 20...300, 5, "%")
            LabeledContent { Text("Xbox, PlayStation and others").foregroundStyle(.secondary) } label: { Text("Controllers"); Text("Connect up to four to this Mac and they work in the game") }
        } header: { Text("Controls") } footer: { Text("While you play, hold ⌘ to get the mouse back. A click gives it to the game again.") }
    }
    @ViewBuilder private var clips: some View {
        Section("Clips") {
            Picker(selection: $session.settings.keepSeconds) { Text("Off").tag(0); Text("15 seconds").tag(15); Text("30 seconds").tag(30); Text("1 minute").tag(60); Text("2 minutes").tag(120) } label: { Text("Keep what just happened"); Text("⌘E saves it as a clip, even if you were not recording") }
        }
    }
    private func slider(_ title: String, _ more: String?, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double, _ unit: String) -> some View {
        LabeledContent {
            HStack {
                // Without `step:`, which draws a mark for each
                Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = ($0 / step).rounded() * step }), in: range).frame(width: 220).accessibilityLabel(title)
                Text("\(Int(value.wrappedValue)) \(unit)").monospacedDigit().frame(width: 74, alignment: .trailing)
            }
        } label: { Text(title); if let more { Text(more) } }
    }
}

// ---- Settings

struct SettingsPage: View {
    @ObservedObject private var session = Session.shared
    @ObservedObject private var updater = Updater.shared
    @Environment(\.openWindow) private var openWindow
    @State private var pcs: Computers?
    @State private var connecting = false
    @State private var removing: PairedPad?
    @State private var updateText: String?
    @State private var login = Login.on

    var body: some View {
        Form {
            devices
            computers
            thisMac
            folders
            about
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .task(id: session.info?.name) { await load() }
        .sheet(isPresented: $connecting) { VStack(spacing: 14) { PairPanel { connecting = false }; Button("Close") { connecting = false }.keyboardShortcut(.cancelAction) }.padding(24) }
        .confirmationDialog("Remove \(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { one in
            Button("Remove", role: .destructive) { Task { await session.remove(one) } }
        } message: { _ in Text("To connect again you need a new code. Backups and screenshots on this Mac stay.") }
    }

    @ViewBuilder private var devices: some View {
        Section("Your devices") {
            ForEach(session.settings.pads) { one in
                LabeledContent {
                    if one.id != session.paired?.id { Button("Use") { session.choose(one) } }
                    Button("Remove…") { removing = one }
                } label: { Text(one.name); Text(one.id == session.paired?.id ? session.info == nil ? "Not connected" : "Connected" : one.address) }
            }
            Button("Connect another…") { connecting = true }
        }
    }
    @ViewBuilder private var computers: some View {
        if let pcs, session.info != nil {
            Section("Computers paired with \(session.info?.name ?? "the device")") {
                ForEach(pcs.pcs) { one in
                    LabeledContent {
                        if one.blocked { Button("Unblock") { change { try await $0.block(one.id, false) } } }
                        else if !one.me { Button("Remove") { change { try await $0.forget(one.id) } }; Button("Block") { change { try await $0.block(one.id, true) } } }
                    } label: { Text(one.name); Text(one.me ? "This Mac" : one.blocked ? "Blocked" : one.on ? "Connected now" : "Last here \(Words.when(one.seen))") }
                }
                Toggle(isOn: Binding(get: { pcs.day }, set: { on in change { try await $0.day(on) } })) { Text("Pairings last 1 day"); Text("A computer needs a new code after a day. Off: it stays paired until you remove it.") }
            }
        }
    }
    @ViewBuilder private var thisMac: some View {
        Section("On this Mac") {
            Toggle(isOn: Binding(get: { session.settings.dailyBackup }, set: { session.settings.dailyBackup = $0; if $0 { AutoBackup.now() } })) { Text("Back up worlds by itself"); Text("Copies every world you played to this Mac, once a day and while no game runs. The newest 7 copies of each world stay.") }
            Toggle(isOn: $session.settings.stay) { Text("Keep running when I close the window"); Text("Crystall stays in the menu bar, so backups go on.") }
            Toggle(isOn: Binding(get: { login }, set: { Login.on = $0; login = Login.on; if login != $0 { session.say("macOS did not allow this. Move Crystall into Applications first.") } })) { Text("Open at login") }
        }
    }
    @ViewBuilder private var folders: some View {
        Section("Folders") {
            folder("Screenshots", $session.settings.pictures)
            folder("Clips", $session.settings.clips)
            folder("World backups", $session.settings.backups)
        }
    }
    @ViewBuilder private var about: some View {
        Section {
            if let update = updater.ready { UpdateRow(update: update) }
            Toggle("Look for updates every day", isOn: $session.settings.lookForUpdates)
            LabeledContent { Button("Look now") { Task { updateText = await updater.look() } } } label: { Text("Updates"); if let updateText { Text(updateText) } }
            LabeledContent { Button("Open") { openWindow(id: "log") }.disabled(session.info == nil) } label: { Text("Log of the device"); Text("What Crystall and the game wrote down, for when something does not work.") }
        } header: { Text("About") } footer: {
            Text("Crystall for Mac \(Updater.mine). Free software under the GPL 3. The connection to your device is encrypted and stays in your own network. Not affiliated with Mojang, Microsoft, Valve or Apple.").foregroundStyle(.secondary)
        }
    }

    private func load() async { pcs = try? await session.pad?.computers() }
    private func change(_ what: @escaping (Pad) async throws -> Void) { Task { await session.attempt(what); await load() } }
    private func folder(_ title: String, _ path: Binding<String>) -> some View {
        LabeledContent {
            Button("Show") { open(folder: path.wrappedValue) }
            Button("Change…") { if let url = Ask.files("Choose the folder for \(title.lowercased())", folders: true, types: []).first { path.wrappedValue = url.path } }
        } label: { Text(title); Text((path.wrappedValue as NSString).abbreviatingWithTildeInPath) }
    }
}

struct UpdateRow: View {
    var update: Updater.Offer
    @ObservedObject private var updater = Updater.shared
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.down.circle").font(.title2)
            VStack(alignment: .leading) { Text("Crystall \(update.version) is ready").font(.headline); if let part = updater.part { ProgressView(value: part) } else { Text("It closes, updates itself and opens again.").font(.subheadline).foregroundStyle(.secondary) } }
            Spacer()
            Button("Update") { Task { await updater.install() } }.glassButton(prominent: true).disabled(updater.part != nil)
        }.padding(14).background(.quinary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct LogView: View {
    @State private var loaded = false
    @ObservedObject private var session = Session.shared
    @State private var before = false
    @State private var text = ""
    @State private var report: Reports.Form?
    var body: some View {
        ScrollViewReader { reader in
            ScrollView { Text(text).font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14); Color.clear.frame(height: 1).id("end") }
                .task(id: before) { await load(); reader.scrollTo("end", anchor: .bottom) }
        }
        .toolbar {
            ToolbarItem { Picker("Which", selection: $before) { Text("Newest").tag(false); Text("The one before").tag(true) }.pickerStyle(.segmented) }
            ToolbarItem { Button("Report", systemImage: "exclamationmark.bubble") { report = Reports.device(session.info, log: text) }.labelStyle(.titleAndIcon).help("Report how the game runs or that it crashed, with this log").disabled(!loaded) }
            ToolbarItemGroup {
                Button("Load again", systemImage: "arrow.clockwise") { Task { await load() } }
                Button("Copy", systemImage: "doc.on.doc") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
                Button("Save", systemImage: "square.and.arrow.down") { if let to = Ask.save("Crystall log \(Words.stamp).txt") { do { try text.write(to: to, atomically: true, encoding: .utf8) } catch { session.say(error.localizedDescription) } } }
            }
        }
        .sheet(item: $report) { ReportSheet(form: $0) }
    }
    private func load() async { await session.attempt { let now = LogView.clean(try await $0.log(before: before)); loaded = !now.isEmpty; text = now.isEmpty ? "There is no log." : now } }

    /// A log is often shown to others: nothing that opens an account may be in it.
    static func clean(_ text: String) -> String {
        let secret = try! NSRegularExpression(pattern: #"(?i)(accessToken|refreshToken|access_token|refresh_token|authorization|--clientId|--xuid|session ?id)(["']?\s*[:=,]?\s*["']?(?:bearer\s+)?)[A-Za-z0-9._\-]{8,}|eyJ[A-Za-z0-9._\-]{20,}"#)
        return secret.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1$2(removed)")
    }
}

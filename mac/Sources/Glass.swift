import SwiftUI
import UniformTypeIdentifiers

// Apple's Liquid Glass where there is some (macOS 26), its older materials before
extension View {
    @ViewBuilder func glass<S: Shape>(in shape: S) -> some View {
        if #available(macOS 26, *) { glassEffect(.regular, in: shape) } else { background(.regularMaterial, in: shape) }
    }
    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }
    /// A picture goes on under the glass of the sidebar and the toolbar
    @ViewBuilder func underGlass() -> some View { if #available(macOS 26, *) { backgroundExtensionEffect() } else { self } }
}

/// Glass close together flows into one piece.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content
    var body: some View { if #available(macOS 26, *) { GlassEffectContainer(spacing: spacing, content: content) } else { content() } }
}

/// One line: a picture, two texts and buttons.
struct Row<Icon: View, Buttons: View>: View {
    var title: String, more: String
    @ViewBuilder var icon: () -> Icon
    @ViewBuilder var buttons: () -> Buttons
    var body: some View {
        HStack(spacing: 14) {
            icon()
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1).truncationMode(.middle)
                if !more.isEmpty { Text(more).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer(minLength: 12)
            buttons()
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }
}

/// A picture from the iPad; the symbol until it is there.
struct PadPicture: View {
    var version: String, kind: String, file: String, symbol: String, width = 128
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image { Image(nsImage: image).resizable().interpolation(image.size.width < 100 ? .none : .high).scaledToFill() }
            else { Image(systemName: symbol).font(.title2).foregroundStyle(.secondary) }
        }
        .task(id: "\(version)|\(kind)|\(file)") { image = await Pictures.shared.get(version, kind, file, width: width) }
    }
}
extension PadPicture {
    func icon() -> some View { frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous)).accessibilityHidden(true) }
}

/// Which version of Minecraft a page is about.
struct VersionPicker: View {
    @ObservedObject var session = Session.shared
    var body: some View {
        if let all = session.library?.instances, !all.isEmpty {
            Picker("Version", selection: Binding(get: { session.version?.key ?? "" }, set: { session.chosen = $0 })) {
                ForEach(all) { Text($0.name).tag($0.key) }
            }.pickerStyle(.menu).fixedSize()
        }
    }
}
extension Session {
    /// Until one is chosen: the one with the most in it
    var version: Instance? { library.flatMap { l in l.instances.first { $0.key == chosen } ?? l.instances.max { $0.worlds + $0.mods < $1.worlds + $1.mods } } }
}

/// Shown while the iPad is not there.
struct Missing: View {
    @ObservedObject var session = Session.shared
    var what: String
    var body: some View {
        ContentUnavailableView {
            Label(session.paired == nil ? "No device yet" : "Open Crystall on your device", systemImage: "wifi.exclamationmark")
        } description: {
            Text(session.problem ?? (session.paired == nil ? "\(what) appear here when your device is connected." : "Both have to be in the same Wi-Fi, and the device has to be unlocked with Crystall on the screen. On Android, “My PC” on Crystall's start page has to be on. It connects by itself."))
        } actions: {
            if session.paired == nil { Button("Connect a device") { session.page = .home }.glassButton(prominent: true) }
        }
    }
}

/// The one long thing that goes on: a copy, a download.
@MainActor final class Work: ObservableObject {
    static let shared = Work()
    @Published private(set) var title: String?
    @Published private(set) var part = 0.0
    private var stopper = Stopper(), last = Date.distantPast

    typealias Moved = @Sendable (Double) -> Void
    /// Says what went wrong by itself; true: everything worked.
    @discardableResult func run(_ title: String, _ job: (Pad, Stopper, @escaping Moved) async throws -> Void) async -> Bool {
        guard self.title == nil else { Session.shared.say("Something is still being copied. Wait for it or stop it."); return false }
        withAnimation(.snappy) { self.title = title }
        part = 0
        let stop = Stopper()
        stopper = stop
        defer { withAnimation(.snappy) { self.title = nil } }
        return await Session.shared.attempt { pad in
            try await job(pad, stop) { value in Task { @MainActor in if stop === self.stopper { self.part = value } } }
        }
    }
    func now(_ title: String) { self.title = title; part = 0 }
    func stop() { stopper.stop() }
}

enum Ask {
    @MainActor static func files(_ title: String, folders: Bool, types: [String]) -> [URL] {
        let panel = NSOpenPanel()
        panel.message = title
        panel.canChooseDirectories = folders
        panel.canChooseFiles = !types.isEmpty
        panel.allowsMultipleSelection = !types.isEmpty
        panel.allowedContentTypes = types.compactMap { UTType(filenameExtension: $0) }
        return panel.runModal() == .OK ? panel.urls : []
    }
    @MainActor static func save(_ name: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}

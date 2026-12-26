import AppKit
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case home, worlds, mods, get, shots, streaming, metal, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: "Home"
        case .worlds: "Worlds"
        case .mods: "Mods and packs"
        case .get: "Get mods"
        case .shots: "Screenshots"
        case .streaming: "Streaming"
        case .metal: "Metal for Minecraft"
        case .settings: "Settings"
        }
    }
    var symbol: String {
        switch self {
        case .home: "house"
        case .worlds: "globe.europe.africa"
        case .mods: "shippingbox"
        case .get: "square.and.arrow.down"
        case .shots: "photo.on.rectangle"
        case .streaming: "play.display"
        case .metal: "cube"
        case .settings: "gearshape"
        }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Updater.shared.follow()
        MainActor.assumeIsolated {
            if ProcessInfo.processInfo.environment["CRYSTALL_PAGE"] == nil { Reports.shared.look(); Task { await Reports.shared.lookForFixes() } }
            else if ProcessInfo.processInfo.environment["CRYSTALL_REPORT"] != nil { Reports.shared.aboutThisApp(crashed: true) }
        }
        // For the pictures that are made of the app while it is built
        if ProcessInfo.processInfo.environment["CRYSTALL_PAGE"] != nil { NSApp.activate(ignoringOtherApps: true) }
        if ProcessInfo.processInfo.environment["CRYSTALL_PAGE"] == "play" {
            Task { @MainActor in
                while Session.shared.info == nil { try? await Task.sleep(for: .seconds(0.3)) }
                Play.show()
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { MainActor.assumeIsolated { !Session.shared.settings.stay } }
}

#if !TEST
@main struct CrystallApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @ObservedObject private var session = Session.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Crystall", id: "main") { MainView().frame(minWidth: 760, minHeight: 500).tint(.crystall) }
            .defaultSize(width: 1080, height: 740)
            .commands {
                CommandGroup(replacing: .newItem) {}
                CommandGroup(after: .appInfo) { Button("Check for Updates…") { session.page = .settings; Task { session.say(await Updater.shared.look()) } } }
                CommandGroup(replacing: .help) { Button("Report a Problem…") { openWindow(id: "main"); Reports.shared.aboutThisApp(crashed: false) } }
                CommandGroup(after: .sidebar) {
                    ForEach(Array(Page.allCases.enumerated()), id: \.element) { i, page in
                        Button(page.title) { session.page = page }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                    }
                    Divider()
                }
            }
        Window("Log of the device", id: "log") { LogView().tint(.crystall) }.defaultSize(width: 860, height: 560)
        MenuBarExtra("Crystall", systemImage: "cube.transparent", isInserted: Binding(get: { session.settings.stay }, set: { if session.settings.stay != $0 { session.settings.stay = $0 } })) { // SwiftUI sets it while it draws: said again each time, it would draw for ever
            Text(session.info.map { $0.game.map { "Running: \($0)" } ?? "\($0.name) is connected" } ?? "No device connected")
            Divider()
            Button("Open Crystall") { openWindow(id: "main"); NSApp.activate() }
            Button("Play on this Mac") { Play.show(); NSApp.activate() }.disabled(session.info?.streamable != true)
            Divider()
            Button("Quit Crystall") { NSApp.terminate(nil) }
        }
    }
}
#endif

extension Color { static let crystall = Color(red: 0.55, green: 0.29, blue: 0.80) }

struct MainView: View {
    @ObservedObject private var session = Session.shared
    @ObservedObject private var work = Work.shared
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var reports = Reports.shared

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { session.page }, set: { if let page = $0, page != session.page { session.page = page } })) {
                ForEach(Page.allCases) { page in Label(page.title, systemImage: page.symbol).tag(page) }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 280)
            .safeAreaInset(edge: .bottom) { device }
        } detail: {
            Group {
                switch session.page {
                case .home: HomePage()
                case .worlds: WorldsPage()
                case .mods: ModsPage()
                case .get: GetPage()
                case .shots: ShotsPage()
                case .streaming: StreamingPage()
                case .metal: MetalPage()
                case .settings: SettingsPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) { bottom }
        }
        .sheet(item: $reports.form) { ReportSheet(form: $0) }
        .alert("Crystall closed by itself", isPresented: $reports.asks) {
            Button("Report") { reports.aboutThisApp(crashed: true) }.keyboardShortcut(.defaultAction)
            Button("Not Now", role: .cancel) {}
        } message: { Text("Would you like to report it? You can look at the log before it is sent. It helps to fix it.") }
        .alert("What you reported is fixed", isPresented: $reports.asksAgain, presenting: reports.fixed) { _ in
            Button("It Works") { reports.answer(works: true) }.keyboardShortcut(.defaultAction)
            Button("Still Not") { reports.answer(works: false) }
            Button("Later", role: .cancel) {}
        } message: { Text($0.text) }
    }

    @ViewBuilder private var device: some View {
        if let one = session.paired {
            HStack(spacing: 10) {
                Image(systemName: Words.symbol(one.name)).font(.title3).foregroundStyle(session.info == nil ? .secondary : .primary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(one.name).font(.callout.weight(.medium)).lineLimit(1)
                    Text(session.info.map { "\(Int($0.battery)) %\($0.charging ? ", charging" : "")" } ?? "Not connected").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).padding(.bottom, 14).accessibilityElement(children: .combine)
        }
    }

    private var bottom: some View {
        GlassGroup(spacing: 10) {
            VStack(spacing: 10) {
                if let title = work.title {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(title).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                            ProgressView(value: work.part).accessibilityLabel(title)
                        }.frame(width: 320)
                        Button("Stop") { work.stop() }
                    }.padding(.horizontal, 20).padding(.vertical, 12).glass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                if let note = session.note { Text(note).multilineTextAlignment(.center).frame(maxWidth: 520).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 20).padding(.vertical, 11).glass(in: RoundedRectangle(cornerRadius: 22, style: .continuous)) }
            }
        }.padding(20)
    }
}

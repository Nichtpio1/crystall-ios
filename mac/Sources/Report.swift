import SwiftUI
import WebKit

/// Reports: how a version runs on the device, with its log, and what is wrong with this app. The form is the one of Crystall itself
/// (Natives/resources/report.html and report.js); it takes private things out of the log and shows it before anything is sent.
@MainActor final class Reports: ObservableObject {
    struct Form: Identifiable {
        let id: UUID
        let json: String
        let log: String
        init(json: String, log: String) { id = UUID(); self.json = json; self.log = log }
    }
    static let shared = Reports()
    @Published var form: Form?
    @Published var asks = false
    @Published var fixed: Fixed?
    @Published var asksAgain = false
    private var crash: URL?
    private static let seen = "crashSeen"

    /// macOS writes a file about every crash. Nothing is there when the player closed the app, by force too.
    nonisolated static func newest(in folder: URL, since: Date) -> URL? {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return all.filter { $0.lastPathComponent.range(of: #"^Crystall[-_]\d.*\.(ips|crash)$"#, options: .regularExpression) != nil && date($0) > since }.max { date($0) < date($1) }
    }

    /// Did the app crash the last time?
    func look() {
        let last = Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: Reports.seen)), now = Date()
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Reports.seen)
        crash = Reports.newest(in: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports"), since: max(last, now.addingTimeInterval(-2 * 86400)))
        asks = crash != nil
    }

    // MARK: The reports sent from here

    /// The server gives every report a ticket, so that only this Mac can ask what became of it.
    private struct News: Decodable {
        struct One: Decodable { let id: Int, state: String, problem: String?, platform: String?, game: String?, fixed: String? }
        let reports: [One]
    }
    struct Fixed { let id: Int, ticket: String, text: String }
    private static let sent = "reportsSent"
    private static var all: [[Any]] {
        get { UserDefaults.standard.array(forKey: sent) as? [[Any]] ?? [] }
        set { UserDefaults.standard.set(Array(newValue.suffix(20)), forKey: sent) }
    }
    static func keep(_ one: [Any]) { if one.count == 2, one[0] is Int, one[1] is String { all.append(one) } }

    private func call(_ path: String, _ what: [String: Any]) async throws -> Data {
        struct Place: Decodable { let api: URL }
        let place = try await Web.json(Place.self, URL(string: "https://nichtpio1.github.io/crystall-ios/server.json")!).api
        guard place.scheme == "https", place.host?.hasSuffix(".workers.dev") == true else { throw PadError.said("The server for reports does not answer.") }
        var ask = URLRequest(url: place.appendingPathComponent("api/" + path))
        ask.httpMethod = "POST"
        ask.httpBody = try JSONSerialization.data(withJSONObject: what)
        let (data, answer) = try await Web.session.data(for: ask)
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw PadError.said("The server for reports does not answer.") }
        return data
    }

    /// Is something fixed that was reported from here? Then the player is asked whether it works now.
    func lookForFixes() async {
        let mine = Reports.all
        guard !mine.isEmpty, let data = try? await call("mine", ["reports": mine]), let news = try? JSONDecoder().decode(News.self, from: data) else { return }
        Reports.all.removeAll { one in news.reports.contains { $0.id == one[0] as? Int && ["done", "gone"].contains($0.state) } }
        let names = ["crash": "It crashes", "freeze": "It freezes", "picture": "The picture is wrong", "controls": "Controls", "sound": "Sound", "slow": "Too slow"]
        for one in news.reports where one.state == "fixed" {
            // Fixed in a version that is not here yet
            if let version = one.fixed, one.platform == "mac", Updater.newer(version, than: Updater.mine) { continue }
            guard let ticket = mine.first(where: { $0[0] as? Int == one.id })?[1] as? String else { continue }
            let game = one.game == "Crystall" ? "Crystall" : (one.game?.first?.isNumber == true ? "Minecraft " : "") + (one.game ?? "")
            fixed = Fixed(id: one.id, ticket: ticket, text: "You wrote about \(game): “\(names[one.problem ?? ""] ?? "Something else")”. That is fixed in Crystall \(one.fixed ?? ""). Please try it again. Does it work now?")
            asksAgain = !asks
            return
        }
    }

    func answer(works: Bool) {
        guard let one = fixed else { return }
        fixed = nil
        Task {
            guard (try? await call("again", ["id": one.id, "ticket": one.ticket, "works": works])) != nil else { return }
            if works { Reports.all.removeAll { $0[0] as? Int == one.id } }
        }
    }

    /// About this app; with the crash it just had, or without one
    func aboutThisApp(crashed: Bool) {
        let log = crashed ? crash.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" : ""
        let system = ProcessInfo.processInfo.operatingSystemVersion
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: size + 1)
        sysctlbyname("hw.model", &model, &size, nil, 0)
        open(["platform": "mac", "device": String(cString: model), "os": "macOS \(system.majorVersion).\(system.minorVersion)", "app": Updater.mine, "game": "Crystall", "crashed": crashed, "log": log], log)
    }

    /// About a game on the device whose log is open
    nonisolated static func device(_ info: PadInfo?, log: String) -> Form? { make(what(info, log), log) }

    nonisolated static func what(_ info: PadInfo?, _ log: String) -> [String: Any] {
        var ask: [String: Any] = ["log": log, "gameLog": log, "device": info?.model ?? "", "os": "log from Crystall for Mac"]
        if let info {
            ask["platform"] = info.android ? "android" : info.model.lowercased().contains("iphone") ? "iphone" : "ipad"
            // "1.0b119", when the device says it that way
            if info.version.range(of: #"^\d{1,3}(\.\d{1,4}){1,3}(b\d{1,4})?$"#, options: .regularExpression) != nil { ask["app"] = info.version }
        }
        // The version the game itself names in its log
        if let at = log.range(of: #"(?:Loading Minecraft |--version,? )[^\s,]+"#, options: .regularExpression) { ask["version"] = String(log[at].split(separator: " ").last!) }
        return ask
    }

    private func open(_ ask: [String: Any], _ log: String) { form = Reports.make(ask, log) }
    nonisolated private static func make(_ ask: [String: Any], _ log: String) -> Form? {
        (try? JSONSerialization.data(withJSONObject: ask)).map { Form(json: String(decoding: $0, as: UTF8.self), log: log) }
    }
}

struct ReportSheet: View {
    let form: Reports.Form
    @Environment(\.dismiss) private var dismiss
    var body: some View { ReportPage(form: form) { dismiss() }.frame(minWidth: 620, idealWidth: 760, minHeight: 480, idealHeight: 680) }
}

private struct ReportPage: NSViewRepresentable {
    let form: Reports.Form, close: () -> Void
    final class Handler: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var page: ReportPage
        init(_ page: ReportPage) { self.page = page }
        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) { web.evaluateJavaScript("start(\(page.form.json));") }
        func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy { action.request.url?.isFileURL == true ? .allow : .cancel }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let one = (message.body as? [String: Any])?["keep"] as? [Any] { Reports.keep(one) }
            else if message.body as? String == "close" { page.close() }
            else if let to = Ask.save("Crystall log \(Words.stamp).txt") { try? page.form.log.write(to: to, atomically: true, encoding: .utf8) }
        }
    }
    func makeCoordinator() -> Handler { Handler(self) }
    func makeNSView(context: Context) -> WKWebView {
        let how = WKWebViewConfiguration()
        how.websiteDataStore = .nonPersistent()
        how.userContentController.add(context.coordinator, name: "report")
        let web = WKWebView(frame: .zero, configuration: how)
        web.navigationDelegate = context.coordinator
        if let page = Bundle.main.url(forResource: "report", withExtension: "html") { web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent()) }
        return web
    }
    func updateNSView(_ web: WKWebView, context: Context) { context.coordinator.page = self }
    static func dismantleNSView(_ web: WKWebView, coordinator: Handler) { web.configuration.userContentController.removeAllScriptMessageHandlers() }
}

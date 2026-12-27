// CrystallAccount: turns on Apple's "Increased Memory Limit" capability for Crystall's App ID,
// so the next time SideStore refreshes Crystall its profile allows Crystall to use more RAM.
//
// Signing in to Apple uses SideSign (https://github.com/SideStore/SideSign, AGPL-3.0) with
// anisette data from a remote anisette server, like SideStore does. Crystall never stores the
// Apple ID password: only the e-mail address and the anisette identity (so Apple keeps seeing
// the same "device") go to the keychain.
//
// An account exported from SideStore (Settings > Export Account, a .sideconf file) can be read:
// its anisette identity is reused, so Apple sees the same device SideStore uses.
//
// Crystall loads this framework only when asked, and talks to it through CrystallAccountBridge.

import Foundation
import CommonCrypto
import CryptoKit
import Security
import SideSign
import AnisetteKit

// MARK: - Keychain

private enum AccountStore {
    static let service = "com.crystall.appleid"

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ key: String, _ value: String?) {
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(match as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var add = match
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess {
            NSLog("[CrystallAccount] keychain: could not save %@ (%d)", key, status)
        }
    }

    static let email = "email"
    static let anisetteIdentifier = "anisetteIdentifier"
    static let anisetteAdiBlob = "anisetteAdiBlob"
    static let anisetteClient = "anisetteClient"
}

// MARK: - SideStore account files

private enum SideStoreAccountFile {
    // SideStore's .sideconf: [16 byte salt][AES-GCM combined: 12 byte nonce, ciphertext, 16 byte tag],
    // key = PBKDF2-HMAC-SHA256(file password, salt, 10000 rounds, 32 bytes).
    // Older SideStore versions exported plain JSON.

    static func jsonObject(_ data: Data) -> [String: Any]? {
        var bytes = data
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        return (try? JSONSerialization.jsonObject(with: Data(bytes))) as? [String: Any]
    }

    static func key(password: String, salt: Data) -> SymmetricKey? {
        let passwordBytes = Array(password.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { saltBuffer -> Int32 in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                 passwordBytes.map { Int8(bitPattern: $0) }, passwordBytes.count,
                                 saltBuffer.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 10_000,
                                 &derived, 32)
        }
        return status == Int32(kCCSuccess) ? SymmetricKey(data: Data(derived)) : nil
    }

    enum Result {
        case account([String: Any])
        case needsPassword
        case failed(String)
    }

    static func read(_ data: Data, filePassword: String?) -> Result {
        if let json = jsonObject(data) { return .account(json) }
        guard let filePassword, !filePassword.isEmpty else { return .needsPassword }
        guard data.count >= 16 + 28 else { return .failed("notAccountFile") }
        let salt = data.prefix(16)
        guard let symmetricKey = key(password: filePassword, salt: Data(salt)) else { return .failed("wrongPassword") }
        do {
            let box = try AES.GCM.SealedBox(combined: Data(data.dropFirst(16)))
            let plain = try AES.GCM.open(box, using: symmetricKey)
            guard let json = jsonObject(plain) else { return .failed("notAccountFile") }
            return .account(json)
        } catch {
            return .failed("wrongPassword")
        }
    }

    static func string(_ json: [String: Any], _ keys: [String]) -> String? {
        for key in keys {
            if let value = json[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }
}

// MARK: - Helpers

private func uuid(fromAnisetteIdentifier text: String) -> UUID? {
    if let id = UUID(uuidString: text) { return id }
    guard let data = Data(base64Encoded: text), data.count == 16 else { return nil }
    let b = [UInt8](data)
    return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                       b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
}

private func anisetteIdentifierText(_ id: UUID) -> String {
    withUnsafeBytes(of: id.uuid) { Data($0).base64EncodedString() }
}

private func describe(_ error: Error) -> String {
    if let localized = (error as? LocalizedError)?.errorDescription, !localized.isEmpty {
        if let reason = (error as? LocalizedError)?.failureReason, !reason.isEmpty {
            return "\(localized)\n\(reason)"
        }
        return localized
    }
    let text = "\(error)"
    return text.isEmpty ? (error as NSError).localizedDescription : text
}

private struct Failure: Error, LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

// Crystall's blocks, kept in one object so the async code can carry them around
private final class Callbacks: @unchecked Sendable {
    let log: (String) -> Void
    let askCode: (String, @escaping (String?) -> Void) -> Void
    let pickTeam: ([String], @escaping (Int) -> Void) -> Void
    let pickAppID: ([String], @escaping (Int) -> Void) -> Void

    init(log: @escaping (String) -> Void,
         askCode: @escaping (String, @escaping (String?) -> Void) -> Void,
         pickTeam: @escaping ([String], @escaping (Int) -> Void) -> Void,
         pickAppID: @escaping ([String], @escaping (Int) -> Void) -> Void) {
        self.log = log
        self.askCode = askCode
        self.pickTeam = pickTeam
        self.pickAppID = pickAppID
    }

    func stage(_ name: String) {
        DispatchQueue.main.async { self.log(name) }
    }

    func code(_ prompt: String) async -> String? {
        await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let once = Once()
            DispatchQueue.main.async {
                self.askCode(prompt) { answer in
                    if once.take() { continuation.resume(returning: answer) }
                }
            }
        }
    }

    func pick(_ list: [String], team: Bool) async -> Int {
        await withCheckedContinuation { (continuation: CheckedContinuation<Int, Never>) in
            let once = Once()
            DispatchQueue.main.async {
                let reply: (Int) -> Void = { index in
                    if once.take() { continuation.resume(returning: index) }
                }
                if team { self.pickTeam(list, reply) } else { self.pickAppID(list, reply) }
            }
        }
    }
}

// Gives up waiting after `seconds` (a dead anisette server can keep a connection open for long)
private func withTimeout<T>(_ seconds: Double, _ operation: @escaping () async throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
        let once = Once()
        let work = Task {
            do {
                let value = try await operation()
                if once.take() { continuation.resume(returning: value) }
            } catch {
                if once.take() { continuation.resume(throwing: error) }
            }
        }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if once.take() {
                work.cancel()
                continuation.resume(throwing: Failure(text: "no answer in \(Int(seconds)) seconds"))
            }
        }
    }
}

private final class Once: @unchecked Sendable {
    private var used = false
    private let lock = NSLock()
    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}

// MARK: - Bridge

@objc(CrystallAccountBridge)
public final class CrystallAccountBridge: NSObject {

    static let xcodeVersion = "26.0"
    // How the sign-in introduces itself, the same with every anisette server. Not taken from the server any
    // more: since November 2026 Apple answers 503 when the system is called "macOS", and refuses the old
    // 10.12.6 most servers still send (-22410). See SideStore issue 1745.
    static let clientInfo = "<MacBookPro13,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"
    static let userAgent = "akd/1.0 CFNetwork/811.5.4 Darwin/16.7.0"

    @objc(savedEmail)
    public static func savedEmail() -> String? {
        AccountStore.get(AccountStore.email)
    }

    @objc(hasSavedAccount)
    public static func hasSavedAccount() -> Bool {
        AccountStore.get(AccountStore.email) != nil || AccountStore.get(AccountStore.anisetteIdentifier) != nil
    }

    @objc(forgetAccount)
    public static func forgetAccount() {
        AccountStore.set(AccountStore.email, nil)
        forgetIdentity()
    }

    /// Reads an account exported from SideStore (.sideconf, or the older plain JSON).
    /// Returns status "ok" (with email, and password when SideStore included it),
    /// "needsPassword" (the file is encrypted) or "error" (with reason: wrongPassword, notAccountFile, missing).
    /// On "ok" the e-mail address and anisette identity are saved; the password is only handed back.
    @objc(importSideStoreAccount:filePassword:)
    public static func importSideStoreAccount(_ data: Data, filePassword: String?) -> [String: Any] {
        switch SideStoreAccountFile.read(data, filePassword: filePassword) {
        case .needsPassword:
            return ["status": "needsPassword"]
        case .failed(let reason):
            return ["status": "error", "reason": reason]
        case .account(let json):
            guard let email = SideStoreAccountFile.string(json, ["email", "appleID", "appleId"]) else {
                return ["status": "error", "reason": "missing"]
            }
            let blob = SideStoreAccountFile.string(json, ["anisetteAdiBlob", "adiPB", "adiPb", "adipb"])
            let identifier = SideStoreAccountFile.string(json, ["anisetteIdentifier", "local_user", "localUser", "localuser"])
            AccountStore.set(AccountStore.email, email)
            if let blob, let identifier, let id = uuid(fromAnisetteIdentifier: identifier), Data(base64Encoded: blob) != nil {
                AccountStore.set(AccountStore.anisetteIdentifier, anisetteIdentifierText(id))
                AccountStore.set(AccountStore.anisetteAdiBlob, blob)
                AccountStore.set(AccountStore.anisetteClient, "sidestore")
            }
            var result: [String: Any] = ["status": "ok", "email": email]
            if let password = SideStoreAccountFile.string(json, ["password"]) {
                result["password"] = password
            }
            return result
        }
    }

    static var anisetteDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return support.appendingPathComponent("CrystallAccount/anisette", isDirectory: true)
    }

    /// Signs in and turns on Increased Memory Limit for the App ID of bundleID (or one the user picks).
    /// log gets stage names (anisette, signin, teams, appids, enable); askCode gets "device|error",
    /// "sms|error" or "voice|error" and answers with the code, nil to cancel; pickTeam and pickAppID
    /// answer with an index, -1 to cancel. done(ok, text): text is the App ID's bundle identifier on
    /// success, else the error. Every block runs on the main queue.
    @objc(enableMoreMemoryForAppleID:password:anisetteServer:bundleID:log:askCode:pickTeam:pickAppID:done:)
    public static func enableMoreMemory(appleID: String,
                                        password: String,
                                        anisetteServer: String,
                                        bundleID: String,
                                        log: @escaping (String) -> Void,
                                        askCode: @escaping (String, @escaping (String?) -> Void) -> Void,
                                        pickTeam: @escaping ([String], @escaping (Int) -> Void) -> Void,
                                        pickAppID: @escaping ([String], @escaping (Int) -> Void) -> Void,
                                        done: @escaping (Bool, String) -> Void) {
        let callbacks = Callbacks(log: log, askCode: askCode, pickTeam: pickTeam, pickAppID: pickAppID)
        let finish = Once()
        let report: @Sendable (Bool, String) -> Void = { ok, text in
            guard finish.take() else { return }
            DispatchQueue.main.async { done(ok, text) }
        }
        Task.detached {
            do {
                let result = try await CrystallAccountBridge.run(appleID: appleID, password: password, server: anisetteServer,
                                           bundleID: bundleID, callbacks: callbacks)
                report(true, result)
            } catch is CancellationError {
                report(false, "cancelled")
            } catch {
                NSLog("[CrystallAccount] failed: %@", "\(error)")
                report(false, describe(error))
            }
        }
    }

    // MARK: Steps

    static func anisette(server: URL, headers: AnisetteRequestHeaders) async throws -> AnisetteData {
        // An identity made while Crystall introduced itself differently is refused: make a new one then
        let madeWith = AccountStore.get(AccountStore.anisetteClient)
        if madeWith != clientInfo && madeWith != "sidestore" { forgetIdentity() }
        let savedID = AccountStore.get(AccountStore.anisetteIdentifier).flatMap(uuid(fromAnisetteIdentifier:))
        let identifier = savedID ?? UUID()
        let blob = savedID == nil ? nil : AccountStore.get(AccountStore.anisetteAdiBlob).flatMap { Data(base64Encoded: $0) }
        try? FileManager.default.createDirectory(at: anisetteDirectory, withIntermediateDirectories: true)
        let manager = AnisetteDataManager(mode: .remote(server: server), baseDirectory: anisetteDirectory)

        let result: (data: AnisetteData, newAdiBlob: Data?)
        do {
            result = try await manager.fetchAnisetteData(identifier: identifier, existingAdiBlob: blob, headers: headers)
        } catch let error where blob != nil && "\(error)".contains("-45061") {
            // The saved provisioning expired: provision the same identity again
            NSLog("[CrystallAccount] anisette provisioning expired, provisioning again")
            result = try await manager.fetchAnisetteData(identifier: identifier, existingAdiBlob: nil, headers: headers)
        }
        if let newBlob = result.newAdiBlob {
            AccountStore.set(AccountStore.anisetteIdentifier, anisetteIdentifierText(identifier))
            AccountStore.set(AccountStore.anisetteAdiBlob, newBlob.base64EncodedString())
            AccountStore.set(AccountStore.anisetteClient, clientInfo)
        }
        return result.data
    }

    static func forgetIdentity() {
        AccountStore.set(AccountStore.anisetteIdentifier, nil)
        AccountStore.set(AccountStore.anisetteAdiBlob, nil)
        AccountStore.set(AccountStore.anisetteClient, nil)
        try? FileManager.default.removeItem(at: anisetteDirectory)
    }

    private typealias Working = (server: URL, headers: AnisetteRequestHeaders, data: AnisetteData)

    // The first server that answers
    private static func firstWorking(_ servers: [URL], callbacks: Callbacks) async throws -> Working {
        let headers = AnisetteRequestHeaders().with {
            $0.clientInfo = clientInfo
            $0.userAgent = userAgent
        }
        var failures: [String] = []
        for server in servers {
            let name = server.host ?? server.absoluteString
            callbacks.stage("server|\(name)")
            do {
                let data = try await withTimeout(40) {
                    try await CrystallAccountBridge.anisette(server: server, headers: headers)
                }
                return (server, headers, data)
            } catch {
                NSLog("[CrystallAccount] anisette server %@ failed: %@", name, "\(error)")
                failures.append("\(name): \(describe(error))")
            }
        }
        throw Failure(text: "No anisette server worked.\n\n" + failures.suffix(5).joined(separator: "\n"))
    }

    private static func signIn(appleID: String, password: String, anisetteData: AnisetteData,
                               callbacks: Callbacks) async throws -> AuthSession {
        callbacks.stage("signin")
        do {
            return try await DeveloperPortal.shared.authenticate(
                appleID: appleID,
                password: password,
                anisetteData: anisetteData,
                xcodeVersion: xcodeVersion,
                verificationHandler: { request in
                    if case .selectDeliveryMethod(let preferred, let phones) = request {
                        switch preferred {
                        case .trustedDevice: return .requestTrustedDevice
                        case .sms: return .requestSMS(phoneID: phones.first?.id ?? "1")
                        case .voice: return .requestVoice(phoneID: phones.first?.id ?? "1")
                        }
                    }
                    let kind: String
                    switch request.mode {
                    case .some(.sms): kind = "sms"
                    case .some(.voice): kind = "voice"
                    default: kind = "device"
                    }
                    guard let code = await callbacks.code("\(kind)|\(request.error ?? "")"),
                          !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        return .cancel
                    }
                    return .verificationCode(code.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            )
        } catch let error where describe(error).contains("503 Service") {
            NSLog("[CrystallAccount] Apple answered 503")
            throw Failure(text: "apple503")
        }
    }

    fileprivate static func run(appleID: String, password: String, server serverText: String, bundleID: String,
                    callbacks: Callbacks) async throws -> String {
        // One address per line: the chosen server first, then the others to fall back to
        let servers: [URL] = serverText.split(whereSeparator: { $0.isNewline }).compactMap { line in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http", url.host != nil else { return nil }
            return url
        }
        guard !servers.isEmpty else {
            throw Failure(text: "Anisette server address is not valid: \(serverText)")
        }

        callbacks.stage("anisette")
        var working = try await firstWorking(servers, callbacks: callbacks)
        DeveloperPortal.shared.customHeaders.grandSlam.userAgent = userAgent
        DeveloperPortal.shared.customHeaders.appleAuth.userAgent = userAgent

        let auth: AuthSession
        do {
            auth = try await signIn(appleID: appleID, password: password, anisetteData: working.data, callbacks: callbacks)
        } catch let error where ["-22410", "-23782"].contains(where: { "\(error) \(describe(error))".contains($0) }) {
            // Apple refuses this device identity (it says so before it looks at the password): once more with a new one
            NSLog("[CrystallAccount] identity refused, making a new one")
            forgetIdentity()
            callbacks.stage("anisette")
            working = try await firstWorking(servers, callbacks: callbacks)
            auth = try await signIn(appleID: appleID, password: password, anisetteData: working.data, callbacks: callbacks)
        }
        AccountStore.set(AccountStore.email, appleID.trimmingCharacters(in: .whitespacesAndNewlines))

        callbacks.stage("teams")
        let teams = try await DeveloperPortal.shared.fetchTeams(for: auth.account, session: auth.session)
        let team: Team
        if teams.count == 1 {
            team = teams[0]
        } else {
            let index = await callbacks.pick(teams.map { "\($0.name) (\($0.identifier))" }, team: true)
            guard teams.indices.contains(index) else { throw CancellationError() }
            team = teams[index]
        }

        callbacks.stage("appids")
        let appIDs = try await DeveloperPortal.shared.fetchAppIDs(for: team, session: auth.session)
        guard !appIDs.isEmpty else { throw Failure(text: "noAppIDs") }
        let appID: AppID
        if let exact = appIDs.first(where: { $0.bundleIdentifier.caseInsensitiveCompare(bundleID) == .orderedSame }) {
            appID = exact
        } else {
            // Not installed with this account, or inside LiveContainer: let the user choose
            let sorted = appIDs.sorted { a, b in
                let ac = a.bundleIdentifier.lowercased().contains("crystall") || a.name.lowercased().contains("crystall")
                let bc = b.bundleIdentifier.lowercased().contains("crystall") || b.name.lowercased().contains("crystall")
                if ac != bc { return ac }
                return a.bundleIdentifier < b.bundleIdentifier
            }
            let index = await callbacks.pick(sorted.map { "\($0.name) (\($0.bundleIdentifier))" }, team: false)
            guard sorted.indices.contains(index) else { throw CancellationError() }
            appID = sorted[index]
        }

        callbacks.stage("enable")
        let (server, headers) = (working.server, working.headers)
        let fresh = (try? await withTimeout(40) {
            try await CrystallAccountBridge.anisette(server: server, headers: headers)
        }) ?? auth.session.anisetteData
        try await turnOnIncreasedMemoryLimit(appID: appID, team: team, session: auth.session, anisette: fresh)
        // Extended Virtual Addressing gives Crystall a large address space: the Switch games reserve more
        // than 5 GB of it, and without it they stop while loading. Apple may refuse it for some accounts:
        // the increased memory limit above is on anyway, so that is not an error.
        try? await turnOnIncreasedMemoryLimit(appID: appID, team: team, session: auth.session, anisette: fresh,
                                              capabilityID: "EXTENDED_VIRTUAL_ADDRESSING")
        return appID.bundleIdentifier
    }

    // The capability is set through the JSON bundle ID API of Apple's developer services
    // (SideSign's updateAppID only knows the older feature list).
    static func turnOnIncreasedMemoryLimit(appID: AppID, team: Team, session: Session, anisette: AnisetteData,
                                           capabilityID: String = "INCREASED_MEMORY_LIMIT") async throws {
        let portal = DeveloperPortal.shared
        let url = portal.servicesBaseURL.appendingPathComponent("bundleIds").appendingPathComponent(appID.identifier)

        let capability: [String: Any] = [
            "type": "bundleIdCapabilities",
            "attributes": ["enabled": true, "settings": [Any]()],
            "relationships": ["capability": ["data": ["type": "capabilities", "id": capabilityID]]]
        ]
        let body: [String: Any] = [
            "data": [
                "type": "bundleIds",
                "id": appID.identifier,
                "attributes": [
                    "identifier": appID.bundleIdentifier,
                    "name": appID.name,
                    "teamId": team.identifier,
                    "seedId": team.identifier,
                    "bundleType": "bundle",
                    "hasExclusiveManagedCapabilities": false
                ],
                "relationships": ["bundleIdCapabilities": ["data": [capability]]]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.timeoutInterval = 60
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        for (field, value) in AnisetteDataManager.toHTTPHeaders(data: anisette) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let headers = portal.customHeaders
        let fields: [String: String] = [
            "Content-Type": "application/vnd.api+json",
            "Accept": "application/json, text/plain, */*",
            "Accept-Language": "en-us",
            "User-Agent": headers.developerServices.userAgent,
            "X-Apple-App-Info": headers.grandSlam.authApp,
            "X-Xcode-Version": session.xcodeVersion,
            "X-Apple-I-Identity-Id": session.dsid,
            "X-Apple-GS-Token": session.authToken,
            "X-Apple-I-Locale": session.anisetteData.locale
        ]
        for (field, value) in fields {
            request.setValue(value, forHTTPHeaderField: field)
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if (200..<300).contains(status), json?["data"] is [String: Any] {
            return
        }
        let errors = json?["errors"] as? [[String: Any]]
        let detail = (errors?.first?["detail"] as? String) ?? (errors?.first?["title"] as? String) ?? (json?["error"] as? String)
        throw Failure(text: detail ?? "Apple did not accept the change (HTTP \(status)).")
    }
}

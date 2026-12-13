// Crystall's built-in JIT helper: a small app extension (its own process) that attaches a debugger
// to Crystall through StikJIT, the way StikDebug does, so JIT needs no second app.
//
// A process cannot debug itself (it would stop together with its debugger), so this runs apart from
// Crystall. Crystall starts it with a request (see Natives/CrystallBuiltInJIT.m):
//   op        "enable" (default), "prepare" (mount the Developer Disk Image only) or "reset" (delete it)
//   pid       Crystall's process id
//   pairing   the pairing file's bytes (RPPairing)
//   script    Crystall's JIT script, base64 (UniversalJIT26.js), or empty for StikJIT's own
//   txm       whether the device has TXM (Crystall knows; the helper cannot read the IORegistry)
//   force     run the script even without TXM
// and gets back ok, message and the last lines of StikJIT's log. On a TXM device "enable" only
// returns once the script ends: the helper stays attached, answering Crystall's JIT requests.
//
// StikJIT (https://github.com/StikDebug/StikJIT, MPL-2.0) is compiled into this extension from its
// source by scripts/jit_helper.sh.

import Foundation

private final class HelperLog {
    private let lock = NSLock()
    private var lines: [String] = []
    func add(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        lines.append(line)
        if lines.count > 80 { lines.removeFirst(lines.count - 80) }
    }
    var text: String {
        lock.lock(); defer { lock.unlock() }
        return lines.joined(separator: "\n")
    }
}

@objc(CrystallJITHelper)
final class CrystallJITHelper: NSObject, NSExtensionRequestHandling {
    static let itemType = "com.crystall.jit.request"
    // StikJIT's calls block and must not run at the same time
    private static let queue = DispatchQueue(label: "com.crystall.jithelper")

    func beginRequest(with context: NSExtensionContext) {
        guard let item = context.inputItems.first as? NSExtensionItem,
              let provider = item.attachments?.first else {
            Self.finish(context, ["ok": false, "message": "The JIT helper got no request."])
            return
        }
        _ = provider.loadDataRepresentation(forTypeIdentifier: Self.itemType) { data, error in
            guard let data,
                  let request = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
                Self.finish(context, ["ok": false, "message": "The JIT helper could not read the request: \(error?.localizedDescription ?? "no data")"])
                return
            }
            Self.queue.async {
                Self.finish(context, Self.run(request))
            }
        }
    }

    private static func finish(_ context: NSExtensionContext, _ result: [String: Any]) {
        let data = (try? PropertyListSerialization.data(fromPropertyList: result, format: .binary, options: 0)) ?? Data()
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: itemType, visibility: .all) { completion in
            completion(data, nil)
            return nil
        }
        let reply = NSExtensionItem()
        reply.attachments = [provider]
        context.completeRequest(returningItems: [reply], completionHandler: nil)
    }

    private static func stageText(_ stage: StikJIT.PreparationStage) -> String {
        switch stage {
        case .checkingReachability: return "Checking the connection (LocalDevVPN)"
        case .checkingDDI: return "Checking the Developer Disk Image"
        case .downloadingDDI(let fraction, let status): return "Downloading the Developer Disk Image \(Int(fraction * 100))% \(status)"
        case .mountingDDI(let fraction): return "Mounting the Developer Disk Image \(Int(fraction * 100))%"
        case .verifyingDDI: return "Checking the mounted Developer Disk Image"
        case .ready: return "Device ready"
        }
    }

    private static func run(_ request: [String: Any]) -> [String: Any] {
        let log = HelperLog()
        let op = request["op"] as? String ?? "enable"
        if let txm = request["txm"] as? Bool { crystallTXMPresent = txm }

        let fm = FileManager.default
        let library = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("StikJIT")
        try? fm.createDirectory(at: library, withIntermediateDirectories: true)
        let paths = DDIPaths.default(in: library)

        if op == "reset" {
            do {
                try StikJIT.resetCachedDDI(at: paths)
                return ["ok": true, "message": "The Developer Disk Image will be downloaded again next time."]
            } catch {
                return ["ok": false, "message": error.localizedDescription]
            }
        }

        guard let pairing = request["pairing"] as? Data, !pairing.isEmpty else {
            return ["ok": false, "message": "No pairing file."]
        }
        // The pairing file only lives here while it is used
        let pairingFile = library.appendingPathComponent("pairingFile-\(UUID().uuidString).plist")
        do {
            try pairing.write(to: pairingFile, options: .atomic)
        } catch {
            return ["ok": false, "message": "The pairing file could not be written: \(error.localizedDescription)"]
        }
        defer { try? fm.removeItem(at: pairingFile) }

        if op == "prepare" {
            let readiness = StikJIT.prepareDevice(pairingFile: pairingFile, paths: paths) { stage in
                log.add(CrystallJITHelper.stageText(stage))
            }
            switch readiness {
            case .ready(let state):
                let txm = state.isTXMPresent.map { $0 ? "TXM" : "no TXM" } ?? "TXM unknown"
                return ["ok": true, "message": "Ready (\(txm)).", "log": log.text]
            case .unreachable(let reason):
                return ["ok": false, "message": "Unreachable: \(reason)", "log": log.text]
            case .preparationFailed(let reason):
                return ["ok": false, "message": "Not ready: \(reason)", "log": log.text]
            }
        }

        guard let pid = (request["pid"] as? NSNumber)?.int32Value, pid > 0 else {
            return ["ok": false, "message": "No process to attach to."]
        }
        let scriptText = request["script"] as? String ?? ""
        let script: StikJIT.Script = scriptText.isEmpty ? .universal : .customBase64(scriptText)
        let force = request["force"] as? Bool ?? false
        do {
            try StikJIT.enableJIT(targetPID: pid,
                                  pairingFile: pairingFile,
                                  ddiPaths: paths,
                                  script: script,
                                  forceScript: force,
                                  preparationProgress: { stage in log.add(CrystallJITHelper.stageText(stage)) },
                                  progress: { line in log.add(line) })
            return ["ok": true, "message": "JIT enabled.", "log": log.text]
        } catch {
            return ["ok": false, "message": error.localizedDescription, "log": log.text]
        }
    }
}

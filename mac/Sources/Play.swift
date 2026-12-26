import AVFoundation
import AppKit
import GameController
import SwiftUI

/// The game from the iPad: its picture in a window, its sound, and everything the player does back to it.
@MainActor final class Play: NSObject, ObservableObject, NSWindowDelegate {
    static private(set) var open: Play?
    enum Phase: Equatable { case waiting(String), playing, over(String) }
    @Published var phase = Phase.waiting("Connecting to your device…")
    @Published var tools = true
    @Published var stats = ""
    @Published var note: String?
    @Published var recording: Date?
    @Published var mini = false
    @Published var dark = false
    let session = Session.shared, screen = GameView()
    private let window: NSWindow
    private var stream: PadStream?, speaker: Speaker?, recorder = Recorder(), pipe: Pipe?
    private var round = 0, started = Date(), java = false, second: Timer?, pads: Timer?, hide: Task<Void, Never>?, noteTask: Task<Void, Never>?, before = NSRect.zero
    private var padStates: [UInt8: [UInt8]] = [:], awake: NSObjectProtocol?
    var overTools = false

    static func show() {
        if let open { open.window.makeKeyAndOrderFront(nil); return }
        let one = Play()
        open = one
        one.window.makeKeyAndOrderFront(nil)
        if one.session.settings.fullScreen { one.window.toggleFullScreen(nil) }
        one.start()
    }

    private override init() {
        let area = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 800), width = min(area.width * 0.85, 1600)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: min(width * 0.6, area.height * 0.9)), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        dark = session.settings.dark
        window.title = "Crystall"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.collectionBehavior = .fullScreenPrimary
        window.delegate = self
        window.minSize = NSSize(width: 320, height: 200)
        screen.play = self
        window.contentView = NSHostingView(rootView: PlayView(play: self))
        window.center()
    }

    // ---- The stream

    /// Everything that happens to a picture away from the window's thread.
    private final class Pipe: @unchecked Sendable {
        let queue = DispatchQueue(label: "crystall.picture", qos: .userInteractive), decoder = Decoder(), lock = NSLock()
        var pictures = 0, bytes = 0, ages: [Int64] = [], latest: CVPixelBuffer?, waiting = 0
        func take() -> (pictures: Int, bytes: Int, age: Int64?) {
            lock.withLock {
                defer { (pictures, bytes, ages) = (0, 0, []) }
                return (pictures, bytes, ages.isEmpty ? nil : ages.reduce(0, +) / Int64(ages.count))
            }
        }
    }

    func start() {
        round += 1
        let mine = round, s = session.settings
        phase = .waiting("Connecting to your device…")
        java = session.info?.java == true
        guard let pad = session.pad else { end("The device is not connected."); return }
        let game = s.gamePixels
        // A picture that stands alone is big: often only when clips need it
        let wish: [String: Any] = ["width": s.height * 16 / 9 / 2 * 2, "height": s.height, "framerate": s.framerate, "kilobits": Int(s.megabits) * 1000, "sound": s.sound != 1, "both": s.sound == 2,
                                   "anew": s.keepSeconds > 0 ? 5 : 600, "dark": dark, "gameWidth": game.width, "gameHeight": game.height]
        Task {
            do {
                let one = try await PadStream.open(pad, wish)
                guard mine == round, Play.open === self else { one.close(); return }
                run(one, mine)
            } catch { if mine == round { end(error.localizedDescription) } }
        }
    }

    private func run(_ one: PadStream, _ mine: Int) {
        let pipe = Pipe(), recorder = recorder, layer = screen.layerForPictures, s = session.settings
        stream = one
        self.pipe = pipe
        phase = .waiting("Waiting for the picture…")
        window.title = "\(session.info?.game ?? "Game") – Crystall"
        recorder.keep = s.keepSeconds
        let speaker = s.sound == 1 ? nil : Speaker()
        speaker?.volume = Float(s.volume / 100)
        self.speaker = speaker
        pipe.decoder.sample = { recorder.video($0, key: $1, at: CMSampleBufferGetPresentationTimeStamp($0).value) }
        pipe.decoder.broken = { [weak one] in one?.keyframe() }
        pipe.decoder.picture = { [weak self, weak one] image, time in
            let first = pipe.lock.withLock { () -> Bool in
                defer { pipe.latest = image; pipe.pictures += 1; if let age = one?.age(time) { pipe.ages.append(age) } }
                return pipe.latest == nil
            }
            Play.show(image, on: layer)
            if first { DispatchQueue.main.async { if let self, self.round == mine { self.began(image) } } }
        }
        one.video = { data, key, time in
            let now = PadStream.now
            // Behind by a second: go on with a picture that stands alone
            guard pipe.lock.withLock({ if pipe.waiting > 60 { return false }; pipe.waiting += 1; pipe.bytes += data.count; return true }) else { one.keyframe(); return }
            pipe.queue.async {
                pipe.decoder.add(data, key: key, time: time, at: now)
                pipe.lock.withLock { pipe.waiting -= 1 }
            }
        }
        one.audio = { speaker?.add($0); recorder.audio(Data($0), at: PadStream.now) }
        one.pointer = { shown, x, y in DispatchQueue.main.async { [weak self] in
            guard let self, self.round == mine else { return }
            self.screen.pointerShown = shown
            if shown && self.stickMoves { self.screen.follow(x, y) }
        } }
        one.ended = { why in DispatchQueue.main.async { [weak self] in if let self, self.round == mine { self.end(why) } } }
        one.start()
        started = .now
        // A controller alone does not keep the screen on
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Playing")
        second = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { [weak self] in self?.everySecond() } }
        padStates = [:]
        pads = Timer.scheduledTimer(withTimeInterval: 0.004, repeats: true) { _ in MainActor.assumeIsolated { [weak self] in self?.askGamepads() } }
        RunLoop.main.add(pads!, forMode: .common)
        window.makeFirstResponder(screen)
        showTools()
    }

    nonisolated static func show(_ image: CVPixelBuffer, on layer: AVSampleBufferDisplayLayer) {
        var format: CMVideoFormatDescription?, made: CMSampleBuffer?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: image, formatDescriptionOut: &format)
        guard let format else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: image, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &made)
        guard let made else { return }
        if let list = CMSampleBufferGetSampleAttachmentsArray(made, createIfNecessary: true), CFArrayGetCount(list) > 0 {
            CFDictionarySetValue(unsafeBitCast(CFArrayGetValueAtIndex(list, 0), to: CFMutableDictionary.self), Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
        renderer.enqueue(made)
    }

    private func began(_ image: CVPixelBuffer) {
        screen.shape = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        withAnimation(.smooth) { phase = .playing }
        screen.take()
    }

    private func everySecond() {
        guard let pipe else { return }
        let now = pipe.take(), loud = Float(session.settings.volume / 100)
        if let speaker, speaker.volume != loud { speaker.volume = loud }
        if let latest = pipe.lock.withLock({ pipe.latest }) { screen.shape = CGSize(width: CVPixelBufferGetWidth(latest), height: CVPixelBufferGetHeight(latest)) }
        let battery = session.info.map { "   \(Int($0.battery)) %" } ?? ""
        stats = "\(now.pictures) fps   \(now.age.map { "\($0 / 1000)" } ?? "–") ms   \((Double(now.bytes) * 8 / 1e6).formatted(.number.precision(.fractionLength(1)))) Mbit/s\(battery)"
        if case .waiting = phase, Date().timeIntervalSince(started) > 8 {
            phase = .waiting(java ? "No picture yet. Minecraft often shows none while it loads its mods; then it comes by itself. If the game is already on the screen of the device, choose the Metal or MobileGlues renderer for this version there." : "No picture yet. The game may still be loading.")
        }
    }

    private func end(_ why: String?) {
        stopStream()
        tools = true
        hide?.cancel()
        withAnimation(.smooth) { phase = .over(why ?? "The stream ended.") }
    }

    private func stopStream() {
        screen.letGo(away: true)
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        second?.invalidate()
        pads?.invalidate()
        stream?.close()
        speaker?.stop()
        if let pipe { pipe.queue.async { pipe.decoder.close() } }
        (stream, speaker, pipe, stats) = (nil, nil, nil, "")
        if recording != nil { record() }
    }

    func windowWillClose(_ notification: Notification) {
        round += 1
        stopStream()
        hide?.cancel()
        Play.open = nil
        window.contentView = nil
    }
    func windowDidResignKey(_ notification: Notification) { screen.letGo(away: true) }
    func close() { window.close() }

    // ---- Buttons

    func say(_ text: String) {
        withAnimation(.snappy) { note = text }
        noteTask?.cancel()
        noteTask = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { withAnimation(.snappy) { note = nil } } }
    }
    func showTools() {
        if !tools { withAnimation(.snappy) { tools = true } }
        hide?.cancel()
        hide = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled, !overTools, phase == .playing { withAnimation(.snappy) { tools = false } }
        }
    }
    private func file(_ folder: String, _ end: String) -> URL { URL(fileURLWithPath: folder).appendingPathComponent("\(Files.safe(session.info?.game ?? "Crystall")) \(Words.stamp)\(end)") }

    func picture() {
        guard let pipe, let image = pipe.lock.withLock({ pipe.latest }) else { return }
        let to = file(session.settings.pictures, ".png")
        Task {
            do {
                try await Pad.on(DispatchQueue.global(qos: .userInitiated)) {
                    try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try CIContext().writePNGRepresentation(of: CIImage(cvPixelBuffer: image), to: to, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
                }
                say("Screenshot saved")
            } catch { say("The screenshot could not be saved: \(error.localizedDescription)") }
        }
    }
    func clip() {
        guard session.settings.keepSeconds > 0 else { say("This is off. Turn it on under Streaming, Clips."); return }
        let to = file(session.settings.clips, ".mp4")
        Task { do { _ = try await recorder.saveLast(to); say("Clip saved") } catch { say(error.localizedDescription) } }
    }
    func record() {
        if recording != nil {
            recording = nil
            Task { do { if try await recorder.stop() != nil { say("Recording saved") } } catch { say(error.localizedDescription) } }
        } else if phase == .playing {
            recorder.start(file(session.settings.clips, ".mp4"))
            stream?.keyframe()
            recording = .now
        }
    }
    func toggleDark() {
        dark.toggle()
        session.settings.dark = dark
        stream?.dark(dark)
        say(dark ? "The device's screen is black. Tap it twice to see the game there." : "The device shows the game again.")
    }
    func toggleFull() { if mini { toggleMini() }; window.toggleFullScreen(nil) }
    func toggleMini() {
        if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil); return }
        mini.toggle()
        if mini, let area = window.screen?.visibleFrame {
            before = window.frame
            let height = 460 * screen.shape.height / max(screen.shape.width, 1)
            window.setFrame(NSRect(x: area.maxX - 478, y: area.minY + 18, width: 460, height: height), display: true, animate: true)
        } else if !mini { window.setFrame(before, display: true, animate: true) }
        window.level = mini ? .floating : .normal
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(kind)?.isHidden = mini }
    }

    /// The menu's shortcuts; true: it was one
    func shortcut(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command) else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "s": picture()
        case "e": clip()
        case "r": record()
        case "b": toggleDark()
        case "m" where event.modifierFlags.contains(.shift): toggleMini()
        case "f": toggleFull()
        case "w": close()
        default: return false
        }
        return true
    }

    // ---- The player

    var live: PadStream? { phase == .playing ? stream : nil }
    var wantsText: Bool { java }
    var mouseSpeed: Double { session.settings.mouseSpeed / 100 }

    /// In Minecraft's menus the left stick moves the pointer on the iPad, and the one here goes with it
    private var stickAt = Date.distantPast
    var stickMoves: Bool { java && Date.now.timeIntervalSince(stickAt) < 0.3 }

    // Asked 250 times a second; only changes are sent
    private func askGamepads() {
        guard let stream, phase == .playing else { return }
        let there = GCController.controllers().filter { $0.extendedGamepad != nil }.prefix(4)
        for (i, one) in there.enumerated() {
            let state = window.isKeyWindow ? Play.bytes(one.extendedGamepad!) : [UInt8](repeating: 0, count: 12), index = UInt8(i)
            if i == 0, window.isKeyWindow, let stick = one.extendedGamepad?.leftThumbstick, hypot(stick.xAxis.value, stick.yAxis.value) > 0.24 { stickAt = .now }
            if padStates[index] != state { padStates[index] = state; stream.gamepad(index, state) }
        }
        for index in padStates.keys where index >= there.count { padStates[index] = nil; stream.gamepad(index, []) }
    }

    /// As Windows' XINPUT_GAMEPAD
    static func bytes(_ g: GCExtendedGamepad) -> [UInt8] {
        var buttons: UInt16 = 0
        let all: [(GCControllerButtonInput?, UInt16)] = [(g.dpad.up, 1), (g.dpad.down, 2), (g.dpad.left, 4), (g.dpad.right, 8), (g.buttonMenu, 0x10), (g.buttonOptions, 0x20), (g.leftThumbstickButton, 0x40), (g.rightThumbstickButton, 0x80),
            (g.leftShoulder, 0x100), (g.rightShoulder, 0x200), (g.buttonA, 0x1000), (g.buttonB, 0x2000), (g.buttonX, 0x4000), (g.buttonY, 0x8000)]
        for (button, bit) in all where button?.isPressed == true { buttons |= bit }
        var out = [UInt8(buttons & 255), UInt8(buttons >> 8), UInt8((g.leftTrigger.value * 255).rounded()), UInt8((g.rightTrigger.value * 255).rounded())]
        for axis in [g.leftThumbstick.xAxis, g.leftThumbstick.yAxis, g.rightThumbstick.xAxis, g.rightThumbstick.yAxis] {
            let v = UInt16(bitPattern: Int16((max(-1, min(1, axis.value)) * 32767).rounded()))
            out += [UInt8(v & 255), UInt8(v >> 8)]
        }
        return out
    }
}

/// Shows the pictures and takes keys and mouse.
final class GameView: NSView {
    weak var play: Play?
    let layerForPictures = AVSampleBufferDisplayLayer()
    var shape = CGSize(width: 16, height: 10)
    /// While the game hides its pointer the mouse stays in the window and turns the view
    var pointerShown = true { didSet { if pointerShown != oldValue { caught(false); catchIfWanted() } } }
    private var away = true, holds = false, keys: [UInt16: UInt8] = [:], buttons: [Int: (UInt32, Int32)] = [:], moveX = 0.0, moveY = 0.0, wheel = 0.0, usedShortcut = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = .black
        layerForPictures.videoGravity = .resizeAspect
        layer?.addSublayer(layerForPictures)
        setAccessibilityLabel("The game")
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }
    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { play?.mini == true && away }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layerForPictures.frame = bounds
        CATransaction.commit()
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    func take() { away = false; window?.makeFirstResponder(self); catchIfWanted() }
    func letGo(away: Bool) {
        for key in Set(keys.values) { play?.live?.key(key, false) }
        for (flag, data) in buttons.values { play?.live?.mouse(flag, data) }
        keys = [:]
        buttons = [:]
        if away { self.away = true }
        caught(false)
    }
    private func catchIfWanted() { if !away && !pointerShown && play?.live != nil && window?.isKeyWindow == true { caught(true) } }
    private func caught(_ on: Bool) {
        guard on != holds else { return }
        holds = on
        if on, let window, let main = NSScreen.screens.first {
            // In the middle, so that a click is always for the game
            let at = window.convertPoint(toScreen: convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil))
            CGWarpMouseCursorPosition(CGPoint(x: at.x, y: main.frame.maxY - at.y))
        }
        CGAssociateMouseAndMouseCursorPosition(on ? 0 : 1)
        if on { NSCursor.hide() } else { NSCursor.unhide() }
    }

    // ---- Keys. Command gives the mouse back to the Mac; a click gives it to the game again

    static let places: [UInt16: UInt8] = [36: 0x0D, 48: 0x09, 49: 0x20, 51: 0x08, 53: 0x1B, 56: 0xA0, 60: 0xA1, 59: 0xA2, 62: 0xA3, 58: 0xA4, 61: 0xA5, 57: 0x14,
        122: 0x70, 120: 0x71, 99: 0x72, 118: 0x73, 96: 0x74, 97: 0x75, 98: 0x76, 100: 0x77, 101: 0x78, 109: 0x79, 103: 0x7A, 111: 0x7B,
        123: 0x25, 126: 0x26, 124: 0x27, 125: 0x28, 115: 0x24, 119: 0x23, 116: 0x21, 121: 0x22, 117: 0x2E, 114: 0x2D,
        29: 0x30, 18: 0x31, 19: 0x32, 20: 0x33, 21: 0x34, 23: 0x35, 22: 0x36, 26: 0x37, 28: 0x38, 25: 0x39,
        27: 0xBD, 24: 0xBB, 33: 0xDB, 30: 0xDD, 42: 0xDC, 41: 0xBA, 39: 0xDE, 43: 0xBC, 47: 0xBE, 44: 0xBF, 50: 0xC0, 10: 0xE2,
        82: 0x60, 83: 0x61, 84: 0x62, 85: 0x63, 86: 0x64, 87: 0x65, 88: 0x66, 89: 0x67, 91: 0x68, 92: 0x69, 65: 0x6E, 67: 0x6A, 69: 0x6B, 75: 0x6F, 78: 0x6D, 76: 0x0D]
    static func virtualKey(_ code: UInt16, _ letters: String?) -> UInt8? {
        // Letters as they are printed on this keyboard, everything else by its place
        if places[code] == nil || code == 33 || code == 41 || code == 39, let c = letters?.uppercased().utf8.first, letters?.utf8.count == 1, (65...90).contains(c) { return c }
        return places[code]
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, let play, play.shortcut(event) else { return super.performKeyEquivalent(with: event) }
        usedShortcut = true
        return true
    }
    override func keyDown(with event: NSEvent) {
        guard let play, let stream = play.live, !event.modifierFlags.contains(.command) else { return }
        if away { take() }
        if play.wantsText, let text = event.characters, let first = text.unicodeScalars.first, first.value >= 32, first.value != 127, !(0xF700...0xF8FF).contains(first.value) { stream.text(text) }
        guard let key = GameView.virtualKey(event.keyCode, event.charactersIgnoringModifiers), !event.isARepeat || play.wantsText else { return }
        keys[event.keyCode] = key
        stream.key(key, true)
    }
    override func keyUp(with event: NSEvent) { if let key = keys.removeValue(forKey: event.keyCode) { play?.live?.key(key, false) } }
    override func flagsChanged(with event: NSEvent) {
        let code = event.keyCode
        if code == 55 || code == 54 {
            if event.modifierFlags.contains(.command) { usedShortcut = false; letGo(away: true); play?.showTools() } else if usedShortcut, window?.isKeyWindow == true { take() }
            return
        }
        guard !away, let key = GameView.places[code], let stream = play?.live else { return }
        if code == 57 { stream.key(key, true); stream.key(key, false); return }
        // The bits tell the left from the right key
        let bits: [UInt16: UInt] = [56: 2, 60: 4, 59: 1, 62: 0x2000, 58: 0x20, 61: 0x40], down = event.modifierFlags.rawValue & (bits[code] ?? 0) != 0
        if down { keys[code] = key } else { keys[code] = nil }
        stream.key(key, down)
    }

    // ---- Mouse

    private func place(_ event: NSEvent) {
        let at = convert(event.locationInWindow, from: nil), scale = min(bounds.width / max(shape.width, 1), bounds.height / max(shape.height, 1))
        let width = shape.width * scale, height = shape.height * scale
        guard width > 1, height > 1 else { return }
        let x = (at.x - (bounds.width - width) / 2) / width, y = 1 - (at.y - (bounds.height - height) / 2) / height
        play?.live?.place(Float(min(max(x, 0), 1)), Float(min(max(y, 0), 1)))
    }
    func follow(_ x: Float, _ y: Float) {
        guard !away, pointerShown, let window, window.isKeyWindow, let main = NSScreen.screens.first else { return }
        let scale = min(bounds.width / max(shape.width, 1), bounds.height / max(shape.height, 1)), width = shape.width * scale, height = shape.height * scale
        let place = NSPoint(x: (bounds.width - width) / 2 + CGFloat(x) * width, y: (bounds.height - height) / 2 + (1 - CGFloat(y)) * height)
        let at = window.convertPoint(toScreen: convert(place, to: nil))
        CGWarpMouseCursorPosition(CGPoint(x: at.x, y: main.frame.maxY - at.y))
    }
    private func moved(_ event: NSEvent) {
        if away || pointerShown && convert(event.locationInWindow, from: nil).y > bounds.height - 70 { play?.showTools() }
        guard !away, let play, let stream = play.live else { return }
        if pointerShown { if !play.stickMoves { place(event) }; return }
        moveX += event.deltaX * play.mouseSpeed
        moveY += event.deltaY * play.mouseSpeed
        let x = moveX.rounded(.towardZero), y = moveY.rounded(.towardZero)
        guard x != 0 || y != 0 else { return }
        (moveX, moveY) = (moveX - x, moveY - y)
        stream.move(Int32(max(min(x, 9999), -9999)), Int32(max(min(y, 9999), -9999)))
    }
    private func press(_ event: NSEvent, _ down: Bool) {
        guard let stream = play?.live else { return }
        if down { window?.makeFirstResponder(self) }
        if away { if down { take() }; return }
        let n = event.buttonNumber
        let (press, release, data): (UInt32, UInt32, Int32) = n == 0 ? (2, 4, 0) : n == 1 ? (8, 0x10, 0) : n == 2 ? (0x20, 0x40, 0) : (0x80, 0x100, n == 3 ? 1 : 2)
        if pointerShown { place(event) }
        if down { buttons[n] = (release, data); stream.mouse(press, data) } else if buttons.removeValue(forKey: n) != nil { stream.mouse(release, data) }
    }
    override func mouseMoved(with event: NSEvent) { moved(event) }
    override func mouseDragged(with event: NSEvent) { moved(event) }
    override func rightMouseDragged(with event: NSEvent) { moved(event) }
    override func otherMouseDragged(with event: NSEvent) { moved(event) }
    override func mouseDown(with event: NSEvent) { press(event, true) }
    override func mouseUp(with event: NSEvent) { press(event, false) }
    override func rightMouseDown(with event: NSEvent) { press(event, true) }
    override func rightMouseUp(with event: NSEvent) { press(event, false) }
    override func otherMouseDown(with event: NSEvent) { press(event, true) }
    override func otherMouseUp(with event: NSEvent) { press(event, false) }
    override func scrollWheel(with event: NSEvent) {
        guard !away, let stream = play?.live else { return }
        // A notch of a wheel is 120; a trackpad gets there in small steps
        if event.hasPreciseScrollingDeltas { wheel += event.scrollingDeltaY * 4 } else { wheel += event.scrollingDeltaY == 0 ? 0 : event.scrollingDeltaY > 0 ? 120 : -120 }
        let notches = (wheel / 120).rounded(.towardZero)
        guard notches != 0 else { return }
        wheel -= notches * 120
        stream.mouse(0x800, Int32(max(min(notches, 10), -10)) * 120)
    }
}

struct GameScreen: NSViewRepresentable {
    let view: GameView
    func makeNSView(context: Context) -> GameView { view }
    func updateNSView(_ view: GameView, context: Context) {}
}

struct PlayView: View {
    @ObservedObject var play: Play

    var body: some View {
        ZStack {
            GameScreen(view: play.screen).ignoresSafeArea()
            switch play.phase {
            case .playing: EmptyView()
            case .waiting(let text): message(text) { ProgressView().controlSize(.large) }
            case .over(let text):
                message(text) {
                    HStack(spacing: 10) {
                        Button("Connect again") { play.start() }.glassButton(prominent: true)
                        Button("Close") { play.close() }.glassButton()
                    }.controlSize(.large)
                }
            }
        }
        .overlay(alignment: .top) { if play.tools { bar.padding(.top, play.mini ? 8 : 14).transition(.move(edge: .top).combined(with: .opacity)) } }
        .overlay(alignment: .bottomLeading) {
            if play.session.settings.stats, !play.stats.isEmpty, !play.mini, play.phase == .playing {
                Text(play.stats).font(.callout.monospacedDigit()).padding(.horizontal, 14).padding(.vertical, 7).glass(in: Capsule()).padding(16).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if let note = play.note { Text(note).padding(.horizontal, 18).padding(.vertical, 10).glass(in: Capsule()).padding(20).allowsHitTesting(false).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .background(.black)
        .preferredColorScheme(.dark)
    }

    private func message<Below: View>(_ text: String, @ViewBuilder _ below: () -> Below) -> some View {
        VStack(spacing: 20) {
            Text(text).font(.title3).multilineTextAlignment(.center).frame(maxWidth: 420)
            below()
        }.padding(32).glass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var bar: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                if !play.mini {
                    tool("Screenshot", "camera", "⌘S") { play.picture() }
                    tool("Save clip", "scissors", "⌘E") { play.clip() }
                    if let since = play.recording {
                        Button { play.record() } label: {
                            HStack(spacing: 7) { Image(systemName: "stop.circle.fill").foregroundStyle(.red); Text(since, style: .timer).monospacedDigit() }.padding(.horizontal, 4)
                        }.glassButton().help("Stop recording  ⌘R").accessibilityLabel("Stop recording")
                    } else { tool("Record", "record.circle", "⌘R") { play.record() } }
                    tool(play.dark ? "Screen on" : "Black screen", play.dark ? "sun.max" : "moon", "⌘B") { play.toggleDark() }
                    tool("Full screen", "arrow.up.left.and.arrow.down.right", "⌘F") { play.toggleFull() }
                }
                tool(play.mini ? "Big window" : "Mini window", play.mini ? "pip.exit" : "pip.enter", "⇧⌘M") { play.toggleMini() }
                tool("Leave", "xmark", "⌘W") { play.close() }
            }
        }
        .controlSize(play.mini ? .regular : .large)
        .onHover { play.overTools = $0; if !$0 { play.showTools() } }
    }
    private func tool(_ name: String, _ icon: String, _ keys: String, _ what: @escaping () -> Void) -> some View {
        Button(action: what) { Image(systemName: icon).frame(width: 22, height: 20) }.glassButton().help("\(name)  \(keys)").accessibilityLabel(name)
    }
}

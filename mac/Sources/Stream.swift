import AVFoundation
import VideoToolbox

private extension Data {
    // Data slices keep their old indexes: always count from the start
    func big64(_ at: Int) -> Int64 { Int64(bitPattern: (0..<8).reduce(UInt64(0)) { $0 << 8 | UInt64(self[startIndex + at + $1]) }) }
    func big32(_ at: Int) -> UInt32 { (0..<4).reduce(UInt32(0)) { $0 << 8 | UInt32(self[startIndex + at + $1]) } }
}

/// The game's picture and sound coming in, and what the player does going out. The messages are described in windows/Crystall.Link/Pad.cs.
final class PadStream: @unchecked Sendable {
    /// H.264 with start codes, whether it starts anew, and the iPad's time in microseconds
    var video: (Data, Bool, Int64) -> Void = { _, _, _ in }
    /// 16-bit stereo at 48 kHz
    var audio: (Data) -> Void = { _ in }
    var pointer: (Bool, Float, Float) -> Void = { _, _, _ in }
    /// With the reason, or nil after close
    var ended: (String?) -> Void = { _ in }
    private let link: MacLink, sending = DispatchQueue(label: "crystall.input", qos: .userInteractive), lock = NSLock()
    private var over = false, queued = 0, offset: Int64?, bestTrip = Int64.max

    init(_ link: MacLink) { self.link = link }

    static func open(_ pad: Pad, _ wish: [String: Any]) async throws -> PadStream {
        try await Pad.on(DispatchQueue.global(qos: .userInitiated)) {
            let link = try pad.open()
            var ask = wish
            ask["do"] = "stream"
            guard link.ask(ask) != nil else { link.close(); throw link.problem.map { PadError.said($0) } ?? PadError.gone }
            return PadStream(link)
        }
    }

    static var now: Int64 { Int64(DispatchTime.now().uptimeNanoseconds / 1000) }
    /// How long ago the iPad showed this picture, in microseconds; nil while the clocks are not compared yet
    func age(_ time: Int64) -> Int64? { lock.withLock { offset.map { max(PadStream.now + $0 - time, 0) } } }

    /// Call once, after setting the callbacks.
    func start() {
        link.patience(8)
        let run = Thread { [self] in receive() }
        run.qualityOfService = .userInteractive
        run.start()
        Thread { [self] in
            for i in 0... {
                if lock.withLock({ over }) { return }
                var m = Data([7])
                withUnsafeBytes(of: PadStream.now.bigEndian) { m.append(contentsOf: $0) }
                input(m)
                Thread.sleep(forTimeInterval: i < 10 ? 0.05 : 0.5)
            }
        }.start()
    }

    private func receive() {
        var why: String?, more = true
        while more {
            autoreleasepool {
                guard let m = link.next(), let kind = m.first else { why = "The connection to the device was lost."; more = false; return }
                switch kind {
                case 3 where m.count > 10: video(m.dropFirst(10), m[1] == 1, m.big64(2))
                case 4 where m.count > 1: audio(m.dropFirst())
                case 8 where m.count == 10:
                    let at = m.big64(2)
                    pointer(m[1] == 1, Float(bitPattern: UInt32(truncatingIfNeeded: at >> 32)), Float(bitPattern: UInt32(truncatingIfNeeded: at)))
                case 7 where m.count == 17:
                    let sent = m.big64(1), pad = m.big64(9), now = PadStream.now, trip = now - sent
                    // The quickest answer compares the clocks best; it counts less as time goes by
                    lock.withLock { if trip <= bestTrip { bestTrip = trip; offset = pad - (sent + now) / 2 } else { bestTrip += 20 } }
                case 9: why = "The game on the device ended."; more = false
                case 6: why = String(decoding: m.dropFirst(), as: UTF8.self); more = false
                default: break
                }
            }
        }
        let mine = lock.withLock { let was = over; over = true; return was }
        link.close()
        ended(mine ? nil : why)
    }

    // Sent by a queue of its own: a slow network must not hold up the window, and old input is worth nothing
    private func input(_ what: Data) {
        guard lock.withLock({ if over || queued > 500 { return false }; queued += 1; return true }) else { return }
        sending.async { [self] in
            link.send(5, what)
            lock.withLock { queued -= 1 }
        }
    }
    private func input(_ kind: UInt8, _ a: UInt32, _ b: UInt32) {
        var m = Data([kind])
        for v in [a, b] { withUnsafeBytes(of: v.bigEndian) { m.append(contentsOf: $0) } }
        input(m)
    }
    func key(_ virtualKey: UInt8, _ down: Bool) { input(Data([1, virtualKey, down ? 1 : 0])) }
    func place(_ x: Float, _ y: Float) { input(2, x.bitPattern, y.bitPattern) }
    func move(_ x: Int32, _ y: Int32) { input(3, UInt32(bitPattern: x), UInt32(bitPattern: y)) }
    /// As Windows' MOUSEEVENTF_...
    func mouse(_ flags: UInt32, _ data: Int32) { input(4, flags, UInt32(bitPattern: data)) }
    /// The twelve bytes of XInput's XINPUT_GAMEPAD; empty: it is gone
    func gamepad(_ index: UInt8, _ state: [UInt8]) { input(Data([5, index] + state)) }
    func keyframe() { input(Data([6])) }
    func text(_ text: String) { input(Data([8]) + Data(text.utf8)) }
    /// The iPad's own screen goes black, or shows the game again
    func dark(_ on: Bool) { input(Data([10, on ? 1 : 0])) }

    func close() {
        guard lock.withLock({ if over { return false }; over = true; return true }) else { return }
        // After the last input: the iPad lets go of what is held
        sending.async { [self] in link.send(9, Data()); link.close() }
    }
}

/// Turns the stream into pictures.
final class Decoder {
    /// On the thread of `add`: the compressed picture, for recording
    var sample: (CMSampleBuffer, Bool) -> Void = { _, _ in }
    var picture: (CVPixelBuffer, Int64) -> Void = { _, _ in }
    /// A broken picture: ask for one that stands alone
    var broken: () -> Void = {}
    private var session: VTDecompressionSession?, format: CMVideoFormatDescription?, sps = Data(), pps = Data(), waiting = true

    static func units(_ data: Data) -> [Data] {
        data.withUnsafeBytes { raw -> [Data] in
            let p = raw.bindMemory(to: UInt8.self), n = p.count
            var all: [Data] = [], start = -1, i = 0
            func add(_ end: Int) {
                guard start >= 0 else { return }
                var end = end
                while end > start && p[end - 1] == 0 { end -= 1 }
                if end > start { all.append(Data(p[start..<end])) }
            }
            while i + 2 < n {
                if p[i + 2] > 1 { i += 3; continue }
                if p[i] == 0 && p[i + 1] == 0 && p[i + 2] == 1 { add(i); start = i + 3; i += 3 } else { i += 1 }
            }
            add(n)
            return all
        }
    }

    func add(_ data: Data, key: Bool, time: Int64, at now: Int64) {
        if waiting && !key { return }
        var body = Data(capacity: data.count + 16)
        for unit in Decoder.units(data) {
            switch unit[0] & 31 {
            case 7: if unit != sps { sps = unit; format = nil }
            case 8: if unit != pps { pps = unit; format = nil }
            case 9: break
            default:
                withUnsafeBytes(of: UInt32(unit.count).bigEndian) { body.append(contentsOf: $0) }
                body.append(unit)
            }
        }
        if format == nil && !makeFormat() { waiting = true; broken(); return }
        guard !body.isEmpty, let format, let session, let one = Decoder.buffer(body, format, now) else { return }
        waiting = false
        if !key, let list = CMSampleBufferGetSampleAttachmentsArray(one, createIfNecessary: true), CFArrayGetCount(list) > 0 {
            CFDictionarySetValue(unsafeBitCast(CFArrayGetValueAtIndex(list, 0), to: CFMutableDictionary.self), Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        sample(one, key)
        var bad = false
        let status = VTDecompressionSessionDecodeFrame(session, sampleBuffer: one, flags: [], infoFlagsOut: nil) { [self] status, _, image, _, _ in
            if status == noErr, let image { picture(image, time) } else if status != noErr { bad = true }
        }
        if status != noErr || bad { self.format = nil; waiting = true; broken() }
    }

    private func makeFormat() -> Bool {
        guard !sps.isEmpty, !pps.isEmpty else { return false }
        var made: CMFormatDescription?
        let status = sps.withUnsafeBytes { a in pps.withUnsafeBytes { b in
            CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: 2,
                parameterSetPointers: [a.bindMemory(to: UInt8.self).baseAddress!, b.bindMemory(to: UInt8.self).baseAddress!], parameterSetSizes: [a.count, b.count], nalUnitHeaderLength: 4, formatDescriptionOut: &made)
        } }
        guard status == noErr, let made else { return false }
        if let session { VTDecompressionSessionInvalidate(session) }
        session = nil
        let wish: [CFString: Any] = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true]
        guard VTDecompressionSessionCreate(allocator: nil, formatDescription: made, decoderSpecification: nil, imageBufferAttributes: wish as CFDictionary, outputCallback: nil, decompressionSessionOut: &session) == noErr, let session else { return false }
        VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        format = made
        return true
    }

    private static func buffer(_ body: Data, _ format: CMFormatDescription, _ now: Int64) -> CMSampleBuffer? {
        guard let block = block(body) else { return nil }
        var made: CMSampleBuffer?, size = body.count
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(value: now, timescale: 1_000_000), decodeTimeStamp: .invalid)
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &made)
        return made
    }
    static func block(_ body: Data) -> CMBlockBuffer? {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: body.count, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: body.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block,
              body.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: body.count) }) == noErr else { return nil }
        return block
    }

    func close() { if let session { VTDecompressionSessionInvalidate(session) }; session = nil; format = nil; waiting = true }
}

/// Plays the game's sound with as little delay as the Wi-Fi allows.
final class Speaker {
    private let engine = AVAudioEngine(), lock = NSLock()
    private var ring = [Float](repeating: 0, count: 48000), read = 0, filled = 0, playing = false
    var volume: Float = 1 { didSet { engine.mainMixerNode.outputVolume = volume } }

    init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        let source = AVAudioSourceNode(format: format) { [unowned self] _, _, frames, list in
            let out = UnsafeMutableAudioBufferListPointer(list), n = Int(frames)
            lock.lock()
            defer { lock.unlock() }
            // Starts with 40 ms in hand, and again after a gap
            if !playing && filled >= 1920 * 2 { playing = true }
            if playing && filled < n * 2 { playing = false }
            for i in 0..<n {
                for c in 0..<2 {
                    out[min(c, out.count - 1)].mData!.assumingMemoryBound(to: Float.self)[i] = playing ? ring[(read + i * 2 + c) % ring.count] : 0
                }
            }
            if playing { read = (read + n * 2) % ring.count; filled -= n * 2 }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        try? engine.start()
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .AVAudioEngineConfigurationChange, object: engine)
    }
    // Other headphones
    @objc private func changed() { DispatchQueue.main.async { [weak self] in try? self?.engine.start() } }

    func add(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        data.withUnsafeBytes { raw in
            for i in 0..<raw.count / 2 where filled < ring.count {
                ring[(read + filled) % ring.count] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768
                filled += 1
            }
        }
        // More than 160 ms came late: catch up
        if filled > 7680 * 2 { let drop = filled - 2880 * 2; read = (read + drop) % ring.count; filled -= drop }
    }
    func stop() { NotificationCenter.default.removeObserver(self); engine.stop() }
}

/// Writes the stream into an .mp4 as it came: the picture is not compressed a second time.
final class Movie {
    private let writer: AVAssetWriter, video: AVAssetWriterInput, sound: AVAssetWriterInput?
    private let begin: CMTime
    private(set) var good = true
    let url: URL
    static let pcm: CMAudioFormatDescription = {
        var about = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
        var made: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &about, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &made)
        return made!
    }()

    init(_ url: URL, first: CMSampleBuffer, withSound: Bool) throws {
        self.url = url
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        video = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: CMSampleBufferGetFormatDescription(first))
        video.expectsMediaDataInRealTime = true
        writer.add(video)
        if withSound {
            let one = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000], sourceFormatHint: Movie.pcm)
            one.expectsMediaDataInRealTime = true
            writer.add(one)
            sound = one
        } else { sound = nil }
        begin = CMSampleBufferGetPresentationTimeStamp(first)
        guard writer.startWriting() else { throw writer.error ?? PadError.said("The clip could not be written.") }
        writer.startSession(atSourceTime: begin)
    }

    func add(_ sample: CMSampleBuffer, to input: AVAssetWriterInput) {
        guard good else { return }
        for _ in 0..<2000 where !input.isReadyForMoreMediaData { usleep(1000) }
        if !input.isReadyForMoreMediaData || !input.append(sample) { good = false }
    }
    func add(video sample: CMSampleBuffer) { add(sample, to: video) }
    func add(audio sample: CMSampleBuffer) { if let sound, CMSampleBufferGetPresentationTimeStamp(sample) >= begin { add(sample, to: sound) } }

    func finish() async throws -> URL {
        video.markAsFinished()
        sound?.markAsFinished()
        await writer.finishWriting()
        guard good, writer.status == .completed else { try? FileManager.default.removeItem(at: url); throw writer.error ?? PadError.said("The clip could not be written.") }
        return url
    }
}

/// Keeps the last seconds for clips and records.
final class Recorder: @unchecked Sendable {
    var keep = 30
    private let queue = DispatchQueue(label: "crystall.record", qos: .utility)
    private var kept: [(sample: CMSampleBuffer, video: Bool, key: Bool, time: Int64)] = [], movie: Movie?, wanted: URL?, soundEnd: Int64 = 0

    func video(_ sample: CMSampleBuffer, key: Bool, at now: Int64) {
        queue.async { [self] in
            if let url = wanted, key {
                wanted = nil
                movie = try? Movie(url, first: sample, withSound: now - soundEnd < 2_000_000)
            }
            movie?.add(video: sample)
            store(sample, true, key, now)
        }
    }
    func audio(_ data: Data, at now: Int64) {
        queue.async { [self] in
            // One after the other without gaps; only when the clocks went apart anew
            let frames = data.count / 4, length = Int64(frames) * 1_000_000 / 48000
            let time = abs(now - length - soundEnd) < 100_000 ? soundEnd : now - length
            soundEnd = time + length
            guard frames > 0, let block = Decoder.block(data) else { return }
            var made: CMSampleBuffer?
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: Movie.pcm, sampleCount: frames, presentationTimeStamp: CMTime(value: time, timescale: 1_000_000), packetDescriptions: nil, sampleBufferOut: &made)
            guard let made else { return }
            movie?.add(audio: made)
            store(made, false, false, time)
        }
    }
    private func store(_ sample: CMSampleBuffer, _ video: Bool, _ key: Bool, _ time: Int64) {
        guard keep > 0 else { kept = []; return }
        kept.append((sample, video, key, time))
        // Everything before the last picture that stands alone and is old enough can go
        guard video, key, let old = kept.lastIndex(where: { $0.key && $0.time <= time - Int64(keep) * 1_000_000 }), old > 0 else { return }
        kept.removeFirst(old)
    }

    func start(_ url: URL) { queue.async { self.wanted = url } }
    func stop() async throws -> URL? {
        let one: Movie? = await withCheckedContinuation { done in queue.async { let m = self.movie; self.movie = nil; self.wanted = nil; done.resume(returning: m) } }
        guard let one else { throw PadError.said("The recording was too short, or its folder cannot be written.") }
        return try await one.finish()
    }
    func saveLast(_ url: URL) async throws -> URL {
        let all = await withCheckedContinuation { done in queue.async { done.resume(returning: self.kept) } }
        guard let last = all.last, let from = all.lastIndex(where: { $0.key && $0.time <= last.time - Int64(self.keep) * 1_000_000 }) ?? all.firstIndex(where: { $0.key }) else { throw PadError.said("There is nothing to save yet.") }
        let part = all[from...]
        let movie = try Movie(url, first: part.first!.sample, withSound: part.contains { !$0.video })
        try await Pad.on(DispatchQueue.global(qos: .userInitiated)) { for one in part { if one.video { movie.add(video: one.sample) } else { movie.add(audio: one.sample) } } }
        return try await movie.finish()
    }
}

//
//  RunData.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 12.12.2026.
//

import Foundation

/// One quantity of the BNO055 row. Offsets follow sensor.read_row:
/// accel(3) lin_acc(3) gravity(3) gyro(3) euler(3) quat(4) = 19 × Int16
nonisolated enum Channel: String, CaseIterable, Identifiable, Sendable {
    case linAcc = "Lin acc", accel = "Accel", gyro = "Gyro", euler = "Euler", gravity = "Gravity"

    var id: Self { self }

    /// column of the first (x) component inside the 19 values
    var offset: Int {
        switch self {
        case .accel: 0
        case .linAcc: 3
        case .gravity: 6
        case .gyro: 9
        case .euler: 12
        }
    }

    /// 0...4, used to address the aggregates
    var index: Int { offset / 3 }

    /// int16 → physical unit (same as SkiProtocol.scale…)
    var scale: Float {
        switch self {
        case .gyro, .euler: 16
        default: 100
        }
    }

    var unit: String {
        switch self {
        case .gyro: "°/s"
        case .euler: "°"
        default: "m/s²"
        }
    }

    var axisNames: [String] { self == .euler ? ["head", "roll", "pitch"] : ["x", "y", "z"] }
}

/// One point on the chart: the mean of a time bucket plus its min–max band.
nonisolated struct Bucket: Sendable {
    let t: Double
    let mean: Float
    let lo: Float
    let hi: Float
}

/// Where a data packet sits in the file, and when its first row was measured.
nonisolated struct PacketRef: Sendable {
    let offset: Int     // byte offset of the first row
    let rows: Int
    let t: Double       // seconds since run start, phone clock
}

/// One sensor of one run: index + aggregates, raw bytes stay in the mapped file.
nonisolated struct SensorFile: Identifiable, Sendable {
    static let keys = 20             // 5 channels × (x, y, z, |v|)
    static let rowSize = 42          // <I19h

    let side: String
    let data: Data                   // memory-mapped .bin
    let packets: [PacketRef]
    let startMs: Double              // phone ms at run start (file header)
    let offsetMs: Double             // phone − sensor clock
    let duration: Double

    let binSeconds: Double
    let binCount: [Int32]            // rows per bin
    let binSum: [Float]              // bin * keys + key
    let binMin: [Float]
    let binMax: [Float]

    let syncs: Int
    let syncDelayMs: Double?         // best round trip; nil = no sync, rough timing
    let lostPackets: Int

    var id: String { side }

    static func key(_ ch: Channel, axis: Int) -> Int { ch.index * 4 + axis }

    func time(sensorMs: UInt32) -> Double { (Double(sensorMs) + offsetMs - startMs) / 1000 }

    func peak(_ ch: Channel) -> Float {
        let k = Self.key(ch, axis: 3)
        var m: Float = 0
        for b in binCount.indices where binCount[b] > 0 { m = max(m, binMax[b * Self.keys + k]) }
        return m
    }

    /// At most `n` buckets for the range. Short ranges come from the raw rows,
    /// long ones from the 1 s aggregates.
    func buckets(_ ch: Channel, axis: Int, in range: ClosedRange<Double>, max n: Int, raw: Bool) -> [Bucket] {
        raw ? rawBuckets(ch, axis: axis, in: range, max: n)
            : aggregateBuckets(ch, axis: axis, in: range, max: n)
    }

    // MARK: raw path: decode only the packets inside the range

    private func rawBuckets(_ ch: Channel, axis: Int, in range: ClosedRange<Double>, max n: Int) -> [Bucket] {
        var acc = Accumulator(range: range, n: n)
        var i = max(firstPacket(after: range.lowerBound) - 1, 0)
        data.withUnsafeBytes { p in
            while i < packets.count, packets[i].t <= range.upperBound {
                let ref = packets[i]
                for r in 0..<ref.rows {
                    let o = ref.offset + r * Self.rowSize
                    let t = time(sensorMs: RunLoader.u32(p, o))
                    if range.contains(t) {
                        let v = RunLoader.value(p, row: o, channel: ch, axis: axis)
                        acc.add(t: t, lo: v, hi: v, sum: v, count: 1)
                    }
                }
                i += 1
            }
        }
        return acc.buckets()
    }

    private func firstPacket(after t: Double) -> Int {
        var lo = 0, hi = packets.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if packets[mid].t < t { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    // MARK: aggregate path: merge the 1 s bins

    private func aggregateBuckets(_ ch: Channel, axis: Int, in range: ClosedRange<Double>, max n: Int) -> [Bucket] {
        var acc = Accumulator(range: range, n: n)
        let k = Self.key(ch, axis: axis)
        let first = max(Int(range.lowerBound / binSeconds), 0)
        let last = min(Int(range.upperBound / binSeconds), binCount.count - 1)
        guard first <= last else { return [] }
        for b in first...last where binCount[b] > 0 {
            let i = b * Self.keys + k
            acc.add(t: (Double(b) + 0.5) * binSeconds,
                    lo: binMin[i], hi: binMax[i], sum: binSum[i], count: binCount[b])
        }
        return acc.buckets()
    }
}

/// Collects values into n equal-width time buckets (mean, min, max).
nonisolated struct Accumulator {
    let range: ClosedRange<Double>
    let n: Int
    private var tSum: [Double], sum: [Float], lo: [Float], hi: [Float], count: [Int32]

    init(range: ClosedRange<Double>, n: Int) {
        self.range = range
        self.n = n
        tSum = Array(repeating: 0, count: n)
        sum = Array(repeating: 0, count: n)
        lo = Array(repeating: .infinity, count: n)
        hi = Array(repeating: -.infinity, count: n)
        count = Array(repeating: 0, count: n)
    }

    mutating func add(t: Double, lo l: Float, hi h: Float, sum s: Float, count c: Int32) {
        let width = max(range.upperBound - range.lowerBound, 1e-9)
        let b = min(max(Int((t - range.lowerBound) / width * Double(n)), 0), n - 1)
        tSum[b] += t * Double(c)
        sum[b] += s
        lo[b] = min(lo[b], l)
        hi[b] = max(hi[b], h)
        count[b] += c
    }

    func buckets() -> [Bucket] {
        (0..<n).compactMap { b in
            guard count[b] > 0 else { return nil }   // no data (gap): skip
            let c = Float(count[b])
            return Bucket(t: tSum[b] / Double(count[b]), mean: sum[b] / c, lo: lo[b], hi: hi[b])
        }
    }
}

nonisolated enum RunLoader {
    static let packetHeader = 4      // <I seq
    static let infoSize = 11         // <6s1sBBH
    static let fileHeader = 4 + 1 + infoSize + 8   // "SKIR" + version + info + startMs = 24
    static let binSeconds = 1.0

    // MARK: listing

    static var sessionsRoot: URL { URL.documentsDirectory.appending(path: "sessions") }

    static func sessions() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: sessionsRoot, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }   // newest first
    }

    /// run numbers found in raw/, from names like run_003_L.bin
    static func runs(in session: URL) -> [Int] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: session.appending(path: "raw").path())) ?? []
        let numbers = names.compactMap { name -> Int? in
            guard name.hasPrefix("run_"), name.hasSuffix(".bin") else { return nil }
            return Int(name.dropFirst(4).prefix(3))
        }
        return Set(numbers).sorted()
    }

    // MARK: opening

    static func load(session: URL, run: Int) -> [SensorFile] {
        let dir = session.appending(path: "raw")
        let prefix = String(format: "run_%03d_", run)
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "bin" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap(open)
    }

    static func open(_ url: URL) -> SensorFile? {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped),
              data.count >= fileHeader, data.prefix(4) == Data("SKIR".utf8) else { return nil }
        let side = url.deletingPathExtension().lastPathComponent
            .split(separator: "_").last.map(String.init) ?? "?"

        return data.withUnsafeBytes { p -> SensorFile? in
            let version = p[4]
            let startMs = Double(u64(p, 5 + infoSize))

            // Pass 1: walk the records, remember where each packet is, evaluate syncs
            var refs: [(offset: Int, rows: Int, sensorMs: UInt32)] = []
            var fallbackOffset: Double?                  // first packet: includes BLE latency
            var best: (offset: Double, delay: Double)?   // sync with the shortest round trip
            var syncs = 0, lost = 0
            var lastSeq: UInt32?

            var o = fileHeader
            while o < p.count {
                // record: [type u8 (v2+)] [len u16] [phone rx ms u64] [payload]
                let type: UInt8
                if version >= 2 { type = p[o]; o += 1 } else { type = 1 }
                guard o + 10 <= p.count else { break }
                let len = Int(u16(p, o))
                let rxMs = Double(u64(p, o + 2))
                let body = o + 10
                o = body + len
                guard o <= p.count else { break }

                switch type {
                case 1 where len >= packetHeader + SensorFile.rowSize:     // data packet
                    let seq = u32(p, body)
                    if let last = lastSeq, seq > last + 1 { lost += Int(seq - last - 1) }
                    lastSeq = seq
                    let rows = (len - packetHeader) / SensorFile.rowSize
                    let first = body + packetHeader
                    refs.append((first, rows, u32(p, first)))
                    if fallbackOffset == nil {
                        let lastRowMs = u32(p, first + (rows - 1) * SensorFile.rowSize)
                        fallbackOffset = rxMs - Double(lastRowMs)
                    }

                case 2 where len >= 16:                  // sync reply <QII, phone rx = t4
                    let t1 = Double(u64(p, body)), t2 = Double(u32(p, body + 8)), t3 = Double(u32(p, body + 12))
                    let offset = ((t1 - t2) + (rxMs - t3)) / 2   // phone − sensor
                    let delay = (rxMs - t1) - (t3 - t2)          // pure transport time
                    syncs += 1
                    if best == nil || delay < best!.delay { best = (offset, delay) }

                default:
                    break
                }
            }
            guard let lastRef = refs.last else { return nil }

            let offsetMs = best?.offset ?? fallbackOffset ?? 0
            func time(_ ms: UInt32) -> Double { (Double(ms) + offsetMs - startMs) / 1000 }
            let end = time(u32(p, lastRef.offset + (lastRef.rows - 1) * SensorFile.rowSize))

            // Pass 2: aggregate every row into 1 s bins (mean, min, max of all 20 keys)
            let keys = SensorFile.keys
            let nBins = max(Int(end / binSeconds) + 1, 1)
            var count = [Int32](repeating: 0, count: nBins)
            var sum = [Float](repeating: 0, count: nBins * keys)
            var mn = [Float](repeating: .infinity, count: nBins * keys)
            var mx = [Float](repeating: -.infinity, count: nBins * keys)
            var v = [Float](repeating: 0, count: keys)

            for ref in refs {
                for r in 0..<ref.rows {
                    let row = ref.offset + r * SensorFile.rowSize
                    let b = min(max(Int(time(u32(p, row)) / binSeconds), 0), nBins - 1)
                    decodeAll(p, row: row, into: &v)
                    count[b] += 1
                    for k in 0..<keys {
                        let i = b * keys + k
                        sum[i] += v[k]
                        mn[i] = min(mn[i], v[k])
                        mx[i] = max(mx[i], v[k])
                    }
                }
            }

            return SensorFile(
                side: side, data: data,
                packets: refs.map { PacketRef(offset: $0.offset, rows: $0.rows, t: time($0.sensorMs)) },
                startMs: startMs, offsetMs: offsetMs, duration: end,
                binSeconds: binSeconds, binCount: count, binSum: sum, binMin: mn, binMax: mx,
                syncs: syncs, syncDelayMs: best?.delay, lostPackets: lost)
        }
    }

    // MARK: byte helpers (little-endian)

    static func u16(_ p: UnsafeRawBufferPointer, _ o: Int) -> UInt16 {
        UInt16(littleEndian: p.loadUnaligned(fromByteOffset: o, as: UInt16.self))
    }
    static func u32(_ p: UnsafeRawBufferPointer, _ o: Int) -> UInt32 {
        UInt32(littleEndian: p.loadUnaligned(fromByteOffset: o, as: UInt32.self))
    }
    static func u64(_ p: UnsafeRawBufferPointer, _ o: Int) -> UInt64 {
        UInt64(littleEndian: p.loadUnaligned(fromByteOffset: o, as: UInt64.self))
    }
    static func i16(_ p: UnsafeRawBufferPointer, _ o: Int) -> Int16 {
        Int16(littleEndian: p.loadUnaligned(fromByteOffset: o, as: Int16.self))
    }

    /// one value of one row; axis 3 = magnitude
    static func value(_ p: UnsafeRawBufferPointer, row o: Int, channel ch: Channel, axis: Int) -> Float {
        func comp(_ a: Int) -> Float { Float(i16(p, o + 4 + 2 * (ch.offset + a))) / ch.scale }
        if axis < 3 { return comp(axis) }
        let x = comp(0), y = comp(1), z = comp(2)
        return (x * x + y * y + z * z).squareRoot()
    }

    /// all 20 keys of one row
    static func decodeAll(_ p: UnsafeRawBufferPointer, row o: Int, into v: inout [Float]) {
        for ch in Channel.allCases {
            var sq: Float = 0
            for a in 0..<3 {
                let x = Float(i16(p, o + 4 + 2 * (ch.offset + a))) / ch.scale
                v[ch.index * 4 + a] = x
                sq += x * x
            }
            v[ch.index * 4 + 3] = sq.squareRoot()
        }
    }
}
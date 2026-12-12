//
//  FileReader.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 12.12.2026.
//

import Foundation

struct RecordingHeader {
    let fileVersion: UInt8
    let info: SensorInfo?
    let startMs: UInt64
    var startDate: Date { Date(timeIntervalSince1970: Double(startMs) / 1000) }
}

struct RecordingFile {
    let url: URL
    let header: RecordingHeader
    let packetCount: Int
    let rowCount: Int
    let lostPackets: Int
    let lastRows: [SensorRow]

    /**
     
     Reads a .bin file (PROTOCOL.md: File format) and keeps the last `n` rows. we define it as 20
     */
    static func load(_ url: URL, keepLast n: Int = 20) -> RecordingFile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        var r = ByteReader(data)

        guard r.readData(4) == Data("SKIR".utf8),
              let version = r.read(UInt8.self),
              let infoBytes = r.readData(SkiProtocol.infoSize),
              let startMs = r.read(UInt64.self) else { return nil }

        var rows: [SensorRow] = []
        var packets = 0, total = 0, lost = 0
        var lastSeq: UInt32?

        while let length = r.read(UInt16.self),
              let _ = r.read(UInt64.self),                    // phone_rx_ms (not needed here)
              let packetData = r.readData(Int(length)) {
            guard let packet = RowDecoder.decodePacket(packetData) else { continue }
            packets += 1
            total += packet.rows.count
            if let last = lastSeq, packet.seq > last + 1 { lost += Int(packet.seq - last - 1) }
            lastSeq = packet.seq

            rows.append(contentsOf: packet.rows)
            if rows.count > n { rows.removeFirst(rows.count - n) }
        }

        return RecordingFile(
            url: url,
            header: RecordingHeader(fileVersion: version, info: SensorInfo(data: infoBytes), startMs: startMs),
            packetCount: packets, rowCount: total, lostPackets: lost, lastRows: rows)
    }
}

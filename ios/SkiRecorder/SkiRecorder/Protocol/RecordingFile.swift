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
    let syncCount: Int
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

        var syncs = 0
        while r.remaining > 0 {
            let type: UInt8
            if version >= 2 {
                guard let t = r.read(UInt8.self) else { break }
                type = t
            } else {
                type = 1
            }
            guard let length = r.read(UInt16.self),
                let _ = r.read(UInt64.self),
                let payload = r.readData(Int(length)) else { break }

            switch type {
            case 1:
                guard let packet = RowDecoder.decodePacket(payload) else { continue }
                packets += 1
                total += packet.rows.count
                if let last = lastSeq, packet.seq > last + 1 { lost += Int(packet.seq - last - 1) }
                lastSeq = packet.seq

                rows.append(contentsOf: packet.rows)
                if rows.count > n { rows.removeFirst(rows.count - n) }
            case 2:
                syncs += 1
            default:
                continue
            }
        }

    return RecordingFile(
        url: url,
        header: RecordingHeader(fileVersion: version, info: SensorInfo(data: infoBytes), startMs: startMs),
        packetCount: packets, rowCount: total, lostPackets: lost, syncCount: syncs, lastRows: rows)
    }
}

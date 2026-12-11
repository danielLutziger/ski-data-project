//
//  RowDecoder.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//
import Foundation

struct Packet {
    let seq: UInt32
    let rows: [SensorRow]
}

enum RowDecoder {

    /// One TX notification = 4-byte seq header + N rows of 42 bytes.
    /// An incomplete row at the end is ignored.
    static func decodePacket(_ data: Data) -> Packet? {
        guard data.count >= SkiProtocol.headerSize else { return nil }

        let seq = data.withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 0, as: UInt32.self))
        }

        var rows: [SensorRow] = []
        var offset = SkiProtocol.headerSize
        while offset + SkiProtocol.rowSize <= data.count {
            rows.append(row(in: data, at: offset))
            offset += SkiProtocol.rowSize
        }
        return Packet(seq: seq, rows: rows)
    }

    /// One row starting at byte offset `o`:
    /// t_ms (UInt32) followed by 19 Int16 values, divided by their scale factors.
    private static func row(in data: Data, at o: Int) -> SensorRow {
        data.withUnsafeBytes { buf in
            func i16(_ i: Int) -> Double {
                Double(Int16(littleEndian:
                    buf.loadUnaligned(fromByteOffset: o + 4 + i * 2, as: Int16.self)))
            }
            func vec(_ start: Int, _ n: Int, _ scale: Double) -> [Double] {
                (0..<n).map { i16(start + $0) / scale }
            }

            let t = UInt32(littleEndian:
                buf.loadUnaligned(fromByteOffset: o, as: UInt32.self))

            return SensorRow(
                t: t,
                accel:   vec(0,  3, SkiProtocol.scaleAcc),
                linAcc:  vec(3,  3, SkiProtocol.scaleAcc),
                gravity: vec(6,  3, SkiProtocol.scaleAcc),
                gyro:    vec(9,  3, SkiProtocol.scaleGyro),
                euler:   vec(12, 3, SkiProtocol.scaleEuler),
                quat:    vec(15, 4, SkiProtocol.scaleQuat))
        }
    }
}

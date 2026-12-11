//
//  SensorInfo.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 12.12.2026.
//

import Foundation

struct SensorInfo {
    let deviceID: String       // hex, e.g. "30eda05b1e78"
    let side: String           // "L" / "R"
    let firmwareVersion: Int
    let formatVersion: Int
    let hz: Int

    init?(data: Data) { // this might work or not -> we can let it fail
        guard data.count >= SkiProtocol.infoSize else { return nil }
        let b = [UInt8](data)
        deviceID = b[0..<6].map { String(format: "%02x", $0) }.joined()
        side = String(UnicodeScalar(b[6]))
        firmwareVersion = Int(b[7])
        formatVersion = Int(b[8])
        hz = Int(UInt16(b[9]) | UInt16(b[10]) << 8)    // little-endian
    }
}

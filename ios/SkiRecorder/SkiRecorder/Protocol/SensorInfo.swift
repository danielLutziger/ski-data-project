//
//  SensorInfo.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 12.12.2026.
//

import Foundation

struct SensorInfo {
    let deviceID: String
    let side: String
    let firmwareVersion: Int
    let formatVersion: Int
    let hz: Int

    // from the 11 INFO bytes (BLE)
    init?(data: Data) {
        guard data.count >= SkiProtocol.infoSize else { return nil }
        let b = [UInt8](data)
        deviceID = b[0..<6].map { String(format: "%02x", $0) }.joined()
        side = String(UnicodeScalar(b[6]))
        firmwareVersion = Int(b[7])
        formatVersion = Int(b[8])
        hz = Int(UInt16(b[9]) | UInt16(b[10]) << 8)
    }

    // from known values (previews, tests)
    init(deviceID: String, side: String, firmwareVersion: Int, formatVersion: Int, hz: Int) {
        self.deviceID = deviceID
        self.side = side
        self.firmwareVersion = firmwareVersion
        self.formatVersion = formatVersion
        self.hz = hz
    }
}

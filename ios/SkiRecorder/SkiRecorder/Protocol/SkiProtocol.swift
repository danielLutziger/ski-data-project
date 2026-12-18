//
//  SkiProtocol.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//

import CoreBluetooth

enum SkiProtocol {
    static let serviceUUID = CBUUID(string: "c11e3001-28c5-4e60-af17-e3db1ceb992b")
    static let rxUUID      = CBUUID(string: "c11e3002-28c5-4e60-af17-e3db1ceb992b")
    static let txUUID      = CBUUID(string: "c11e3003-28c5-4e60-af17-e3db1ceb992b")
    static let infoUUID    = CBUUID(string: "c11e3004-28c5-4e60-af17-e3db1ceb992b")
    static let syncUUID    = CBUUID(string: "c11e3005-28c5-4e60-af17-e3db1ceb992b")

    static let namePrefix    = "SkiSensor"
    static let expectedSensors = 2
    static let formatVersion = 3
    static let syncBurst = 5
    static let syncIntervalMs: UInt64 = 30_000
    static let headerSize    = 4
    static let infoSize      = 11

    // bytes
    static let rowSize    = 42        // 4 (UInt32) + 19 x 2 (Int16) - to be extended
    static let scaleAcc   = 100.0     // accel, lin_acc, gravity
    static let scaleGyro  = 16.0
    static let scaleEuler = 16.0
    static let scaleQuat  = 16384.0

    static let cmdStart = Data("S".utf8)
    static let cmdStop  = Data("X".utf8)

    static func cmdSync(phoneMs: UInt64) -> Data {
        var d = Data("T".utf8)
        d.appendLE(phoneMs)
        return d
    }
}

extension UInt64 {
    static var nowMs: UInt64 { UInt64(Date().timeIntervalSince1970 * 1000) }
}
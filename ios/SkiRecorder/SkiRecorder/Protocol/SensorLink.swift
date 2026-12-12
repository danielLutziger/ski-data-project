//
//  SensorLink.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//
import CoreBluetooth

@Observable
final class SensorLink {
    let peripheral: CBPeripheral
    var rx: CBCharacteristic?
    var tx: CBCharacteristic?
    var packetCount = 0          // for the card indication
    var info: SensorInfo?
    var rowCount = 0
    var lastRow: SensorRow?
    var lastSeq: UInt32?
    var lostPackets = 0
    var infoBytes: Data?

    init(peripheral: CBPeripheral) { self.peripheral = peripheral }

    var isReady: Bool { rx != nil && tx != nil }
}

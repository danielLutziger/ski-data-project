//
//  Sensor.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//
import CoreBluetooth

struct DiscoveredSensor: Identifiable {
    let id: UUID                 // = peripheral.identifier
    let name: String             // the advertised name
    let rssi: Int                // signal strength in dBm
}

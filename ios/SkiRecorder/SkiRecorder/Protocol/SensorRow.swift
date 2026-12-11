//
//  SensorRow.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//

struct SensorRow {
    let t: UInt32            // ms since start
    let accel: [Double]      // m/s²
    let linAcc: [Double]
    let gravity: [Double]
    let gyro: [Double]       // °/s
    let euler: [Double]      // °
    let quat: [Double]       // w, x, y, z
}

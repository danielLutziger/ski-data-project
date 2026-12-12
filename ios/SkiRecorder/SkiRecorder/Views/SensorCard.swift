//
//  SensorCard.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//
import SwiftUI

struct SensorCard: View {
    let sensor: DiscoveredSensor
    let state: LinkState
    let info: SensorInfo?
    let lastRow: SensorRow?
    let rowCount: Int
    let lostPackets: Int

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(sensor.name)
                    .font(.headline)

                if let info {
                    Text("\(info.side) · \(info.deviceID) · \(info.hz) Hz")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(sensor.rssi) dBm")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                if state == .connected, let row = lastRow {
                    Text(String(format: "roll %.1f° · pitch %.1f° · |a| %.1f",
                                row.euler[1], row.euler[2],
                                (row.linAcc.map { $0 * $0 }.reduce(0, +)).squareRoot()))
                        .font(.caption.monospacedDigit())
                }
                
                if state == .connected {
                    Text("\(rowCount) rows · \(lostPackets) lost")
                        .font(.caption)
                        .foregroundStyle(lostPackets > 0 ? .orange : .primary)
                }
            }

            Spacer()

            Circle()
                .fill(dotColor)
                .frame(width: 12, height: 12)
        }
        .padding()
        .background(Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 12))
    }

    private var dotColor: Color {
        switch state {
        case .disconnected: .red
        case .connecting:   .orange
        case .connected:    .green
        }
    }
}

#Preview {
    VStack(spacing: 12) {
        SensorCard(
            sensor: .init(id: UUID(), name: "SkiSensor-L", rssi: -58),
            state: .connected,
            info: SensorInfo(deviceID: "30eda05b1e78", side: "L",
                             firmwareVersion: 2, formatVersion: 2, hz: 50),
            lastRow: nil,
            rowCount: 1520,
            lostPackets: 0)

        SensorCard(
            sensor: .init(id: UUID(), name: "SkiSensor-R", rssi: -71),
            state: .connecting,
            info: nil,
            lastRow: nil,
            rowCount: 0,
            lostPackets: 0)

        SensorCard(
            sensor: .init(id: UUID(), name: "SkiSensor-R", rssi: -80),
            state: .disconnected,
            info: nil,
            lastRow: nil,
            rowCount: 0,
            lostPackets: 3)
    }
    .padding()
}

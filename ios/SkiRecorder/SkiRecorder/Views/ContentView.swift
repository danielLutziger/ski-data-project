//
//  ContentView.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//

import SwiftUI

struct ContentView: View {
    @Environment(BLEManager.self) var ble   // shared bluetooth manager
    @State private var showLabels = false
    
    var body: some View {
        
        ScrollView {
            VStack(spacing: 12) {
                ForEach(ble.sensors) { sensor in
                    let link = ble.links[sensor.id]

                    SensorCard(sensor: sensor,
                               state: ble.state(for: sensor.id),
                               info: link?.info,
                               rowCount: link?.rowCount ?? 0,
                               lostPackets: link?.lostPackets ?? 0)
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                        .onTapGesture { ble.connect(sensor.id) }
                        .onLongPressGesture { ble.disconnect(sensor.id) }
                }

                HStack(spacing: 12) {
                    Button("Start run") { ble.startRun() }
                        .buttonStyle(.borderedProminent)
                    Button("Stop run") { ble.stopRun() }
                        .buttonStyle(.bordered)
                }
                .disabled(!ble.isConnected)
                .padding(.top, 8)
            }
            .padding()
        }
                
        VStack(spacing: 20) {
            Text(ble.isConnected ? "Connected" : "Searching…")
            Button("Start run") { ble.startRun() }
            Button("Stop run")  { ble.stopRun() }
        }
        .disabled(!ble.isConnected)
    }
    
}

#Preview {
    ContentView().environment(BLEManager())
}

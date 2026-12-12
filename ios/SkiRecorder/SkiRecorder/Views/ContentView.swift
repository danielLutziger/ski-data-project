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
    @State private var tapCount = 0
    @State private var pressCount = 0
    
    var body: some View {
        
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if ble.isScanning {
                        HStack { ProgressView(); Text("Searching…") }
                            .foregroundStyle(.secondary)
                    } else if ble.sensors.isEmpty {
                        Text("No sensors found – pull down to search")
                            .foregroundStyle(.secondary)
                    }

                    ForEach(ble.sensors) { sensor in
                        let link = ble.links[sensor.id]

                        SensorCard(sensor: sensor,
                                   state: ble.state(for: sensor.id),
                                   info: link?.info,
                                   lastRow: link?.lastRow,
                                   rowCount: link?.rowCount ?? 0,
                                   lostPackets: link?.lostPackets ?? 0)
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                            .onTapGesture {
                                tapCount += 1
                                ble.connect(sensor.id)
                            }
                            .onLongPressGesture {
                                pressCount += 1
                                ble.disconnect(sensor.id)
                            }
                    }

                    HStack(spacing: 12) {
                        Button("Start run") { ble.startRun() }
                            .buttonStyle(.borderedProminent)
                        Button("Stop run") {
                            ble.stopRun()
                            showLabels = true
                        }
                        .buttonStyle(.bordered)
                    }
                    .disabled(!ble.isConnected)
                    .padding(.top, 8)
                    
                    NavigationLink {
                         DataPreviewView()
                     } label: {
                         HStack {
                             Image(systemName: "doc.text.magnifyingglass")
                             Text("Latest session")
                             Spacer()
                             Image(systemName: "chevron.right").foregroundStyle(.secondary)
                         }
                         .padding()
                         .background(Color(.secondarySystemBackground),
                                     in: RoundedRectangle(cornerRadius: 12))
                     }
                     .buttonStyle(.plain)
                }
                .padding()
            }
            .navigationTitle("SkiRecorder")
            .sensoryFeedback(.impact(weight: .light), trigger: tapCount)
            .sensoryFeedback(.impact(weight: .heavy), trigger: pressCount)
            .sensoryFeedback(.success, trigger: ble.readyCount)
            .refreshable {
                ble.startScan()
                try? await Task.sleep(for: .seconds(1.5))
            }
            .sheet(isPresented: $showLabels) {
                LabelSheetView(recorder: ble.recorder)
            }
        }
    }
}

#Preview {
    ContentView().environment(BLEManager())
}

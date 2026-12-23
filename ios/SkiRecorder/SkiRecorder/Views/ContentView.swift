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
                // Sensors
                VStack(spacing: 28) {
                    GroupHeader("Sensors")
                    if ble.isScanning {
                        HStack { ProgressView(); Text("Searching…") }
                            .foregroundStyle(.secondary)
                    } else if ble.sensors.isEmpty {
                        Text("No sensors found – pull down to search")
                            .foregroundStyle(.secondary)
                    }
                    VStack(spacing: 8) {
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
                    }

                    VStack(spacing: 12) {
                        GroupHeader("Run")
                        HStack(spacing: 12) {
                            RunButton(title: "Start", icon: "play.fill") {
                                ble.startRun()
                            }
                            RunButton(title: "Stop", icon: "stop.fill") {
                                ble.stopRun()
                                showLabels = true
                            }
                        }
                        .disabled(!ble.isConnected)
                        .opacity(ble.isConnected ? 1 : 0.4)
                    }
                    
                    VStack(spacing: 12) {
                        GroupHeader("Data")

                        NavigationLink {
                            VisualizeView()
                        } label: {
                            HStack {
                                Image(systemName: "chart.xyaxis.line")
                                Text("Visualize")
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .card()
                        }

                        NavigationLink {
                            DataPreviewView()
                        } label: {
                            HStack {
                                Image(systemName: "doc.text.magnifyingglass")
                                Text("Latest session")
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .card()
                        }
                    }
                    .buttonStyle(.plain)

                                        
                    VStack(spacing: 12) {
                        GroupHeader("Data")
                        .buttonStyle(.plain)
                    }

                    SyncSection()

                }
                .padding()
            }
            .navigationTitle("SkiRecorder")
            .toolbar(.hidden, for: .navigationBar)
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


struct GroupHeader: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    ContentView().environment(BLEManager())
}

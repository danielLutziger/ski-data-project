//
//  DataPreviewView.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//

import SwiftUI

struct DataPreviewView: View {
    @State private var session: URL?
    @State private var left: RecordingFile?
    @State private var right: RecordingFile?

    var body: some View {
        VStack(spacing: 0) {
            SensorFileSection(title: "SkiSensor-L", file: left)
            Divider()
            SensorFileSection(title: "SkiSensor-R", file: right)
        }
        .navigationTitle(session?.lastPathComponent ?? "No session")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Reload", systemImage: "arrow.clockwise", action: load)
        }
        .onAppear(perform: load)
    }

    private func load() {
        session = SessionStore.latestSession()
        guard let session else { left = nil; right = nil; return }
        left  = SessionStore.latestRun(in: session, side: "L").flatMap { RecordingFile.load($0) }
        right = SessionStore.latestRun(in: session, side: "R").flatMap { RecordingFile.load($0) }
    }
}

struct SensorFileSection: View {
    let title: String
    let file: RecordingFile?

    var body: some View {
        List {
            Section {
                if let file {
                    LabeledContent("File", value: file.url.lastPathComponent)
                    LabeledContent("Device", value: file.header.info?.deviceID ?? "–")
                    LabeledContent("Format / FW",
                                   value: "v\(file.header.info?.formatVersion ?? 0) / \(file.header.info?.firmwareVersion ?? 0)")
                    LabeledContent("Started",
                                   value: file.header.startDate.formatted(date: .omitted, time: .standard))
                    LabeledContent("Rows · lost", value: "\(file.rowCount) · \(file.lostPackets)")
                } else {
                    Text("No recording for this sensor").foregroundStyle(.secondary)
                }
            } header: {
                Text(title).font(.headline)
            }

            if let file {
                Section("Latest rows") {
                    Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 2) {
                        GridRow {
                            Text("t [s]"); Text("roll"); Text("pitch"); Text("|a|")
                        }
                        .foregroundStyle(.secondary)

                        ForEach(Array(file.lastRows.reversed().enumerated()), id: \.offset) { _, row in
                            GridRow {
                                Text(String(format: "%.2f", Double(row.t) / 1000))
                                Text(String(format: "%.1f°", row.euler[1]))
                                Text(String(format: "%.1f°", row.euler[2]))
                                Text(String(format: "%.2f", row.linAccMagnitude))
                            }
                        }
                    }
                    .font(.caption2.monospacedDigit())
                }

                Section("GPS") {
                    Text("No GPS data yet").foregroundStyle(.secondary)
                }
                Section("Labels") {
                    Text("No labels for this session yet").foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

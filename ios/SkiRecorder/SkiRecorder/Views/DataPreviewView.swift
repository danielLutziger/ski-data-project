//
//  DataPreviewView.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//

import SwiftUI

struct DataPreviewView: View {
    @State private var session: URL?
    @State private var run: Int?
    @State private var label: RunLabel?
    @State private var left: RecordingFile?
    @State private var right: RecordingFile?

    var body: some View {
        VStack(spacing: 0) {
            RunSummary(run: run, label: label)
            Divider()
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
        guard let session else {
            run = nil; label = nil; left = nil; right = nil
            return
        }
        let leftURL  = SessionStore.latestRun(in: session, side: "L")
        let rightURL = SessionStore.latestRun(in: session, side: "R")

        left  = leftURL.flatMap  { RecordingFile.load($0) }
        right = rightURL.flatMap { RecordingFile.load($0) }

        run = [leftURL, rightURL].compactMap { $0 }
                                 .compactMap { SessionStore.runNumber(of: $0) }
                                 .max()
                                 
        label = run.flatMap { SessionStore.label(in: session, run: $0) }
    }
}

struct RunSummary: View {
    let run: Int?
    let label: RunLabel?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(run.map { "Run \($0)" } ?? "No run").font(.headline)

            if let label {
                Text("\(label.runType.title) · \(label.feeling)/10 · \(label.snow.title) · \(label.terrain.title) · conf. \(label.confidence.title.lowercased())")
                    .font(.caption)
                if !label.notes.isEmpty {
                    Text("“\(label.notes)”").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("No label for this run").font(.caption).foregroundStyle(.secondary)
            }

            Text("GPS: not recorded yet").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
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
                    LabeledContent("Rows · lost · syncs", value: "\(file.rowCount) · \(file.lostPackets) · \(file.syncCount)")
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
            }
        }
        .listStyle(.insetGrouped)
    }
}

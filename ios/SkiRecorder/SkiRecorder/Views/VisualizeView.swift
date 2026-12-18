//
//  VisualizeView.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 18.12.2026.
//

import SwiftUI
import Charts

// MARK: - Sessions

struct VisualizeView: View {
    @State private var sessions: [URL] = []

    var body: some View {
        List(sessions, id: \.self) { session in
            NavigationLink(session.lastPathComponent) { RunListView(session: session) }
        }
        .navigationTitle("Visualize")
        .overlay {
            if sessions.isEmpty {
                ContentUnavailableView("No sessions yet", systemImage: "chart.xyaxis.line")
            }
        }
        .task { sessions = RunLoader.sessions() }
    }
}

// MARK: - Runs of one session

struct RunListView: View {
    let session: URL
    @State private var runs: [Int] = []

    /// reads only the run type from metadata/run_NNN.json, if there is a label
    private struct LabelPeek: Decodable { let runType: String? }

    var body: some View {
        List(runs, id: \.self) { run in
            NavigationLink {
                RunPlotView(session: session, run: run)
            } label: {
                LabeledContent(String(format: "Run %03d", run), value: runType(run) ?? "")
            }
        }
        .navigationTitle(session.lastPathComponent)
        .task { runs = RunLoader.runs(in: session) }
    }

    private func runType(_ run: Int) -> String? {
        let url = session.appending(path: String(format: "metadata/run_%03d.json", run))
        guard let data = try? Data(contentsOf: url),
              let peek = try? JSONDecoder().decode(LabelPeek.self, from: data) else { return nil }
        return peek.runType?.capitalized
    }
}

// MARK: - Plot of one run

nonisolated struct PlotPoint: Identifiable, Sendable {
    let id: Int
    let side: String
    let t: Double
    let mean: Float
    let lo: Float
    let hi: Float
}

struct RunPlotView: View {
    let session: URL
    let run: Int

    @State private var files: [SensorFile]?
    @State private var channel = Channel.linAcc
    @State private var axis = 3                 // 0...2 = x y z, 3 = |v|
    @State private var window: Double = 30
    @State private var start: Double = 0

    private let windows: [(name: String, seconds: Double)] =
        [("10 s", 10), ("30 s", 30), ("2 min", 120), ("10 min", 600), ("All", .infinity)]
    private let rawLimit: Double = 120          // up to 2 min: raw 50 Hz rows, above: 1 s aggregates
    private let maxBuckets = 300                // points per line on screen
    private let colors: [Color] = [.blue, .orange, .green]

    var body: some View {
        Group {
            if let files {
                if files.isEmpty {
                    ContentUnavailableView("No sensor data", systemImage: "waveform.slash")
                } else {
                    content(files)
                }
            } else {
                ProgressView("Indexing run…")
            }
        }
        .navigationTitle(String(format: "Run %03d", run))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let session = session, run = run
            files = await Task.detached { RunLoader.load(session: session, run: run) }.value
        }
    }

    private func content(_ files: [SensorFile]) -> some View {
        let duration = files.map(\.duration).max() ?? 0
        let range = visibleRange(duration)
        let raw = range.upperBound - range.lowerBound <= rawLimit
        let points = points(files, in: range, raw: raw)

        return List {
            Section {
                Picker("Channel", selection: $channel) {
                    ForEach(Channel.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Axis", selection: $axis) {
                    ForEach(0..<4) { a in Text(axisLabel(a)).tag(a) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Chart(points) { p in
                    AreaMark(x: .value("Time", p.t),
                             yStart: .value("Min", p.lo),
                             yEnd: .value("Max", p.hi))
                        .foregroundStyle(by: .value("Sensor", p.side))
                        .opacity(0.2)
                    LineMark(x: .value("Time", p.t),
                             y: .value(channel.unit, p.mean),
                             series: .value("Sensor", p.side))
                        .foregroundStyle(by: .value("Sensor", p.side))
                        .lineStyle(StrokeStyle(lineWidth: 1.2))
                }
                .chartForegroundStyleScale(domain: files.map(\.side),
                                           range: Array(colors.prefix(files.count)))
                .chartXScale(domain: range)
                .chartXAxisLabel("time (s)")
                .chartYAxisLabel("\(channel.rawValue) \(axisLabel(axis)) (\(channel.unit))")
                .chartPlotStyle { $0.clipped() }
                .frame(height: 280)

                Picker("Window", selection: $window) {
                    ForEach(windows, id: \.seconds) { Text($0.name).tag($0.seconds) }
                }
                .pickerStyle(.segmented)

                if window < duration {
                    Slider(value: $start, in: 0...(duration - window))
                }
                Text(String(format: "%.0f – %.0f s of %.0f s · ", range.lowerBound, range.upperBound, duration)
                     + (raw ? "raw 50 Hz" : "1 s aggregates") + " · line = mean, band = min–max")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Run") {
                LabeledContent("Duration", value: String(format: "%.0f s", duration))
                ForEach(files) { f in
                    LabeledContent("\(f.side) · peak acceleration",
                                   value: String(format: "%.1f g", f.peak(.linAcc) / 9.81))
                    LabeledContent("\(f.side) · peak rotation",
                                   value: String(format: "%.0f °/s", f.peak(.gyro)))
                    LabeledContent("\(f.side) · timing", value: timing(f))
                }
            }
        }
    }

    // MARK: data for the chart

    private func visibleRange(_ duration: Double) -> ClosedRange<Double> {
        guard window < duration else { return 0...max(duration, 0.1) }
        let s = min(max(start, 0), duration - window)
        return s...(s + window)
    }

    private func points(_ files: [SensorFile], in range: ClosedRange<Double>, raw: Bool) -> [PlotPoint] {
        var out: [PlotPoint] = []
        for f in files {
            for b in f.buckets(channel, axis: axis, in: range, max: maxBuckets, raw: raw) {
                out.append(PlotPoint(id: out.count, side: f.side, t: b.t, mean: b.mean, lo: b.lo, hi: b.hi))
            }
        }
        return out
    }

    private func axisLabel(_ a: Int) -> String {
        a < 3 ? channel.axisNames[a] : "|v|"
    }

    private func timing(_ f: SensorFile) -> String {
        var s = f.syncDelayMs.map { String(format: "%d syncs, ±%.0f ms", f.syncs, $0 / 2) } ?? "no sync, rough"
        if f.lostPackets > 0 { s += " · \(f.lostPackets) lost" }
        return s
    }
}

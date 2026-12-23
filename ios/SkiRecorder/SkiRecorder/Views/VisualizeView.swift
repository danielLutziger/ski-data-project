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
    @State private var peeks: [Int: LabelPeek] = [:]
    @State private var error: String?

    /// reads only what the list shows from metadata/run_NNN.json
    private struct LabelPeek: Decodable {
        let runType: String?
        let isTest: Bool?
    }

    var body: some View {
        List(runs, id: \.self) { run in
            let peek = peeks[run]
            let isTest = peek?.isTest == true

            NavigationLink {
                RunPlotView(session: session, run: run)
            } label: {
                HStack {
                    Text(String(format: "Run %03d", run))
                    if isTest {
                        Text("Test")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.orange.opacity(0.2), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Text(peek?.runType?.capitalized ?? "").foregroundStyle(.secondary)
                }
            }
            // swipe left: mark old runs as test / real; the next sync uploads the changed label
            .swipeActions {
                Button(isTest ? "Real" : "Test") { setTest(run, !isTest) }
                    .tint(isTest ? .green : .orange)
            }
        }
        .navigationTitle(session.lastPathComponent)
        .task { reload() }
        .alert("Couldn't change the label", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func labelURL(_ run: Int) -> URL {
        session.appending(path: String(format: "metadata/run_%03d.json", run))
    }

    private func reload() {
        runs = RunLoader.runs(in: session)
        var found: [Int: LabelPeek] = [:]
        for run in runs {
            if let data = try? Data(contentsOf: labelURL(run)),
               let peek = try? JSONDecoder().decode(LabelPeek.self, from: data) {
                found[run] = peek
            }
        }
        peeks = found
    }

    /// Rewrites metadata/run_NNN.json with the new flag (same format as Recorder.saveLabel).
    private func setTest(_ run: Int, _ isTest: Bool) {
        let url = labelURL(run)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var label: RunLabel
        if FileManager.default.fileExists(atPath: url.path()) {
            // never replace an existing label we can't read: that would erase its answers
            guard let data = try? Data(contentsOf: url),
                  let existing = try? decoder.decode(RunLabel.self, from: data) else {
                error = "The label of this run couldn't be read, so it was left unchanged."
                return
            }
            label = existing
        } else {
            label = RunLabel(run: run)       // unlabeled run: create a label that only carries the flag
        }
        label.isTest = isTest

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(label).write(to: url, options: .atomic)
        } catch {
            self.error = error.localizedDescription
        }
        reload()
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
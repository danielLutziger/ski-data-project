//
//  Recorder.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//

import Foundation
import Observation

@Observable
final class Recorder {
    private(set) var sessionURL: URL?
    private(set) var runNumber = 0
    private var handles: [UUID: FileHandle] = [:]
    
    private(set) var openURLs: Set<URL> = []
    
    private(set) var lastLabel: RunLabel?

    enum RecordType: UInt8 { case data = 1, sync = 2 }

    static var sessionsRoot: URL {
        URL.documentsDirectory.appending(path: "sessions")
    }


    func startRun(for links: [UUID: SensorLink]) {
        let session = sessionURL ?? makeSession()
        runNumber += 1
        let startMs = UInt64(Date().timeIntervalSince1970 * 1000)

        for (id, link) in links {
            let side = link.info?.side ?? "X"
            let name = String(format: "run_%03d_%@.bin", runNumber, side)
            let url = session.appending(path: "raw/\(name)")

            FileManager.default.createFile(atPath: url.path(), contents: header(info: link.infoBytes, startMs: startMs))
            openURLs.insert(url)
            handles[id] = try? FileHandle(forWritingTo: url)
            handles[id]?.seekToEndOfFile()
        }
    }

    func append(_ payload: Data, type: RecordType, from id: UUID) {
        guard let handle = handles[id] else { return }
        var record = Data()
        record.append(type.rawValue)
        record.appendLE(UInt16(payload.count))
        record.appendLE(UInt64.nowMs)
        record.append(payload)
        handle.write(record)
    }

    func stopRun() {
        handles.values.forEach { try? $0.close() }
        handles = [:]
        openURLs = []
    }


    private func makeSession() -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm"
        let url = Self.sessionsRoot.appending(path: f.string(from: Date()))
        for sub in ["raw", "metadata", "gps"] {
            try? FileManager.default.createDirectory(at: url.appending(path: sub),
                                                     withIntermediateDirectories: true)
        }
        sessionURL = url
        runNumber = 0
        return url
    }

    private func header(info: Data?, startMs: UInt64) -> Data {
        var d = Data("SKIR".utf8)
        d.append(2)                                              // file_version
        d.append(info ?? Data(count: SkiProtocol.infoSize))      // 11 bytes, zeros if unknown
        d.appendLE(startMs)
        return d
    }
    
    // New label for the current run, pre-filled with the last answers (except notes)
    func draftLabel() -> RunLabel {
        var label = lastLabel ?? RunLabel(run: runNumber)
        label.run = runNumber
        label.notes = ""
        label.isTest = nil
        label.labeledAt = .now
        return label
    }

    func saveLabel(_ label: RunLabel) throws {
        guard let sessionURL else { return }
        let url = sessionURL.appending(path: String(format: "metadata/run_%03d.json", label.run))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(label).write(to: url, options: .atomic)
        lastLabel = label
    }
    
}

extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

//
//  SessionStore.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 12.12.2026.
//

import Foundation

enum SessionStore {
    static func latestSession() -> URL? {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: Recorder.sessionsRoot, includingPropertiesForKeys: nil)) ?? []
        return urls.filter(\.hasDirectoryPath)
                   .max { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func latestRun(in session: URL, side: String) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: session.appending(path: "raw"), includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasSuffix("_\(side).bin") }
                    .max { $0.lastPathComponent < $1.lastPathComponent }
    }
    
    /// "run_003_L.bin" → 3
    static func runNumber(of file: URL) -> Int? {
        let parts = file.deletingPathExtension().lastPathComponent.split(separator: "_")
        guard parts.count >= 2 else { return nil }
        return Int(parts[1])
    }

    static func label(in session: URL, run: Int) -> RunLabel? {
        let url = session.appending(path: String(format: "metadata/run_%03d.json", run))
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(RunLabel.self, from: data)
    }
}

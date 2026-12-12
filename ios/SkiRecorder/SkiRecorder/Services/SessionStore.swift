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
}

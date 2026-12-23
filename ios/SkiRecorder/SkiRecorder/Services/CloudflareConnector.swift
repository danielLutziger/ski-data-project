//
//  CloudflareConnector.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 23.12.2026.
//

import Foundation
import Observation
import Security

@Observable
final class CloudflareConnector {
    enum Status: Equatable {
        case idle
        case checking                       // listing what's already in R2
        case uploading(done: Int, total: Int)
        case done(uploaded: Int)
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var lastSync: Date? = UserDefaults.standard.object(forKey: "cf.lastSync") as? Date
    private(set) var hasToken = Keychain.get("cf.token") != nil

    var endpoint: String = UserDefaults.standard.string(forKey: "cf.endpoint") ?? "" {
        didSet { UserDefaults.standard.set(endpoint, forKey: "cf.endpoint") }
    }

    var isConfigured: Bool { baseURL != nil && hasToken }

    var isBusy: Bool {
        switch status {
        case .checking, .uploading: true
        default: false
        }
    }

    private var baseURL: URL? {
        let s = endpoint.trimmingCharacters(in: .whitespaces)
        guard s.hasPrefix("https://"), let url = URL(string: s) else { return nil }
        return url
    }

    // MARK: - Settings

    func saveToken(_ token: String) {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { Keychain.delete("cf.token") } else { Keychain.set(t, for: "cf.token") }
        hasToken = !t.isEmpty
    }

    /// GET /ping: checks URL and token. Returns nil on success, else an error text.
    func testConnection() async -> String? {
        do {
            let (_, response) = try await URLSession.shared.data(for: request("ping"))
            return check(response)
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Sync

    /// `open`: files that are still being written (the running recording); they are skipped.
    func sync(skipping open: Set<URL> = []) {
        guard isConfigured, !isBusy else { return }
        Task { await runSync(skipping: open) }
    }

    private func runSync(skipping open: Set<URL>) async {
        status = .checking
        do {
            // 1 + 2
            let remote = try await remoteFiles()
            let local = localFiles(skipping: open)

            // 3: new, different size, or changed locally after the last upload (e.g. a re-saved label)
            let todo = local.filter { file in
                guard let r = remote[file.key] else { return true }
                if r.size != file.size { return true }
                if let uploaded = r.uploaded, file.modified > uploaded { return true }
                return false
            }
            .sorted { $0.key < $1.key }

            // 4 + 5
            for (i, file) in todo.enumerated() {
                status = .uploading(done: i, total: todo.count)
                try await upload(file)
            }

            status = .done(uploaded: todo.count)
            lastSync = .now
            UserDefaults.standard.set(lastSync, forKey: "cf.lastSync")
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    // MARK: 1. remote

    private struct RemoteList: Decodable {
        struct File: Decodable {
            let key: String
            let size: Int
            let uploaded: String
        }
        let files: [File]
    }

    private func remoteFiles() async throws -> [String: (size: Int, uploaded: Date?)] {
        let req = try request("list", query: [URLQueryItem(name: "prefix", value: "sessions/")])
        let (data, response) = try await URLSession.shared.data(for: req)
        if let error = check(response) { throw SyncError.server("List: \(error)") }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]   // "2026-12-23T09:40:12.345Z"

        var out: [String: (size: Int, uploaded: Date?)] = [:]
        for f in try JSONDecoder().decode(RemoteList.self, from: data).files {
            out[f.key] = (f.size, iso.date(from: f.uploaded))
        }
        return out
    }

    // MARK: 2. local

    private struct LocalFile {
        let url: URL
        let key: String         // "sessions/2026-12-19_10-30/raw/run_001_R.bin"
        let size: Int
        let modified: Date
    }

    /// Every file under Documents/sessions/ whose key the Worker accepts.
    private func localFiles(skipping open: Set<URL>) -> [LocalFile] {
        // resolve /var → /private/var so paths from different APIs compare equal
        func path(_ url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path }

        let docs = path(URL.documentsDirectory)
        let root = URL.documentsDirectory.appending(path: "sessions")
        let openPaths = Set(open.map(path))
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        // same rule as the Worker's KEY regex
        let pattern = #/sessions/\d{4}-\d{2}-\d{2}_\d{2}-\d{2}/(raw|metadata|gps)/[A-Za-z0-9._-]+/#

        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { return [] }

        var out: [LocalFile] = []
        for case let url as URL in walker {
            guard let v = try? url.resourceValues(forKeys: Set(keys)),
                  v.isRegularFile == true,
                  let size = v.fileSize, size > 0 else { continue }

            let p = path(url)
            guard !openPaths.contains(p), p.hasPrefix(docs + "/") else { continue }

            let key = String(p.dropFirst(docs.count + 1))
            guard key.wholeMatch(of: pattern) != nil else { continue }

            out.append(LocalFile(url: url, key: key, size: size,
                                 modified: v.contentModificationDate ?? .distantPast))
        }
        return out
    }

    // MARK: 4 + 5. upload and verify

    private struct PutResult: Decodable {
        let key: String
        let size: Int
    }

    private func upload(_ file: LocalFile) async throws {
        var req = try request("o/" + file.key, method: "PUT")
        req.setValue(file.url.pathExtension == "json" ? "application/json" : "application/octet-stream",
                     forHTTPHeaderField: "Content-Type")

        // upload(fromFile:) streams from disk and sets Content-Length, which R2 needs
        let (data, response) = try await URLSession.shared.upload(for: req, fromFile: file.url)
        if let error = check(response) { throw SyncError.server("\(file.url.lastPathComponent): \(error)") }

        let result = try JSONDecoder().decode(PutResult.self, from: data)
        guard result.size == file.size else {
            throw SyncError.server("\(file.url.lastPathComponent): sent \(file.size) B, stored \(result.size) B")
        }
    }

    // MARK: - Helpers

    enum SyncError: LocalizedError {
        case server(String)
        var errorDescription: String? {
            switch self { case .server(let message): message }
        }
    }

    func request(_ path: String, method: String = "GET", query: [URLQueryItem] = []) throws -> URLRequest {
        guard let baseURL, let token = Keychain.get("cf.token") else { throw URLError(.userAuthenticationRequired) }
        var url = baseURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return r
    }

    /// nil = 2xx, otherwise a readable error
    func check(_ response: URLResponse) -> String? {
        guard let http = response as? HTTPURLResponse else { return "No HTTP response" }
        switch http.statusCode {
        case 200..<300: return nil
        case 400: return "Rejected by the Worker (400)"
        case 401: return "Token rejected (401)"
        case 404: return "Worker found, path unknown (404): check the URL"
        default: return "HTTP \(http.statusCode)"
        }
    }
}

/// Minimal Keychain wrapper for one string per key.
enum Keychain {
    private static func base(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "SkiRecorder",
         kSecAttrAccount as String: key]
    }

    static func set(_ value: String, for key: String) {
        delete(key)
        var item = base(key)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        var query = base(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func delete(_ key: String) {
        SecItemDelete(base(key) as CFDictionary)
    }
}
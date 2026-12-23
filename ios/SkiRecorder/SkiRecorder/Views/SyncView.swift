//
//  Theme.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 23.12.2026.
//

import SwiftUI

struct SyncSection: View {
    @Environment(CloudflareConnector.self) var cfc
    @Environment(BLEManager.self) var ble
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                GroupHeader("Sync")
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Button { cfc.sync(skipping: ble.recorder.openURLs) } label: {
                    HStack {
                        Image(systemName: "icloud.and.arrow.up")
                        Text("Sync with Cloud")
                        Spacer()
                        if cfc.isBusy { ProgressView() }
                    }
                }
                .disabled(!cfc.isConfigured || cfc.isBusy)

                statusLine
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .card()
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $showSettings) { CloudSettingsView(cfc: cfc) }
        .sensoryFeedback(.success, trigger: cfc.lastSync)
    }

    @ViewBuilder private var statusLine: some View {
        switch cfc.status {
        case .idle:
            if !cfc.isConfigured {
                Text("Not set up yet: tap the gear to add the Worker URL and token")
            } else if let last = cfc.lastSync {
                Text("Last sync \(last, style: .relative) ago")
            } else {
                Text("Never synced")
            }
        case .checking:
            Text("Checking what's already in the cloud…")
        case .uploading(let done, let total):
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                Text("\(done) of \(total) files")
            }
        case .done(let uploaded):
            Label(uploaded == 0 ? "Everything is up to date" : "\(uploaded) files uploaded",
                  systemImage: "checkmark.circle")
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }
}

struct CloudSettingsView: View {
    @Bindable var cfc: CloudflareConnector
    @Environment(\.dismiss) private var dismiss
    @State private var tokenDraft = ""
    @State private var testResult: String?
    @State private var testing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://ski-sync.daniellutziger.workers.dev", text: $cfc.endpoint)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Worker URL")
                }

                Section {
                    SecureField(cfc.hasToken ? "•••••••• (saved, type to replace)" : "Paste token", text: $tokenDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !tokenDraft.isEmpty {
                        Button("Save token") {
                            cfc.saveToken(tokenDraft)
                            tokenDraft = ""
                        }
                    }
                    if cfc.hasToken {
                        Button("Remove token", role: .destructive) { cfc.saveToken("") }
                    }
                } header: {
                    Text("Token")
                } footer: {
                    Text("Stored in the iPhone Keychain, never in the project files.")
                }

                Section {
                    Button {
                        Task {
                            testing = true
                            testResult = await cfc.testConnection() ?? "✓ Connected"
                            testing = false
                        }
                    } label: {
                        HStack {
                            Text("Test connection")
                            Spacer()
                            if testing { ProgressView() }
                        }
                    }
                    .disabled(!cfc.isConfigured || testing)

                    if let testResult {
                        Text(testResult).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Cloud")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
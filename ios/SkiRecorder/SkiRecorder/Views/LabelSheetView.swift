//
//  LabelSheetView.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//

import SwiftUI

struct LabelSheetView: View {
    let recorder: Recorder
    @Environment(\.dismiss) private var dismiss
    @State private var label: RunLabel

    init(recorder: Recorder) {
        self.recorder = recorder
        _label = State(initialValue: recorder.draftLabel())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Run type") {
                    Picker("Run type", selection: $label.runType) {
                        ForEach(RunType.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Feeling: \(label.feeling) / 10") {
                    Slider(value: feeling, in: 0...10, step: 1) {
                        Text("Feeling")
                    } minimumValueLabel: { Text("0") } maximumValueLabel: { Text("10") }
                }

                Section("Snow") {
                    Picker("Snow", selection: $label.snow) {
                        ForEach(Snow.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Terrain") {
                    Picker("Terrain", selection: $label.terrain) {
                        ForEach(Terrain.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Label confidence") {
                    Picker("Confidence", selection: $label.confidence) {
                        ForEach(Confidence.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Remarks") {
                    TextField("Optional – tap the mic on the keyboard to dictate",
                              text: $label.notes, axis: .vertical)
                        .lineLimit(2...6)
                }
                Section {
                    Toggle("Test recording", isOn: Binding(
                        get: { label.isTest ?? false },
                        set: { label.isTest = $0 }))
                } footer: {
                    Text("Test runs are kept, but left out of the dashboard figures.")
                }
            }
            .navigationTitle("Run \(label.run)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        try? recorder.saveLabel(label)
                        dismiss()
                    }
                }
            }
        }
    }

    /// The slider works with Double, the label stores an Int.
    private var feeling: Binding<Double> {
        Binding(get: { Double(label.feeling) },
                set: { label.feeling = Int($0) })
    }
}

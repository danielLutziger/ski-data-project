//
//  RunControlsView.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//

import SwiftUI

struct RunButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .card()
        }
        .buttonStyle(.plain)
    }
}

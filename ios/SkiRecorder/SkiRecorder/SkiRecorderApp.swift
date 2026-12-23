//
//  SkiRecorderApp.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//

import SwiftUI

@main
struct SkiRecorderApp: App {
    @State private var ble = BLEManager()
    @State private var cfc = CloudflareConnector()
    var body: some Scene {
        WindowGroup {
            ContentView().environment(ble).environment(cfc)
        }
    }
}

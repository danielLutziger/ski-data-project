//
//  RunLabel.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 12.12.2026.
//

import Foundation

enum RunType: String, Codable, CaseIterable, Identifiable {
    case carving, shortTurns = "short_turns", mixed, other, skinning
    var id: Self { self }
    var title: String {
        switch self {
        case .carving: "Carving"
        case .shortTurns: "Short turns"
        case .mixed: "Mixed"
        case .other: "Other"
        case .skinning: "Uphill"
        }
        
    }
}

enum Snow: String, Codable, CaseIterable, Identifiable {
    case hard, soft, powder, mixed, slush
    var id: Self { self }
    var title: String { rawValue.capitalized }
}

enum Terrain: String, Codable, CaseIterable, Identifiable {
    case groomed, offPiste = "off_piste", moguls, backcountry
    var id: Self { self }
    var title: String {
        switch self {
        case .groomed: "Groomed"
        case .offPiste: "Off-piste"
        case .moguls: "Moguls"
        case .backcountry: "Backcountry"
        }
    }
}

enum Confidence: String, Codable, CaseIterable, Identifiable {
    case high, mid, low
    var id: Self { self }
    var title: String { rawValue.capitalized }
}

struct RunLabel: Codable {
    var run: Int
    var runType: RunType = .carving
    var feeling: Int = 5              // 0 = very bad … 10 = very good
    var snow: Snow = .hard
    var terrain: Terrain = .groomed
    var confidence: Confidence = .high
    var notes: String = ""
    var labeledAt: Date = .now
    var isTest: Bool?
}

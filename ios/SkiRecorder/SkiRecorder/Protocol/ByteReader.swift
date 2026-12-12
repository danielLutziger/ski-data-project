//
//  ByteReader.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 12.12.2026.
//

import Foundation

struct ByteReader {
    private let data: Data
    private(set) var offset = 0

    init(_ data: Data) { self.data = Data(data) }   // copy, indexes always start at 0
    var remaining: Int { data.count - offset }

    mutating func read<T: FixedWidthInteger>(_ type: T.Type) -> T? {
        let size = MemoryLayout<T>.size
        guard remaining >= size else { return nil }
        let raw = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: T.self) }
        offset += size
        return T(littleEndian: raw)
    }

    mutating func readData(_ count: Int) -> Data? {
        guard remaining >= count else { return nil }
        defer { offset += count }
        return data.subdata(in: offset..<offset + count)
    }
}

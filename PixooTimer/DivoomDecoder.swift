//
//  DivoomDecoder.swift
//  PixooTimer
//

import Foundation
import CommonCrypto

/// Unpacks the files in Divoom's gallery, for the three kinds that hold 64x64 art.
///
/// Divoom doesn't document its formats. The layouts here follow the ones worked
/// out by servoom (https://github.com/fabkury/servoom, Apache License 2.0).
nonisolated enum DivoomDecoder {
    struct Animation {
        /// 64x64 RGB, three bytes a pixel.
        let frames: [Data]
        let frameMilliseconds: Int
    }

    private enum Format: UInt8 {
        case still = 17
        case animation = 18
        case paletteAnimation = 26
    }

    private static let side = 64
    private static let tileSide = 16
    private static let tilesPerSide = 4
    private static let frameSize = side * side * 3
    private static let defaultMilliseconds = 100

    static func canDecode(_ data: Data) -> Bool {
        data.first.flatMap(Format.init) != nil
    }

    static func decode(_ data: Data) throws -> Animation {
        var reader = ByteReader(bytes: [UInt8](data))
        guard let format = Format(rawValue: try reader.byte()) else { throw PixelArtDecoder.DecodeError.unreadable }

        if format == .still {
            try requireFullSize(&reader)
            let length = try reader.bigEndian(4)
            var content = ByteReader(bytes: try decrypt(reader.rest()))
            let frame = try LZO.decompress(content.take(length), size: frameSize)
            return Animation(frames: [untiled(frame)], frameMilliseconds: defaultMilliseconds)
        }

        let count = Int(try reader.byte())
        let milliseconds = try reader.bigEndian(2)
        try requireFullSize(&reader)
        guard count > 0 else { throw PixelArtDecoder.DecodeError.unreadable }

        var content = format == .animation ? ByteReader(bytes: try decrypt(reader.rest())) : reader
        let frames = try (0..<count).map { _ in
            let packed = try content.take(content.bigEndian(4))
            return untiled(try format == .animation
                ? LZO.decompress(packed, size: frameSize)
                : unpackPalette(packed))
        }
        return Animation(
            frames: frames,
            frameMilliseconds: milliseconds > 0 ? milliseconds : defaultMilliseconds
        )
    }

    private static func requireFullSize(_ reader: inout ByteReader) throws {
        let rows = try reader.byte(), columns = try reader.byte()
        guard rows == tilesPerSide, columns == tilesPerSide else { throw PixelArtDecoder.DecodeError.unreadable }
    }

    // MARK: - Unpacking

    /// The key is the same for every file and built into Divoom's own apps.
    private static func decrypt(_ bytes: ArraySlice<UInt8>) throws -> [UInt8] {
        let key = Array("78hrey23y28ogs89".utf8), start = Array("1234567890123456".utf8)
        let input = Array(bytes.prefix(bytes.count / kCCBlockSizeAES128 * kCCBlockSizeAES128))
        var output = [UInt8](repeating: 0, count: input.count)
        var written = 0
        let status = CCCrypt(
            CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), 0,
            key, key.count, start, input, input.count, &output, output.count, &written
        )
        guard status == kCCSuccess, written == input.count else { throw PixelArtDecoder.DecodeError.unreadable }
        return output
    }

    /// A list of colors, then each pixel's place in it, packed into as few bits as fit.
    private static func unpackPalette(_ bytes: ArraySlice<UInt8>) throws -> [UInt8] {
        let bytes = Array(bytes)
        let header = 8
        guard bytes.count >= header, bytes[5] == 0x0C else { throw PixelArtDecoder.DecodeError.unreadable }

        let colorCount = bytes[6] == 0 ? 256 : Int(bytes[6])
        let bits = Int.bitWidth - (colorCount - 1).leadingZeroBitCount
        let pixels = header + colorCount * 3

        var frame = [UInt8](repeating: 0, count: frameSize)
        for pixel in 0..<(side * side) {
            let position = pixel * bits
            let first = pixels + position / 8, shift = position % 8
            // Missing pixels stay black, which is how Divoom's own files use them.
            guard bits == 0 || first + (shift + bits - 1) / 8 < bytes.count else { continue }

            var value = 0
            if bits > 0 {
                value = Int(bytes[first]) >> shift
                if shift + bits > 8 { value |= Int(bytes[first + 1]) << (8 - shift) }
                value &= (1 << bits) - 1
            }
            let color = header + value * 3
            guard color + 2 < bytes.count else { continue }
            for channel in 0..<3 { frame[pixel * 3 + channel] = bytes[color + channel] }
        }
        return frame
    }

    /// Frames are stored as sixteen 16x16 tiles, one after another.
    private static func untiled(_ tiles: [UInt8]) -> Data {
        var frame = Data(capacity: frameSize)
        let rowLength = tileSide * 3, tileLength = tileSide * rowLength
        for y in 0..<side {
            for column in 0..<tilesPerSide {
                let tile = y / tileSide * tilesPerSide + column
                let start = tile * tileLength + y % tileSide * rowLength
                frame.append(contentsOf: tiles[start..<(start + rowLength)])
            }
        }
        return frame
    }
}

/// Reads bytes in order and throws, rather than crashing, when a file is cut short.
nonisolated struct ByteReader {
    let bytes: [UInt8]
    private(set) var position = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func byte() throws -> UInt8 {
        guard position < bytes.count else { throw PixelArtDecoder.DecodeError.unreadable }
        defer { position += 1 }
        return bytes[position]
    }

    mutating func bigEndian(_ count: Int) throws -> Int {
        try (0..<count).reduce(0) { value, _ in value << 8 | Int(try byte()) }
    }

    mutating func littleEndian16() throws -> Int {
        let low = Int(try byte())
        return low | Int(try byte()) << 8
    }

    mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
        guard count >= 0, count <= bytes.count - position else { throw PixelArtDecoder.DecodeError.unreadable }
        defer { position += count }
        return bytes[position..<(position + count)]
    }

    func rest() -> ArraySlice<UInt8> {
        bytes[position...]
    }
}

/// LZO1X decompression, which the system doesn't offer.
nonisolated enum LZO {
    static func decompress(_ input: ArraySlice<UInt8>, size: Int) throws -> [UInt8] {
        var reader = ByteReader(bytes: Array(input))
        var output: [UInt8] = []
        output.reserveCapacity(size)

        func literals(_ count: Int) throws {
            guard output.count + count <= size else { throw PixelArtDecoder.DecodeError.unreadable }
            output += try reader.take(count)
        }
        func repeated(from distance: Int, count: Int) throws {
            guard distance > 0, distance <= output.count, output.count + count <= size
            else { throw PixelArtDecoder.DecodeError.unreadable }
            // Byte by byte, because a match may run into what it's writing.
            for _ in 0..<count { output.append(output[output.count - distance]) }
        }
        /// Long lengths are written as a run of zeros, each worth 255.
        func extended(_ base: Int) throws -> Int {
            var length = base
            while true {
                let next = Int(try reader.byte())
                if next > 0 { return length + next }
                length += 255
            }
        }

        // How many literals came just before: 0 to 3, or 4 for a longer run.
        // The shortest codes mean different things depending on it.
        var before = 0
        if let first = reader.bytes.first, first > 17 {
            let count = Int(try reader.byte()) - 17
            try literals(count)
            before = min(count, 4)
        }

        while true {
            let code = Int(try reader.byte())
            let distance: Int, count: Int, trailing: Int

            switch code {
            case 64...:
                distance = 1 + (code >> 2 & 7) + Int(try reader.byte()) << 3
                count = code >> 5 + 1
                trailing = code & 3
            case 32...:
                count = 2 + (code & 31 > 0 ? code & 31 : try extended(31))
                let place = try reader.littleEndian16()
                distance = 1 + place >> 2
                trailing = place & 3
            case 16...:
                count = 2 + (code & 7 > 0 ? code & 7 : try extended(7))
                let place = try reader.littleEndian16()
                let far = (code & 8) << 11 + place >> 2
                if far == 0 {
                    guard output.count == size else { throw PixelArtDecoder.DecodeError.unreadable }
                    return output
                }
                distance = 0x4000 + far
                trailing = place & 3
            default:
                if before == 0 {
                    try literals(3 + (code > 0 ? code : try extended(15)))
                    before = 4
                    continue
                }
                let place = code >> 2 + Int(try reader.byte()) << 2
                distance = place + (before == 4 ? 0x801 : 1)
                count = before == 4 ? 3 : 2
                trailing = code & 3
            }

            try repeated(from: distance, count: count)
            try literals(trailing)
            before = trailing
        }
    }
}

import Foundation

public struct FlacStreamInfo: Equatable, Sendable {
    public let sampleRate: Int
    public let channels: Int
    public let bitsPerSample: Int

    public init(sampleRate: Int, channels: Int, bitsPerSample: Int) {
        self.sampleRate = sampleRate
        self.channels = channels
        self.bitsPerSample = bitsPerSample
    }
}

/// Validates `"fLaC"` magic bytes and extracts STREAMINFO parameters from `Range: bytes=0-41`.
public enum FlacHeaderParser {
    private static let flacMagic: [UInt8] = [0x66, 0x4C, 0x61, 0x43] // "fLaC"

    public static func isValidFlacMagic(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let bytes = [UInt8](data.prefix(4))
        return bytes == flacMagic
    }

    public static func parse(head data: Data) -> FlacStreamInfo? {
        guard data.count >= 26, isValidFlacMagic(data) else { return nil }
        let bytes = [UInt8](data)
        // Metadata block header at 4..7; block type (lower 7 bits) 0 = STREAMINFO
        let blockType = bytes[4] & 0x7F
        guard blockType == 0 else { return nil }

        // STREAMINFO payload starts at offset 8:
        // bytes 18..20 (upper 20 bits) = sample rate
        // byte 20 bits 3..1 = channels - 1
        // byte 20 bit 0 + byte 21 bits 7..4 = bitsPerSample - 1
        let sampleRate = (Int(bytes[18]) << 12) | (Int(bytes[19]) << 4) | (Int(bytes[20]) >> 4)
        let channels = Int((bytes[20] >> 1) & 0x07) + 1
        let bitsPerSample = ((Int(bytes[20] & 0x01) << 4) | Int(bytes[21] >> 4)) + 1

        guard sampleRate > 0 else { return nil }
        return FlacStreamInfo(sampleRate: sampleRate, channels: channels, bitsPerSample: bitsPerSample)
    }
}

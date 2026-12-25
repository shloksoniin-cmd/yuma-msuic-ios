import Foundation
import YumaCore

public enum SpotifyHashcashError: Error, Equatable, Sendable {
    case invalidParameters
    case timedOut
}

/// Exact port of `SpotifyHashcash.kt`: solves SHA-1 Hashcash where the big-endian
/// `int64` at bytes `12..19` of `SHA-1(prefix || (seed + counter) || counter)` has
/// at least `bits` **trailing** zero bits.
public enum SpotifyHashcash {
    public static func solve(
        context: Data = Data(),
        prefix: Data,
        bits: Int,
        timeoutSeconds: TimeInterval = 30.0
    ) throws -> Data {
        guard (0...64).contains(bits), (1...256).contains(prefix.count) else {
            throw SpotifyHashcashError.invalidParameters
        }

        let contextDigest = [UInt8](YumaCrypto.sha1Bytes(context))
        let seed = readBigEndianInt64(contextDigest, offset: 12)
        let deadline = Date().addingTimeInterval(timeoutSeconds)

        var input = Data(count: prefix.count + 16)
        input.replaceSubrange(0..<prefix.count, with: prefix)

        var counter: Int64 = 0
        while true {
            if (counter & 1023) == 0 && Date() >= deadline {
                throw SpotifyHashcashError.timedOut
            }
            writeBigEndianInt64(seed &+ counter, into: &input, offset: prefix.count)
            writeBigEndianInt64(counter, into: &input, offset: prefix.count + 8)

            let digest = [UInt8](YumaCrypto.sha1Bytes(input))
            let tail = readBigEndianInt64(digest, offset: 12)
            if tail.trailingZeroBitCount >= bits {
                return Data(input.suffix(16))
            }
            counter &+= 1
        }
    }

    public static func verify(context: Data = Data(), prefix: Data, suffix: Data, bits: Int) -> Bool {
        guard suffix.count == 16, (0...64).contains(bits) else { return false }
        var combined = Data()
        combined.append(prefix)
        combined.append(suffix)
        let digest = [UInt8](YumaCrypto.sha1Bytes(combined))
        let tail = readBigEndianInt64(digest, offset: 12)
        let contextDigest = [UInt8](YumaCrypto.sha1Bytes(context))
        let seed = readBigEndianInt64(contextDigest, offset: 12)
        let suffixBytes = [UInt8](suffix)
        let firstWord = readBigEndianInt64(suffixBytes, offset: 0)
        let counter = readBigEndianInt64(suffixBytes, offset: 8)
        return (seed &+ counter) == firstWord && tail.trailingZeroBitCount >= bits
    }

    public static func readBigEndianInt64(_ bytes: [UInt8], offset: Int) -> Int64 {
        var value: UInt64 = 0
        for i in 0..<8 {
            value = (value << 8) | UInt64(bytes[offset + i])
        }
        return Int64(bitPattern: value)
    }

    private static func writeBigEndianInt64(_ value: Int64, into data: inout Data, offset: Int) {
        let raw = UInt64(bitPattern: value)
        for i in 0..<8 {
            data[offset + i] = UInt8((raw >> UInt64((7 - i) * 8)) & 0xFF)
        }
    }
}

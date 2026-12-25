import CryptoKit
import Foundation

public enum YumaCrypto {
    public static func sha1Bytes(_ data: Data) -> Data {
        Data(Insecure.SHA1.hash(data: data))
    }

    public static func sha1Hex(_ string: String) -> String {
        sha1Bytes(Data(string.utf8)).hexString(uppercase: false)
    }

    public static func sha256Hex(_ data: Data) -> String {
        Data(SHA256.hash(data: data)).hexString(uppercase: false)
    }

    public static func sha256Hex(_ string: String) -> String {
        sha256Hex(Data(string.utf8))
    }

    public static func md5Hex(_ string: String) -> String {
        Data(Insecure.MD5.hash(data: Data(string.utf8))).hexString(uppercase: false)
    }

    public static func hmacSHA1(key: Data, message: Data) -> Data {
        let symKey = SymmetricKey(data: key)
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: message, using: symKey)
        return Data(mac)
    }

    /// Standard RFC 4648 Base32 decoder (ignores trailing `=` padding).
    public static func base32Decode(_ input: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var lookup: [Character: UInt8] = [:]
        for (idx, char) in alphabet.enumerated() {
            lookup[char] = UInt8(idx)
        }

        let cleaned = input.uppercased().replacingOccurrences(of: "=", with: "")
        guard !cleaned.isEmpty else { return nil }

        var output = Data()
        var buffer: UInt32 = 0
        var bitsLeft = 0

        for char in cleaned {
            guard let val = lookup[char] else { return nil }
            buffer = (buffer << 5) | UInt32(val)
            bitsLeft += 5
            if bitsLeft >= 8 {
                bitsLeft -= 8
                output.append(UInt8((buffer >> bitsLeft) & 0xFF))
            }
        }
        return output
    }
}

public extension Data {
    init?(hexString: String) {
        let clean = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(clean.count / 2)

        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            guard let byte = UInt8(clean[idx..<next], radix: 16) else { return nil }
            bytes.append(byte)
            idx = next
        }
        self.init(bytes)
    }

    func hexString(uppercase: Bool = false) -> String {
        let format = uppercase ? "%02X" : "%02x"
        return map { String(format: format, $0) }.joined()
    }
}

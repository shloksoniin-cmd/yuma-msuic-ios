import Foundation

public enum ProtobufWireType: UInt64, Sendable {
    case varint = 0
    case fixed64 = 1
    case lengthDelimited = 2
    case fixed32 = 5
}

public struct ProtobufField: Equatable, Sendable {
    public let number: Int
    public let wireType: ProtobufWireType
    public let varintValue: UInt64?
    public let dataValue: Data?

    public var stringValue: String? {
        guard let data = dataValue else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public var intValue: Int {
        Int(truncatingIfNeeded: varintValue ?? 0)
    }

    public var int64Value: Int64 {
        Int64(bitPattern: varintValue ?? 0)
    }

    public var boolValue: Bool {
        (varintValue ?? 0) != 0
    }
}

/// Minimal zero-dependency protobuf wire encoder for Spotify Login5 & ClientToken.
public struct ProtobufWriter: Sendable {
    public private(set) var data = Data()

    public init() {}

    public mutating func writeVarint(_ value: UInt64) {
        var remaining = value
        while remaining >= 0x80 {
            data.append(UInt8((remaining & 0x7F) | 0x80))
            remaining >>= 7
        }
        data.append(UInt8(remaining))
    }

    public mutating func writeTag(fieldNumber: Int, wireType: ProtobufWireType) {
        writeVarint((UInt64(fieldNumber) << 3) | wireType.rawValue)
    }

    public mutating func writeVarint(fieldNumber: Int, value: UInt64) {
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(value)
    }

    public mutating func writeInt(fieldNumber: Int, value: Int) {
        writeVarint(fieldNumber: fieldNumber, value: UInt64(bitPattern: Int64(value)))
    }

    public mutating func writeInt64(fieldNumber: Int, value: Int64) {
        writeVarint(fieldNumber: fieldNumber, value: UInt64(bitPattern: value))
    }

    public mutating func writeBytes(fieldNumber: Int, value: Data) {
        writeTag(fieldNumber: fieldNumber, wireType: .lengthDelimited)
        writeVarint(UInt64(value.count))
        data.append(value)
    }

    public mutating func writeString(fieldNumber: Int, value: String) {
        writeBytes(fieldNumber: fieldNumber, value: Data(value.utf8))
    }

    public mutating func writeMessage(fieldNumber: Int, _ build: (inout ProtobufWriter) -> Void) {
        var nested = ProtobufWriter()
        build(&nested)
        writeBytes(fieldNumber: fieldNumber, value: nested.data)
    }
}

public enum ProtobufError: Error, Sendable {
    case truncated
    case invalidVarint
    case unsupportedWireType(UInt64)
}

/// Minimal zero-dependency protobuf wire decoder for Spotify Login5 & ClientToken.
public struct ProtobufReader: Sendable {
    private let bytes: [UInt8]
    private var offset: Int = 0

    public init(data: Data) {
        self.bytes = [UInt8](data)
    }

    public var hasMore: Bool { offset < bytes.count }

    public mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while offset < bytes.count {
            let byte = bytes[offset]
            offset += 1
            result |= UInt64(byte & 0x7F) << shift
            if (byte & 0x80) == 0 {
                return result
            }
            shift += 7
            if shift >= 64 {
                throw ProtobufError.invalidVarint
            }
        }
        throw ProtobufError.truncated
    }

    public mutating func readBytes(count: Int) throws -> Data {
        guard count >= 0, offset + count <= bytes.count else {
            throw ProtobufError.truncated
        }
        let slice = Data(bytes[offset..<(offset + count)])
        offset += count
        return slice
    }

    public static func parseFields(from data: Data) throws -> [ProtobufField] {
        var reader = ProtobufReader(data: data)
        var fields: [ProtobufField] = []
        while reader.hasMore {
            let tag = try reader.readVarint()
            let fieldNumber = Int(tag >> 3)
            let rawWire = tag & 0x07
            guard let wireType = ProtobufWireType(rawValue: rawWire) else {
                throw ProtobufError.unsupportedWireType(rawWire)
            }
            switch wireType {
            case .varint:
                let value = try reader.readVarint()
                fields.append(ProtobufField(number: fieldNumber, wireType: wireType, varintValue: value, dataValue: nil))
            case .fixed64:
                let raw = try reader.readBytes(count: 8)
                fields.append(ProtobufField(number: fieldNumber, wireType: wireType, varintValue: nil, dataValue: raw))
            case .lengthDelimited:
                let len = Int(try reader.readVarint())
                let raw = try reader.readBytes(count: len)
                fields.append(ProtobufField(number: fieldNumber, wireType: wireType, varintValue: nil, dataValue: raw))
            case .fixed32:
                let raw = try reader.readBytes(count: 4)
                fields.append(ProtobufField(number: fieldNumber, wireType: wireType, varintValue: nil, dataValue: raw))
            }
        }
        return fields
    }
}

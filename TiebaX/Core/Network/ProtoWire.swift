import Foundation

/// 只覆盖首页推荐所需的 protobuf 读写。未知字段一律跳过，损坏数据抛错而不是崩溃。
enum ProtoWire {
    struct Reader {
        let data: Data
        var offset: Int = 0

        var isAtEnd: Bool { offset >= data.count }

        mutating func readVarint() throws -> UInt64 {
            var result: UInt64 = 0
            var shift = 0
            while offset < data.count {
                let byte = data[offset]
                offset += 1
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return result }
                shift += 7
                if shift > 63 { throw ProtoError.truncated }
            }
            throw ProtoError.truncated
        }

        mutating func readBytes() throws -> Data {
            let length = Int(try readVarint())
            guard length >= 0, offset + length <= data.count else { throw ProtoError.truncated }
            let slice = data.subdata(in: offset..<(offset + length))
            offset += length
            return slice
        }

        mutating func skip(wire: Int) throws {
            switch wire {
            case 0: _ = try readVarint()
            case 1:
                guard offset + 8 <= data.count else { throw ProtoError.truncated }
                offset += 8
            case 2: _ = try readBytes()
            case 5:
                guard offset + 4 <= data.count else { throw ProtoError.truncated }
                offset += 4
            default:
                throw ProtoError.unsupported
            }
        }

        mutating func fields() throws -> [(field: Int, wire: Int, payload: FieldPayload)] {
            var items: [(Int, Int, FieldPayload)] = []
            while !isAtEnd {
                let key = try readVarint()
                let field = Int(key >> 3)
                let wire = Int(key & 0x7)
                guard field > 0 else { throw ProtoError.unsupported }
                switch wire {
                case 0:
                    items.append((field, wire, .varint(try readVarint())))
                case 1:
                    guard offset + 8 <= data.count else { throw ProtoError.truncated }
                    let value = data.subdata(in: offset..<(offset + 8))
                    offset += 8
                    items.append((field, wire, .fixed64(value)))
                case 2:
                    items.append((field, wire, .bytes(try readBytes())))
                case 5:
                    guard offset + 4 <= data.count else { throw ProtoError.truncated }
                    offset += 4
                    items.append((field, wire, .fixed32))
                default:
                    throw ProtoError.unsupported
                }
            }
            return items
        }
    }

    enum FieldPayload {
        case varint(UInt64)
        case bytes(Data)
        case fixed64(Data)
        case fixed32
    }

    enum ProtoError: Error {
        case truncated
        case unsupported
    }

    static func varint(_ value: UInt64) -> Data {
        var value = value
        var data = Data()
        while value > 0x7F {
            data.append(UInt8(value & 0x7F) | 0x80)
            value >>= 7
        }
        data.append(UInt8(value))
        return data
    }

    static func key(_ field: Int, _ wire: Int) -> Data {
        varint(UInt64((field << 3) | wire))
    }

    static func intField(_ field: Int, _ value: Int64) -> Data {
        key(field, 0) + varint(UInt64(bitPattern: value))
    }

    static func uintField(_ field: Int, _ value: UInt64) -> Data {
        key(field, 0) + varint(value)
    }

    static func bytesField(_ field: Int, _ value: Data) -> Data {
        key(field, 2) + varint(UInt64(value.count)) + value
    }

    static func stringField(_ field: Int, _ value: String) -> Data {
        bytesField(field, Data(value.utf8))
    }

    static func doubleField(_ field: Int, _ value: Double) -> Data {
        var bits = value.bitPattern.littleEndian
        let payload = Data(bytes: &bits, count: 8)
        return key(field, 1) + payload
    }

    static func messageField(_ field: Int, _ value: Data) -> Data {
        bytesField(field, value)
    }
}

import CommonCrypto
import Foundation
import Security
import zlib

enum TiebaIMCrypto {
    /// 贴吧客户端写死的 WebSocket RSA 公钥，SubjectPublicKeyInfo DER 的 Base64。
    static let publicKeyBase64 = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAwQpwBZxXJV/JVRF/uNfyMSdu7YWwRNLM8+2xbniGp2iIQHOikPpTYQjlQgMi1uvq1kZpJ32rHo3hkwjy2l0lFwr3u4Hk2Wk7vnsqYQjAlYlK0TCzjpmiI+OiPOUNVtbWHQiLiVqFtzvpvi4AU7C1iKGvc/4IS45WjHxeScHhnZZ7njS4S1UgNP/GflRIbzgbBhyZ9kEW5/OO5YfG1fy6r4KSlDJw4o/mw5XhftyIpL+5ZBVBC6E1EIiP/dd9AbK62VV1PByfPMHMixpxI3GM2qwcmFsXcCcgvUXJBa9k6zP8dDQ3csCM2QNT+CQAOxthjtp/TFWaD7MzOdsIYb3THwIDAQAB"

    static let pbkdfSalt = Data([0xA4, 0x0B, 0xC8, 0x34, 0xD6, 0x95, 0xF3, 0x13])

    static func randomSecret() -> Data {
        var bytes = [UInt8](repeating: 0, count: 31)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            bytes = (0..<31).map { _ in UInt8.random(in: 0...255) }
        }
        return Data(bytes)
    }

    static func aesKey(secret: Data) throws -> Data {
        var derived = Data(count: 32)
        let status = derived.withUnsafeMutableBytes { derivedBytes in
            secret.withUnsafeBytes { secretBytes in
                pbkdfSalt.withUnsafeBytes { saltBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        secretBytes.bindMemory(to: Int8.self).baseAddress,
                        secret.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        pbkdfSalt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
                        5,
                        derivedBytes.bindMemory(to: UInt8.self).baseAddress,
                        32
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw TiebaError.network("私信密钥派生失败") }
        return derived
    }

    static func rsaEncrypt(secret: Data) throws -> Data {
        guard let spki = Data(base64Encoded: publicKeyBase64) else {
            throw TiebaError.decode
        }
        let pkcs1 = try pkcs1PublicKey(fromSPKI: spki)
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: 2048
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(pkcs1 as CFData, attributes as CFDictionary, &error) else {
            throw TiebaError.network("私信公钥无法使用")
        }
        guard let encrypted = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, secret as CFData, &error) as Data? else {
            throw TiebaError.network("私信密钥加密失败")
        }
        return encrypted
    }

    static func pack(payload: Data, cmd: Int32, requestID: Int32, secret: Data, encrypt: Bool, compress: Bool) throws -> Data {
        var body = payload
        var flag: UInt8 = 0x08
        if compress {
            flag |= 0b0100_0000
            body = try gzip(body)
        }
        if encrypt {
            flag |= 0b1000_0000
            body = try aes(body, secret: secret, encrypt: true)
        }
        var packet = Data([flag])
        packet.append(contentsOf: withUnsafeBytes(of: cmd.bigEndian, Array.init))
        packet.append(contentsOf: withUnsafeBytes(of: requestID.bigEndian, Array.init))
        packet.append(body)
        return packet
    }

    static func unpack(_ packet: Data, secret: Data) throws -> (payload: Data, cmd: Int32, requestID: Int32) {
        guard packet.count >= 9 else { throw TiebaError.decode }
        let flag = packet[packet.startIndex]
        let cmd = packet.subdata(in: 1..<5).withUnsafeBytes { $0.load(as: Int32.self).bigEndian }
        let requestID = packet.subdata(in: 5..<9).withUnsafeBytes { $0.load(as: Int32.self).bigEndian }
        var body = packet.subdata(in: 9..<packet.count)
        if flag & 0b1000_0000 != 0 {
            body = try aes(body, secret: secret, encrypt: false)
        }
        if flag & 0b0100_0000 != 0 {
            body = try gunzip(body)
        }
        return (body, cmd, requestID)
    }

    static func aes(_ data: Data, secret: Data, encrypt: Bool) throws -> Data {
        let key = try aesKey(secret: secret)
        let outputCapacity = data.count + kCCBlockSizeAES128
        var output = Data(count: outputCapacity)
        var moved = 0
        let status = output.withUnsafeMutableBytes { outputBytes in
            data.withUnsafeBytes { dataBytes in
                key.withUnsafeBytes { keyBytes in
                    CCCrypt(
                        CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode),
                        keyBytes.baseAddress,
                        key.count,
                        nil,
                        dataBytes.baseAddress,
                        data.count,
                        outputBytes.baseAddress,
                        outputCapacity,
                        &moved
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw TiebaError.network("私信报文加解密失败") }
        output.count = moved
        return output
    }

    private static func pkcs1PublicKey(fromSPKI data: Data) throws -> Data {
        var offset = 0
        func readLength() throws -> Int {
            guard offset < data.count else { throw TiebaError.decode }
            let first = Int(data[offset])
            offset += 1
            if first & 0x80 == 0 { return first }
            let count = first & 0x7F
            guard count > 0, count <= 4, offset + count <= data.count else { throw TiebaError.decode }
            var length = 0
            for _ in 0..<count {
                length = (length << 8) | Int(data[offset])
                offset += 1
            }
            return length
        }
        func expect(_ tag: UInt8) throws -> Int {
            guard offset < data.count, data[offset] == tag else { throw TiebaError.decode }
            offset += 1
            return try readLength()
        }
        _ = try expect(0x30)
        let algorithmLength = try expect(0x30)
        offset += algorithmLength
        let bitLength = try expect(0x03)
        guard bitLength > 1, offset < data.count, data[offset] == 0 else { throw TiebaError.decode }
        offset += 1
        let keyLength = bitLength - 1
        guard offset + keyLength <= data.count else { throw TiebaError.decode }
        return data.subdata(in: offset..<(offset + keyLength))
    }

    private static func gzip(_ data: Data) throws -> Data {
        try transform(data, windowBits: 15 + 16, compress: true)
    }

    private static func gunzip(_ data: Data) throws -> Data {
        try transform(data, windowBits: 15 + 32, compress: false)
    }

    private static func transform(_ data: Data, windowBits: Int32, compress: Bool) throws -> Data {
        var stream = z_stream()
        let initStatus: Int32
        if compress {
            initStatus = deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, windowBits, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        } else {
            initStatus = inflateInit2_(&stream, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        }
        guard initStatus == Z_OK else { throw TiebaError.decode }
        defer {
            if compress { deflateEnd(&stream) } else { inflateEnd(&stream) }
        }

        var output = Data()
        let chunk = 16_384
        var buffer = [UInt8](repeating: 0, count: chunk)
        try data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: Bytef.self).baseAddress else { throw TiebaError.decode }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            while true {
                let status: Int32 = buffer.withUnsafeMutableBytes { out in
                    stream.next_out = out.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunk)
                    if compress {
                        return deflate(&stream, Z_FINISH)
                    }
                    return inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunk - Int(stream.avail_out)
                if produced > 0 {
                    output.append(buffer, count: produced)
                }
                if status == Z_STREAM_END { break }
                if status != Z_OK { throw TiebaError.decode }
                if !compress && stream.avail_in == 0 && produced == 0 { break }
            }
        }
        return output
    }
}

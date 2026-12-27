import Foundation

/// Google Authenticator's "Transfer accounts" QR codes: `otpauth-migration://offline?data=…`, a small Protocol
/// Buffers message. Only the fields used here are read.
public enum GoogleMigration {
    public struct Batch: Sendable {
        public var items: [Importer.Item]
        /// Which QR code this is, from 0.
        public var index: Int
        public var size: Int
    }

    public static func parse(_ text: String, now: Date = Date()) -> Batch? {
        guard text.count <= 16_000,
              let components = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme == "otpauth-migration",
              var encoded = components.queryItems?.first(where: { $0.name == "data" })?.value else { return nil }
        encoded = encoded.replacingOccurrences(of: " ", with: "+")
        guard let data = Data(base64Encoded: encoded), let fields = fields(data) else { return nil }
        var batch = Batch(items: [], index: 0, size: 1)
        for (number, value) in fields {
            switch (number, value) {
            case (1, .bytes(let account)): batch.items.append(item(account, now: now))
            case (3, .number(let n)): batch.size = Int(clamping: n)
            case (4, .number(let n)): batch.index = Int(clamping: n)
            default: break
            }
        }
        return batch
    }

    private static func item(_ data: Data, now: Date) -> Importer.Item {
        var secret = Data(), name = "", issuer = ""
        var algorithm: UInt64 = 1, digits: UInt64 = 1, type: UInt64 = 2, counter: UInt64 = 0
        for (number, value) in fields(data) ?? [] {
            switch (number, value) {
            case (1, .bytes(let v)): secret = v
            case (2, .bytes(let v)): name = String(decoding: v, as: UTF8.self)
            case (3, .bytes(let v)): issuer = String(decoding: v, as: UTF8.self)
            case (4, .number(let v)): algorithm = v
            case (5, .number(let v)): digits = v
            case (6, .number(let v)): type = v
            case (7, .number(let v)): counter = v
            default: break
            }
        }
        var account = name
        if let colon = name.firstIndex(of: ":") {
            if issuer.isEmpty { issuer = String(name[..<colon]) }
            account = String(name[name.index(after: colon)...])
        }
        let label = issuer.isEmpty ? account : issuer
        guard !secret.isEmpty else { return .failed(name: label, reason: .badKey) }
        let algorithms: [UInt64: OTPAlgorithm] = [0: .sha1, 1: .sha1, 2: .sha256, 3: .sha512]
        guard let method = algorithms[algorithm], type != 1 || counter < .max else { return .failed(name: label, reason: .unsupported) }
        return .entry(Entry(issuer: OTPAuthURI.clip(issuer), account: OTPAuthURI.clip(account), secret: secret,
                            kind: type == 1 ? .hotp : .totp, algorithm: method, digits: digits == 2 ? 8 : 6,
                            counter: counter, now: now))
    }

    private enum Value { case number(UInt64), bytes(Data) }

    private static func fields(_ data: Data) -> [(Int, Value)]? {
        let bytes = [UInt8](data)
        var i = 0
        var out: [(Int, Value)] = []

        func varint() -> UInt64? {
            var result: UInt64 = 0, shift: UInt64 = 0
            while i < bytes.count, shift < 64 {
                let byte = bytes[i]
                i += 1
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return result }
                shift += 7
            }
            return nil
        }

        while i < bytes.count {
            guard let tag = varint() else { return nil }
            let number = Int(clamping: tag >> 3)
            switch tag & 7 {
            case 0:
                guard let v = varint() else { return nil }
                out.append((number, .number(v)))
            case 2:
                guard let length = varint(), length <= UInt64(bytes.count - i) else { return nil }
                out.append((number, .bytes(Data(bytes[i..<i + Int(length)]))))
                i += Int(length)
            default:
                return nil
            }
        }
        return out
    }
}

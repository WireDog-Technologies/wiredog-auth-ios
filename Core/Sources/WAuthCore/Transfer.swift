import CryptoKit
import Compression
import Foundation

/// Moving codes between devices with QR codes only. See `docs/file-format.md`.
///
/// The new device shows a one-time 256-bit secret. The old device encrypts its list with a key made from it and shows
/// the result as a repeating series of QR codes.
public enum Transfer {
    static let offerPrefix = "wdauth-move:1:"
    static let partPrefix = "wdauth-part:1:"
    public static let chunkSize = 420
    static let maxParts = 200
    static let maxPlainBytes = 5_000_000

    public struct Offer: Equatable, Sendable {
        public let secret: Data

        public init() { secret = Crypto.randomBytes(32) }

        public init?(_ text: String) {
            guard text.hasPrefix(Transfer.offerPrefix),
                  let secret = Data(base64Encoded: String(text.dropFirst(Transfer.offerPrefix.count))),
                  secret.count == 32 else { return nil }
            self.secret = secret
        }

        public var text: String { Transfer.offerPrefix + secret.base64EncodedString() }

        var key: SymmetricKey {
            HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret),
                                   info: Data("wiredog-authenticator-move-1".utf8), outputByteCount: 32)
        }
    }

    struct Payload: Codable { var records: [Entry] }

    /// The texts of the QR codes, in order. Only codes in the list are sent.
    public static func parts(for records: [Entry], offer: Offer) throws -> [String] {
        let live = records.filter(\.isLive)
        let plain = try canonicalJSON(Payload(records: live))
        let packed = try (plain as NSData).compressed(using: .zlib) as Data
        let sealed = try Crypto.seal(packed, key: offer.key, context: "\(partPrefix)\(live.count)")
        let total = max(1, (sealed.count + chunkSize - 1) / chunkSize)
        guard total <= maxParts else { throw CryptoError.badData }
        return (0..<total).map { i in
            let chunk = sealed.dropFirst(i * chunkSize).prefix(chunkSize)
            return "\(partPrefix)\(live.count):\(i):\(total):\(Data(chunk).base64EncodedString())"
        }
    }

    /// Collects parts in any order, on the new device.
    public struct Receiver {
        public let offer: Offer
        private var chunks: [Int: Data] = [:]
        public private(set) var total = 0
        public private(set) var codeCount = 0

        public init(offer: Offer) { self.offer = offer }

        public var received: Int { chunks.count }
        public var isComplete: Bool { total > 0 && chunks.count == total }
        public var codesSoFar: Int { total == 0 ? 0 : codeCount * chunks.count / total }

        /// Returns false for anything that isn't a part of this move.
        @discardableResult
        public mutating func accept(_ text: String) -> Bool {
            guard text.count < 2000, text.hasPrefix(Transfer.partPrefix) else { return false }
            let fields = text.dropFirst(Transfer.partPrefix.count).split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count == 4, let count = Int(fields[0]), let index = Int(fields[1]), let parts = Int(fields[2]),
                  let chunk = Data(base64Encoded: String(fields[3])),
                  (0...10_000).contains(count), (1...Transfer.maxParts).contains(parts), (0..<parts).contains(index)
            else { return false }
            if parts != total || count != codeCount {
                chunks = [:]
                total = parts
                codeCount = count
            }
            chunks[index] = chunk
            return true
        }

        public func records() throws -> [Entry] {
            guard isComplete else { throw CryptoError.badData }
            var sealed = Data()
            for i in 0..<total { sealed.append(chunks[i] ?? Data()) }
            let packed = try Crypto.open(sealed, key: offer.key, context: "\(Transfer.partPrefix)\(codeCount)")
            let plain = try Transfer.inflate(packed)
            return try JSONDecoder().decode(Payload.self, from: plain).records
        }
    }

    /// Raw DEFLATE with a size limit.
    static func inflate(_ data: Data) throws -> Data {
        var offset = data.startIndex
        let filter = try InputFilter(.decompress, using: .zlib) { (length: Int) -> Data? in
            let end = data.index(offset, offsetBy: length, limitedBy: data.endIndex) ?? data.endIndex
            defer { offset = end }
            return offset == end ? nil : data.subdata(in: offset..<end)
        }
        var out = Data()
        while let page = try filter.readData(ofLength: 65_536), !page.isEmpty {
            out.append(page)
            guard out.count <= maxPlainBytes else { throw CryptoError.badData }
        }
        return out
    }
}

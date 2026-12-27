import Foundation

/// RFC 4648 Base32, the form setup keys come in.
public enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")

    public enum Problem: Error, Equatable {
        case empty
        /// A character that is never in a setup key. `group` counts groups of four from 1.
        case badCharacter(Character, group: Int)
        case tooShort
    }

    /// Spaces, hyphens, padding and letter case are ignored.
    public static func clean(_ text: String) -> String {
        String(text.uppercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "=" })
    }

    public static func decode(_ text: String) -> Result<Data, Problem> {
        let cleaned = clean(text)
        if cleaned.isEmpty { return .failure(.empty) }
        var bits = 0, value = 0
        var out = Data()
        for (index, character) in cleaned.enumerated() {
            guard let digit = alphabet.firstIndex(of: character) else {
                return .failure(.badCharacter(character, group: index / 4 + 1))
            }
            value = ((value << 5) | digit) & 0xFFFF
            bits += 5
            if bits >= 8 {
                bits -= 8
                out.append(UInt8((value >> bits) & 0xFF))
            }
        }
        return out.isEmpty ? .failure(.tooShort) : .success(out)
    }

    public static func encode(_ data: Data) -> String {
        var bits = 0, value = 0
        var out = ""
        for byte in data {
            value = ((value << 8) | Int(byte)) & 0xFFFF
            bits += 8
            while bits >= 5 {
                bits -= 5
                out.append(alphabet[(value >> bits) & 31])
            }
        }
        if bits > 0 { out.append(alphabet[(value << (5 - bits)) & 31]) }
        return out
    }

    /// In groups of four, as websites show it.
    public static func grouped(_ data: Data) -> String {
        let text = Array(encode(data))
        return stride(from: 0, to: text.count, by: 4)
            .map { String(text[$0..<min($0 + 4, text.count)]) }
            .joined(separator: " ")
    }
}

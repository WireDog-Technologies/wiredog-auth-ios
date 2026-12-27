import Foundation

/// The backup password made for the user: six words from a 2,048-word list, 66 bits.
public enum Passphrase {
    public static let wordCount = 6
    public static let minimumOwnLength = 12

    public static func make(from words: [String]) -> [String] {
        precondition(words.count >= 2048, "The word list is missing or short")
        var generator = SystemRandomNumberGenerator()
        return (0..<wordCount).map { _ in words.randomElement(using: &generator)! }
    }
}

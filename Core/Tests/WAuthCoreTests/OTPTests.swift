import XCTest
@testable import WAuthCore

/// The published vectors.
final class OTPTests: XCTestCase {
    func testRFC4226() {
        let secret = Data("12345678901234567890".utf8)
        let expected = ["755224", "287082", "359152", "969429", "338314",
                        "254676", "287922", "162583", "399871", "520489"]
        for (counter, code) in expected.enumerated() {
            XCTAssertEqual(OTP.hotp(secret: secret, counter: UInt64(counter), digits: 6, algorithm: .sha1), code)
        }
    }

    func testRFC6238() {
        let secrets: [OTPAlgorithm: Data] = [
            .sha1: Data("12345678901234567890".utf8),
            .sha256: Data("12345678901234567890123456789012".utf8),
            .sha512: Data("1234567890123456789012345678901234567890123456789012345678901234".utf8),
        ]
        let vectors: [(TimeInterval, String, String, String)] = [
            (59, "94287082", "46119246", "90693936"),
            (1111111109, "07081804", "68084774", "25091201"),
            (1111111111, "14050471", "67062674", "99943326"),
            (1234567890, "89005924", "91819424", "93441116"),
            (2000000000, "69279037", "90698825", "38618901"),
            (20000000000, "65353130", "77737706", "47863826"),
        ]
        for (time, sha1, sha256, sha512) in vectors {
            for (algorithm, expected) in [(OTPAlgorithm.sha1, sha1), (.sha256, sha256), (.sha512, sha512)] {
                let entry = Entry(issuer: "Test", account: "", secret: secrets[algorithm]!, algorithm: algorithm, digits: 8)
                XCTAssertEqual(entry.code(at: Date(timeIntervalSince1970: time)), expected)
            }
        }
    }

    func testSecondsLeftAndSplit() {
        XCTAssertEqual(OTP.secondsLeft(at: Date(timeIntervalSince1970: 60), period: 30), 30)
        XCTAssertEqual(OTP.secondsLeft(at: Date(timeIntervalSince1970: 89.9), period: 30), 1)
        XCTAssertEqual(OTP.split("482915"), "482 915")
        XCTAssertEqual(OTP.split("12345678"), "1234 5678")
    }

    func testSetupKeys() {
        XCTAssertEqual(try Base32.decode("jbsw y3dp-ehpk 3pxp").get(), Data([0x48, 0x65, 0x6C, 0x6C, 0x6F, 0x21, 0xDE, 0xAD, 0xBE, 0xEF]))
        XCTAssertEqual(Base32.decode("JBSW Y3DP EHPK 3PX1"), .failure(.badCharacter("1", group: 4)))
        XCTAssertEqual(Base32.decode("  "), .failure(.empty))
        let secret = Crypto.randomBytes(20)
        XCTAssertEqual(try Base32.decode(Base32.encode(secret)).get(), secret)
    }

    func testLinkRoundTrip() throws {
        var entry = Entry(issuer: "Work email", account: "sample@work.example", secret: Data("made-up".utf8),
                          algorithm: .sha512, digits: 8, period: 60)
        let parsed = try OTPAuthURI.parse(OTPAuthURI.string(for: entry))
        XCTAssertEqual(parsed.issuer, entry.issuer)
        XCTAssertEqual(parsed.account, entry.account)
        XCTAssertEqual(parsed.codeIdentity, entry.codeIdentity)
        entry.kind = OTPKind.hotp.rawValue
        entry.counter = 7
        XCTAssertEqual(try OTPAuthURI.parse(OTPAuthURI.string(for: entry)).counter, 7)
    }
}

import XCTest
@testable import WAuthCore

/// Files made by `scripts/make_fixtures.py`, which shares no code with the app. Android must pass the same ones.
final class FormatTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil))
        return try Data(contentsOf: url)
    }

    private let password = "maple river lantern orbit copper meadow"

    func testBackupFile() throws {
        let records = try BackupFile.read(try fixture("backup-v1.wdauth"), password: password)
        XCTAssertEqual(records.map(\.issuer), ["GitHub", "Credit union", "Caf\u{e9}"])
        XCTAssertEqual(records.map(\.websites), [["github.com", "example.com"], [], []])
        XCTAssertEqual(records[1].digits, 8)
        XCTAssertNotNil(records[2].extra["aFieldFromTheFuture"], "unknown fields are kept")
    }

    /// Test devices and their backups hold one address in `website`.
    func testSingleWebsiteBackup() throws {
        let records = try BackupFile.read(try fixture("backup-v1-single-website.wdauth"), password: password)
        XCTAssertEqual(records.map(\.websites), [["github.com"], [], []])
        XCTAssertNil(records[0].extra["website"])
        let written = String(decoding: try canonicalJSON(records[0]), as: UTF8.self)
        XCTAssertTrue(written.contains(#""websites":["github.com"]"#))
        XCTAssertFalse(written.contains(#""website":"#))
    }

    func testTransfer() throws {
        let lines = String(decoding: try fixture("transfer-v1.txt"), as: UTF8.self).split(separator: "\n").map(String.init)
        var receiver = Transfer.Receiver(offer: try XCTUnwrap(Transfer.Offer(lines[0])))
        for part in lines.dropFirst().reversed() { XCTAssertTrue(receiver.accept(part)) }
        XCTAssertTrue(receiver.isComplete)
        XCTAssertEqual(try receiver.records().map(\.websites), [["github.com", "example.com"], [], []])
    }

    func testOwnTransferRoundTrip() throws {
        let records = (0..<200).map { Entry(issuer: "Site \($0)", account: "sample@example.com", secret: Crypto.randomBytes(20)) }
        let offer = Transfer.Offer()
        var receiver = Transfer.Receiver(offer: offer)
        for part in try Transfer.parts(for: records, offer: offer) { receiver.accept(part) }
        XCTAssertEqual(try receiver.records(), records)
        var wrong = Transfer.Receiver(offer: Transfer.Offer())
        for part in try Transfer.parts(for: records, offer: offer) { wrong.accept(part) }
        XCTAssertThrowsError(try wrong.records())
    }

    func testGoogleTransfer() throws {
        let batch = try XCTUnwrap(GoogleMigration.parse(String(decoding: try fixture("google-migration.txt"), as: UTF8.self)))
        XCTAssertEqual(batch.size, 2)
        guard case .entry(let entry) = batch.items.first else { return XCTFail() }
        XCTAssertEqual(entry.issuer, "GitHub")
        XCTAssertEqual(entry.account, "sample@example.com")
        XCTAssertEqual(entry.secret, Data("made-up-google-secret".utf8))
    }

    func testOtherApps() throws {
        let files = [
            #"{"services":[{"name":"GitHub","secret":"JBSWY3DPEHPK3PXP","otp":{"account":"a","digits":6,"period":30,"algorithm":"SHA1","tokenType":"TOTP"}}]}"#,
            #"{"version":1,"header":{},"db":{"entries":[{"type":"totp","name":"a","issuer":"GitHub","info":{"secret":"JBSWY3DPEHPK3PXP","algo":"SHA1","digits":6,"period":30}}]}}"#,
            #"{"encrypted":false,"items":[{"name":"GitHub","login":{"totp":"JBSWY3DPEHPK3PXP","username":"a"}}]}"#,
            #"{"version":1,"entries":[{"content":{"uri":"otpauth://totp/a?secret=JBSWY3DPEHPK3PXP&issuer=GitHub"}}]}"#,
            "name,login_totp,login_username\n\"GitHub\",JBSWY3DPEHPK3PXP,a\n",
            "otpauth://totp/GitHub:a?secret=JBSWY3DPEHPK3PXP\n",
        ]
        for file in files {
            let items = try Importer.read(Data(file.utf8))
            guard items.count == 1, case .entry(let entry) = items[0] else { XCTFail(file); continue }
            XCTAssertEqual(entry.issuer, "GitHub", file)
        }
        XCTAssertThrowsError(try Importer.read(Data(#"{"servicesEncrypted":"x","services":[]}"#.utf8))) {
            XCTAssertEqual($0 as? Importer.Problem, .encrypted)
        }
    }

    /// Extreme numbers in a file or QR code never crash, at restore, at the next launch or on a tap.
    func testExtremeNumbers() throws {
        let key = try BackupFile.Key(password: password, kdf: .new(iterations: 1, memoryBytes: 8192))
        var old = Entry(issuer: "Old", account: "", secret: Data("made-up-old".utf8))
        old.revision = .max
        old.trashed = 0
        var odd = Entry(issuer: "Odd", account: "", secret: Data("made-up-odd".utf8), kind: .hotp, counter: .max)
        odd.digits = -1
        let read = try BackupFile.read(try BackupFile.write([old, odd], key: key), key: key)
        let restored = Merge.add(read, to: [], install: UUID()).records
        XCTAssertEqual(restored.count, 2)

        let expired = Merge.expireTrash(restored, install: UUID())
        XCTAssertEqual(expired.first { $0.id == old.id }?.purged, true)
        XCTAssertEqual(expired.first { $0.id == old.id }?.revision, .max)

        var counted = try XCTUnwrap(restored.first { $0.id == odd.id })
        XCTAssertFalse(counted.isUsable)
        XCTAssertNil(counted.code(at: Date()))
        counted.advanceCounter()
        XCTAssertEqual(counted.counter, .max)
    }

    func testLargestCounterIsRefused() throws {
        let link = "otpauth://hotp/x?secret=JBSWY3DPEHPK3PXP&counter="
        XCTAssertThrowsError(try OTPAuthURI.parse(link + "18446744073709551615"))
        var entry = try OTPAuthURI.parse(link + "18446744073709551614")
        entry.advanceCounter()
        XCTAssertEqual(entry.counter, .max)
        // The same in Google's format: secret, counter type, largest counter.
        let account = Data([0x0A, 2, 1, 2, 0x30, 1, 0x38] + [UInt8](repeating: 0xFF, count: 9) + [1])
        let message = Data([0x0A, UInt8(account.count)]) + account
        let batch = try XCTUnwrap(GoogleMigration.parse("otpauth-migration://offline?data=" + message.base64EncodedString()))
        guard case .failed(_, .unsupported)? = batch.items.first else { return XCTFail("Expected a refusal") }
    }

    /// Hostile input may be refused, but must never crash.
    func testGarbage() {
        for size in 0..<300 {
            let data = Crypto.randomBytes(size)
            _ = try? Importer.read(data)
            _ = try? BackupFile.inspect(data)
            _ = GoogleMigration.parse("otpauth-migration://offline?data=" + data.base64EncodedString())
            _ = try? OTPAuthURI.parse("otpauth://totp/x?secret=" + String(decoding: data, as: UTF8.self))
        }
    }
}

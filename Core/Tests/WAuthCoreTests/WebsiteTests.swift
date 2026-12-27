import XCTest
@testable import WAuthCore

final class WebsiteTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(Website.normalize("Example.com"), "example.com")
        XCTAssertEqual(Website.normalize("  https://www.Example.com/login?next=1 "), "example.com")
        XCTAssertEqual(Website.normalize("accounts.example.co.uk:443"), "accounts.example.co.uk")
        XCTAssertEqual(Website.normalize("www.com"), "www.com")
        for bad in ["", "example", "my site.com", "jamie@gmail.com", "https://user@example.com", "192.168.0.1",
                    "-a.com", "a..com", "ex\u{430}mple.com"] {
            XCTAssertNil(Website.normalize(bad), bad)
        }
    }

    /// Records without a website are written exactly as before, and a deleted record keeps no address.
    func testRecordField() throws {
        var entry = Entry(issuer: "Site", account: "sample@example.com", secret: Data("made-up".utf8))
        XCTAssertFalse(String(decoding: try canonicalJSON(entry), as: UTF8.self).contains("website"))
        entry.websites = ["example.com", "example.org"]
        let read = try JSONDecoder().decode(Entry.self, from: try canonicalJSON(entry))
        XCTAssertEqual(read.websites, ["example.com", "example.org"])
        entry.purge(by: UUID())
        XCTAssertEqual(entry.websites, [])
    }

    func testSeveralAddresses() {
        XCTAssertEqual(Website.clean(["https://www.Example.com/a", "example.com", "no", "example.org"]),
                       ["example.com", "example.org"])
        XCTAssertEqual(Website.offered([], automatic: ["example.com"]), ["example.com"])
        XCTAssertEqual(Website.offered([], automatic: []), [])
        XCTAssertEqual(Website.offered(["not an address"], automatic: ["example.com"]), ["example.com"])
        XCTAssertEqual(Website.offered(["example.org"], automatic: ["example.com"]), ["example.org"])

        // Only a choice that differs from the automatic one is stored.
        XCTAssertEqual(Website.choice(["www.Example.com", " "], automatic: ["example.com"]), [])
        XCTAssertEqual(Website.choice([""], automatic: ["example.com"]), [])
        XCTAssertEqual(Website.choice(["example.com", "example.org"], automatic: ["example.com"]),
                       ["example.com", "example.org"])
        XCTAssertEqual(Website.choice(["example.org"], automatic: []), ["example.org"])
        XCTAssertNil(Website.choice(["example.com", "example"], automatic: ["example.com"]))

        let both = ["example.com", "example.org"]
        for site in ["example.com", "Login.Example.org"] { XCTAssertTrue(Website.covers(site, both), site) }
        for site in ["badexample.com", "example.com.evil.test", "example.net"] {
            XCTAssertFalse(Website.covers(site, both), site)
        }
    }

    /// Every address the system sends counts, and each must still be the site or a true subdomain.
    func testEveryAddressSent() {
        let addresses = ["example.com"]
        XCTAssertEqual(Website.match(["example.net", "login.example.com"], addresses), "login.example.com")
        XCTAssertNil(Website.match(["example.net", "example.com.evil.test", "badexample.com"], addresses))
        XCTAssertNil(Website.match([], addresses))
    }

    /// Backup, restore and transfer all carry every address.
    func testAddressesSurviveBackupAndTransfer() throws {
        var entry = Entry(issuer: "Site", account: "sample@example.com", secret: Data("made-up".utf8))
        entry.websites = ["example.com", "example.org"]

        let password = "maple river lantern orbit copper meadow"
        let key = try BackupFile.Key(password: password, kdf: .new(iterations: 1, memoryBytes: 8 * 1024 * 1024))
        let file = try BackupFile.write([entry], key: key)
        let restored = Merge.add(try BackupFile.read(file, password: password), to: [], install: UUID())
        XCTAssertEqual(restored.records.first?.websites, entry.websites)

        let offer = Transfer.Offer()
        var receiver = Transfer.Receiver(offer: offer)
        for part in try Transfer.parts(for: [entry], offer: offer) { receiver.accept(part) }
        XCTAssertEqual(try receiver.records().first?.websites, entry.websites)
    }
}

import XCTest
@testable import NokcanduCore
@testable import NokcanduStreams

/// Account IDs typed by hand, addresses pasted after signing in with a browser, the registration's reasons, and stream
/// logs that are safe to post publicly.
final class PSNSignInAndLogTests: XCTestCase {
    private let id = Data([0xC7, 0x9F, 0xC0, 0x6F, 0x4C, 0x67, 0x23, 0x7C])   // "x5/Ab0xnI3w="

    func testAccountIDsAreReadInEveryFormPeopleFindThemIn() {
        XCTAssertEqual(id.base64EncodedString(), "x5/Ab0xnI3w=")
        for typed in ["x5/Ab0xnI3w=", "x5/Ab0xnI3w", "  x5/Ab0xnI3w=\n", "\"x5/Ab0xnI3w=\"", "x5_Ab0xnI3w=", "x5/Ab0x nI3w="] {
            XCTAssertEqual(PlayStationAccount.entry(typed), .valid(id), typed)
        }
        let n = UInt64(littleEndian: id.withUnsafeBytes { $0.load(as: UInt64.self) })
        XCTAssertEqual(PlayStationAccount.entry(String(n)), .valid(id))                       // Sony's numeric user ID
        XCTAssertEqual(PlayStationAccount.entry(String(n, radix: 16)), .valid(id))            // hexadecimal (has letters)
        XCTAssertEqual(PlayStationAccount.entry(""), .empty)
    }

    func testWrongAccountIDsSayWhatsWrong() {
        guard case .problem(let online) = PlayStationAccount.entry("Alex_Gamer") else { return XCTFail() }
        XCTAssertTrue(online.contains("online ID"))
        guard case .problem(let online12) = PlayStationAccount.entry("AlexGamer123") else { return XCTFail() }   // 12 chars: 9 bytes
        XCTAssertTrue(online12.contains("online ID"))
        guard case .problem(let short) = PlayStationAccount.entry(Data([1, 2, 3, 4]).base64EncodedString()) else { return XCTFail() }
        XCTAssertTrue(short.contains("4 bytes"), short)
        guard case .problem(let zeros) = PlayStationAccount.entry("AAAAAAAAAAA=") else { return XCTFail() }
        XCTAssertTrue(zeros.contains("zeros"))
        XCTAssertNil(PlayStationAccount.bytes("not an id!"))
        // An 11-character name whose last letter carries bits base64 of 8 bytes can't have isn't taken as an ID.
        XCTAssertNil(PlayStationAccount.bytes("AlexPlaysPB"))
    }

    func testAddressesPastedAfterSigningInWithABrowser() {
        let page = "https://remoteplay.dl.playstation.net/remoteplay/redirect?code=v3.AbC123&cid=x"
        XCTAssertEqual(PlayStationAccount.pasted(page), .code("v3.AbC123"))
        XCTAssertEqual(PlayStationAccount.pasted("  <\(page)>\n"), .code("v3.AbC123"))
        XCTAssertEqual(PlayStationAccount.pasted("remoteplay.dl.playstation.net/remoteplay/redirect?code=v3.AbC123"), .code("v3.AbC123"))
        XCTAssertEqual(PlayStationAccount.pasted("v3.AbC123"), .code("v3.AbC123"))
        XCTAssertEqual(PlayStationAccount.pasted(""), .empty)
        guard case .refused(let why) = PlayStationAccount.pasted("https://remoteplay.dl.playstation.net/remoteplay/redirect?error=invalid_scope&error_description=bad%20scope") else { return XCTFail() }
        XCTAssertTrue(why.contains("bad scope"), why)
        guard case .problem(let sony) = PlayStationAccount.pasted("https://my.account.sony.com/central/signin/?x=1") else { return XCTFail() }
        XCTAssertTrue(sony.contains("Finish signing in"))
        guard case .problem = PlayStationAccount.pasted("https://example.com/remoteplay/redirect?code=abc") else { return XCTFail() }
        guard case .problem = PlayStationAccount.pasted("https://remoteplay.dl.playstation.net/remoteplay/redirect") else { return XCTFail() }
    }

    func testTheSignInAsksInEnglishAsSonysOwnAppDoes() {
        XCTAssertTrue(PlayStationAccount.signInURL(duid: PlayStationPSN.newClientDUID()).absoluteString.contains("request_locale=en_US"))
    }

    func testRegistrationFailuresSayWhy() {
        let reason = { PlayStationRegistrationHelp.reason(fromLog: $0) ?? "" }
        XCTAssertTrue(reason(["Regist received HTTP code 403", "Reported Application Reason: 0x80108b09 (Registration failed, probably invalid PIN)"]).contains("PIN"))
        XCTAssertTrue(reason(["Reported Application Reason: 0x80108b02 (Invalid PSN ID)"]).contains("PSN account"))
        XCTAssertTrue(reason(["Reported Application Reason: 0x80108b10 (Remote is already in use)"]).contains("in use"))
        XCTAssertTrue(reason(["The console refused the registration search, keep its Link Device (PS5) or Add Device (PS4) screen with the code open while registering"]).contains("Link Device"))
        XCTAssertTrue(reason(["Regist failed to send search: Operation not permitted"]).contains("Local Network"))
        XCTAssertTrue(reason(["Regist timed out waiting for search response"]).contains("didn't answer"))
        XCTAssertNil(PlayStationRegistrationHelp.reason(fromLog: ["Regist starting search"]))
    }

    func testLogsAreSafeToPostPublicly() {
        let me = ShareableLog.Identity(home: "/Users/alexm", user: "alexm", fullName: "Alex Morgan", macName: "Alex's MacBook Air", hostName: "Alexs-MacBook-Air.local",
                                       otherNames: ["Jordans-Gaming-Rig"])
        let secrets = [
            "https://remoteplay.dl.playstation.net/remoteplay/redirect?code=v3.ZZsecretcode&cid=1",
            "token request: refresh_token=8f3kd93kdk3kd93kdk3 access_token: aBcD1234eFgH5678",
            "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig",
            "account ID x5/Ab0xnI3w= registered",
            "user_id=7279847329471023811 and 7279847329471023811 again",
            "regist key 0f1e2d3c4b5a69788796a5b4c3d2e1f0 console 00000007004100801234567890abcdef1234567890abcdef",
            "rp_key: qL3Xb9Zp0Tn5Vw2Ky8Ra1A==",
            "console MAC 3C:22:FB:0A:1B:2C",
            "Remote Play (PSN): session 7d3e8f1a-2b4c-4d5e-9f60-718293a4b5c6 via 73.94.12.200 and 2601:441:8000:1:a8b2::5",
            "mail alex.morgan@example.com from /Users/alexm/Library/Logs/x and Alex's MacBook Air (Alexs-MacBook-Air)",
            "Alex's PC answered; Morgan too; pin=48213307 passcode: 1234",
            "Check Jordans-Gaming-Rig at 192.168.1.214: The host didn't answer in time.",
            "PSN members {\"onlineId\":\"AlexPlays\",\"accountId\":\"7279847329471023811\"}",
        ].joined(separator: "\n")
        let out = ShareableLog.clean(secrets, identity: me)
        for leak in ["ZZsecretcode", "8f3kd93kdk3kd93kdk3", "aBcD1234eFgH5678", "eyJhbGci", "x5/Ab0xnI3w", "7279847329471023811", "0f1e2d3c4b5a",
                     "1234567890abcdef", "qL3Xb9Zp0Tn5Vw2Ky8Ra1A", "3C:22:FB", "7d3e8f1a", "73.94.12.200", "2601:441", "alex.morgan@", "alexm",
                     "Alex", "Morgan", "MacBook Air", "48213307", "AlexPlays", "1234", "Jordan"] {
            XCTAssertFalse(out.contains(leak), "\(leak) survived:\n\(out)")
        }
        // What troubleshooting needs stays.
        let kept = ShareableLog.clean("2026-12-05T04:12:33Z Remote Play: found PS5-344 (PS5 at 192.168.1.181, on, system 0x09608011)\nRegist received HTTP code 403\nReported Application Reason: 0x80108b09\nPSN sign-in: my.account.sony.com/central/signin answered HTTP 400\nVideo: HEVC 1920×1080 at 60 fps", identity: me)
        for k in ["PS5-344", "192.168.1.181", "HTTP code 403", "0x80108b09", "my.account.sony.com/central/signin answered HTTP 400", "HEVC 1920×1080 at 60 fps", "2026-12-05T04:12:33Z"] {
            XCTAssertTrue(kept.contains(k), "\(k) was lost:\n\(kept)")
        }
    }
}

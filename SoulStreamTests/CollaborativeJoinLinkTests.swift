import Foundation
import Testing
@testable import SoulStream

struct CollaborativeJoinLinkTests {
    @Test func roundTripsSoulStreamJoinURL() throws {
        let link = CollaborativeJoinLink(sessionID: "abc", peerName: "Host Phone", token: "tok123", pin: "0421")
        let parsed = try #require(CollaborativeJoinLink.parse(link.url))
        #expect(parsed.sessionID == "abc")
        #expect(parsed.peerName == "Host Phone")
        #expect(parsed.token == "tok123")
        #expect(parsed.pin == "0421")
        #expect(link.url.scheme == "soulstream")
    }

    @Test func acceptsLegacySoulStreamScheme() throws {
        let url = try #require(URL(string: "minidisc://join?session=s1&peer=Car&token=secret&pin=1111"))
        let parsed = try #require(CollaborativeJoinLink.parse(url))
        #expect(parsed.sessionID == "s1")
        #expect(parsed.token == "secret")
    }

    @Test func rejectsUnrelatedURLs() {
        #expect(CollaborativeJoinLink.parse(URL(string: "https://example.test/join")!) == nil)
        #expect(CollaborativeJoinLink.parse(URL(string: "soulstream://other?session=s&token=t")!) == nil)
    }

    @Test func parseAnyReadsBrowserGuestURL() throws {
        let url = try #require(URL(string: "http://192.168.1.8:8741/?t=tok123&session=s1&peer=Car&pin=1111"))
        let parsed = try #require(CollaborativeJoinLink.parseAny(url))
        #expect(parsed.token == "tok123")
        #expect(parsed.sessionID == "s1")
        #expect(parsed.peerName == "Car")
        #expect(CollaborativeJoinLink.parse(url) == nil)
    }
}

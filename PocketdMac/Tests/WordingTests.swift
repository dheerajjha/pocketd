import Foundation
import Testing
@testable import PocketdKit

/// What a Mac says about itself: in its own windows, in the pages it serves, and in what it tells other apps.
@Suite("Wording")
struct WordingTests {
    /// The words in quotes on each line of code, with where they are. Comments are skipped.
    private func strings(in file: String) throws -> [(line: Int, text: String)] {
        let quoted = /"((?:[^"\\]|\\.)*)"/
        return try Repository.text(file).components(separatedBy: "\n").enumerated().flatMap { index, line -> [(line: Int, text: String)] in
            guard !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") else { return [] }
            return line.matches(of: quoted).map { (index + 1, String($0.output.1)) }
        }
    }

    private var sources: [String] { Repository.swiftFiles(in: "PocketdMac/Sources") }

    @Test("nothing in the app talks about tapping, or calls the Mac a phone")
    func macWords() throws {
        #expect(sources.count > 25)
        // The one place a phone is named is the purchase that covers both.
        let aboutThePurchase = ["Your iPhone too", "One purchase covers Pocketd on your Mac and your iPhone.", "iphone"]
        for file in sources {
            for (line, text) in try strings(in: file) where !aboutThePurchase.contains(text) {
                let words = text.lowercased().split { !$0.isLetter }
                for word in ["tap", "tapped", "phone", "iphone", "ipad", "swipe"] {
                    #expect(!words.contains(Substring(word)), "\(file):\(line) says \(word)")
                }
            }
        }
    }

    /// App Review turned Pocketd 1.1.3 down for wording that led people to a permission sheet's answer. The iPhone app's
    /// `PermissionWordingTests` hold its screens to that, and these hold this app's.
    @Test("nothing says which answer to give macOS, and usage data is never called anonymous")
    func permissionWords() throws {
        for file in sources {
            for (line, text) in try strings(in: file) {
                let lower = text.lowercased()
                for phrase in ["click allow", "choose allow", "press allow", "click ok", "grant", "turn on all", "allow the prompt", "anonymous", "anonymis", "anonymiz"] {
                    #expect(!lower.contains(phrase), "\(file):\(line) says \(phrase)")
                }
                #expect(!["Connect", "Allow", "Set it up"].contains(text), "\(file):\(line) is a button called \(text)")
            }
        }
        let server = try Repository.text("PocketdMac/Sources/Views/ServerView.swift")
        #expect(server.contains("macOS may ask about your local network; any answer is fine."))
    }

    @Test("no price is written down")
    func noPrices() throws {
        for file in sources + Repository.swiftFiles(in: "PocketdMac/Tests") {
            for (line, text) in try strings(in: file) {
                #expect(text.firstMatch(of: /[$€£₹¥]\s?\d+[.,]\d/) == nil, "\(file):\(line) has a price in it")
            }
        }
    }

    // MARK: The pages the server gives a browser

    @Test("every phrase meant for a phone is still in the pages, and is said about a Mac")
    func servedPhrases() {
        let pages = ChatPage.html + SetupPage.html(serverName: "Pocketd") + "Tap New code on the phone."
        for (phone, mac) in MacWording.phrases {
            #expect(pages.contains(phone), "no longer in a page, so it is no longer replaced: \(phone)")
            #expect(!mac.lowercased().contains("phone"), "\(mac)")
            #expect(hostWords(pages).contains(mac), "\(mac)")
        }
    }

    @Test("a page served by a Mac never calls it a phone")
    func servedPages() {
        for page in [ChatPage.html, SetupPage.html(serverName: "Pocketd")] {
            let shown = hostWords(page)
                .replacing(/(?s)\/\*.*?\*\//, with: "")
                .replacing(/(?s)<!--.*?-->/, with: "")
                .components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            for line in shown {
                let words = line.lowercased().split { !$0.isLetter }
                #expect(!words.contains("phone") && !words.contains("iphone"), "\(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }

    @Test("being paused is said about a Mac too")
    func paused() {
        for condition in [ServeCondition.thermal, .battery] {
            #expect(condition.message.contains("Mac"))
            #expect(!condition.message.lowercased().contains("phone"))
            #expect(condition.macSentence?.isEmpty == false)
        }
        #expect(ServeCondition.ok.macSentence == nil)
    }

    @Test("the examples point at this Mac and never at a phone")
    func snippets() throws {
        let address = try #require(URL(string: "http://127.0.0.1:11434"))
        let snippets = ClientSnippets.all(baseURL: address, apiKey: "pk-test", model: "qwen3-1.7b")
        #expect(snippets.map(\.title) == ["curl", "Python", "JavaScript", "Open WebUI"])
        for snippet in snippets {
            #expect(snippet.body.contains("http://127.0.0.1:11434"), "\(snippet.title)")
            #expect(snippet.body.contains("pk-test"), "\(snippet.title)")
            #expect(!"\(snippet.body) \(snippet.note ?? "")".lowercased().contains("phone"), "\(snippet.title)")
        }
    }

    // MARK: Failures

    @Test("every failure has a sentence written for a Mac", arguments: [
        InferenceError.noModelLoaded, .modelNotFound("x"), .modelMismatch(requested: "a", loaded: "b"), .contextExhausted, .cancelled,
        .backend("ggml: something internal"), SystemModelFailure.guardrail.error, SystemModelFailure.unavailable(.turnedOff)
    ])
    func failures(error: InferenceError) {
        let failure = ReplyFailure(error)
        #expect(!failure.sentence.isEmpty)
        for word in ["iPhone", "phone", "ggml", " in Settings"] where !failure.sentence.contains("limit in Settings") {
            #expect(!failure.sentence.contains(word), "\(failure.sentence)")
        }
    }

    // MARK: The project

    @Test("the engine and the event library are the iPhone app's, at the same versions")
    func samePins() throws {
        let (mac, iPhone) = (try Repository.text("PocketdMac/project.yml"), try Repository.text("project.yml"))
        for pin in [/revision: ([0-9a-f]{40})/, /exactVersion: ([0-9.]+)/] {
            let ours = try #require(mac.firstMatch(of: pin)?.output.1)
            #expect(iPhone.matches(of: pin).map(\.output.1).contains(ours))
        }
        // One identifier is what makes one purchase cover both.
        #expect(mac.contains("PRODUCT_BUNDLE_IDENTIFIER: dev.pocketd.app\n"))
        #expect(iPhone.contains("POCKETD_BUNDLE_ID: dev.pocketd.app\n"))
    }
}

import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PocketdKit

// The small rules, each on its own.

@MainActor
@Suite("Awake, and letting go")
struct AwakeTests {
    @Test("only a server on mains power keeps the Mac awake, and only if it may")
    func modes() {
        func mode(_ serving: Bool, _ writing: Bool, keeps: Bool = true, plugged: Bool = true) -> StayAwake.Mode {
            StayAwake.mode(isServing: serving, isWriting: writing, keepsAwake: keeps, isPluggedIn: plugged)
        }
        #expect(mode(true, false) == .awake)
        #expect(mode(true, false, plugged: false) == .working)
        #expect(mode(true, false, keeps: false) == .working)
        #expect(mode(false, true) == .working)
        #expect(mode(false, false) == .off)
    }

    @Test("memory is let go after the wait, never while something is being written")
    func delays() throws {
        let used = Date(timeIntervalSinceReferenceDate: 0)
        #expect(!ReleaseDelay.fifteenMinutes.isDue(lastUse: used, now: used + 14 * 60, isBusy: false))
        #expect(ReleaseDelay.fifteenMinutes.isDue(lastUse: used, now: used + 15 * 60, isBusy: false))
        #expect(!ReleaseDelay.fifteenMinutes.isDue(lastUse: used, now: used + 60 * 60, isBusy: true))
        #expect(!ReleaseDelay.never.isDue(lastUse: used, now: used + 1_000_000, isBusy: false))

        let suite = "pocketd.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        #expect(ReleaseDelay.stored(in: defaults) == .fifteenMinutes)
        defaults.set(ReleaseDelay.never.rawValue, forKey: Keys.releaseAfter)
        #expect(ReleaseDelay.stored(in: defaults) == .never)
        defaults.removePersistentDomain(forName: suite)
    }
}

@Suite("Lists and exports")
struct TranscriptTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    @Test("chats are grouped by calendar day, not by hours gone")
    @MainActor
    func days() throws {
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 0, minute: 30)))
        func chat(_ title: String, hoursAgo: Double) -> ChatModel.Summary {
            .init(Conversation(title: title, updatedAt: now.addingTimeInterval(-hoursAgo * 3600), messages: [.user(title)]))
        }
        let chats = [
            chat("just now", hoursAgo: 0.2), chat("before midnight", hoursAgo: 1), chat("three days", hoursAgo: 72),
            chat("two weeks", hoursAgo: 14 * 24), chat("last year", hoursAgo: 400 * 24)
        ]
        let groups = ChatDays.group(chats, now: now, calendar: calendar)
        #expect(groups.map(\.title) == ["Today", "Yesterday", "This week", "This month", "Older"])
        #expect(groups.map { $0.chats.map(\.title) } == [["just now"], ["before midnight"], ["three days"], ["two weeks"], ["last year"]])
        #expect(ChatDays.group([], now: now, calendar: calendar).isEmpty)
    }

    @Test("a chat exports as Markdown, pictures counted and the brain named")
    func markdown() {
        let conversation = Conversation(
            title: "Bakery", createdAt: Date(timeIntervalSince1970: 1_798_000_000),
            messages: [
                ChatMessage(role: .system, content: "hidden"),
                ChatMessage(role: .user, content: "Name it", images: [Data([1])]), ChatMessage(role: .assistant, content: "**Salt**")
            ]
        )
        let text = TranscriptText.markdown(conversation, brain: "Qwen3 1.7B", locale: Locale(identifier: "en_GB"), timeZone: .gmt)
        #expect(text.hasPrefix("# Bakery\n\n"))
        #expect(text.contains(" · Qwen3 1.7B\n"))
        #expect(text.contains("**You**\n\n_1 picture_\nName it\n\n**Pocketd**\n\n**Salt**\n"))
        #expect(!text.contains("hidden"))
    }

    @Test("a title makes a file name nothing trips over", arguments: [
        ("What does a/b: mean?", "What does a b mean"), ("…", "Conversation"), ("  Two\nlines ", "Two lines"), ("..hidden", "hidden")
    ])
    func fileNames(title: String, name: String) {
        #expect(TranscriptText.fileName(for: Conversation(title: title, messages: [.user("Hello")])) == name)
    }

    @Test("a request says where it came from, how fast it went and how long it took")
    func requestText() {
        let entry = RequestLogEntry(
            method: "POST", path: "/v1/chat/completions", clientAddress: "::1", statusCode: 200, model: "qwen3-1.7b",
            promptTokens: 1840, completionTokens: 412, duration: 3.94, streamed: true
        )
        #expect(entry.source == "This Mac")
        #expect(entry.durationText == "\(3.9.formatted(.number.precision(.fractionLength(1)))) s")
        #expect(entry.speedText == "105")
        #expect(entry.tokenText == "\(Format.count(1840)) in, 412 out")
        let waiting = RequestLogEntry(method: "POST", path: "/api/chat", clientAddress: "192.168.1.9")
        #expect(waiting.source == "192.168.1.9")
        #expect(waiting.outcomeText == "Answering…")
        #expect(waiting.speedText == nil && waiting.durationText == nil && waiting.tokenText == nil)
    }

    @Test("memory is counted in the Mac's own gigabytes")
    func memory() {
        #expect(memoryText(24 * 1_073_741_824) == "24 GB")
        #expect(memoryText(Int64(13.92 * 1_073_741_824)) == "\(13.9.formatted()) GB")
        #expect(memoryText(512 * 1_048_576).hasPrefix("512"))
    }
}

@Suite("Pictures")
struct PictureTests {
    private func png(_ width: Int, _ height: Int, alpha: Bool) throws -> Data {
        let info = alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info.rawValue
        ))
        if !alpha {
            context.setFillColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        let out = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return out as Data
    }

    private func image(_ data: Data) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    @Test("a big picture comes down to 896 on its long side, and a small one stays as it is")
    func sizes() throws {
        let large = try image(#require(Pictures.prepare(png(2400, 1200, alpha: false))))
        #expect(large.width == 896 && large.height == 448)
        let small = try image(#require(Pictures.prepare(png(300, 200, alpha: false))))
        #expect(small.width == 300 && small.height == 200)
    }

    @Test("see-through parts come out white, not black")
    func transparency() throws {
        let picture = try image(#require(Pictures.prepare(png(40, 40, alpha: true))))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(pixel[0] > 250 && pixel[1] > 250 && pixel[2] > 250)
    }

    @Test("something that isn't a picture is turned away")
    func junk() { #expect(Pictures.prepare(Data("not a picture".utf8)) == nil) }
}

/// Searching, against a server on this Mac that answers as Hugging Face does.
@MainActor
@Suite("Hugging Face search")
struct HubTests {
    private let budget = DeviceBudget(physicalMemoryBytes: 16 * 1_073_741_824, hasIncreasedMemoryLimit: true, servedContextTokens: 4096)

    private func model(_ web: LocalWeb) -> HubModel {
        HubModel(hub: HuggingFaceSearch(session: .init(configuration: .ephemeral), host: web.url), pause: .milliseconds(1))
    }

    @Test("lists chat models that could fit, and the sizes of the one opened")
    func search() async throws {
        let web = try await LocalWeb { path in
            if path.contains("/tree/") {
                return .json("""
                [{"path": "README.md", "size": 10}, {"path": "Qwen3-4B-Q8_0.gguf", "size": 4280000000},
                 {"path": "Qwen3-4B-Q4_K_M.gguf", "size": 2500000000}, {"path": "Qwen3-4B-BF16.gguf", "size": 99000000000}]
                """)
            }
            return .json("""
            [{"id": "Qwen/Qwen3-4B-GGUF", "downloads": 412000, "likes": 1, "gated": false, "pipeline_tag": "text-generation"},
             {"id": "someone/Qwen3-Embedding-4B-GGUF", "downloads": 900000, "gated": false, "pipeline_tag": "feature-extraction"},
             {"id": "someone/Qwen3-4B-uncensored-GGUF", "downloads": 800000, "gated": false, "pipeline_tag": "text-generation"}]
            """)
        }
        let hub = model(web)
        await hub.search("q", budget: budget)
        #expect(hub.results == .idle)
        #expect(web.requests.isEmpty)

        await hub.search(" qwen3 ", budget: budget)
        guard case let .found(repositories) = hub.results else { Issue.record("\(hub.results)"); return }
        #expect(repositories.map(\.id) == ["Qwen/Qwen3-4B-GGUF"])
        #expect(web.requests.first?.path.contains("search=qwen3") == true)

        await hub.read("Qwen/Qwen3-4B-GGUF")
        guard case let .sizes(weights, projector)? = hub.files["Qwen/Qwen3-4B-GGUF"] else { Issue.record("no sizes"); return }
        #expect(projector == nil)
        let offers = HubModel.offers(in: "Qwen/Qwen3-4B-GGUF", weights: weights, projector: projector, budget: budget)
        #expect(offers.map(\.title) == ["Q4_K_M", "Q8_0", "BF16"])
        #expect(offers.map(\.isUsualChoice) == [true, false, false])
        #expect(offers.map(\.isOffered) == [true, true, false])
        #expect(offers.first?.record.downloadURL.absoluteString.hasPrefix("https://huggingface.co/Qwen/Qwen3-4B-GGUF/resolve/main/") == true)

        // Read once, however often it is opened.
        let before = web.requests.count
        await hub.read("Qwen/Qwen3-4B-GGUF")
        #expect(web.requests.count == before)
        web.stop()
    }

    @Test("says what went wrong without the address in it", arguments: [(429, "busy"), (401, "account"), (500, "Try again")])
    func failures(status: Int, word: String) async throws {
        let web = try await LocalWeb { _ in .json("{}", status: status) }
        let hub = model(web)
        await hub.search("qwen3", budget: budget)
        guard case let .failed(sentence) = hub.results else { Issue.record("\(hub.results)"); return }
        #expect(sentence.contains(word))
        #expect(!sentence.contains("127.0.0.1"))
        web.stop()
    }

    @Test("nothing found, and nobody there")
    func nothing() async throws {
        let web = try await LocalWeb { _ in .json("[]") }
        let hub = model(web)
        await hub.search("zzzz", budget: budget)
        #expect(hub.results == .nothing("zzzz"))
        web.stop()
        let dead = HubModel(hub: HuggingFaceSearch(host: try #require(URL(string: "http://127.0.0.1:9"))), pause: .milliseconds(1))
        await dead.search("qwen3", budget: budget)
        #expect(dead.results == .failed("Hugging Face can't be reached from this network."))
        #expect(HubModel.sentence(for: URLError(.notConnectedToInternet)).contains("offline"))
    }

    @Test("a search given up for the next letter leaves no error behind")
    func givenUp() async throws {
        let web = try await LocalWeb { _ in .json("[]") }
        let hub = HubModel(hub: HuggingFaceSearch(session: .init(configuration: .ephemeral), host: web.url), pause: .seconds(30))
        let search = Task { await hub.search("qwen", budget: budget) }
        try await Task.sleep(for: .milliseconds(20))
        search.cancel()
        await search.value
        #expect(hub.results == .idle)
        #expect(web.requests.isEmpty)
        web.stop()
    }
}

/// The iPhone app's splitter, compiled here as it is.
@Suite("Message markdown")
struct MarkdownTests {
    @Test("splits prose, lists and code, and holds an unfinished code block together")
    func blocks() {
        let blocks = MessageMarkdown.blocks(of: "## Title\n\nSome *words*.\n\n- one\n- two\n\n```swift\nlet a = 1\n")
        #expect(blocks.count == 4)
        #expect(blocks.first == .heading(level: 2, text: "Title"))
        #expect(blocks[1] == .paragraph("Some *words*."))
        if case let .list(ordered, items) = blocks[2] {
            #expect(!ordered)
            #expect(items.map(\.text) == ["one", "two"])
        } else { Issue.record("not a list") }
        if case let .code(language, code) = blocks[3] {
            #expect(language == "swift")
            #expect(code.contains("let a = 1"))
        } else { Issue.record("not code") }
    }
}

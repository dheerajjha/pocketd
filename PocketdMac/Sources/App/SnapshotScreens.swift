#if DEBUG
import PocketdKit
import SwiftUI

/// Every screen, with something in it and with nothing, for `-snapshot`. Nothing here is reachable in the app.
@MainActor
enum SnapshotScreens {
    static var all: [Snapshots.Screen] {
        [
            screen("server") { serving($0) },
            screen("server-idle") { app in
                serving(app)
                app.server.stage(state: .running(host: "192.168.1.31", port: 11434), requests: Array(Demo.requests.dropFirst()))
                app.server.traffic.clear()
            },
            screen("server-min", MainWindow.smallest.width, MainWindow.smallest.height) { serving($0) },
            screen("server-wide", 1760, 1000) { serving($0) },
            screen("server-room", 1460, 890) { app in
                serving(app)
                let others = ["192.168.1.12", "192.168.1.67"].map {
                    RequestLogEntry(date: Date().addingTimeInterval(-33), method: "POST", path: "/api/chat", clientAddress: $0,
                                    statusCode: 200, model: "qwen3-1.7b", completionTokens: 165, duration: 2.5, streamed: true)
                }
                app.server.stage(state: app.server.state, requests: [Demo.requests[0]] + others + Demo.requests.dropFirst(), pairing: app.server.pairing)
            },
            screen("desk", 1160, 765) { app in serving(app); app.desk = true },
            screen("server-off") { app in
                app.place = .server
                app.brains.stage(installed: Demo.installed)
            },
            screen("server-port-taken") { app in
                app.place = .server
                app.isPro = true
                app.brains.stage(installed: Demo.installed, resident: "qwen3-1.7b")
                app.server.stage(state: .failed(""), wanted: true, problem: .portTaken(11434, free: 11435))
            },
            screen("server-no-brain") { app in
                app.place = .server
                app.isPro = true
                app.brains.stage()
                app.server.stage(state: .running(host: "127.0.0.1", port: 11434))
            },
            screen("server-cooling") { app in
                serving(app)
                app.server.stage(state: app.server.state, pairing: app.server.pairing, condition: .thermal)
                app.server.traffic.clear()
            },

            screen("brains") { library($0) },
            screen("brains-min", MainWindow.smallest.width, MainWindow.smallest.height) { library($0) },
            screen("brains-wide", 1430, 952) { library($0) },
            screen("brains-shelf", 1420, 876) { app in
                app.place = .brains
                app.isPro = true
                app.brains.stage(installed: Demo.installed, transfers: [Demo.arrivingLarge], resident: "qwen3-1.7b",
                                 choice: .downloaded(id: "qwen3-1.7b"))
                app.chat.stage(Demo.conversations, showing: nil)
            },
            screen("brains-library", 1510, 986) { Demo.bigLibrary($0) },
            screen("brains-long", 860, 622) { Demo.bigLibrary($0) },
            .init("brains-small-memory", width: 1120, height: 1040) {
                MainWindow().environment(Demo.app(memoryGB: 4) { $0.place = .brains; $0.brains.stage() })
            },
            .init("brains-filter", width: 1120, height: 720) {
                NavigationSplitView { Sidebar().navigationSplitViewColumnWidth(min: 200, ideal: 228, max: 320) } detail: { BrainsView(localSearch: "024") }
                    .environment(Demo.app { Demo.bigLibrary($0) })
            },
            screen("brains-paused") { app in
                app.place = .brains
                var pick = Demo.arriving
                pick.advance(to: .paused(DownloadInterruption.offline.sentence))
                app.brains.stage(transfers: [pick])
            },
            .init("portraits", width: 920, height: 480) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 30) {
                    ForEach([ModelRecord.builtInID, ModelRecord.privateCloudComputeID] + ModelCatalog.all.map(\.id), id: \.self) { id in
                        VStack(spacing: 10) {
                            BrainPortrait(id: id, size: 115)
                            BrainPortrait(id: id, size: 32)
                            Text(verbatim: id).font(.caption)
                        }
                    }
                }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.pd.canvas)
            },
            screen("brains-empty") { app in
                app.place = .brains
                app.brains.stage()
            },
            .init("brains-search", width: 1080, height: 720) { hub(isPro: true, Demo.found, Demo.files) },
            .init("brains-search-locked", width: 1080, height: 720) { hub(isPro: false, .idle, [:]) },
            .init("brains-search-offline", width: 1080, height: 720) {
                hub(isPro: true, .failed(HubModel.sentence(for: URLError(.notConnectedToInternet))), [:])
            },

            screen("requests") { app in
                serving(app)
                app.place = .requests
            },
            screen("requests-min", MainWindow.smallest.width, MainWindow.smallest.height) { app in
                serving(app)
                app.place = .requests
            },
            screen("requests-full", 1210, 768) { app in
                serving(app)
                app.place = .requests
                let more = (0..<192).map { index in
                    RequestLogEntry(date: .now.addingTimeInterval(-900 - Double(index * 4)), method: "POST", path: "/api/chat",
                                    clientAddress: "192.168.1.\(1 + index % 9)", statusCode: 200, model: "smollm2-360m",
                                    completionTokens: index + 3, duration: 2.5, streamed: true)
                }
                app.server.stage(state: app.server.state, requests: Demo.requests + more)
                app.server.selectedRequest = Demo.requests[1].id
            },
            screen("requests-empty") { app in
                app.place = .requests
                app.server.stage(state: .running(host: "127.0.0.1", port: 11434))
            },

            screen("chat") { talking($0) },
            screen("chat-min", MainWindow.smallest.width, MainWindow.smallest.height) { talking($0) },
            screen("chat-wide", 1760, 1000) { talking($0) },
            screen("chat-reading", 1190, 850) { talking($0) },
            screen("chat-long", 860, 598) { app in
                Demo.bigLibrary(app)
                app.place = .chat
                let thread = Conversation(messages: [.user(String(repeating: "كلمة طويلة في هذا السؤال · ", count: 18)),
                    .assistant(String(repeating: "The first draft has an exceptionally long name. ", count: 6) + "\n\n```swift\nlet project = \"" + String(repeating: "abcdef", count: 44) + "\"\n```")])
                app.chat.stage([thread] + Demo.conversations, showing: thread.id)
                app.chat.draft = String(repeating: "كيف يمكنني اختصار هذا النص؟ ", count: 12)
            },
            screen("chat-new") { app in
                app.brains.stage(installed: Demo.installed, choice: .downloaded(id: "qwen3-1.7b"))
                app.chat.stage(Demo.conversations, showing: nil)
            },
            screen("chat-first") { $0.brains.stage() },
            screen("chat-first-min", MainWindow.smallest.width, MainWindow.smallest.height) { $0.brains.stage(builtIn: .available) },
            screen("chat-thinking") { app in
                app.brains.stage(installed: Demo.installed, choice: .downloaded(id: "qwen3-1.7b"))
                app.chat.stage(Demo.conversations, showing: Demo.short.id, replying: ("", .thinking))
            },
            .init("chat-writing", width: 1080, height: 720) { Writing() },
            screen("chat-arriving") { app in
                app.brains.stage(transfers: [Demo.arriving])
                app.chat.stage(Demo.conversations, showing: nil)
                app.chat.draft = "What should I pack for three days in Hampi in January?"
                app.chat.send()
            },
            screen("chat-failed") { app in
                app.brains.stage(installed: Demo.installed, choice: .downloaded(id: "qwen3-1.7b"))
                app.chat.stage(Demo.conversations, showing: Demo.asked.id, failure: ReplyFailure(InferenceError.contextExhausted))
            },
            screen("chat-day") { app in
                app.brains.stage(installed: Demo.installed, choice: .downloaded(id: "qwen3-1.7b"))
                app.chat.stage(Demo.conversations, showing: nil)
                app.chat.draft = "What's on my calendar tomorrow?"
                app.chat.send()
            },
            screen("chat-agenda") { app in
                day(app)
                app.place = .chat
                let card = AnswerCard(source: PersonalDataToolNames.calendar, symbol: "calendar", title: String(localized: "Today"),
                    sections: [.list(.init(items: app.day.events.map { event in
                        AnswerCard.Item(text: event.title, detail: event.timeText() + " – " + Format.time(event.end), accent: event.location, symbol: "clock")
                    }))], subject: CalendarRange.today.rawValue)
                let discussion = Conversation(modelID: "qwen3-1.7b", messages: [
                    .user(OfferedQuestion.today.text),
                    .init(role: .assistant, content: app.day.agenda.summary, cards: [card]),
                    .user("When do I have time for a run?"),
                    .assistant("Try **11:00 to 11:45**. That gives you 15 minutes after the review and another 45 minutes before lunch.")
                ])
                app.chat.stage([discussion] + Demo.conversations, showing: discussion.id)
            },

            settings("settings-general", .general, 514),
            settings("settings-server", .server, 600),
            settings("settings-server-end", .server, 600, anchor: .bottom),
            settings("settings-chat", .chat, 476),
            settings("settings-privacy", .privacy, 610),
            settings("settings-privacy-end", .privacy, 610, anchor: .bottom),
            settings("settings-pro", .pro, 356),

            panel("menubar-on", 480) { serving($0) },
            panel("menubar-off", 315) { $0.brains.stage(installed: Demo.installed, choice: .downloaded(id: "qwen3-1.7b")) },
            panel("menubar-trouble", 395) { app in
                app.isPro = true
                app.brains.stage(transfers: [Demo.arriving])
                app.server.stage(wanted: true, problem: .portTaken(11434, free: 11435))
            },
            .init("menubar-icon", width: 300, height: 90) { MenuBarIcons() },
            .init("menubar-motion", width: 840, height: 194) { MenuBarFrames() },

            intro("welcome", .meet), intro("welcome-choices", .brain), intro("welcome-connect", .connect),
            intro("welcome-morning", .everyMorning), intro("welcome-ready", .allSet),
            screen("today") { day($0) }, screen("today-empty") { $0.place = .today },
            screen("today-min", 860, 540) { day($0) },
            screen("today-long", 860, 700) { app in
                day(app)
                app.day.name = String(repeating: "نورالهدى ", count: 6)
            },
            screen("routines") { day($0); $0.place = .routines },
            screen("routines-empty") { $0.place = .routines },
            .init("routine-editor", width: 490, height: 542) {
                RoutineEditor(draft: RoutineDraft(.overdueWatcher)).environment(Demo.app { day($0) })
            },
            .init("routine-result", width: 530, height: 352) {
                RoutineResult().environment(Demo.app { app in day(app); app.routines.resultID = app.routines.items.last?.id })
            },
            .init("pro", width: 752, height: 510) { sheet(staged, note: nil) },
            .init("pro-unavailable", width: 752, height: 510) { sheet(.unavailable, note: nil) },
            .init("pro-pending", width: 752, height: 510) { sheet(staged, note: ProCopy.waitingForApproval) }
        ] + [0.06, 0.19, 0.29, 0.46, 0.71, 0.96, 1.18, 1.38].enumerated().map { i, time in
            screen("arc-\(i)") { app in
                serving(app)
                app.server.traffic.stage(progress: time, chunks: 11)
            }
        }
    }

    // MARK: Building one

    private static func intro(_ name: String, _ screen: Intro.Screen) -> Snapshots.Screen {
        .init(name, width: 720, height: 486) {
            WelcomeView(screen: screen).environment(Demo.app { app in
                app.brains.stage(builtIn: .available)
                if screen == .everyMorning || screen == .allSet { day(app) }
            })
        }
    }

    private static func day(_ app: AppState) {
        let cal = Calendar.current
        func at(_ hour: Int, _ minute: Int = 0) -> Date {
            cal.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
        }
        app.place = .today
        app.brains.stage(installed: Demo.installed, resident: "qwen3-1.7b", choice: .downloaded(id: "qwen3-1.7b"))
        app.chat.stage(Demo.conversations, showing: nil)
        app.day.name = "Sam"
        app.day.stage([
            DayEvent(eventIdentifier: "a", title: "Design review", location: "Studio 4", start: at(10), end: at(10, 45)),
            DayEvent(eventIdentifier: "b", title: "Lunch with Maya", location: "Olive Café", start: at(12, 30), end: at(13, 30)),
            DayEvent(eventIdentifier: "c", title: "Pick up prints", start: at(16), end: at(16, 15))
        ], [DayReminder(id: "a", title: "Send Sam the book list", due: at(8), dueHasTime: true),
            DayReminder(id: "b", title: "Return the library books", due: at(14), dueHasTime: true),
            DayReminder(id: "c", title: "Buy fresh ginger", due: at(18), dueHasTime: true)], now: at(10, 15))
        var morning = RoutineTemplate.morningBrief.task()
        morning.settle(.nothingToReport(firing: at(7, 30), ranAt: at(7, 30), context: .foreground))
        var overdue = RoutineTemplate.overdueWatcher.task()
        overdue.settle(.reported(firing: at(9), ranAt: at(9), context: .foreground, output: Untrusted("One reminder is overdue. Send Sam the book list.")))
        app.routines.stage([morning, overdue])
    }

    private static func screen(_ name: String, _ width: CGFloat = 1080, _ height: CGFloat = 720,
                               _ stage: @escaping (AppState) -> Void) -> Snapshots.Screen {
        .init(name, width: width, height: height) { MainWindow().environment(Demo.app(stage)) }
    }

    private static func settings(_ name: String, _ tab: SettingsView.Tab, _ height: CGFloat, anchor: UnitPoint = .top) -> Snapshots.Screen {
        .init(name, width: 578, height: height) {
            SettingsView(tab: tab).defaultScrollAnchor(anchor).environment(ProStore(sample: .locked)).environment(Demo.app { app in
                app.brains.stage(installed: Demo.installed)
                app.chat.stage(Demo.conversations, showing: nil)
            })
        }
    }

    private static func panel(_ name: String, _ height: CGFloat, _ stage: @escaping (AppState) -> Void) -> Snapshots.Screen {
        .init(name, width: 300, height: height) {
            MenuBarPanel().environment(Demo.app(stage)).frame(maxHeight: .infinity, alignment: .top).background(.regularMaterial)
        }
    }

    private static func hub(isPro: Bool, _ results: HubModel.Results, _ files: [String: HubModel.Files]) -> some View {
        let hub = HubModel(hub: HuggingFaceSearch(host: URL(string: "http://127.0.0.1:9")!), pause: .seconds(3600))
        hub.stage(results, files: files)
        return NavigationSplitView { Sidebar().navigationSplitViewColumnWidth(min: 200, ideal: 228, max: 320) } detail: {
            BrainsView(hub: hub, search: "qwen3")
        }
            .tint(Color.pd.accent)
            .environment(Demo.app { app in
                app.isPro = isPro
                app.place = .brains
                app.brains.stage(installed: Demo.installed)
            })
    }

    /// A price for the screenshot comes from the command line. There is none in the app to show.
    private static var staged: ProSheet.Price {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "-price"), index + 1 < arguments.count else { return .loading }
        return .ready(arguments[index + 1])
    }

    private static func sheet(_ price: ProSheet.Price, note: String?) -> some View {
        ProSheet(price: price, note: nil, buy: {}, restore: {}, close: {}, pending: note != nil)
    }

    private static func serving(_ app: AppState) {
        app.place = .server
        app.isPro = true
        app.brains.stage(installed: Demo.installed, resident: "qwen3-1.7b", choice: .downloaded(id: "qwen3-1.7b"))
        app.chat.stage(Demo.conversations, showing: nil)
        var configuration = ServerConfiguration(binding: .localNetwork, apiKey: "pk-example-for-screenshot-only-0000", maxContextTokens: 8192)
        configuration.thermalTolerance = .pausesOnlyWhenCritical
        app.server.stage(
            state: .running(host: "192.168.1.31", port: 11434), requests: Demo.requests,
            pairing: .init(code: "482917", expires: Date().addingTimeInterval(540), attemptsRemaining: 5), configuration: configuration
        )
        app.server.traffic.stage(progress: 1.18, chunks: 25)
    }

    private static func library(_ app: AppState) {
        app.place = .brains
        app.brains.stage(installed: Demo.installed, transfers: [Demo.arrivingLarge, Demo.paused], resident: "qwen3-1.7b",
                         choice: .downloaded(id: "qwen3-1.7b"), builtIn: .available)
    }

    private static func talking(_ app: AppState) {
        app.brains.stage(installed: Demo.installed, resident: "qwen3-1.7b", choice: .downloaded(id: "qwen3-1.7b"))
        app.chat.stage(Demo.conversations, showing: Demo.long.id, speed: .init(brain: "Qwen3 1.7B", tokensPerSecond: 112, seconds: 3.1, modelID: "qwen3-1.7b"))
    }

    /// A reply longer than the window, arriving, to see that the window follows it down.
    private struct Writing: View {
        @State private var app = Demo.app { stage($0, lines: 0) }

        var body: some View {
            MainWindow().environment(app).task {
                for lines in 1...40 {
                    Self.stage(app, lines: lines)
                    try? await Task.sleep(for: .milliseconds(15))
                }
            }
        }

        private static func stage(_ app: AppState, lines: Int) {
            app.brains.stage(installed: Demo.installed, resident: "qwen3-1.7b", choice: .downloaded(id: "qwen3-1.7b"))
            let text = (0..<lines).map { "\($0 + 1). Name number \($0 + 1), and a word about the sea." }.joined(separator: "\n")
            app.chat.stage(Demo.conversations, showing: Demo.short.id, replying: (text, lines == 0 ? .thinking : .writing))
        }
    }

    private struct MenuBarIcons: View {
        var body: some View {
            HStack(spacing: 24) {
                ForEach([true, false], id: \.self) { isOn in
                    Image(nsImage: MenuBarIcon.image(isOn: isOn))
                    Image(nsImage: MenuBarIcon.image(isOn: isOn)).resizable().frame(width: 60, height: 48)
                }
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// At menu-bar resolution the clearing around a pulse matters as much as
    /// the point itself. Show the frames at 1x and enlarged on the same surface.
    private struct MenuBarFrames: View {
        var body: some View {
            let origin = Date(timeIntervalSince1970: 10)
            HStack(spacing: 18) {
                ForEach(0...10, id: \.self) { frame in
                    let at = origin.addingTimeInterval(Double(frame) * 0.13)
                    let pulse = Flight.positions(at: at, received: origin, sent: [origin.addingTimeInterval(0.5)])
                    let icon = MenuBarIcon.image(isOn: true, pulse: pulse.incoming ?? pulse.outgoing.first)
                    VStack(spacing: 17) {
                        Image(nsImage: icon)
                        Image(nsImage: icon).resizable().frame(width: 56, height: 45)
                        Text(verbatim: String(frame * 130)).monospacedDigit().font(.caption)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.regularMaterial)
        }
    }
}

@MainActor
private enum Demo {
    static func app(memoryGB: Int64 = 24, _ stage: (AppState) -> Void) -> AppState {
        let suite = "pocketd.snapshots.\(ProcessInfo.processInfo.processIdentifier)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: Keys.completedWelcome)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("snapshots-\(UUID().uuidString)")
        let app = AppState(.standIns(folder: folder, defaults: defaults, memory: memoryGB * 1_073_741_824))
        if CommandLine.arguments.contains("-large") { app.chat.setTextSize(ChatModel.sizes.upperBound) }
        app.place = .chat
        stage(app)
        return app
    }

    private static func ago(_ minutes: Double) -> Date { Date().addingTimeInterval(-minutes * 60) }

    // MARK: Brains

    static let installed = ["qwen3-1.7b", "smolvlm-500m", "smollm2-360m"].compactMap(ModelCatalog.model)

    static func bigLibrary(_ app: AppState) {
        app.place = .brains
        var records = [ModelRecord]()
        for n in 0..<96 {
            var record = ModelCatalog.all[n % ModelCatalog.all.count]
            let suffix = String(format: "%03d", n)
            record.id = "collection-" + suffix
            record.displayName = n.isMultiple(of: 4) ? "تصنيف مجموعة الصور والمنشورات-Extended-Multilingual-Edition-Q4_K_M-" + suffix : "Local edition " + suffix
            records.append(record)
        }
        app.brains.stage(installed: records, choice: .downloaded(id: records[0].id))
        let history = (0..<400).map { n in
            Conversation(updatedAt: ago(Double(n * 45)), messages: [.user("Notes for the next launch: feedback from the long review, item \(n)")])
        }
        app.chat.stage(history, showing: nil)
    }

    private static func transfer(_ id: String, _ fraction: Double, rate: Double) -> ModelTransfer {
        let record = ModelCatalog.model(withID: id)!
        let total = record.totalDownloadBytes
        let received = Int64(Double(total) * fraction)
        return ModelTransfer(record: record, state: .running(DownloadProgress(
            modelID: id, receivedBytes: received, totalBytes: total, bytesPerSecond: rate, secondsRemaining: Double(total - received) / rate
        )))
    }

    static let arriving = transfer("qwen3-1.7b", 0.34, rate: 11_400_000)
    static let arrivingLarge = transfer("gemma-4-e2b", 0.62, rate: 24_800_000)
    static let paused: ModelTransfer = {
        var stopped = transfer("llama-3.2-3b", 0.21, rate: 1)
        let bytes = byteText(stopped.bytesSoFar?.receivedBytes ?? 0)
        stopped.advance(to: .paused(mac("Paused. \(bytes) kept.")))
        return stopped
    }()

    // MARK: The hub

    /// The package makes these only from the hub's answers, so they are read from one.
    private static func read<T: Decodable>(_ json: String) -> T {
        try! JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    static let found = HubModel.Results.found(read("""
    [{"id": "Qwen/Qwen3-4B-GGUF", "downloads": 412000, "likes": 210, "gated": false},
     {"id": "unsloth/Qwen3-8B-GGUF", "downloads": 286300, "likes": 164, "gated": false},
     {"id": "bartowski/Qwen_Qwen3-14B-GGUF", "downloads": 97400, "likes": 88, "gated": false},
     {"id": "someone/Qwen3-Private-7B-GGUF", "downloads": 1240, "likes": 3, "gated": true}]
    """))
    static let files: [String: HubModel.Files] = ["unsloth/Qwen3-8B-GGUF": .sizes(read("""
    [{"path": "Qwen3-8B-Q3_K_M.gguf", "sizeBytes": 4120000000},
     {"path": "Qwen3-8B-Q4_K_M.gguf", "sizeBytes": 5030000000},
     {"path": "Qwen3-8B-Q8_0.gguf", "sizeBytes": 8710000000},
     {"path": "Qwen3-8B-BF16.gguf", "sizeBytes": 16390000000}]
    """), projector: nil)]

    // MARK: Requests

    static let requests: [RequestLogEntry] = [
        .init(date: ago(0.1), method: "POST", path: "/v1/chat/completions", clientAddress: "192.168.1.44", model: "qwen3-1.7b", streamed: true),
        .init(date: ago(1.4), method: "POST", path: "/v1/chat/completions", clientAddress: "127.0.0.1", statusCode: 200, model: "qwen3-1.7b",
              promptTokens: 1840, completionTokens: 412, duration: 3.9, streamed: true),
        .init(date: ago(2.2), method: "POST", path: "/api/chat", clientAddress: "192.168.1.44", statusCode: 200, model: "qwen3-1.7b",
              promptTokens: 96, completionTokens: 230, duration: 2.1, streamed: true),
        .init(date: ago(3), method: "POST", path: "/api/chat", clientAddress: "192.168.1.44", statusCode: 503),
        .init(date: ago(6), method: "GET", path: "/v1/models", clientAddress: "192.168.1.58", statusCode: 401),
        .init(date: ago(7), method: "POST", path: "/pair", clientAddress: "192.168.1.44", statusCode: 200),
        .init(date: ago(7.5), method: "POST", path: "/pair", clientAddress: "192.168.1.44", statusCode: 403),
        .init(date: ago(12), method: "POST", path: "/api/generate", clientAddress: "127.0.0.1", statusCode: 200, model: "smollm2-360m",
              promptTokens: 22, completionTokens: 64, duration: 0.4)
    ]

    // MARK: Conversations

    private static func turn(_ question: String, _ answer: String, _ minutes: Double) -> [ChatMessage] {
        [ChatMessage(role: .user, content: question, sentAt: ago(minutes)), ChatMessage(role: .assistant, content: answer, sentAt: ago(minutes))]
    }

    static let long = Conversation(
        createdAt: ago(12), updatedAt: ago(2), modelID: "qwen3-1.7b",
        messages: turn("How do I read a JSON file in Swift without crashing on bad input?", """
        Decode it with `JSONDecoder` and let the error come back to you instead of forcing it:

        ```swift
        func load<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(type, from: data)
        }
        ```

        Three things to watch for:

        - **Missing keys** throw, so make a field optional if it can be absent.
        - Dates need a `dateDecodingStrategy`, or they are read as numbers.
        - `try?` hides *which* key was wrong. Use it only where any failure means the same thing.
        """, 12) + turn("Which of those is the most common mistake?", """
        The first. A file written by an older version of an app is usually missing a key that the new version expects, and the whole file fails to load because of it.
        """, 2)
    )

    static let asked = Conversation(
        createdAt: ago(30), updatedAt: ago(26), modelID: "qwen3-1.7b",
        messages: turn("Summarise the notes I pasted earlier.", "They cover the move to the new office: dates, who packs what, and the two rooms still without desks.", 30)
            + [ChatMessage(role: .user, content: "Now turn all of it into a checklist, room by room.", sentAt: ago(26))]
    )

    static let short = Conversation(
        createdAt: ago(1), updatedAt: ago(1), modelID: "qwen3-1.7b",
        messages: [ChatMessage(role: .user, content: "Give me three names for a small bakery by the sea.", sentAt: ago(1)),
                   ChatMessage(role: .assistant, content: "", sentAt: ago(1))]
    )

    static let conversations = [
        long, asked, short,
        Conversation(createdAt: ago(1500), updatedAt: ago(1500), modelID: "qwen3-1.7b", messages: turn("Make this email shorter and friendlier", "Sure.", 1500)),
        Conversation(createdAt: ago(1700), updatedAt: ago(1700), modelID: "smollm2-360m", messages: turn("Regex for a UK postcode", "Here it is.", 1700)),
        Conversation(createdAt: ago(5200), updatedAt: ago(5200), modelID: "qwen3-1.7b", messages: turn("What does errno 48 mean?", "The address is in use.", 5200)),
        Conversation(createdAt: ago(22_000), updatedAt: ago(22_000), modelID: "qwen3-1.7b", messages: turn("Plan a slow week in Lisbon", "Happily.", 22_000))
    ]
}
#endif

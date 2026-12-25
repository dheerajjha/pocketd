# pocketd

pocketd turns an iPhone into a local model server that speaks the Ollama and OpenAI wire formats, inside an iOS app.
`Sources/PocketdKit` is the server and its API, a Swift package with no inference dependency. The app target (`App/`,
generated from `project.yml` by XcodeGen) adds llama.cpp through LocalLLMClient and Apple's FoundationModels.
`CONTRIBUTING.md` holds the rules for routes, the package boundary and capability claims.

## Build and verify
- `make test` runs the package tests in about a second. `make verify` runs them and then compiles the app for a
  simulator, and is what "it builds" means here. `make app` only runs `xcodegen generate`; a green `make app` says
  nothing about whether the app compiles.
- The app needs Xcode 27, because it calls iOS 27 SDK API. Command-line builds pass `-skipMacroValidation`, since
  LocalLLMClient's macro plugin otherwise waits for a "Trust & Enable" click that no headless build can give.
- `make catalogue` checks every curated weights file and projector at its exact byte count using a four-byte GGUF
  probe; both parts count toward fit. `make smoke BASE=http://<phone-ip>:11434 KEY=pk-...` exercises a running server on a device.
- CI runs on every push to `main` and every pull request: package tests on macOS 26 and 15, and a simulator build of
  the app on Xcode 27.
- Those package jobs use older Swift toolchains than Xcode 27. Before Swift 6.4 a struct with a private stored
  property has a private memberwise initializer (write the `init` out), and `swift build` copies String Catalogs
  without compiling them (tests that need another language take the `.needsCompiledCatalogs` trait). Reproduce both
  with `swift test --build-system native --scratch-path <temporary folder>`.

## Simulator and device limits
- A simulator gives the app about 722 MB (`os_proc_available_memory()`, which the no-memory-limit entitlements file does
  not change). Only SmolLM2 360M fits, and it is correctly refused tools, so checking that a model calls a tool and the
  tool writes needs a physical device. llama.cpp runs on the simulator's CPU, so simulator speed means nothing.
- `make device-install DEVICE=<udid>` builds Release and stamps `CURRENT_PROJECT_VERSION` with a timestamp, so the
  build on the phone can be identified. Record something as verified on a device only against a build you can name;
  when a claim or a capture depends on exactly which code is running, use a TestFlight build.
- Debug builds started from Xcode load Pocketd Pro from `App/Resources/Pocketd.storekit`. A simulator launched from the
  command line ignores that file; pass `-pocketd.proOverride on|off|early` instead.
- For an isolated, read-only Debug preview, set `POCKETD_SAMPLE_SCREEN` to `ask-day`, `ask-reminder`, `brain`,
  `today`, `sleep`, `routines`, `server` or `models`. `SampleApp` replaces the normal launch before any stores or
  services start. It uses a separate defaults domain, fictional records and a display-only server state. The older
  interactive seed and tour can write to EventKit. Keep them separate. A new language needs a row in `SampleDay`;
  `SampleDayTests` checks every translated reminder against Ask. A mounted preview reports its locale and layout
  in the container's `tmp/sample-ready.json`.

## Cancellation and dictation
- An interrupted scheduled prompt stays due. A cancelled stream can end without throwing, even after emitting words; neither that prefix nor an empty result is a completed run.
- Tap the Ask mic to start and again to finish, or hold and release. Only confirmed final words may send, once, to the same ready brain and selection intent. PCC must be explicitly chosen, effective and resident. A changed or unavailable destination, interruption or missing final leaves the draft editable.
- Dictating into existing words or a staged photo adds to the draft for an explicit Send. Within a mic turn, revise overlapping audio rather than appending hypotheses. Keep separate request IDs across long pauses; segment timestamps can be absent or start again at zero in a new request.
- Constructing or discarding a composer must not open the microphone. `AVAudioEngine.inputNode` creates the input on first access; release only the tap, engine and session acquired by an explicit authorized Start.

## Conversation entry
- Main Ask resumes the explicitly chosen chat. Pages reuse their own discussions (routines by ID); a Shortcut question gets its invocation's thread. A supplied question must not take an existing draft or its photos, or cut off a previous reply. `ConversationEntryTests` cover the policy and old transcript format.
- New, History and page switches require a successful save of the outgoing editor. A failed save keeps its text/photos visible and retires that tap; in-sheet examples and follow-ups use the same empty-draft guard as a supplied question.

## Apple Private Cloud Compute
- Only an explicit phone selection may send a request to PCC. Preserve the local defaults, a separate cloud model ID, and downloaded-only LAN serving. Recheck the signed build, Apple's actual readiness, and the per-user quota rather than guessing from the device name or a previous launch. See `docs/apple-private-cloud-compute.md` for device and signing verification.

## Model-origin calendar and reminder changes
- `ModelPersonalDataWrites` checks the explicitly submitted Ask turn before even looking for a duplicate or completion target. Keep model proposals and history out of the authority channel. A card tap or Undo is a different, native action. Show the actual write-body receipt; a parsed call, a failed save and an already-existing reminder are not new writes. Unrecognized command forms fail closed (English directive, arbitrary-script title).

## Upload-time rule
App Intent, App Shortcut and Control strings must not name Apple products (iPhone, iPad, Apple Watch, Siri). Nothing
fails locally; Apple rejects the build during processing (ITMS-90626). Before an upload, `grep -i` the built app's
`Metadata.appintents/extract.actionsdata` and the widget extension's. The rule covers every translation of those
strings, not only the English.

## Localization
English plus 33 languages: ar ca cs da de el es fi fr he hi hr hu id it ja ko ms nb nl pl pt-BR pt-PT ro ru sk sv th
tr uk vi zh-Hans zh-Hant. There are five String Catalogs:
- `App/Resources/Localizable.xcstrings`, `InfoPlist.xcstrings` and `AppShortcuts.xcstrings`, named one by one in
  project.yml like the other `App/Resources` files.
- `App/Widgets/Localizable.xcstrings`, which the widget's source folder picks up.
- `Sources/PocketdKit/Resources/Localizable.xcstrings`, the package's resource (`defaultLocalization: "en"`).

XcodeGen derives knownRegions from the catalogues, so a new language needs no project.yml change. Never rewrite a
catalogue with a JSON library: insert text, or let Xcode write it.

The design components take a `String` and draw it with `Text(String)`, which looks nothing up. So a user-facing literal
is localized where it is written, with `String(localized:comment:)`, and a bare literal passed to `PrimaryButton`,
`SectionLabel` and the like stays English in every language. Kit code passes `bundle: .module`, except in the five Kit
files the widget compiles (`Format`, `WidgetBrief`, `WidgetBriefStore`, `SchedulePublication`,
`SchedulePublicationStore`; only `Format` has strings today). Those pass `bundle: .pocketdKit`, which is `.module` in
the package and the widget's own bundle in the widget, so their keys belong in the widget's catalogue too.

Ask reads other languages by way of English. The router, the offers, the day reads and the write grammar match English
words and stay that way. `AskReading` (`Sources/PocketdKit/Language`) turns a question in another language into the
English sentence it stands for, on the phone, from one word table per language (`AskLexicon+Europe`, `AskLexicon+World`),
and `ChatMessage.english` carries it beside the words. Code that matches words reads `message.routed`; a person and a
brain get `message.content`. Pocketd's own chips and examples are `OfferedQuestion`s, which hold their English
themselves. "Remind me", "add" and "tick off" in another language are read whole by `AskCommand` and made by the phone
(`PhoneChange`), never by a brain; what is not read whole changes nothing and the reply says how to ask. An English phone
takes none of these paths. After adding a word, a chip or a language, run `swift test --filter AskLanguage`.

Match on ids, never on display text: `ScheduledTask.template`, `AnswerCard.subject` and `.wrote`,
`SystemModelFailure.sentence` (shown as `.display`), `ReplyMarker.stopped` (shown as `.label`). Outside English
(`AppLanguage.isEnglish`) the brief is always the template, because `BriefFactCheck` reads only English, and the
sentences the phone writes are parts that stand in any order ("Heute: 3 Termine."). Health's sentences are English, for
the brain; the card is drawn from `HealthReading`. Don't read a value back out of a localized sentence either: an event's
row takes its times from `AnswerCard.Item.when`, because the clock scanner in `AnswerCardView` knows only AM and PM and
takes Finnish "26.12." for a time.

A sentence put together in code takes its joints from the app's language: `Format.list` for "a, b and c",
`BriefPrompt.sentence(from:)` for clauses, `Format.counted` for a number and its noun, `AppLanguage.marks` for a comma or
a full stop, and `Format.closed` where a sentence ends in a date, which in German brings a full stop of its own. A test
scans the source for a list joined with "and". It can't show the result: strings come from the process's language, which
in `swift test` is English whatever `AppLanguage.pretend` says, so read such a sentence in the app itself.

What a listing may say about asking in its own language: you can ask about your calendar, reminders and health and add
reminders and events. On first sight the tables read 907 of 988 machine-translated questions about the day, in 26
languages, and mistook 3 of 520 others for one. Catalan, Croatian, Czech, Greek, Hungarian, Romanian and Slovak were
checked on the app's own strings and a few typed sentences only. So never "ask any way you like", and never that AI
writes the brief outside English. Apple's built-in brain speaks 16 of the 33 (`BuiltInBrainAvailability.spokenLanguages`);
the others need a downloaded brain. The phone answers questions about the day itself there. Anything else is as good as
the brain: Qwen3 1.7B kept to the language asked for every time, in nonsense Greek, Finnish and Hebrew and clumsy Czech,
Dutch, Polish and Swedish among others, so don't promise good chat in those.

## What belongs in this repository
It is a public MIT repository that holds only the product. Listing copy, store screenshots, competitor material and the
tooling that builds them live outside the checkout in `../pocketd-store`, and `.gitignore` backstops the usual paths.
`reference/` holds other projects' code fetched by `reference/sync.sh` and is never committed. Commit messages are
plain sentences that say why. Search from the repository root: the laptop server lives in `Sources/PocketdKit/Server`,
outside `App/`. `docs/` publishes through GitHub Pages on every push to `main`.

## Store copy
The listing describes the build on the store, not `main`. The app is iPhone-only, and analytics reporting is on by
default (`optOutTrackingByDefault: false`), so the listing can't claim iPad support or "no telemetry".

## Permission wording
App Review rejected 1.1.3 under guideline 5.1.1(iv) (24 Nov 2026): a "Connect" button after a custom message, and
primers that named iOS's own Allow buttons. Every control that raises an iOS permission sheet (Calendar, Reminders,
Health, notifications, speech, local network) says Continue, or Next; a primer says iOS may ask next and that any
answer is fine, never which button to tap. `PermissionWordingTests` scans `App/Sources` and `Sources` for the
rejected wording. The connect step's page button is Next, so UI tests find it by `intro.connect.continue`.
Left as they are, by EM judgement: the "Allow other devices" switch (an in-app feature name with no message before it),
"Try again" after a failed ask, Save and template rows under neutral primers, and the "Connect it in Pocketd" chat replies.

## Analytics
Use `AppModel.record` / `ProductAnalytics` for events, not the raw sink: this preserves
consent, current context and the persisted external-success first-value latch. See
`docs/ANALYTICS.md`. Analytics-only plan publication must never change `ProAccess` or
use `hasChecked`/cached entitlement as verified ownership.

Every event carries an ID for the installation, so never call the data anonymous. A new
property goes in `AnalyticsSchema` by hand, is filed under one of Apple's data types in
`StoredDataAuditRulesTests`, and is declared in the same release: the manifest, the App Store
privacy label and `docs/index.html`.

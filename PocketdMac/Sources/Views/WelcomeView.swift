import PocketdKit
import SwiftUI

struct WelcomeView: View {
    @Environment(AppState.self) private var app
    @Environment(ProStore.self) private var pro: ProStore?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State var screen: Intro.Screen = .meet
    @State private var selected: Intro.BrainPlan.Option?
    @State private var time = RoutineDraft.date(from: RoutineTemplate.morningBrief.defaultTime)
    @State private var weekdays = true
    @State private var saving = false
    @State private var offer = false
    @State private var name = ""
    @State private var backwards = false
    @State private var startInChat = false
    private var brains: BrainLibrary { app.brains }

    private var plan: Intro.BrainPlan {
        .make(chosen: brains.choice, builtIn: brains.builtInAvailability, cloud: brains.cloud,
              installed: brains.installed, arriving: brains.transfers.values.filter(\.isActive).map(\.record), recommendation: brains.recommended)
    }

    private var pick: Intro.BrainPlan.Option? { plan.selection(forDraft: selected) }
    private var title: String {
        switch screen {
        case .meet: Intro.Copy.meetTitle
        case .brain: Intro.Copy.brainTitle
        case .connect: Intro.Copy.connectTitle
        case .everyMorning: Intro.Copy.morningTitle
        case .allSet: transferProblem == nil ? Intro.Copy.allSetTitle : Intro.Copy.getBrainTitle
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Cover(step: screen.rawValue, brain: illustrationID, morning: time)
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 6) {
                    ForEach(Intro.Screen.allCases, id: \.rawValue) { step in
                        Capsule().fill(step <= screen ? Color.pd.accent : Color.pd.fillTile)
                            .frame(width: step == screen ? 32 : 12, height: 4)
                    }
                    Spacer()
                    if app.replaying {
                        Button(String(localized: "Close")) { app.finishWelcome() }.keyboardShortcut(.cancelAction)
                    }
                }.frame(height: 18).accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(localized: "Step \(screen.rawValue + 1) of \(Intro.Screen.allCases.count)"))
                ScrollView {
                    VStack(alignment: .leading, spacing: 17) {
                        Text(title).font(.system(size: 28, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        content
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                    .id(screen)
                    .transition(reduced ? .identity : .asymmetric(insertion: .move(edge: backwards ? .leading : .trailing),
                                                                   removal: .opacity))
                }.scrollBounceBehavior(.basedOnSize)
                actions
            }.frame(maxWidth: .infinity).padding(.horizontal, 28).padding(.vertical, 23)
                .animation(reduced ? nil : .spring(duration: 0.37, bounce: 0.06), value: screen)
        }
        .frame(width: 720, height: 458)
        .background(Color.pd.card).tint(Color.pd.accent)
        .onAppear {
            name = app.day.name
            selected = app.defaults.string(forKey: Intro.BrainPlan.draftKey).flatMap(Intro.BrainPlan.Option.init(rawValue:))
            if let existing = app.routines.existing(.morningBrief) {
                let draft = RoutineDraft(existing); time = draft.time; weekdays = draft.days == Weekday.workdays
            }
        }
        .onChange(of: screen, initial: true) { _, page in app.usage.record(.onboardingStepViewed(step: page.analyticsStep)) }
        .sheet(isPresented: $offer, onDismiss: complete) {
            if let pro { ProSheetHost(pro: pro, feature: nil, onboarding: true) }
        }
    }

    @ViewBuilder private var content: some View {
        switch screen {
        case .meet:
            Text(mac("Private chat, a daily brief and a model server for your apps."))
                .font(.system(size: 16)).foregroundStyle(Color.pd.inkSecondary).lineSpacing(2)
            VStack(alignment: .leading, spacing: 12) {
                line("lock", mac("Local answers stay on this Mac."))
                line("person.crop.circle", String(localized: "No Pocketd account or sign-in"))
                HStack(spacing: 6) {
                    line("network", mac("Share a downloaded model with your devices."))
                    if !app.isPro { ProTag() }
                }
            }
            Hairline()
            VStack(alignment: .leading, spacing: 5) {
                Toggle(String(localized: "Share Usage Data"), isOn: Binding(get: { app.usage.consent.permitsSending }, set: app.usage.share))
                    .toggleStyle(.switch).controlSize(.small)
                Text(mac("Your questions and answers stay out of usage data. Change this in Settings › Privacy."))
                    .font(.callout).foregroundStyle(Color.pd.inkSecondary)
            }
        case .brain:
            if !brains.hasLoaded { ProgressView().controlSize(.small) }
            else {
                VStack(spacing: 9) {
                    if plan.builtIn != nil {
                        option(.builtIn, id: ModelRecord.builtInID, title: BuiltInWords.title, line: BuiltInWords.detail(for: brains.builtInAvailability))
                    }
                    if let download = plan.download {
                        let record = download.record
                        option(.download, id: record.id, title: record.displayName,
                                line: record.specialty + "\n" + (brains.isInstalled(record.id) ? mac("On this Mac") : byteText(record.totalDownloadBytes) + "  ·  " + brains.fit(record).words))
                    }
                    if plan.canSelect(.privateCloudCompute) {
                        option(.privateCloudCompute, id: ModelRecord.privateCloudComputeID, title: AppleCloudStatus.title, line: AppleCloudStatus.detail)
                    }
                    if plan.layout == .nothingFits { Text(Intro.Copy.nothingFitsTitle) }
                }
                Text(prompt)
                    .foregroundStyle(Color.pd.inkSecondary).font(.callout)
            }
        case .connect:
            Text(brains.effective == .privateCloudCompute ? AppleCloudStatus.detail : mac("Your paired devices cannot read your calendar or reminders."))
                .foregroundStyle(Color.pd.inkSecondary)
            SourceChoices()
        case .everyMorning:
            Text(Intro.Copy.morningLine).foregroundStyle(Color.pd.inkSecondary)
            HStack {
                DatePicker(String(localized: "Time"), selection: $time, displayedComponents: .hourAndMinute).controlSize(.large)
                Spacer()
                Toggle(String(localized: "Weekdays only"), isOn: $weekdays)
            }
            HStack(spacing: 12) {
                IconTile(symbol: "sun.horizon", size: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(RoutineTemplate.morningBrief.title).font(.headline)
                    Text(BriefPrompt.notificationSentence(snapshot: app.day.snapshot, now: Date(), calendar: .current)
                         ?? RoutineTemplate.morningBrief.blurb).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color.pd.accentSoft, in: RoundedRectangle(cornerRadius: 13))
            Text(app.routines.failure ?? mac("macOS may ask about notifications. Either answer is fine."))
                .font(.callout).foregroundStyle(Color.pd.inkSecondary)
        case .allSet:
            VStack(alignment: .leading, spacing: 12) {
                if let transfer = brains.transfers.values.first(where: \.isActive) {
                    line("arrow.down.circle", transfer.record.displayName + "  ·  " + transfer.fraction.formatted(.percent))
                    ProgressStripe(fraction: transfer.fraction, height: 5, isIndeterminate: transfer.state == .waiting)
                } else if let reason = transferProblem {
                    Text(reason).foregroundStyle(Color.pd.caution)
                    Button(String(localized: "Try again")) { if let record = plan.download?.record { app.get(record) } }
                } else if let choice = brains.effective {
                    line("checkmark.circle.fill", brains.name(of: choice.modelID))
                } else { line("brain", Intro.Copy.nothingFitsTitle) }
                ForEach(PersonalDay.abilities.filter { app.day.connected.contains($0) }) { source in
                    line("checkmark.circle.fill", source.title)
                }
                if let morning = app.routines.existing(.morningBrief), morning.isEnabled {
                    line("checkmark.circle.fill", ScheduleWords.cardLine(morning))
                }
            }
            Hairline()
            Text(Intro.Copy.nameQuestion).font(.headline)
            TextField(Intro.Copy.namePlaceholder, text: $name).textFieldStyle(.roundedBorder).controlSize(.large)
            if brains.effective == .privateCloudCompute { Text(Intro.Copy.nameUseWithCloud).font(.callout) }
        }
    }

    private var illustrationID: String? {
        switch pick {
        case .builtIn: ModelRecord.builtInID
        case .download: plan.download?.record.id
        case .privateCloudCompute: ModelRecord.privateCloudComputeID
        case nil: nil
        }
    }

    private var prompt: String {
        if case .download = plan.action(for: pick) { return Intro.Copy.downloadInBackground }
        return mac("Only downloaded models can answer other devices.")
    }

    private var transferProblem: String? {
        guard let id = plan.download?.record.id else { return nil }
        switch brains.transfers[id]?.state {
        case let .failed(reason), let .paused(reason): return reason
        default: return nil
        }
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(Color.pd.accent).frame(width: 23)
            Text(text).font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func option(_ value: Intro.BrainPlan.Option, id: String, title: String, line: String) -> some View {
        let active = value == pick
        return Button {
            selected = value
            app.defaults.set(value.rawValue, forKey: Intro.BrainPlan.draftKey)
        } label: {
            HStack(spacing: 11) {
                BrainPortrait(id: id, size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(line).font(.callout).foregroundStyle(Color.pd.inkSecondary).fixedSize(horizontal: false, vertical: true)
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: active ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(Color.pd.accent)
            }.padding(12).background(active ? Color.pd.accentSoft : Color.pd.chip, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(active ? Color.pd.accent : .clear))
        }.buttonStyle(PressStyle()).accessibilityAddTraits(active ? .isSelected : [])
    }

    private var actions: some View {
        HStack(spacing: 12) {
            if screen != .meet {
                Button {
                    backwards = true
                    screen = screen == .allSet && app.day.connected.isEmpty ? .connect : Intro.Screen(rawValue: screen.rawValue - 1) ?? .meet
                } label: {
                    Image(systemName: "chevron.backward").padding(6)
                }.help(String(localized: "Back")).accessibilityLabel(String(localized: "Back"))
            }
            if screen == .connect && app.day.connected.isEmpty && !app.replaying && !app.hasShortcut {
                Button(String(localized: "Ask Pocketd")) { startInChat = true; finish() }
                    .buttonStyle(.borderless).accessibilityIdentifier("intro.chat")
            }
            if screen == .everyMorning { Button(Intro.Copy.notNow) { advance() }.buttonStyle(.borderless).accessibilityIdentifier("intro.later") }
            Button(action: next) {
                if saving { ProgressView().controlSize(.small) }
                else { Text(actionLabel).multilineTextAlignment(.center) }
            }.buttonStyle(CommitStyle()).keyboardShortcut(.defaultAction).accessibilityIdentifier("intro.next")
            .disabled(screen == .brain && plan.action(for: pick) == nil)
        }.disabled(saving || app.day.requesting != nil || (screen == .brain && !brains.hasLoaded))
    }

    private var actionLabel: String {
        switch screen {
        case .meet: return Intro.Copy.getStarted
        case .brain:
            if case .download = plan.action(for: pick) { return Intro.Copy.downloadAndContinue }
            return String(localized: "Continue")
        case .connect: return String(localized: "Next")
        case .everyMorning: return Intro.Copy.morningContinue
        case .allSet: return Intro.Copy.openPocketd
        }
    }

    private func advance() {
        backwards = false
        screen = Intro.Screen(rawValue: screen.rawValue + 1) ?? .allSet
    }

    private func next() {
        switch screen {
        case .meet: advance()
        case .connect:
            if app.day.connected.isEmpty { backwards = false; screen = .allSet }
            else { advance() }
        case .brain:
            guard let action = plan.action(for: pick) else { return }
            switch action {
            case .nothing: break
            case .useBuiltIn: brains.use(.builtIn)
            case .usePrivateCloudCompute: brains.use(.privateCloudCompute)
            case let .useDownloaded(id): brains.use(.downloaded(id: id))
            case let .download(record): brains.use(.downloaded(id: record.id)); app.get(record)
            }
            advance()
        case .everyMorning:
            saving = true
            Task { if await app.routines.setMorning(time: time, weekdays: weekdays) { advance() }; saving = false }
        case .allSet: finish()
        }
    }

    private func finish() {
        guard !offer else { return }
        if let pro, !pro.isPro, app.claimIntroOffer(checked: pro.hasChecked, idle: !pro.isRestoring && pro.purchase == .idle) {
            offer = true
        } else { complete() }
    }

    private func complete() {
        app.day.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        app.defaults.removeObject(forKey: Intro.BrainPlan.draftKey)
        app.finishWelcome(startInChat: startInChat)
    }
}

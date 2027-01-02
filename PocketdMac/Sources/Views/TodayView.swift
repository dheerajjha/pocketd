import PocketdKit
import SwiftUI

struct TodayView: View {
    @Environment(AppState.self) private var app
    @State private var voice = ReadAloud()
    @State private var sources = false
    private var day: PersonalDay { app.day }

    var body: some View {
        @Bindable var day = day
        Page(title: String(localized: "Today"), maxWidth: 1190) {
            HStack {
                Button { sources.toggle() } label: { Label(String(localized: "Access"), systemImage: "lock.open") }
                    .popover(isPresented: $sources) {
                        SourceChoices().frame(width: 380).padding(18).background(Color.pd.canvas)
                    }
                Button { app.ask() } label: { Label(String(localized: "Ask Pocketd"), systemImage: "bubble.left") }
                    .buttonStyle(FilledButtonStyle())
            }
        } content: {
            summary
            if let failure = day.failure {
                Notice(kind: .caution, symbol: "exclamationmark.circle", text: failure) {
                    Button(String(localized: "Dismiss")) { day.failure = nil }
                }
            }
            if day.connected.isEmpty {
                Card { SourceChoices() }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        calendar.frame(minWidth: 310)
                        reminders.frame(minWidth: 290)
                    }
                    VStack(spacing: 16) { calendar; reminders }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                await day.refresh()
                if !app.routines.isRunning, !app.server.isAnswering { day.writeBrief() }
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
        .onDisappear {
            voice.stop()
            if day.agenda.reportsSomething || day.due.reportsSomething { app.usage.usefulAnswer() }
        }
        .toolbar {
            Button { Task { day.invalidate(); await day.refresh(); day.writeBrief() } } label: {
                Label(String(localized: "Check again"), systemImage: "arrow.clockwise")
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(day.snapshot.generatedAt, format: .dateTime.weekday(.wide).day().month(.wide))
                        .foregroundStyle(Color.current).font(.system(size: 14, weight: .medium))
                    Text(day.greeting).font(.system(size: 30, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                DayHorizon(date: day.snapshot.generatedAt).frame(minWidth: 112, idealWidth: 182, maxWidth: 216, minHeight: 92, maxHeight: 104)
            }
            Text(day.brief).font(.system(size: 16)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            HStack(spacing: 12) {
                Button {
                    voice.toggle(day.greeting + " " + day.brief)
                } label: {
                    Label(voice.isSpeaking ? String(localized: "Stop reading") : String(localized: "Read aloud"),
                          systemImage: voice.isSpeaking ? "stop.fill" : "speaker.wave.2")
                }.buttonStyle(LampButtonStyle())
                if day.isWriting { ProgressView().controlSize(.small) }
                if app.brains.effective == .privateCloudCompute { Text(AppleCloudStatus.title).foregroundStyle(Color.current) }
            }.padding(.top, 4)
        }.padding(24).foregroundStyle(.white).background { NightSurface() }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var calendar: some View {
        let agenda = day.agenda
        return DayPanel(ability: .calendar, summary: agenda.summary, question: agenda.suggestion) {
            ForEach(agenda.sections) { section in
                SectionLabel(section.group.title).padding(.top, 4)
                ForEach(section.events) { event in EventRow(event: event, now: day.snapshot.generatedAt) }
            }
        }
    }

    private var reminders: some View {
        let due = day.due
        return DayPanel(ability: .reminders, summary: due.summary, question: .remind) {
            if let receipt = day.receipt {
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    if receipt.canUndo(now: tick.date) {
                        HStack {
                            Text(receipt.sentence).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button(String(localized: "Undo")) { Task { await day.undoTick(receipt) } }
                        }.font(.callout).padding(10).background(Color.pd.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            ForEach(due.sections) { section in
                SectionLabel(section.group.title).padding(.top, 4)
                ForEach(section.reminders) { row in TickRow(row: row) }
            }
        }
    }
}

private struct DayPanel<Content: View>: View {
    @Environment(AppState.self) private var app
    let ability: Ability
    let summary: String
    let question: OfferedQuestion
    @ViewBuilder let content: Content

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 13) {
                if app.day.connected.contains(ability) {
                    Label(ability.title, systemImage: ability.symbolName).font(.title3.bold())
                    Text(summary).foregroundStyle(Color.pd.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    Hairline()
                    content
                    Button { app.ask(question, in: .page(question.topic)) } label: {
                        Label(question.text, systemImage: "bubble.left").multilineTextAlignment(.leading)
                    }.buttonStyle(.borderless).foregroundStyle(Color.pd.accent).disabled(app.chat.isReplying)
                } else { SourceRow(ability: ability) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SourceChoices: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(String(localized: "What Pocketd can see")).font(.headline)
            ForEach(PersonalDay.abilities) { ability in SourceRow(ability: ability) }
            Text(mac("macOS may ask next. Either answer is fine. You can change this in System Settings."))
                .font(.callout).foregroundStyle(Color.pd.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SourceRow: View {
    @Environment(AppState.self) private var app
    let ability: Ability
    var body: some View {
        let day = app.day
        HStack(spacing: 11) {
            IconTile.small(ability.symbolName)
            VStack(alignment: .leading, spacing: 3) {
                Text(ability.title).font(.headline)
                Text(Intro.Copy.sourceDetail(for: ability)).font(.callout).foregroundStyle(Color.pd.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if day.requesting == ability { ProgressView().controlSize(.small) }
            else if day.connected.contains(ability) {
                Toggle(ability.title, isOn: Binding(get: { day.connected.contains(ability) }, set: { value in
                    Task { await day.set(ability, on: value) }
                })).labelsHidden().toggleStyle(.switch)
            } else if day.refused.contains(ability) {
                Button(mac("System Settings")) { SystemSettings.open(ability == .calendar ? .calendar : .reminders) }
            } else {
                Button(String(localized: "Continue")) { Task { await day.set(ability, on: true) } }
                    .disabled(day.requesting != nil).accessibilityLabel(ability.title + ", " + String(localized: "Continue"))
            }
        }
    }
}

private struct EventRow: View {
    let event: DayEvent
    let now: Date
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(event.timeText()).font(.callout.monospacedDigit().weight(.medium)).foregroundStyle(Color.pd.accent)
                .frame(minWidth: 62, alignment: .leading).fixedSize()
            let current = event.start <= now && now < event.end
            RoundedRectangle(cornerRadius: 2).fill(Color.pd.accent.opacity(current ? 0.98 : 0.26))
                .frame(width: 3).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                Text(event.detailText()).font(.callout).foregroundStyle(Color.pd.inkSecondary).fixedSize(horizontal: false, vertical: true)
                if let directions = event.directionsURL { Link(String(localized: "Directions"), destination: directions).font(.callout) }
            }
            Spacer(minLength: 0)
            Button {
                if let id = event.eventIdentifier?.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                   let url = URL(string: "ical://ekevent/" + id), NSWorkspace.shared.open(url) { return }
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
            } label: { Label(String(localized: "Open in Calendar"), systemImage: "arrow.up.forward.square") }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help(String(localized: "Open in Calendar"))
        }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 3)
    }
}

struct TickRow: View {
    @Environment(AppState.self) private var app
    let row: DayReminder
    var card: AnswerCard.Item?
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let day = app.day
        let phase = card.map(day.checks.phase) ?? .open
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Button { Task { await day.tick(row, card: card) } } label: {
                Image(systemName: phase.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16)).foregroundStyle(Color.pd.accent).contentShape(Rectangle())
            }.accessibilityLabel(String(localized: "Tick off \(row.title)"))
                .disabled(phase.isDone || day.pending.contains(row.id) || !day.connected.contains(.reminders))
                .buttonStyle(PressStyle())
            Text(row.title).fontWeight(.medium).strikethrough(phase.isDone).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if case .done(let completion) = phase {
                TimelineView(.periodic(from: .now, by: 1)) { clock in
                    if completion.canUndo(now: clock.date) {
                        Button(String(localized: "Undo")) { Task { await day.undoTick(completion, card: card) } }
                    }
                }
            } else if let time = row.dueText(now: day.snapshot.generatedAt) {
                Text(time).monospacedDigit().font(.callout).foregroundStyle(row.isOverdue(now: day.snapshot.generatedAt) ? Color.pd.caution : .pd.inkSecondary)
            }
        }.padding(.vertical, 2).animation(reduced ? nil : .spring(duration: 0.3), value: phase)
    }
}

/// The marker crosses the sky twice a day, switching to a crescent at six.
/// A local clock illustration independent of location or weather access.
struct DayHorizon: View {
    let date: Date

    var body: some View {
        Canvas { ctx, size in
            let hour = Calendar.current.component(.hour, from: date)
            let minute = Calendar.current.component(.minute, from: date)
            let daytime = (6..<18).contains(hour)
            let f = (CGFloat((hour + 6) % 12) + CGFloat(minute) / 60) / 12
            let w = size.width, h = size.height, k = min(w / 240, h / 120)
            func sky(_ t: CGFloat) -> CGPoint {
                .init(x: w * (0.13 + 0.74 * t), y: h * (0.63 - 0.43 * sin(.pi * t)))
            }
            let point = sky(f)
            let glow = Gradient(stops: [.init(color: .current.opacity(0.78), location: 0),
                                        .init(color: .current.opacity(0.12), location: 0.43),
                                        .init(color: .clear, location: 1)])
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(glow, center: point, startRadius: 0, endRadius: 68 * k))
            for n in 0...48 {
                let dot = sky(CGFloat(n) / 48)
                let r = (n.isMultiple(of: 4) ? 1.45 : 0.7) * k
                ctx.fill(Path(ellipseIn: CGRect(x: dot.x-r, y: dot.y-r, width: r*2, height: r*2)), with: .color(.white.opacity(0.47)))
            }
            let disc = CGRect(x: point.x - 15*k, y: point.y - 15*k, width: 30*k, height: 30*k)
            ctx.fill(Path(ellipseIn: disc), with: .linearGradient(Gradient(colors: [.white, .current]),
                startPoint: disc.origin, endPoint: .init(x: point.x, y: disc.maxY)))
            if !daytime { ctx.fill(Path(ellipseIn: disc.offsetBy(dx: 8*k, dy: -5*k)), with: .color(.obsidian)) }
            for i in 0...21 {
                var ridge = Path()
                let depth = CGFloat(i) / 21
                for j in 0...96 {
                    let t = CGFloat(j) / 96
                    let y = 0.66 + depth * 0.36 + sin(8*t + 3*depth) * 0.062 + sin(14*t - 6*depth) * 0.042
                    let p = CGPoint(x: t * w, y: h * y)
                    if j == 0 { ridge.move(to: p) } else { ridge.addLine(to: p) }
                }
                var bank = ridge
                bank.addLine(to: CGPoint(x: w, y: h)); bank.addLine(to: CGPoint(x: 0, y: h)); bank.closeSubpath()
                ctx.fill(bank, with: .color(.obsidian))
                ctx.stroke(ridge, with: .color(Color.current.opacity(0.82 - 0.7 * depth)), lineWidth: k * 0.85)
            }
        }.mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.105),
                                     .init(color: .black, location: 0.895), .init(color: .clear, location: 1)],
                              startPoint: .leading, endPoint: .trailing))
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.09),
                                         .init(color: .black, location: 0.81), .init(color: .clear, location: 1)],
                                  startPoint: .top, endPoint: .bottom))
            .clipped().accessibilityHidden(true)
    }
}

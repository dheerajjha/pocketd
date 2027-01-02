import PocketdKit
import SwiftUI

struct RoutinesView: View {
    @Environment(AppState.self) private var app
    private var list: Routines { app.routines }
    private var available: [RoutineTemplate] { RoutineTemplate.offered.filter { $0 != .sleepWatcher } }
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        @Bindable var list = list
        Page(title: String(localized: "Routines"), maxWidth: 1190) {
            Menu {
                ForEach(available, id: \.self) { template in
                    Button { open(template) } label: { Label(template.title, systemImage: template.symbolName) }
                }
                Divider()
                Button { open(nil) } label: { Label(String(localized: "Custom"), systemImage: "slider.horizontal.3") }
            } label: { Label(String(localized: "New routine"), systemImage: "plus") }
                .fixedSize().controlSize(.large)
        } content: {
            next
            if list.notificationsOff {
                Notice(kind: .info, symbol: "bell.slash", text: mac("Notifications are off. You can still read results here.")) {
                    Button(mac("System Settings")) { SystemSettings.open(.notifications) }
                }
            }
            if let error = list.failure {
                Notice(kind: .caution, symbol: "exclamationmark.circle", text: error) {
                    Button(String(localized: "Close")) { list.failure = nil }
                }
            }
            if let removed = list.removed {
                Notice(kind: .info, symbol: "trash", text: removed.displayTitle) {
                    Button(String(localized: "Undo")) { Task { await list.undoDelete() } }.keyboardShortcut("z")
                }
            }
            ForEach(list.items) { task in RoutineRow(task: task) }
            let choices = available.filter { list.existing($0) == nil }
            if !choices.isEmpty {
                SectionLabel(String(localized: "Add a routine"))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 245), spacing: 14)], alignment: .leading, spacing: 14) {
                    ForEach(choices, id: \.self) { template in
                        Button { open(template) } label: {
                            Card(padding: 16) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 9) {
                                        IconTile.small(template.symbolName)
                                        Text(template.title).font(.headline).multilineTextAlignment(.leading)
                                        Spacer(minLength: 2)
                                        if !app.isPro, template.needsPro { ProTag() }
                                        Image(systemName: "plus").foregroundStyle(Color.pd.accent)
                                    }
                                    Text(template.blurb).foregroundStyle(Color.pd.inkSecondary).font(.callout)
                                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                                }.frame(minHeight: 78, alignment: .topLeading).contentShape(Rectangle())
                            }
                        }.buttonStyle(PressStyle())
                    }
                }
            }
        }
        .animation(reduced ? nil : .spring(duration: 0.36), value: list.items.map(\.id))
        .sheet(item: $list.editing) { draft in RoutineEditor(draft: draft) }
        .sheet(isPresented: Binding(get: { list.resultID != nil }, set: { if !$0 { list.resultID = nil } })) {
            RoutineResult()
        }
    }

    private var next: some View {
        let soonest = list.items.filter(\.isEnabled).compactMap { item in
            FireSequence.next(after: Date(), of: item.recurrence).map { (item, $0) }
        }.min { $0.1 < $1.1 }
        return HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                if let (item, date) = soonest {
                    Text(item.displayTitle).font(.headline).foregroundStyle(Color.current).lineLimit(2).help(item.displayTitle)
                    Text(Format.time(date)).font(.system(size: 37, weight: .medium, design: .rounded)).monospacedDigit()
                    Text(Format.day(date, relativeTo: Date()) + "  ·  " + ScheduleWords.pattern(item.recurrence))
                        .foregroundStyle(.white.opacity(0.78))
                } else {
                    Text(String(localized: "Start every day briefed.")).font(.title.bold())
                    Text(RoutineTemplate.morningBrief.blurb).fixedSize(horizontal: false, vertical: true)
                    Button(RoutineTemplate.morningBrief.title) { open(.morningBrief) }.buttonStyle(LampButtonStyle())
                }
            }
            Spacer(minLength: 4)
            if soonest == nil { DayHorizon(date: RoutineDraft.date(from: RoutineTemplate.morningBrief.defaultTime)).frame(width: 200, height: 114) }
            else { WeekDial() }
        }.foregroundStyle(.white).padding(22).background { NightSurface() }
            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
    }

    private func open(_ template: RoutineTemplate?) {
        if let template, let existing = list.existing(template) { list.editing = RoutineDraft(existing); return }
        let draft = template.map { RoutineDraft($0) } ?? RoutineDraft()
        if template?.needsPro ?? true { app.withPro(.routines) { list.editing = draft } }
        else { list.editing = draft }
    }
}

private struct WeekDial: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: .now) }
        HStack(alignment: .bottom, spacing: 7) {
            ForEach(days, id: \.self) { day in
                let count = app.routines.items.filter { item in
                    let midnight = Calendar.current.startOfDay(for: day)
                    guard item.isEnabled, let next = FireSequence.next(after: midnight.addingTimeInterval(-1), of: item.recurrence) else { return false }
                    return Calendar.current.isDate(next, inSameDayAs: day)
                }.count
                VStack(spacing: 8) {
                    Text(day, format: .dateTime.weekday(.narrow)).foregroundStyle(.white.opacity(0.8))
                    Text(day, format: .dateTime.day()).font(.headline.monospacedDigit())
                    Circle().fill(count > 0 ? Color.current : .white.opacity(0.17)).frame(width: 6, height: 6)
                        .shadow(color: .current.opacity(count > 0 ? 0.7 : 0), radius: 4)
                }.frame(width: 28, height: 78).background(.white.opacity(Calendar.current.isDateInToday(day) ? 0.17 : 0.05), in: Capsule())
                    .help(day.formatted(date: .complete, time: .omitted) + " · " + Format.count(count))
                    .accessibilityElement(children: .ignore).accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                    .accessibilityValue(String(localized: "Routines") + ": " + Format.count(count))
            }
        }.font(.caption)
    }
}

private struct RoutineRow: View {
    @Environment(AppState.self) private var app
    let task: ScheduledTask
    private var list: Routines { app.routines }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Button { list.editing = RoutineDraft(task) } label: {
                        HStack(spacing: 14) {
                            IconTile(symbol: task.template?.symbolName ?? "clock", size: 40)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(task.displayTitle).font(.title3.weight(.semibold)).lineLimit(2)
                                Text(ScheduleWords.recurrence(task.recurrence)).monospacedDigit().foregroundStyle(Color.pd.inkSecondary)
                            }
                            Spacer(minLength: 4)
                        }.contentShape(Rectangle()).multilineTextAlignment(.leading)
                    }.buttonStyle(.plain).help(String(localized: "Edit routine"))
                    Toggle(task.displayTitle, isOn: Binding(get: { task.isEnabled }, set: { on in
                        Task { await list.enable(task.id, on) }
                    })).toggleStyle(.switch).labelsHidden()
                    Menu { actions } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(String(localized: "More options"))
                }
                if let result = ScheduleWords.cardResult(task, isWriting: list.isRunning && task.dueness().isDue) {
                    Hairline()
                    Button {
                        if task.body == .brief { app.place = .today } else { list.resultID = task.id }
                    } label: {
                        HStack {
                            Text(result.text).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(); Image(systemName: "chevron.forward")
                        }.foregroundStyle(result.isTrouble ? Color.pd.caution : Color.pd.accent).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }.contextMenu { actions }
    }

    @ViewBuilder private var actions: some View {
        Button(String(localized: "Edit routine")) { list.editing = RoutineDraft(task) }
        if !task.runs.isEmpty { Button(String(localized: "See the details")) { list.resultID = task.id } }
        Button(String(localized: "Delete routine"), role: .destructive) { Task { await list.delete(task.id) } }
    }
}

struct RoutineEditor: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(ProStore.self) private var pro: ProStore?
    @State var draft: RoutineDraft
    @State private var busy = false
    @State private var offer = false

    var body: some View {
        let problem = draft.problem()
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(draft.taskID == nil ? String(localized: "New routine") : String(localized: "Edit routine"))
                        .font(.headline).foregroundStyle(Color.current)
                    Text(Format.time(draft.repeats == .once ? draft.onceAt : draft.time))
                        .font(.system(size: 26, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                }
                Spacer()
                DayHorizon(date: draft.repeats == .once ? draft.onceAt : draft.time).frame(width: 162, height: 64)
            }.padding(.horizontal, 17).padding(.vertical, 9).background { NightSurface() }
                .clipShape(RoundedRectangle(cornerRadius: 14)).padding([.top, .horizontal], 16)
            Form {
                Section {
                    TextField(String(localized: "Name"), text: $draft.title)
                    Picker(String(localized: "What it does"), selection: $draft.kind) {
                        ForEach(RoutineDraft.Kind.allCases) { Text($0.label).tag($0) }
                    }
                    if draft.kind == .ask {
                        TextField(String(localized: "Your question"), text: $draft.prompt, axis: .vertical).lineLimit(2...6)
                    } else if draft.kind == .rule { rule }
                }
                Section {
                    Picker(String(localized: "Repeat"), selection: $draft.repeats) {
                        ForEach(RoutineDraft.Repeats.allCases) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented)
                    if draft.repeats == .once { DatePicker(String(localized: "Time"), selection: $draft.onceAt) }
                    else { DatePicker(String(localized: "Time"), selection: $draft.time, displayedComponents: .hourAndMinute) }
                    if draft.repeats == .weekly {
                        HStack(spacing: 4) {
                            ForEach(ScheduleWords.ordered(Set(Weekday.allCases)), id: \.self) { day in
                                Button { draft.toggle(day) } label: {
                                    Text(ScheduleWords.shortName(day)).lineLimit(1).minimumScaleFactor(0.7)
                                        .frame(maxWidth: .infinity, minHeight: 30)
                                        .foregroundStyle(draft.days.contains(day) ? Color.pd.onPrimary : Color.pd.inkSecondary)
                                        .background(draft.days.contains(day) ? Color.pd.accent : .pd.chip, in: Capsule())
                                }.buttonStyle(PressStyle()).accessibilityAddTraits(draft.days.contains(day) ? .isSelected : [])
                            }
                        }
                    } else if draft.repeats == .monthly {
                        Stepper(String(localized: "Day of the month") + ": \(draft.monthDay)", value: $draft.monthDay, in: 1...31)
                        if draft.monthDay > 28 {
                            Picker(String(localized: "In shorter months"), selection: $draft.whenShort) {
                                Text(String(localized: "Use the last day")).tag(ShortMonth.lastDay)
                                Text(String(localized: "Skip that month")).tag(ShortMonth.skip)
                            }
                        }
                    }
                }
            }.formStyle(.grouped).frame(minHeight: 308, idealHeight: 371, maxHeight: 460)
            if let note = problem ?? app.routines.failure {
                Text(note).font(.callout).foregroundStyle(Color.pd.caution).padding(.horizontal, 18)
            }
            HStack {
                Toggle(String(localized: "On"), isOn: $draft.isEnabled).toggleStyle(.switch).controlSize(.small)
                if app.routines.needsPro(draft) && !app.isPro { ProTag() }
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(String(localized: "Save")) { save() }.keyboardShortcut(.defaultAction)
                    .disabled(busy || problem != nil).buttonStyle(FilledButtonStyle())
            }.padding(16)
        }.frame(width: 490).tint(Color.pd.accent)
            .sheet(isPresented: $offer, onDismiss: { if pro?.isPro == true { app.isPro = true; save() } }) {
                if let pro { ProSheetHost(pro: pro, feature: .routines) }
            }
    }

    private func save() {
        if !app.isPro && app.routines.needsPro(draft) { offer = true; return }
        busy = true
        Task {
            if await app.routines.save(draft, isPro: app.isPro) { dismiss() }
            busy = false
        }
    }

    @ViewBuilder private var rule: some View {
        Picker(String(localized: "Source"), selection: $draft.source) {
            ForEach(RoutineDraft.Source.allCases) { Text($0.label).tag($0) }
        }
        if draft.source == .events {
            Picker(String(localized: "Which"), selection: $draft.calendarRange) {
                ForEach(CalendarRange.allCases, id: \.self) { Text(AnswerCardBuilders.rangeTitle($0)).tag($0) }
            }
        } else {
            Picker(String(localized: "Which"), selection: $draft.reminderFilter) {
                ForEach(ReminderFilter.allCases, id: \.self) { Text(AnswerCardBuilders.filterTitle($0)).tag($0) }
            }
        }
        Toggle(mac("Notify even when nothing is due"), isOn: $draft.notifyWhenEmpty)
    }
}

struct RoutineResult: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let task = app.routines.items.first(where: { $0.id == app.routines.resultID }) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(task.displayTitle).font(.title.bold()).lineLimit(2)
                        Text(ScheduleWords.recurrence(task.recurrence)).foregroundStyle(Color.current).monospacedDigit()
                    }
                    Spacer()
                    DayHorizon(date: RoutineDraft(task).time).frame(width: 128, height: 63)
                }.foregroundStyle(.white).padding(15).background { NightSurface() }.clipShape(RoundedRectangle(cornerRadius: 15))
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if task.runs.isEmpty { Text(String(localized: "Not written yet.")).foregroundStyle(Color.pd.inkSecondary) }
                        ForEach(task.runs.reversed()) { run in
                            Card {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(ScheduleWords.when(run.ranAt)).font(.callout).foregroundStyle(Color.pd.accent)
                                    Text(ScheduleWords.summary(of: run, in: task).text).textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                HStack {
                    let question = OfferedQuestion.after(task.template)
                    Button(question.text) { dismiss(); app.ask(question, in: .page(.routine(task.id))) }
                        .buttonStyle(.borderless).disabled(app.chat.isReplying)
                    Spacer()
                    Button(String(localized: "Ask Pocketd")) { dismiss(); app.ask(in: .page(.routine(task.id))) }
                        .disabled(app.chat.isReplying)
                    Button(String(localized: "Done")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
            } else {
                Text(String(localized: "This routine was deleted."))
                Button(String(localized: "Done")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width: 530, height: 322).background(Color.pd.canvas)
    }
}

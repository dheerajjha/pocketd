import AppIntents
import EventKit
import PocketdKit
import SwiftUI
import UserNotifications

/// The Mac has no sleep source. Keep exactly the five applicable shared phrases.
struct PocketdShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskPocketdIntent(), phrases: [
            "Ask \(.applicationName)",
            "Ask \(.applicationName) what's on today",
            "Ask \(.applicationName) what's on tomorrow",
            "Ask \(.applicationName) what's due",
            "Ask \(.applicationName) to set a reminder"
        ], shortTitle: "Ask Pocketd", systemImageName: "sparkles")
    }
}

@MainActor enum EntryPoints {
    static func install(_ app: AppState) {
        let centre = NotificationCentre.shared
        centre.attach()
        centre.analyticsEvent = { [weak app] event in app?.usage.record(event) }
        app.routines.requestNotifications = {
            switch await centre.authorizationStatus() {
            case .notDetermined: return await centre.requestAuthorization()
            case .authorized, .provisional: return true
            default: return false
            }
        }
        app.routines.reschedule = { [weak app] _ in
            centre.enqueue { [weak app] in
                guard let app else { return }
                // No unconditional nudge when the rule might have nothing to report.
                await centre.reconcile(app.routines.items.filter {
                    if case .watcher(_, notifyWhenEmpty: false) = $0.body { return false }
                    return true
                })
            }
        }
        app.routines.notify = { completion in
            let task = completion.task, run = completion.run
            if let checked = completion.watched {
                await centre.announce(checked, of: task, firing: run.firing, notifyWhenEmpty: completion.notifyWhenEmpty)
            } else if task.body == .brief {
                await centre.announceBrief(task, firing: run.firing, sentence: run.output?.sanitisedForPrompt())
            } else {
                await centre.announceAwaitingForeground(task, firing: run.firing)
            }
        }
        IntentInbox.onDeliver = { [weak app] words in
            guard let app else { return nil }
            app.hasShortcut = true
            return .init(words, chosen: app.brains.choice, residentID: app.brains.personalResident)
        }
        #if DEBUG
        IntentInbox.stageLaunchQuestionOnce()
        #endif
    }

    static func started(_ app: AppState) async {
        let questions = IntentInbox.questions
        questions.didReadHistory(current: app.chat.currentID, latest: app.chat.currentID)
        observe(app)
        await app.routines.reschedule?(app.routines.items)
    }

    /// A notification or Shortcut can arrive after the window has closed. The
    /// app-scoped listener outlives every window, including a hidden login launch.
    private static func observe(_ app: AppState) {
        let inbox = IntentInbox.questions
        let centre = NotificationCentre.shared
        let canEnter = withObservationTracking {
            _ = centre.requestedTask
            _ = inbox.awaitingPresentation(in: app.chat.currentID)
            _ = inbox.isWaiting
            _ = app.brains.readiness
            return !app.chat.isReplying && !app.showWelcome
        } onChange: { Task { @MainActor in observe(app) } }
        guard canEnter else { return }
        if let id = centre.takeRequestedTask() {
            Task {
                await app.routines.runDue()
                if let task = app.routines.items.first(where: { $0.id == id }) {
                    if task.body == .brief { app.place = .today }
                    else { app.place = .routines; app.routines.resultID = id }
                } else { app.place = .routines }
                reveal(app)
            }
        }
        if let question = inbox.takeForPresentation(in: app.chat.currentID) {
            guard app.chat.enter(.shortcut(question.id)), let words = inbox.stage(question.id, in: app.chat.currentID) else {
                inbox.abandonOpening(question.id); app.hasShortcut = false; reveal(app); return
            }
            app.chat.draft = words
            app.place = .chat
            app.hasShortcut = false
            reveal(app)
        }
        if inbox.isWaiting, inbox.claimSend(in: app.chat.currentID, draft: app.chat.draft, chosen: app.brains.choice,
            usingCloud: app.brains.effective == .privateCloudCompute, cloudIsBlocked: !app.brains.cloud.canChoose,
            ready: app.brains.readiness.canAnswer && app.chat.pictures.isEmpty && app.place == .chat) {
            app.chat.send()
        }
    }

    private static func reveal(_ app: AppState) {
        NSApp.activate()
        app.openMain?()
    }
}

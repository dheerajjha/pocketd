import Foundation
import Testing
@testable import PocketdKit

struct SampleDayTests {
    /// The fixtures belong to the Debug app, outside the package. Read the
    /// actual words so editing a sample can't silently break its Ask turn.
    @Test func everyLanguageHasAUsableReminder() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("App/Sources/Diagnostics/SampleDay.swift"), encoding: .utf8)
        let calendar = Calendar.current
        let morning = try #require(calendar.date(bySettingHour: 9, minute: 41, second: 0, of: Date()))
        var languages = Set<String>()
        for row in source.matches(of: /"([a-zA-Z-]+)": "([^"\n]+)"/) {
            let code = String(row.1), fields = row.2.components(separatedBy: "|")
            #expect(languages.insert(code).inserted)
            #expect(fields.count == 9 && !fields.contains(""), "\(code)")
            guard code != "en" else { continue }
            let request = try #require(fields.last)
            guard let command = AskReading.of(request, languages: [code], now: morning)?.command,
                  command.change == .addReminder, !command.title.isEmpty, let when = command.when,
                  case .moment(let due, true) = MomentPhrase.resolve(when, now: morning, calendar: calendar),
                  calendar.isDate(due, inSameDayAs: morning), calendar.component(.hour, from: due) == 16,
                  calendar.component(.minute, from: due) == 0 else {
                Issue.record("\(code): expected a reminder for 16:00 today: \(request)")
                continue
            }
        }
        #expect(languages == Set(AskLexicon.source.keys).union(["en"]))
    }
}

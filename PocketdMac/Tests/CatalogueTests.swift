import Foundation
import Testing

@Suite("Desktop strings and product boundaries") struct CatalogueTests {
    let languages = Set("ar ca cs da de el es fi fr he hi hr hu id it ja ko ms nb nl pl pt-BR pt-PT ro ru sk sv th tr uk vi zh-Hans zh-Hant".split(separator: " ").map(String.init))

    private struct Catalogue: Decodable {
        struct Entry: Decodable { let localizations: [String: Local] }
        struct Local: Decodable {
            struct Unit: Decodable { let value: String }
            struct Phrases: Decodable { let values: [String] }
            let stringUnit: Unit?
            let stringSet: Phrases?
        }
        let sourceLanguage: String
        let strings: [String: Entry]
    }

    private func table(_ name: String) throws -> Catalogue {
        let url = Repository.root.appendingPathComponent("PocketdMac/Support/\(name).xcstrings")
        return try JSONDecoder().decode(Catalogue.self, from: Data(contentsOf: url))
    }

    @Test("every desktop and purpose string has all translations with usable format fields", arguments: ["Mac", "InfoPlist"])
    func translated(_ name: String) throws {
        let strings = try table(name)
        #expect(strings.sourceLanguage == "en")
        #expect(strings.strings.count >= (name == "Mac" ? 150 : 5))
        func fields(_ text: String) -> [String] {
            text.matches(of: /%(?:[0-9]+\$)?(lld|@)/).map { String($0.output.1) }.sorted()
        }
        for (key, entry) in strings.strings {
            #expect(Set(entry.localizations.keys).subtracting(["en"]) == languages, "\(key)")
            let expected = fields(key)
            for (language, unit) in entry.localizations {
                let value = try #require(unit.stringUnit?.value)
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(language) \(key)")
                #expect(fields(value) == expected, "\(language) \(key) → \(value)")
                if !key.contains("iPhone") {
                    #expect(!value.contains("iPhone") && !value.contains("iOS"), "\(language) \(key) → \(value)")
                }
            }
        }
    }

    @Test("five supported Shortcut phrases, with no product names, in each language")
    func phrases() throws {
        let value = try #require(try table("AppShortcuts").strings.values.first)
        #expect(Set(value.localizations.keys) == languages.union(["en"]))
        for (code, unit) in value.localizations {
            let phrases = try #require(unit.stringSet?.values)
            #expect(phrases.count == 5, "\(code)")
            for phrase in phrases {
                #expect(phrase.contains("${applicationName}"))
                #expect(phrase.firstMatch(of: /(?i)iphone|ipad|apple watch|siri/) == nil)
            }
        }
    }

    @Test("both builds are sandboxed listeners; only the distribution target asks for managed cloud access")
    func signing() throws {
        for name in ["Debug", "Release"] {
            let file = Repository.root.appendingPathComponent("PocketdMac/Support/\(name).entitlements")
            let content = try Data(contentsOf: file)
            let entitlements = try #require(PropertyListSerialization.propertyList(from: content, format: nil) as? [String: Any])
            for key in ["app-sandbox", "network.client", "network.server", "device.audio-input", "personal-information.calendars"] {
                #expect(entitlements["com.apple.security." + key] as? Bool == true, "\(name): \(key)")
            }
            #expect((entitlements["com.apple.developer.private-cloud-compute"] as? Bool == true) == (name == "Release"))
            #expect(entitlements["com.apple.security.application-groups"] == nil)
            if name == "Release" { #expect(!entitlements.keys.contains { $0.contains("temporary-exception") }) }
        }
    }
}

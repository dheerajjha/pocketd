import AppKit
import PocketdKit
import SwiftUI

// UIKit's names for what the shared `Theme.swift` uses to build its colours, over AppKit. The palette stays one file for
// both apps.

typealias UIColor = NSColor

struct AppearanceTrait {
    enum Style { case light, dark }
    let userInterfaceStyle: Style
}

extension NSColor {
    convenience init(_ color: @escaping (AppearanceTrait) -> NSColor) {
        self.init(name: nil) { appearance in
            color(AppearanceTrait(userInterfaceStyle: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light))
        }
    }
}

extension Color {
    init(uiColor: NSColor) { self.init(nsColor: uiColor) }
}

extension View {
    /// AppKit can keep the system's direction when just one app is set to another
    /// language. Make SwiftUI read in the direction of the selected catalog.
    func desktopLayout() -> some View {
        environment(\.layoutDirection, ["ar", "he"].contains(AppLanguage.current) ? .rightToLeft : .leftToRight)
    }
}

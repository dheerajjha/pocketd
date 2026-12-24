import Foundation

extension Bundle {
    /// Where PocketdKit's own strings live. The package resolves to its resource bundle;
    /// the widget extension compiles Format.swift and WidgetBrief.swift directly, without the
    /// package, so there the strings come from the extension's own catalogue.
    static var pocketdKit: Bundle {
        #if SWIFT_PACKAGE
        return .module
        #else
        return .main
        #endif
    }
}

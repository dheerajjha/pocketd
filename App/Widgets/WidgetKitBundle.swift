import Foundation

extension Bundle {
    /// Format.swift and WidgetBrief.swift are compiled straight into the widget, so their
    /// strings come from the widget's own catalogue.
    static var pocketdKit: Bundle { .main }
}

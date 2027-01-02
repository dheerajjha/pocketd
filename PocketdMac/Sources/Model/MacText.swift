import Foundation

/// Desktop-only copy lives in a separate table. Shared labels use the app catalog directly.
func mac(_ key: String.LocalizationValue) -> String {
    String(localized: key, table: "Mac")
}

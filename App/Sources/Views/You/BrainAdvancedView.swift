import PocketdKit
import SwiftUI

/// More brains › Technical details: the real vocabulary, for anyone who came
/// looking for it.
///
/// One of the two places in Pocketd where the words are allowed to be the
/// engineering ones — quantisation, context window, tokens a second. The rule
/// that keeps them off every other screen only works if there is somewhere
/// honest for them to go, and this is two levels below the choice anyone
/// actually makes.
///
/// Read-only. What can be changed is changed in Server settings, and the row
/// at the bottom goes there rather than offering a second set of controls that
/// could disagree with the first.
struct BrainAdvancedView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    var body: some View {
        YouDetailScreen(
            title: String(localized: "Technical details", comment: "Screen title · BrainAdvancedView"),
            subtitle: model.cloudStatus.isListed || model.isUsingPrivateCloudCompute
                ? String(localized: "Where Pocketd answers and what this iPhone can run.", comment: "Screen subtitle · BrainAdvancedView") : String(localized: "What runs Pocketd on this iPhone, and how fast.", comment: "Screen subtitle · BrainAdvancedView")
        ) {
            inUse
            speed
            memory
            defaults
        }
    }

    // MARK: - In use

    @ViewBuilder
    private var inUse: some View {
        if model.isUsingPrivateCloudCompute {
            YouSection(String(localized: "Selected brain", comment: "Section heading in settings · BrainAdvancedView")) {
                ValueRow(title: String(localized: "Brain", comment: "Settings row label · BrainAdvancedView"), value: AppleCloudStatus.title)
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Processing", comment: "Settings row label · BrainAdvancedView"), value: String(localized: "Apple’s private cloud", comment: "Value in a row or tile, keep short · BrainAdvancedView"))
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Availability", comment: "Settings row label · BrainAdvancedView"), value: model.cloudStatus.statusLine)
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Other devices use", comment: "Settings row label · BrainAdvancedView"), value: servedName ?? String(localized: "A download, when one asks", comment: "Value in a row or tile, keep short · BrainAdvancedView"))
            }
        } else if model.isUsingBuiltInBrain {
            YouSection(String(localized: "In use", comment: "Section heading in settings · BrainAdvancedView")) {
                ValueRow(title: String(localized: "Brain", comment: "Settings row label · BrainAdvancedView"), value: BuiltInBrainOffer.title)
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Made by", comment: "Settings row label · BrainAdvancedView"), value: BuiltInBrainOffer.provider)
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Context window", comment: "Settings row label · BrainAdvancedView"), value: String(localized: "\(Format.count(ModelRecord.builtIn.contextLength)) tokens", comment: "Value in a row or tile, keep short · BrainAdvancedView"))
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Other devices use", comment: "Settings row label · BrainAdvancedView"), value: servedName ?? String(localized: "A download, when one asks", comment: "Value in a row or tile, keep short · BrainAdvancedView"))
            }
        } else if let record = residentDownload {
            let window = min(record.contextLength, model.configuration.maxContextTokens)
            YouSection(String(localized: "In use", comment: "Section heading in settings · BrainAdvancedView"), footnote: String(localized: "Other devices ask for this brain by its identifier.", comment: "Footnote under a settings section · BrainAdvancedView")) {
                ValueRow(title: String(localized: "Brain", comment: "Settings row label · BrainAdvancedView"), value: record.displayName)
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Identifier", comment: "Settings row label · BrainAdvancedView"), value: record.id)
                if record.parameters != "—", !record.parameters.isEmpty {
                    RowDivider(inset: 0)
                    ValueRow(title: String(localized: "Parameters", comment: "Settings row label · BrainAdvancedView"), value: record.parameters)
                }
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Quantisation", comment: "Settings row label · BrainAdvancedView"), value: record.quantization)
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "File size", comment: "Settings row label · BrainAdvancedView"), value: pdBytes(record.sizeBytes))
                if record.projectorSizeBytes > 0 {
                    RowDivider(inset: 0)
                    ValueRow(title: String(localized: "Picture part", comment: "Settings row label · BrainAdvancedView"), value: pdBytes(record.projectorSizeBytes))
                }
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Estimated model memory", comment: "Settings row label · BrainAdvancedView"), value: pdBytes(record.memoryEstimate(atContext: window).totalBytes))
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Context window", comment: "Settings row label · BrainAdvancedView"), value: String(localized: "\(Format.count(window)) tokens", comment: "Value in a row or tile, keep short · BrainAdvancedView"))
                RowDivider(inset: 0)
                ValueRow(
                    title: String(localized: "Reads your day", comment: "Settings row label · BrainAdvancedView"),
                    value: record.dayAccess(resident: model.personalDataToolGate).readsYourDay ? String(localized: "Yes", comment: "Value in a row or tile, keep short · BrainAdvancedView") : String(localized: "No", comment: "Value in a row or tile, keep short · BrainAdvancedView")
                )
            }
        } else {
            YouSection(String(localized: "In use", comment: "Section heading in settings · BrainAdvancedView")) {
                Text("Nothing is in memory right now. Pocketd loads its brain when something needs it.")
                    .font(Font.pd.secondary)
                    .foregroundStyle(Color.pd.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, PDSpacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The installed record also has the weight dimensions read from the file.
    private var residentDownload: ModelRecord? {
        guard let id = model.loadedModelID, id != ModelRecord.builtInID, id != ModelRecord.privateCloudComputeID else { return nil }
        return model.installed.first { $0.id == id } ?? model.catalog.first { $0.id == id }
    }

    /// The download the server holds while the phone uses Apple's model.
    private var servedName: String? {
        guard let id = model.downloadedResidentID else { return nil }
        return model.catalog.first { $0.id == id }?.displayName
    }

    // MARK: - Speed

    /// Tokens a second, from the request log rather than from a benchmark.
    ///
    /// The log is the only place this number is measured on real work, so it
    /// is the only place worth reading it from. Empty until something has been
    /// answered, and the copy says so rather than printing a zero that reads
    /// like a failure.
    @ViewBuilder
    private var speed: some View {
        let rates = model.log.compactMap(\.tokensPerSecond)

        let title = model.isUsingPrivateCloudCompute ? String(localized: "Speed for other devices", comment: "Title · BrainAdvancedView") : String(localized: "Speed", comment: "Title · BrainAdvancedView")
        YouSection(title, footnote: rates.isEmpty ? nil : String(localized: "Measured on real answers. It drops as the phone warms up.", comment: "Footnote under a settings section · BrainAdvancedView")) {
            if rates.isEmpty {
                Text("Nothing measured yet this session.")
                    .font(Font.pd.secondary)
                    .foregroundStyle(Color.pd.inkSecondary)
                    .padding(.vertical, PDSpacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ValueRow(title: String(localized: "Most recent", comment: "Settings row label · BrainAdvancedView"), value: tokensPerSecond(rates[0]))
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Best this session", comment: "Settings row label · BrainAdvancedView"), value: tokensPerSecond(rates.max() ?? 0))
                RowDivider(inset: 0)
                ValueRow(title: String(localized: "Answers measured", comment: "Settings row label · BrainAdvancedView"), value: Format.count(rates.count))
            }
        }
    }

    private func tokensPerSecond(_ rate: Double) -> String {
        String(localized: "\(rate.formatted(.number.precision(.fractionLength(1)))) tokens/s", comment: "BrainAdvancedView")
    }

    // MARK: - Memory

    private var memory: some View {
        YouSection(String(localized: "Memory", comment: "Section heading in settings · BrainAdvancedView"), footnote: model.budget.environmentNote) {
            ValueRow(title: String(localized: "Pocketd may use", comment: "Settings row label · BrainAdvancedView"), value: pdBytes(model.budget.usableBytes))
            RowDivider(inset: 0)
            // The phone the verdicts are judged as: this one, or on the
            // simulator the 8 GB iPhone it stands in for (the footnote says so).
            ValueRow(title: String(localized: "This iPhone has", comment: "Settings row label · BrainAdvancedView"), value: pdBytes(model.budget.verdictMemoryBytes))
            RowDivider(inset: 0)
            ValueRow(
                title: String(localized: "Ceiling", comment: "Settings row label · BrainAdvancedView"),
                // "Proven" is not a synonym for "estimated": it means a brain
                // of that size has actually loaded here, which is the only
                // measurement this app ever gets.
                value: model.budget.isProven ? String(localized: "Proven by a real load", comment: "Value in a row or tile, keep short · BrainAdvancedView") : String(localized: "Estimated", comment: "Value in a row or tile, keep short · BrainAdvancedView")
            )
        }
    }

    // MARK: - Defaults

    private var defaults: some View {
        let parameters = model.configuration.sampling

        return YouSection(String(localized: "Answer settings for other devices", comment: "Section heading in settings · BrainAdvancedView")) {
            ValueRow(title: String(localized: "Temperature", comment: "Settings row label · BrainAdvancedView"), value: parameters.temperature.formatted(.number.precision(.fractionLength(2))))
            RowDivider(inset: 0)
            ValueRow(title: String(localized: "Top-p", comment: "Settings row label · BrainAdvancedView"), value: parameters.topP.formatted(.number.precision(.fractionLength(2))))
            RowDivider(inset: 0)
            ValueRow(title: String(localized: "Top-k", comment: "Settings row label · BrainAdvancedView"), value: "\(parameters.topK)")
            RowDivider(inset: 0)
            ValueRow(title: String(localized: "Repeat penalty", comment: "Settings row label · BrainAdvancedView"), value: parameters.repeatPenalty.formatted(.number.precision(.fractionLength(2))))
            RowDivider(inset: 0)
            ValueRow(title: String(localized: "Seed", comment: "Settings row label · BrainAdvancedView"), value: parameters.seed.map(String.init) ?? String(localized: "Random", comment: "Value in a row or tile, keep short · BrainAdvancedView"))
            RowDivider(inset: 0)
            ValueRow(title: String(localized: "Thinks first", comment: "Settings row label · BrainAdvancedView"), value: model.configuration.reasoningEnabled ? String(localized: "Yes", comment: "Value in a row or tile, keep short · BrainAdvancedView") : String(localized: "No", comment: "Value in a row or tile, keep short · BrainAdvancedView"))
            RowDivider(inset: 0)
            NavRow(symbol: "slider.horizontal.3", title: String(localized: "Change these", comment: "Settings row label · BrainAdvancedView"), detail: String(localized: "In Server settings", comment: "Row description · BrainAdvancedView")) {
                navigator.push(.settings)
            }
        }
    }
}

// MARK: - Previews

#Preview("Technical details light") {
    NavigationStack { BrainAdvancedView() }
        .environment(AppModel())
        .environment(Navigator())
}

#Preview("Technical details dark") {
    NavigationStack { BrainAdvancedView() }
        .environment(AppModel())
        .environment(Navigator())
        .preferredColorScheme(.dark)
}

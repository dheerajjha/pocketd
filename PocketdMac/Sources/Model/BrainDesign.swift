import Foundation
import PocketdKit

/// Silhouettes are deliberate for the catalogue. Published models get a
/// repeatable cut and colour from their full identifier, including the variant.
struct BrainDesign: Equatable {
    enum Motif: Equatable { case sail, comet, lens, crystal, pages, feather, cube, peaks, orbit, cloud, prism }
    let motif: Motif
    let hue: Double
    let seed: UInt32

    init(_ id: String) {
        // Adjacent suffixes such as Q4 and Q5 should be easy to tell apart.
        let code = id.utf8.reduce(UInt32(17)) { ($0 &* 31) &+ UInt32($1) } &* 2_654_435_761
        seed = code
        let degrees: Double
        switch id {
        case "qwen3-1.7b": (motif, degrees) = (.sail, 184)
        case "smollm2-360m": (motif, degrees) = (.comet, 42)
        case "smolvlm-500m": (motif, degrees) = (.lens, 265)
        case "gemma-4-e2b": (motif, degrees) = (.crystal, 325)
        case "llama-3.2-1b": (motif, degrees) = (.pages, 149)
        case "llama-3.2-3b": (motif, degrees) = (.feather, 11)
        case "qwen3-4b": (motif, degrees) = (.cube, 212)
        case "gemma-3-4b-vision": (motif, degrees) = (.peaks, 285)
        case ModelRecord.builtInID: (motif, degrees) = (.orbit, 202)
        case ModelRecord.privateCloudComputeID: (motif, degrees) = (.cloud, 230)
        default: (motif, degrees) = (.prism, Double(code % 360))
        }
        hue = degrees / 360
    }
}

/// The gauge uses the serving budget's estimate. Until the model header is on
/// disk, only file sizes (including the image projector) are available.
struct MemoryFill: Equatable {
    let bytes: Int64
    let capacity: Int64
    let measured: Bool
    var fraction: Double { min(1, max(0, Double(bytes) / Double(max(1, capacity)))) }
    var display: String { (measured ? "" : "≈ ") + memoryText(bytes) }

    init(bytes: Int64, capacity: Int64) {
        self.bytes = bytes
        self.capacity = capacity
        measured = false
    }

    init(_ record: ModelRecord, budget: DeviceBudget) {
        let estimate = record.memoryEstimate(atContext: min(record.contextLength, budget.servedContextTokens))
        bytes = estimate.totalBytes
        capacity = budget.usableBytes
        measured = estimate.isMeasured
    }
}

extension ModelRecord {
    func matchesLibrary(_ filter: String) -> Bool {
        let term = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || [displayName, id, repoID, quantization].contains { $0.localizedStandardContains(term) }
    }
}

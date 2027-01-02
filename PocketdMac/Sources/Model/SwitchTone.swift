import Foundation

/// A short, damped two-note chime. A very quiet contact sound comes first, then
/// the higher note blooms as the arc reaches its feet. Both ends go to silence.
enum SwitchTone {
    static let sampleRate = 24_000

    static func wave(on: Bool) -> Data {
        let frames = on ? 8_640 : 6_000
        var data = Data(capacity: 44 + 2 * frames)
        func append<T: FixedWidthInteger>(_ number: T) {
            withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + 2 * frames))
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(sampleRate)); append(UInt32(2 * sampleRate))
        append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(UInt32(2 * frames))

        func note(_ hz: Double, _ t: Double, _ decay: Double) -> Double {
            guard t > 0 else { return 0 }
            let envelope = (1 - exp(-t * 430)) * exp(-decay * t)
            let phase = 2 * Double.pi * hz * t
            return envelope * (sin(phase) + 0.15 * sin(2.007 * phase))
        }
        for i in 0..<frames {
            let t = Double(i) / Double(sampleRate)
            let contact = 0.45 * note(1750, t, 245)
            let first = note(on ? 523.25 : 659.25, t, 26)
            let second = note(on ? 784 : 440, t - 0.047, on ? 14 : 24)
            let fade = min(1, Double(frames - 1 - i) / 960)
            append(Int16(5_300 * fade * (contact + first + second * 0.66)))
        }
        return data
    }
}

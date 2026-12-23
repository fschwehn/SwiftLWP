import Foundation
import LWPCodec

/// Something that a sensor can measure.
///
/// The hub describes how values are transmitted, but not what they mean. Modes are found by their names, because their
/// numbers may differ between devices. SPEC-C2
struct SensorMode<Value: Sendable>: Sendable {
    var name: String
    var dataSetCount: Int
    /// Gets exactly `dataSetCount` raw values.
    var convert: @Sendable ([Double], ModeDescription) -> Value

    func value(from data: Data, _ mode: ModeDescription) throws -> Value {
        guard let values = try? mode.rawValues(from: data), values.count == dataSetCount else {
            throw SensorError.unreadableValue
        }
        return convert(values, mode)
    }
}

/// For values without a fraction. Floats could be anything, so this must not trap.
func integer(_ value: Double) -> Int {
    Int(exactly: value.rounded()) ?? 0
}

import LWPCodec

/// What a new command does to the one that its motor is executing.
public enum MotorCommandStart: Hashable, Sendable {
    /// Replaces it. The interrupted call throws `MotorError.interrupted`.
    case immediately
    /// Waits in the hub until that one is completed, which leaves no gap between the two. Only one command can wait.
    case afterCurrent
}

// Checked here because LWP 3.32 leaves open what the hub does with other values.

func checkedSpeed(_ percent: Int) throws -> Int8 {
    guard (-100...100).contains(percent) else { throw MotorError.speedOutOfRange(percent) }
    return Int8(percent)
}

/// For commands with a target, which a motor without speed never reaches.
func checkedMovingSpeed(_ percent: Int) throws -> Int8 {
    guard percent != 0 else { throw MotorError.speedOutOfRange(percent) }
    return try checkedSpeed(percent)
}

/// For commands that find the direction themselves. LWP 3.32.11
func checkedPositiveSpeed(_ percent: Int) throws -> Int8 {
    guard percent > 0 else { throw MotorError.speedOutOfRange(percent) }
    return try checkedSpeed(percent)
}

func checkedPower(_ percent: Int) throws -> MotorPower {
    guard (-100...100).contains(percent) else { throw MotorError.powerOutOfRange(percent) }
    return MotorPower(rawValue: Int8(percent))
}

func checkedMaxPower(_ percent: Int) throws -> UInt8 {
    guard (0...100).contains(percent) else { throw MotorError.powerOutOfRange(percent) }
    return UInt8(percent)
}

func checkedDegrees(_ degrees: Int, max: Int) throws -> Int32 {
    guard (1...max).contains(degrees) else { throw MotorError.degreesOutOfRange(degrees) }
    return Int32(degrees)
}

func checkedPosition(_ position: Int) throws -> Int32 {
    guard let result = Int32(exactly: position) else { throw MotorError.positionOutOfRange(position) }
    return result
}

func checkedMilliseconds(_ duration: Duration, max: Int16 = .max) throws -> Int16 {
    let milliseconds = (duration / .milliseconds(1)).rounded()
    guard milliseconds >= 0, milliseconds <= Double(max) else { throw MotorError.durationOutOfRange(duration) }
    return Int16(milliseconds)
}

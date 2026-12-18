import Foundation

/// Parses `0F 00 04`, `0F-00-04`, `0f:00:04`, `0x0F, 0x00, 0x04` and `0F0004`.
/// Returns nil if anything else is in there, or a byte is incomplete.
func parseHexBytes(_ text: String) -> Data? {
    var data = Data()
    for token in text.split(whereSeparator: { " ,-:\t\n".contains($0) }) {
        var digits = token[...]
        if digits.hasPrefix("0x") || digits.hasPrefix("0X") {
            digits = digits.dropFirst(2)
        }
        guard !digits.isEmpty, digits.count.isMultiple(of: 2) else { return nil }
        while !digits.isEmpty {
            let pair = digits.prefix(2)
            // UInt8(_:radix:) alone would accept a sign, as in "+1".
            guard pair.allSatisfy(\.isHexDigit), let byte = UInt8(pair, radix: 16) else { return nil }
            data.append(byte)
            digits = digits.dropFirst(2)
        }
    }
    return data.isEmpty ? nil : data
}

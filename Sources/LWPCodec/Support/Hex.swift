import Foundation

func hex(_ value: some BinaryInteger, digits: Int) -> String {
    let text = String(value, radix: 16, uppercase: true)
    return String(repeating: "0", count: max(0, digits - text.count)) + text
}

func hex(_ data: Data) -> String {
    data.map { hex($0, digits: 2) }.joined(separator: " ")
}

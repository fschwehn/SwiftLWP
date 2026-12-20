import Foundation
import Testing

@testable import LWPTransport

@Suite struct FrameAssemblerTests {
    private func assemble(_ notifications: [UInt8]...) -> [[UInt8]] {
        var assembler = FrameAssembler()
        return notifications.flatMap { assembler.append(Data($0)) }.map { [UInt8]($0.data) }
    }

    @Test func passesCompleteFrames() {
        #expect(assemble([4, 0, 2, 1], [5, 0, 4, 2, 0]) == [[4, 0, 2, 1], [5, 0, 4, 2, 0]])
    }

    @Test func joinsSplitFrames() {
        var assembler = FrameAssembler()
        #expect(assembler.append(Data([5, 0, 4])) == [])
        #expect(
            assembler.append(Data([2, 0])) == [.init(data: Data([5, 0, 4, 2, 0]), notificationCount: 2)])
        #expect(assembler.append(Data([4, 0, 2, 1])) == [.init(data: Data([4, 0, 2, 1]), notificationCount: 1)])
    }

    @Test func joinsFramesWithTwoLengthBytes() {
        let frame = [0x82, 0x01, 0x00, 0x18] + [UInt8](repeating: 0x5A, count: 126)
        #expect(assemble(Array(frame[..<1]), Array(frame[1..<60]), Array(frame[60...])) == [frame])
    }

    @Test func passesOnFramesThatAreTooLong() {
        #expect(assemble([4, 0, 2, 1, 9], [4, 0, 2, 1]) == [[4, 0, 2, 1, 9], [4, 0, 2, 1]])
    }

    @Test func recoversFromAFrameThatStaysIncomplete() {
        #expect(assemble([20, 0, 4], [4, 0, 2, 1], [4, 0, 2, 2]) == [[20, 0, 4], [4, 0, 2, 1], [4, 0, 2, 2]])
        #expect(assemble([5, 0, 4], [4, 0, 2, 1]) == [[5, 0, 4], [4, 0, 2, 1]])
    }

    @Test func passesOnEmptyNotifications() {
        #expect(assemble([], [4, 0, 2, 1]) == [[], [4, 0, 2, 1]])
    }
}

import BoostKit
import LWPCodec
import Testing

@testable import boostctl

@Suite struct InfoTests {
    @Test func printsPortsAsTables() {
        let version = VersionNumber(rawValue: 0x1000_0000)
        let full = ValueRange(min: -100, max: 100)
        let degrees = ValueRange(min: -360, max: 360)
        let port = PortDescription(
            device: AttachedDevice(
                port: 0x00, type: .internalMotorWithTacho,
                kind: .physical(hardwareRevision: version, softwareRevision: version)),
            capabilities: [.output, .input, .combinable], combinations: [[1, 2]],
            modes: [
                ModeDescription(
                    number: 0, isInput: false, isOutput: true, name: "POWER", rawRange: full, percentRange: full,
                    siRange: full, symbol: "PCT", inputMapping: [], outputMapping: .absolute,
                    format: ValueFormat(dataSetCount: 1, type: .int8, figures: 1, decimals: 0)),
                ModeDescription(
                    number: 2, isInput: true, isOutput: true, name: "POS", rawRange: degrees, percentRange: full,
                    siRange: degrees, symbol: "DEG", inputMapping: .relative, outputMapping: .relative,
                    format: ValueFormat(dataSetCount: 1, type: .int32, figures: 4, decimals: 0)),
            ])
        #expect(
            describe(port) == """
                Port 0x00  internalMotorWithTacho  (hardware 1.0.00.0000, software 1.0.00.0000)
                  output, input, combinable
                  can combine modes 1, 2
                  Mode  Name   Use     Values     Raw         SI          Unit  In   Out
                  0     POWER  out     1 x int8   -100...100  -100...100  PCT        abs
                  2     POS    in/out  1 x int32  -360...360  -360...360  DEG   rel  rel
                """)
    }
}

import Foundation
import LWPCodec
import Testing

@Suite struct ValueTests {
    /// LWP 3.4.6: 1.7.37.1510 is 0x17, 0x37, 0x15, 0x10 from the most significant byte down.
    @Test func versionNumberFromSpec() {
        let version = VersionNumber(rawValue: 0x1737_1510)
        #expect(version.major == 1)
        #expect(version.minor == 7)
        #expect(version.bugfix == 37)
        #expect(version.build == 1510)
        #expect(version.description == "1.7.37.1510")
    }

    @Test func versionNumberKeepsLeadingZeros() {
        #expect(VersionNumber(rawValue: 0x2000_0017).description == "2.0.00.0017")
    }

    @Test func versionNumbersAreOrdered() {
        #expect(VersionNumber(rawValue: 0x1737_1510) < VersionNumber(rawValue: 0x2000_0017))
        #expect(VersionNumber(rawValue: 0x2000_0009) < VersionNumber(rawValue: 0x2000_0010))
    }

    @Test func lwpVersion() {
        let version = LWPVersion(rawValue: 0x1203)
        #expect(version.major == 12)
        #expect(version.minor == 3)
        #expect(version.description == "12.03")
    }

    /// LWP 2.2: the Boost Hub is SSS 010, DDDDD 00000.
    @Test func systemTypeID() {
        #expect(SystemTypeID.boostMoveHub.rawValue == 0x40)
        #expect(SystemTypeID(rawValue: 0b100_00010).systemType == 4)
        #expect(SystemTypeID(rawValue: 0b100_00010).deviceNumber == 2)
    }

    @Test func macAddress() {
        #expect(MACAddress(bytes: [0x00, 0x16, 0x53, 0x0A, 0xBC, 0xFF])?.description == "00:16:53:0A:BC:FF")
        #expect(MACAddress(bytes: [0x00]) == nil)
    }

    /// Catches a case missing from `known`, a duplicate, and a wrong number. The expected values are typed off
    /// the spec's tables.
    @Test func openEnumsMatchTheSpec() {
        check(
            MessageType.self,
            [
                0x01, 0x02, 0x03, 0x04, 0x05, 0x08, 0x10, 0x18, 0x19, 0x1A, 0x21, 0x22, 0x41, 0x42, 0x43, 0x44, 0x45,
                0x46,
                0x47, 0x48, 0x61, 0x81, 0x82,
            ])
        check(HubProperty.self, Array(0x01...0x19))
        check(HubAction.self, [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x30, 0x31, 0x32, 0x34, 0x35])
        check(AlertType.self, Array(0x01...0x07))
        check(AlertStatus.self, [0x00, 0xFF])
        check(ErrorCode.self, Array(0x01...0x08))
        check(ButtonState.self, [0, 1])
        check(BatteryType.self, [0, 1])
        check(PortInformationType.self, [0x00, 0x01, 0x02])
        check(ModeInformationType.self, [0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x07, 0x08, 0x80])
        check(DataSetType.self, [0, 1, 2, 3])
        check(BatteryChargingStatus.self, [0, 1])
        // 0x0008 is from the 2019 revision
        check(
            IOType.self,
            [
                0x0001, 0x0002, 0x0005, 0x0008, 0x0014, 0x0015, 0x0016, 0x0017, 0x0022, 0x0023, 0x0025, 0x0026, 0x0027,
                0x0028,
            ])
    }

    private func check<T: OpenEnum>(
        _ type: T.Type, _ expected: [T.RawValue], sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(T.known.map(\.rawValue) == expected, sourceLocation: sourceLocation)
        for rawValue in 0...T.RawValue(0xFF) {
            #expect(T(rawValue: rawValue).rawValue == rawValue, sourceLocation: sourceLocation)
        }
    }

    @Test func openEnumsCompareByRawValue() {
        #expect(ErrorCode.unknown(0x05) == .commandNotRecognized)
        #expect(Set([ErrorCode.unknown(0x05), .commandNotRecognized]).count == 1)
        #expect(ErrorCode.unknown(0x55) != .unknown(0x56))
    }

    /// Equality hides this difference, but a `switch` does not.
    @Test func knownNumbersDecodeToTheirCase() {
        guard case .commandNotRecognized = ErrorCode(rawValue: 0x05) else {
            Issue.record("Decoded as unknown")
            return
        }
    }

    /// LWP 3.26.2
    @Test(
        arguments: [
            (.int8, [0xFE], -2, 254), (.int16, [0xFE, 0xFF], -2, 65534),
            (.int32, [0xFE, 0xFF, 0xFF, 0xFF], -2, 4_294_967_294), (.float, [0x00, 0x00, 0xC0, 0xBF], -1.5, -1.5),
        ] as [(DataSetType, [UInt8], Double, Double)])
    func valueFormatReadsAllTypes(type: DataSetType, bytes: [UInt8], signed: Double, unsigned: Double) throws {
        let format = ValueFormat(dataSetCount: 2, type: type, figures: 0, decimals: 0)
        #expect(try format.values(from: Data(bytes + bytes), isSigned: true) == [signed, signed])
        #expect(try format.values(from: Data(bytes + bytes), isSigned: false) == [unsigned, unsigned])
        #expect(throws: LWPDecodingError.self) { try format.values(from: Data(bytes), isSigned: true) }
        #expect(throws: LWPDecodingError.trailingBytes(count: 1)) {
            try format.values(from: Data(bytes + bytes + [0]), isSigned: true)
        }
    }

    @Test func valueFormatRejectsUnknownTypes() {
        let format = ValueFormat(dataSetCount: 1, type: .unknown(4), figures: 0, decimals: 0)
        #expect(throws: LWPDecodingError.unknownDataSetType(4)) { try format.values(from: Data([0]), isSigned: false) }
    }

    @Test func modeMaskAndDataSet() {
        #expect(ModeMask(rawValue: 0x8005).modes == [0, 2, 15])
        #expect(([0, 2, 15] as ModeMask).rawValue == 0x8005)
        #expect(!ModeMask(rawValue: 0xFFFF).contains(16))
        #expect(ModeDataSet(mode: 6, dataSet: 2)?.rawValue == 0x62)
        #expect(ModeDataSet(mode: 16, dataSet: 0) == nil)
    }

    /// LWP 3.29.1
    @Test func combinedControlByte() {
        let format = PortInputFormatCombined(port: 0, control: 0x82, dataSetPointers: 1)
        #expect(format.combinationIndex == 2)
        #expect(format.isMultiUpdateEnabled)
    }
}

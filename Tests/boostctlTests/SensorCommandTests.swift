import ArgumentParser
import Testing

@testable import boostctl

@Suite struct SensorCommandTests {
    @Test func readsColors() {
        #expect(LED.Light("red") == .color(.red))
        #expect(LED.Light("LightBlue") == .color(.lightBlue))
        #expect(LED.Light("255,128,0") == .components(red: 255, green: 128, blue: 0))
        for wrong in ["", "reddish", "256,0,0", "1,2", "1,2,3,4", "1,,3", "-1,0,0"] {
            #expect(LED.Light(wrong) == nil, "\(wrong)")
        }
    }

    @Test(arguments: [["led"], ["led", "reddish"], ["led", "red", "--seconds", "nan"], ["sensor-stream"],
        ["sensor-stream", "smell"], ["sensor-stream", "angle", "--seconds", "0"]])
    func refuses(arguments: [String]) {
        #expect(throws: (any Error).self) { try Boostctl.parseAsRoot(arguments) }
    }

    @Test func acceptsEverySensor() throws {
        for sensor in SensorStream.Sensor.allCases {
            #expect(try SensorStream.parse([sensor.rawValue]).sensor == sensor)
        }
    }
}

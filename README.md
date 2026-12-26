# SwiftLWP

Swift implementation of the LEGO® Wireless Protocol 3 (LWP) for Powered Up hubs, starting with the BOOST Move Hub
(17101). Not affiliated with the LEGO Group.

- **BoostKit**: motors, sensors and light of the Move Hub, with async/await
- **LWPTransport**: the Bluetooth connection, for your own messages
- **LWPCodec**: encodes and decodes messages, without any I/O
- **boostctl**: a command-line tool for trying things out on macOS

Requires macOS 15 or iOS 18, and Swift 6.2. iOS is built but has not been tested on a device.

## Installation

```swift
dependencies: [
    .package(url: "https://github.com/fschwehn/SwiftLWP.git", branch: "main")
]
```

Add the product `BoostKit` to your target. An app also needs `NSBluetoothAlwaysUsageDescription` in its Info.plist, and
a sandboxed Mac app the Bluetooth entitlement.

## Usage

```swift
import BoostKit

let hub = MoveHub()
try await hub.connect()  // Press the green button.

try await hub.led.setColor(.green)
try await hub.motorA.run(degrees: 360, speed: 50)
try await hub.motorsAB.run(for: .seconds(2), speedA: 40, speedB: -40)

if let sensor = await hub.colorDistanceSensors.first {
    for try await reading in try await sensor.readings() {
        print(reading.color as Any, reading.distance)
        if reading.distance < 3 { break }
    }
}

await hub.disconnect()
```

Good to know:

- `run` and `go` return when the target is reached. They throw `MotorError.interrupted` if the motor is stalled or
  another command takes over. Cancelling the task brakes the motor.
- A sensor measures one thing at a time. Asking it for another ends the first stream with `SensorError.interrupted`.
- A port has room for one waiting command: `start: .afterCurrent`.

### Lost connections

A connection that breaks by accident is restored for up to a minute. The hub turns itself off after about 10 seconds
alone; press its button if it was away for longer. Sensor streams go on afterwards. Calls that were
waiting for the hub throw `HubError.connectionLost`, and **no command is ever repeated**; motors that were interrupted
this way are braked. If the hub was switched off, it stays disconnected.

```swift
for await state in await hub.connectionStates() { print(state) }
```

`MoveHub(reconnect: nil)` turns this off, and a `ReconnectPolicy` changes the timing. Tested with a
real hub that was carried out of range.

## boostctl

```
swift run boostctl info
swift run boostctl motor a --degrees 360
swift run boostctl sensor-stream color
swift run boostctl --help
```

macOS asks for permission to use Bluetooth on behalf of your terminal.

## Development

`swift test` needs no Bluetooth. The [plan](docs/plan.md) describes the design, and the
[spec issues](docs/spec-issues.md) what the specification leaves open and what a real hub does (firmware 2.0.00.0017).

LEGO® is a trademark of the LEGO Group, which does not sponsor, authorize or endorse this project.

# Implementation plan, Phase 1 (Move Hub)

Status: accepted 2026-12-18, including D1–D4. M0 and M1 are implemented; M2 is implemented and works on hardware (HW 1, 2026-12-19; results in `spec-issues.md`). M3 is implemented and works on hardware (HW 2, 2026-12-20); combined mode in BoostKit is still to do. M4 is implemented and works on hardware (HW 3, 2026-12-22). M5 is implemented and works on hardware (HW 4, 2026-12-24). M6 is implemented and works on hardware (HW 5, 2026-12-26), except that giving up after 60 s and restoring the stream of an external sensor have not been seen there; 0.1.0 is not tagged yet. IDs such as A6 or C1 refer to `spec-issues.md`.

## What shapes the order

1. **The spec left 22 questions only hardware can answer.** So the transport and `boostctl raw` come
   before most of the codec, and the first hardware session happens early.
2. **The spec has two complete example frames (C1).** Tests need other sources, labelled by how far we trust them.
3. **Feedback describes port state, not commands (A6).** `await motor.run(degrees:)` depends on a small state
   machine that deserves its own tests.

## Design

```
boostctl ──► BoostKit ──► LWPTransport ──► CoreBluetooth
                │              │
                └──► LWPCodec ◄┘
```

### LWPCodec
- `enum Message` with one payload struct per type, plus `.unknown(type:payload:)`. Both directions encode *and*
  decode, so `raw` logs and round-trip tests cover everything.
- `Message(decoding: Data) throws(LWPDecodingError)` and `message.encoded() -> Data`.
- Unknown enum values are kept (`.unknown(UInt8)`), never an error: the hub's firmware and the spec differ in age.
- Port values stay raw bytes in 0x45/0x46, because decoding them needs the port's current format. A separate pure
  function takes bytes plus `ValueFormat`.

### LWPTransport
- `actor HubConnection` running on the `DispatchSerialQueue` that CoreBluetooth calls back on, so delegate
  callbacks enter the actor without hops and in order.
- `protocol HubLink` (send, messages, connection state) is the seam that lets BoostKit be tested with a fake hub.
- `messages()` returns a new `AsyncStream<Message>` per caller, because a single stream cannot have several consumers.
- Writes use write-without-response and wait for `canSendWriteWithoutResponse`.
- Reconnect: exponential backoff to the same peripheral, with state changes visible to the layer above. An
  intentional disconnect or switch-off does not trigger it.

### BoostKit
- `HubSession` (internal actor): matches replies to requests (A12), timeouts, port table from Attached I/O.
- `PortCommandTracker` (pure struct): section 4.2 as a state machine; input is feedback, output is the fate of each command.
- Public API: `MoveHub`, `Motor`, `MotorPair`, `ColorDistanceSensor`, `TiltSensor`, `HubLED`, `VoltageSensor`, `CurrentSensor`.
- Mode *structure* is queried and cached by device type and revision, as in diagram 6.7.1. Mode *meaning* is
  looked up by mode name (C2).
- After a reconnect: enumerate again, restore subscriptions, fail commands that were running.
  **Motor commands are never repeated automatically.**

### boostctl
`scan`, `info`, `motor`, `led`, `sensor-stream`, `raw`, all with `--log <file>` writing a timestamped JSONL transcript
of every frame. In addition `decode <hex>`, which works offline.

## Test vectors

| Tier | Source | Trust |
|---|---|---|
| 1 `spec` | Bytes printed in the spec | Highest, but few |
| 2 `derived` | Built by hand from the spec's field tables, with the section cited | Shows we follow the table, not that the hub does |
| 3 `capture` | Frames recorded from your hub, with firmware version | Decides every A-item |
| 4 `thirdparty` | Frames from the reference projects' tests (all MIT) | Hints; replaced by tier 3 where possible |

In addition: round-trip tests for all messages, and truncated or random input must throw, never crash.

## Milestones

Each one ends with green tests. **HW** marks the sessions you run; I prepare the exact commands and turn the transcripts into fixtures.

### M0 – Scaffold
Package with four targets, Swift 6 language mode, Swift Testing, CI that builds and tests without hardware.

### M1 – Codec foundation
Header and length encoding, version numbers, Hub Properties, Hub Actions, Hub Alerts, Attached I/O, Generic Error, `.unknown`.
*Done when* both complete spec frames and all tier 2 vectors pass.

### M2 – Transport and `scan`, `raw`
Scan by service UUID and system type 0x40, connect, subscribe, send, stream, `--log`. No reconnect yet.
**HW 1 – Evidence:** startup burst, mode dump of every device by raw frames, properties, probes for newer commands, idle behaviour.
*Settles* A1, A3, A4, A8–A11, A16–A20, A22.

### M3 – Port information and input
0x21, 0x22, 0x41–0x48, value decoding, `HubSession`, `info` with complete mode tables.
**HW 2:** `info` against the HW 1 dump, fast mode switching, combined mode on tilt and motor, then on Color & Distance.
Combined mode is in the codec only; BoostKit gets it once HW 2 shows how the hub behaves.
*Settles* A2, A12–A15, A21, A23.

### M4 – Motors
0x81 with every sub-command, 0x82, 0x61 (codec only, A8), `PortCommandTracker`, `Motor`, `MotorPair`, `boostctl motor`.
`try await hub.motorA.run(degrees: 360, speed: 50, endState: .brake)` works here.
**HW 3:** every sub-command on A, B, AB and the external motor; buffering, interruption, a stalled motor.
Also the late start through sub-command 0x01 (A4) and the sub-commands that are new in 3.1.00 (A18, A24).
*Settles* A5–A7, A18, A24 and B10.

### M5 – Sensors and LED
Color & Distance, tilt (including presets), LED by number and RGB, voltage, current, button; `led` and `sensor-stream`.
A sensor has one mode at a time, so asking for another one ends the streams of the first with `SensorError.interrupted`.
**HW 4:** light, known colours and distances, all orientations, voltage against a multimeter.
*Settles* A31–A33, C2–C4 and C11.

### M6 – Reconnect and release
`ReconnectPolicy` in LWPTransport, `HubSession.restore`, `MoveHub.connectionStates`, `boostctl soak`.
Backoff, restored subscriptions, clear errors for interrupted commands, API documentation, README, 0.1.0.
**HW 5:** switch the hub off, go out of range, pull a sensor, all while motors and subscriptions are active. Then a 30-minute soak test.
*Settles* A34–A36 and C9.

M1 and M2 can overlap, since `raw` needs only the header. M3 to M5 depend on HW 1.

## Risks

| Risk | Mitigation |
|---|---|
| Command-line tools need Bluetooth permission on macOS. The prompt normally goes to the terminal app; some launch contexts get no prompt. | First check in HW 1. If needed, embed an Info.plist in the binary |
| Combined mode is broken for the Color & Distance Sensor (A15) | Not offered in BoostKit for that sensor; its single mode 8 already carries colour and distance |
| Your hub runs firmware 1.x with other port numbers (A9) | Ports are discovered, and the version is logged at connect |
| Captures contain the hub's MAC address and name | `--log` redacts both by default |

## Decisions

| # | Question | Decision |
|---|---|---|
| D1 | Minimum OS | macOS 15 and iOS 18, for modern concurrency primitives. iOS is built in CI but not tested on hardware |
| D2 | What cancelling the task of a running motor command does | Brakes the motor. Otherwise it keeps turning with nobody waiting for it |
| D3 | A stalled motor in `run(degrees:)` | Throws `MotorError.interrupted`, rather than returning as if the target had been reached |
| D4 | Default `maxPower` | 100 %, as in the reference projects; hardware test scripts use 50 % |
| D5 | A motor whose command was cut off by the loss of the connection | Braked after reconnecting, for the same reason as D2. HW 5: the hub stops motors itself on `disconnect()` (A34). Whether also when the signal is lost was not observed, so the brake stays as a precaution |

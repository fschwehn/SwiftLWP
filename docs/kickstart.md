We're building our own Swift implementation of the LEGO Wireless Protocol 3.0 (LWP),
initially for the LEGO BOOST Move Hub (set 17101). Goal: a clean, modern
Swift library plus a CLI tool for testing against real hardware.

Context:
- The official spec lives in docs/lwp/ (a clone of
  github.com/LEGO/lego-ble-wireless-protocol-docs). It is the source of truth.
  Where it's ambiguous, flag it explicitly instead of guessing.
- Use existing implementations only as secondary references: bricklife/BoostBLEKit
  (Swift), nathankellenicki/node-poweredup (JS), undera/pylgbst (Python).
- Service UUID 00001623-1212-EFDE-1623-785FEABCD123,
  characteristic 00001624-1212-EFDE-1623-785FEABCD123.

Architecture (Swift package, Swift 6, strict concurrency):
1. LWPCodec: pure encode/decode layer. Message types as enums/structs,
   Data <-> Message. No dependency on CoreBluetooth. Full test coverage
   using byte examples from the spec.
2. LWPTransport: actor wrapping CoreBluetooth for scan/connect/write, with
   incoming notifications exposed as AsyncStream<Message>. Reconnect handling.
3. BoostKit: high-level API (MoveHub, Motor, sensors) using async/await,
   e.g. try await hub.motorA.run(degrees: 360, speed: 50, endState: .brake).
4. boostctl: macOS CLI (swift-argument-parser) for hardware testing:
   scan, info, motor, led, sensor-stream, raw (send hex and log what comes back).

Phase 1 scope (Move Hub):
- Common header, Hub Properties, Hub Actions, Hub Alerts, Hub Attached I/O,
  Generic Error, Port Information / Port Mode Information (query dynamically;
  avoid hardcoded mode tables where possible), Port Input Format Setup
  (single + combined), Port Value, Port Output Command 0x81 including all
  motor sub-commands and Port Output Command Feedback, virtual port AB.
- Devices: internal tacho motors, external tacho motor, Color & Distance
  Sensor, internal tilt sensor, RGB LED, voltage/current.

Don't write any code yet. First read the spec, then produce:
- an implementation plan with ordering and milestones,
- a list of places where the spec is ambiguous or incomplete,
- a proposed CLAUDE.md (conventions, testing approach, and how we handle
  hardware tests, which only I can run).

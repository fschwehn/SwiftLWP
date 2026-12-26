# SwiftLWP

Swift implementation of the LEGO Wireless Protocol 3 (LWP), starting with the BOOST Move Hub (17101).
Plan and milestones: `docs/plan.md`. Open spec questions: `docs/spec-issues.md`.

## Sources of truth

1. `docs/lwp/`, the official spec. It is git-ignored; clone it with
   `git clone https://github.com/LEGO/lego-ble-wireless-protocol-docs docs/lwp`. We work against commit `309677c` (LWP 3.1.00).
2. Captures from real hardware in `Tests/Fixtures/captures/`. Where a capture contradicts the spec, follow the
   capture and record the difference in `docs/spec-issues.md`.
3. BoostBLEKit, node-poweredup, pylgbst: hints only. Never cite them as proof, and do not copy their code.

**Do not guess.** If the spec is unclear, add an entry to `docs/spec-issues.md` with the working assumption, cite its
ID in the code (`// SPEC-A3`), and say so in your summary.

The spec is HTML with tables nested inside table cells. Simple text conversion silently drops the inner ones, which
hold the motor command parameters. Check the HTML itself when a parameter list looks short.

## Architecture

| Target | Contents | May import |
|---|---|---|
| `LWPCodec` | Messages, encode and decode. Pure, no I/O | Foundation |
| `LWPTransport` | CoreBluetooth: scan, connect, send, streams, reconnect. Logic belongs in `HubConnection`, which is tested with a fake `BluetoothDriver` | LWPCodec, CoreBluetooth |
| `BoostKit` | `MoveHub`, `Motor`, sensors, request matching | LWPCodec, LWPTransport |
| `boostctl` | macOS CLI for hardware tests | all, ArgumentParser |

- CoreBluetooth types never appear in the public API of any target.
- BoostKit talks to `HubLink`, not to a concrete connection, so that tests can use a fake hub.

## Code conventions

- Swift 6 language mode. No `@unchecked Sendable`, `nonisolated(unsafe)` or `@preconcurrency` without a comment giving the reason.
- Value types for messages; actors for anything with a connection or mutable shared state.
- Decoding never crashes: no force unwraps, no unchecked subscripts on received bytes. `Data` slices do not start at
  index 0, so read through `ByteReader`.
- Unknown message types, properties, device types and enum values are preserved as `.unknown`, not rejected.
- Ports and modes are discovered at runtime. Hardcoding a mode number needs a comment with the reason.
- Every message type cites its spec section in its doc comment, e.g. `/// LWP 3.22, Port Input Format Setup (Single)`.
- Names follow the spec where it is clear, and Swift API guidelines otherwise.
- Never repeat a motor command automatically (reconnect, timeout, retry).
- Never send Go Into Boot Mode (0x10).

## Testing

- `swift build` and `swift test` must pass before work is called done. No test may need Bluetooth.
- Swift Testing (`@Test`, `#expect`), parameterised for byte vectors.
- Every byte vector names its source: `spec` (with section), `derived` (with section), `capture` (with file) or `thirdparty` (with project).
- Never invent a frame and label it `spec` or `capture`.
- Each message needs a known-bytes test, a round trip, and truncated input.
- Timing is tested with an injected clock, not with real sleeps.
- The thread sanitizer reports false races between actor jobs and callbacks on the same `DispatchSerialQueue`
  (`HubConnection`, `HubScanner`), because it does not see how Swift enqueues actor jobs. Reports of any other shape are real.

## Hardware tests

Only the user can run them. Claude must not run `boostctl` subcommands that use Bluetooth (`scan`, `info`,
`motor`, `led`, `sensor-stream`, `soak`, `raw`). `--help` and `decode` are fine.

1. Claude writes `docs/hardware/HW-<n>.md`: purpose, setup, firmware needed, and numbered steps. Each step has the exact
   command, what to watch for, and the issue IDs it settles.
2. The user runs it with `--log` and supplies the transcript and anything seen that the log cannot show.
3. Claude turns the frames into fixtures and tests, then updates the status in `docs/spec-issues.md`.

Rules:
- Until a transcript exists, describe behaviour as "untested on hardware". Passing unit tests do not change that.
- Steps that move motors state it first, use at most 50 % power, and have a limit in time or degrees. Assume the model
  is on a table: ask for the wheels to be off the ground.
- Any step that could change the hub permanently (e.g. its name) says so and includes how to undo it.
- Captures are committed with MAC address and hub name redacted.

## Git

- Work on branches, small commits, imperative subject lines. Commit or push only when asked.

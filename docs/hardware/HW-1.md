# HW-1: Evidence

**Done on 2026-12-19.** Results are in `docs/spec-issues.md`, "Results of HW-1".

**Purpose:** find out how the real hub behaves where the spec is unclear, before we build on assumptions.
Settles A1, A3, A4, A8–A11 and A16–A20 in `docs/spec-issues.md`, plus A22 if you do the optional step 7.

**Firmware:** any. Please do not update the hub first.

## Setup

- Move Hub with fresh batteries, lying on a table. **Wheels off the ground:** motor A turns in step 5.
- External motor on port **C**, Color & Distance Sensor on port **D**. If you only have one of them, leave the other
  port empty and tell me; the script then just records errors.
- No phone or tablet nearby that connects to the hub by itself.
- Run all commands in the project folder, in your usual terminal. macOS asks for Bluetooth permission the first time.

Each command waits for the hub: start it, then press the green button. If anything goes wrong, hold the green button
until the hub turns off. Log files are never overwritten, so delete or rename one before repeating a step.

## Steps

### 1. Is the hub visible?

    swift run boostctl scan

Expected: one line with `[Move Hub]`. If macOS does not ask for permission or the command crashes, stop here and send me
the output.

### 2. Startup (A9, A10, A16)

    swift run boostctl raw --script docs/hardware/hw1/1-startup.txt --log Tests/Fixtures/captures/hw1-1-startup.jsonl

Expected: "connected", then a burst of `hubAttachedIO` lines.

### 3. Properties (A1, A12, A19, A20)

    swift run boostctl raw --script docs/hardware/hw1/2-properties.txt --log Tests/Fixtures/captures/hw1-2-properties.jsonl

It asks you to press the green button **briefly** three times. A long press turns the hub off.

### 4. Modes (A1, A3, A16, A17)

    swift run boostctl raw --script docs/hardware/hw1/3-modes.txt --log Tests/Fixtures/captures/hw1-3-modes.jsonl

Takes about a minute. Nothing to do. **Many `genericError` lines are normal:** the hub does not know information types
0x07 and 0x08, and the script also asks for modes that do not exist. It is done when "disconnected" appears.

    swift run boostctl raw --script docs/hardware/hw1/3b-modes-rest.txt --log Tests/Fixtures/captures/hw1-3b-modes-rest.jsonl

Added during the session on 2026-12-19, when the first run was stopped at port 0x32. It covers the remaining ports and
port 0x46, which we had not expected.

### 5. Probes (A3, A4, A8, A18) – MOTOR A MOVES

    swift run boostctl raw --script docs/hardware/hw1/4-probes.txt --log Tests/Fixtures/captures/hw1-4-probes.jsonl

30 % power, one second at a time. Please watch and note:
- Does the motor run forward, then backward, then **forward a second time**? The last run uses the undocumented command.
- Is there a difference between the soft stop (float) and the hard one (brake)?

It then asks you to tilt the hub.

### 6. Idle connection (A11)

    swift run boostctl raw --no-greeting --listen 120 "# silent" --log Tests/Fixtures/captures/hw1-5-silent.jsonl
    swift run boostctl raw --listen 120 "# one message" --log Tests/Fixtures/captures/hw1-6-greeting.jsonl

Two minutes each; do not touch the hub. Does it stay on, and does the first run lose its connection earlier?

### 7. Optional: name with an umlaut (A22) – CHANGES THE HUB

This sets the hub's name to "Hüb" and then resets it. **The old name is lost.** This turned out to be true even for an
unchanged hub: ours was called "LEGO Move Hub" before and "Move Hub" after the reset. To get the old name back:

    swift run boostctl raw "12 00 01 01 01 4C 45 47 4F 20 4D 6F 76 65 20 48 75 62" "05 00 01 01 05"

The reply should end with `advertisingName("LEGO Move Hub")`.

    swift run boostctl raw --no-greeting --show-identity --script docs/hardware/hw1/5-name.txt --log Tests/Fixtures/captures/hw1-7-name.jsonl

`--show-identity` is needed here because names are hidden otherwise. This log contains no MAC address.

## Afterwards

Tell me that the files are there, and what you noticed in steps 5 and 6. MAC address and custom name are already
replaced in logs 1 to 6.

Not tested on purpose: the new actions Reboot and Reset (A19), because we do not know what Reset deletes.

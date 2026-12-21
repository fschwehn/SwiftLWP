# HW-3: Motors

**Purpose:** find out what every motor command does, and what feedback the hub sends when commands are buffered,
interrupted or blocked. Settles A5–A7, A18 (in part), A24, A28 and B10 in `docs/spec-issues.md`, and repeats A4.

**Firmware:** as in HW-1 (2.0.00.0017).

**MOTORS MOVE IN EVERY STEP**, at 50 % power at most. Every movement ends by itself or is stopped by the script. Nothing
is changed permanently.

If something goes wrong: hold the green button until the hub turns off. Do not rely on Ctrl-C, because we do not know yet
whether the motors stop when the connection is lost.

## Setup

- Hub on a table, **wheels off the ground**, nothing attached to motor A and B that could jam.
- A wheel on motor A that you can hold and that has a visible mark, so that you can see how far it turns.
- External motor on port **C**, also with a wheel or a beam.

Start each command, then press the green button. Logs are never overwritten, so delete or rename one before repeating a
step.

## Steps

### 1. Motor A, every command (A4, A6, B10)

    swift run boostctl raw --script docs/hardware/hw3/1-single.txt --log Tests/Fixtures/captures/hw3-1-single.jsonl

Please watch and note:
- Does the motor hold against your hand when asked?
- Is there a visible difference between the two long runs near the end (first with slow start and stop, then without)?
- Of the three short runs after that, does any start late?

### 2. Motors A and B together (A5, B16)

    swift run boostctl raw --script docs/hardware/hw3/2-pair.txt --log Tests/Fixtures/captures/hw3-2-pair.jsonl

When A turns forward and B backward by half as much: do they arrive at the same time?

### 3. Buffering and interruption (A6, A7, A28)

    swift run boostctl raw --script docs/hardware/hw3/3-buffer.txt --log Tests/Fixtures/captures/hw3-3-buffer.jsonl

One `genericError` is expected near the start. Please note what motor **B** does when A alone gets a new command ("A
interrupts AB"): does it stop or carry on?

### 4. Blocked motor (A6, A18) – THE MOTOR PUSHES AGAINST YOUR HAND

    swift run boostctl raw --script docs/hardware/hw3/4-stall.txt --log Tests/Fixtures/captures/hw3-4-stall.jsonl

At most 30 % power. **Hold the wheel, not a gear.** If you cannot hold it, let go; the movement is short. Please note each
time whether the motor gives up before you are asked to let go.

### 5. New commands (A18, A24)

    swift run boostctl raw --script docs/hardware/hw3/5-new.txt --log Tests/Fixtures/captures/hw3-5-new.jsonl

Three half turns: does the second one go the other way?

### 6. External motor

    swift run boostctl raw --script docs/hardware/hw3/6-external.txt --log Tests/Fixtures/captures/hw3-6-external.jsonl

### 7. `boostctl motor` (D2)

One turn forward, back to where it started, and both motors together:

    swift run boostctl motor a --degrees 360 --log Tests/Fixtures/captures/hw3-7a-degrees.jsonl
    swift run boostctl motor a --to 0 --log Tests/Fixtures/captures/hw3-7b-position.jsonl
    swift run boostctl motor ab --degrees 360 --speed -30 --log Tests/Fixtures/captures/hw3-7c-pair.jsonl

Do not turn the hub off between the first two. Does the second one go back by one turn, so has the hub kept its position
without a connection (C9)?

This one is meant to fail: it should brake after 2 seconds and report that the motor has not arrived in time.

    swift run boostctl motor a --degrees 3600 --give-up 2 --log Tests/Fixtures/captures/hw3-7d-cancelled.jsonl

## Afterwards

Tell me that the files are there, and what you noticed. MAC address and custom name are already replaced in the logs.

Not tested on purpose: SetSpeedPIDs and SetPositionPIDs (A18), because we do not know safe values (C7). BoostKit does not
offer them, nor InvertMotorDirection and StallEnableDisable, until this session has shown what they do.

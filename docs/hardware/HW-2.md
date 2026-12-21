# HW-2: Port information and input

**Purpose:** check `boostctl info`, and find out how the hub behaves when modes change or are combined.
Settles A2, A12–A15, A21 and A23 in `docs/spec-issues.md`.

**Firmware:** as in HW-1 (2.0.00.0017). **No motor runs in this session**, and nothing is changed permanently.

## Setup

- As in HW-1: external motor on port **C**, Color & Distance Sensor on port **D**, hub on a table.
- A **red** and a **blue** brick, a ruler, and a wheel or gear on motor A that you can turn by hand.

Start each command, then press the green button. Many steps wait for you to press Return. Logs are never overwritten, so
delete or rename one before repeating a step.

## Steps

### 1. Info

    swift run boostctl info --log Tests/Fixtures/captures/hw2-1-info.jsonl

Takes 15 to 20 seconds. Expected: versions and battery level, then a table for each of the ten ports. Does anything look
wrong or missing?

### 2. Fast switching (A12, A21)

    swift run boostctl raw --gap 0 --script docs/hardware/hw2/2-switching.txt --log Tests/Fixtures/captures/hw2-2-switching.jsonl

Two `genericError` lines are expected at the start.

### 3. Combined mode, tilt sensor (A2, A13, A14)

    swift run boostctl raw --script docs/hardware/hw2/3-combined-tilt.txt --log Tests/Fixtures/captures/hw2-3-combined-tilt.jsonl

Errors in the second half are possible: it tests an order that the hub may refuse.

### 4. Combined mode, motor A (A2, A13)

    swift run boostctl raw --script docs/hardware/hw2/4-combined-motor.txt --log Tests/Fixtures/captures/hw2-4-combined-motor.jsonl

The motor does not run. Turn it gently by hand when asked.

### 5. Color & Distance Sensor (A15)

    swift run boostctl raw --script docs/hardware/hw2/5-color-distance.txt --log Tests/Fixtures/captures/hw2-5-color-distance.jsonl

You are asked to hold bricks at six positions, and then at the same six again. Rough distances are enough.

### 6. Button (A23)

    swift run boostctl raw --script docs/hardware/hw2/6-button.txt --log Tests/Fixtures/captures/hw2-6-button.jsonl

**Do not hold the button longer than about a second**, or the hub turns off. That does no harm, but the step has to be
repeated.

## Afterwards

Tell me that the files are there, and whether anything in step 1 looked wrong. MAC address and custom name are already
replaced in the logs.

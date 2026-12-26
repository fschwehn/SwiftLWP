# HW-5: Losing the connection, and the soak test

**Done on 2026-12-26.** Results are in `docs/spec-issues.md`, logs in `Tests/Fixtures/captures/hw5-*.jsonl`. Step 4 went
differently: the hub was switched on again twice, in time to reconnect, and was then switched off, so giving up after a minute was not seen. The Color &
Distance Sensor was plugged in only for steps 5 and 6.

**Purpose:** find out what the hub does when the connection ends, and whether SwiftLWP restores it. Settles A34–A36 and
C9 in `docs/spec-issues.md`.

**Firmware:** as in HW-1 (2.0.00.0017).

**Motor A moves in steps 1 and 3 to 6**, at up to 50 % power and for at most 5 seconds at a time. **Wheels off the
ground**, for example with the hub on a box. Nothing changes the hub permanently.

## Setup

- Fresh or fully charged batteries, because step 6 takes 30 minutes.
- Color & Distance Sensor on port **C** or **D**.
- Room to carry the hub out of range: another floor, or about 30 m with walls in between.

Start each command, then press the green button. Logs are never overwritten, so delete or rename one before repeating a
step. Please write down what the steps ask for; most of it cannot be seen in the logs.

## Steps

### 1. A motor without a connection (A34): MOTOR A MOVES

    swift run boostctl raw --script docs/hardware/hw5/1-motor.txt --listen 1 --log Tests/Fixtures/captures/hw5-1-motor.jsonl

After Return the motor turns for 5 seconds, but the connection ends after 1.

**Note:** Does the motor stop after about 1 second or after 5? Does the light flash afterwards, and how many seconds
until the hub turns itself off?

### 2. What the hub remembers (C9)

    swift run boostctl raw --script docs/hardware/hw5/2-formats.txt --log Tests/Fixtures/captures/hw5-2a-formats.jsonl

Do **not** turn the hub off in between. If it does not connect by itself, press the green button briefly.

    swift run boostctl raw --script docs/hardware/hw5/2-listen.txt --log Tests/Fixtures/captures/hw5-2b-listen.jsonl

### 3. Out of range (A35, A36): MOTOR A MOVES

    swift run boostctl soak --minutes 6 --motor a --rest 1 --log Tests/Fixtures/captures/hw5-3-range.jsonl

Let it run for half a minute. Then carry the hub away until the screen says `reconnecting`, wait 10 seconds, and come
back. When it says `connected`, tilt the hub and press the button briefly. Do this twice.

**Note:** Did `connected` appear without pressing the button? Did the motor stop while the hub was away, and did the
light flash?

### 4. Away for good (A35): MOTOR A MOVES

    swift run boostctl soak --minutes 6 --motor a --rest 1 --log Tests/Fixtures/captures/hw5-4-gone.jsonl

As in step 3, but **take a battery out** instead of walking away. After about a minute the command should end with an
error of its own accord. Put the battery back afterwards.

### 5. Unplugging, and switching off (A36): MOTOR A MOVES

    swift run boostctl soak --minutes 6 --motor a --rest 1 --log Tests/Fixtures/captures/hw5-5-off.jsonl

1. After half a minute, unplug the Color & Distance Sensor. `color: nothingAttached` should appear once; the rest goes on.
2. After 10 seconds, plug it in again.
3. After 10 more seconds, hold the green button until the hub turns off. The command should end at once, without trying
   to reconnect.

### 6. Soak test: MOTOR A MOVES

    swift run boostctl soak --minutes 30 --motor a --rest 10 --log Tests/Fixtures/captures/hw5-6-soak.jsonl

Leave the hub close to the computer and keep the computer awake. The motor turns for 2 seconds, then rests for 10. A
summary appears every minute.

**Expected:** no lost connection and no line with FAILED.

## Afterwards

Tell me that the files are there, and what you noted in steps 1, 3 and 5. The MAC address and any custom name are
already replaced in the logs.

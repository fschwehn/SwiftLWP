# HW-4: Light and sensors

**Done on 2026-12-23 and 24, except step 5**, which has to be repeated: its first version addressed port D, but the sensor
was on port C. Results are in `docs/spec-issues.md`, logs in `Tests/Fixtures/captures/hw4-*.jsonl`.

**Purpose:** find out how the light and the tilt settings have to be addressed, and what the numbers of the sensors
mean. Settles A31–A33, C2–C4 and C11 in `docs/spec-issues.md`, and tries out `led` and `sensor-stream`.

**Firmware:** as in HW-1 (2.0.00.0017).

**A motor moves only in step 6**, which says so again. Steps 3 and 4 change settings of the tilt sensor that the hub
might keep when it is off; each step says how they are undone.

## Setup

- Hub on a table. Color & Distance Sensor on port **C** (step 5 addresses this port), motors as they are.
- Bricks in white and as many of these as you have: black, blue, green, yellow, red, orange. A ruler.
- For step 6, if you have one: a multimeter on the battery contacts. **Do not bridge the contacts with the probes.** The
  step works without it.

Start each command, then press the green button. **READY?** waits for Return, **QUESTION** for a few words, which are
saved in the log. "Not sure" is a fine answer. Logs are never overwritten, so delete or rename one before repeating a step.

## Steps

### 1. Light (A31, C3)

    swift run boostctl raw --script docs/hardware/hw4/1-led.txt --log Tests/Fixtures/captures/hw4-1-led.jsonl

You are asked about the light around the green button after every change. Say what you see, not what is expected.

### 2. Sides of the hub (A32)

    swift run boostctl raw --script docs/hardware/hw4/2-tilt.txt --log Tests/Fixtures/captures/hw4-2-tilt.jsonl

Turn the hub first, hold it still, then answer and keep holding it for two seconds. The order of the sides does not
matter, because you say which one it is.

### 3. Bumps and normal orientation (A33): CHANGES A SETTING

    swift run boostctl raw --script docs/hardware/hw4/3-tilt-settings.txt --log Tests/Fixtures/captures/hw4-3-tilt-settings.jsonl

The script changes which side counts as the bottom, and sets it back to 0, the default, at the end. If it is interrupted,
undo it with:

    swift run boostctl raw "0A 00 41 3A 05 01 00 00 00 00" "08 00 81 3A 11 51 05 00"

### 4. Sensitivity to bumps (A33): CHANGES A SETTING

First read the present setting and **write it down**. It is the last two bytes, XX YY, of the line `06 00 45 3A XX YY`:

    swift run boostctl raw "0A 00 41 3A 06 01 00 00 00 01" "05 00 21 3A 00" --log Tests/Fixtures/captures/hw4-4a-before.jsonl

If there is no such line, stop here and skip the rest of step 4: the setting could not be restored.

    swift run boostctl raw --script docs/hardware/hw4/4-impact-settings.txt --log Tests/Fixtures/captures/hw4-4b-impact-settings.jsonl

Turn the hub off (hold the green button), then see whether it has kept the new setting (`78 0A`):

    swift run boostctl raw "0A 00 41 3A 06 01 00 00 00 01" "05 00 21 3A 00" --log Tests/Fixtures/captures/hw4-4c-after.jsonl

**Undo it** if it did, with your two bytes in place of XX YY:

    swift run boostctl raw "0A 00 41 3A 06 01 00 00 00 01" "09 00 81 3A 11 51 06 XX YY" "05 00 21 3A 00" --log Tests/Fixtures/captures/hw4-4d-restored.jsonl

### 5. Color & Distance Sensor (C2, C3)

    swift run boostctl raw --script docs/hardware/hw4/5-color-distance.txt --log Tests/Fixtures/captures/hw4-5b-color-distance.jsonl

Eight distances with a white brick, then up to seven colours. Measure from the front of the sensor.

### 6. Voltage and current (C4, C11): MOTOR A MOVES

    swift run boostctl raw --script docs/hardware/hw4/6-power.txt --log Tests/Fixtures/captures/hw4-6-power.jsonl

Four times for 3 seconds, at up to 50 % power, after a prompt. **Wheels off the ground.**

### 7. `boostctl led` and `boostctl sensor-stream`

    swift run boostctl led red green blue 255,128,0 black --log Tests/Fixtures/captures/hw4-7a-led.jsonl

Do the colours match the names on the screen? The fourth should be orange, and the last one off.

    swift run boostctl sensor-stream color --log Tests/Fixtures/captures/hw4-7b-color.jsonl
    swift run boostctl sensor-stream angle --log Tests/Fixtures/captures/hw4-7c-angle.jsonl
    swift run boostctl sensor-stream direction --log Tests/Fixtures/captures/hw4-7d-direction.jsonl
    swift run boostctl sensor-stream button --log Tests/Fixtures/captures/hw4-7e-button.jsonl
    swift run boostctl sensor-stream voltage --seconds 5 --log Tests/Fixtures/captures/hw4-7f-voltage.jsonl

Each runs for 20 seconds, the last one for 5. Move a brick or the hub meanwhile; press the button only briefly, or the
hub turns off. Do the values follow without a noticeable delay?

## Afterwards

Tell me that the files are there, and what you noticed in step 7. MAC address and custom name are already replaced in the
logs.

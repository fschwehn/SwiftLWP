# LWP spec: ambiguities, contradictions and gaps

Checked against `docs/lwp` at commit `309677c` (LWP 3.1.00, 2026-12-08), sections as numbered there.
The previous public revision (`59bb5db`, 2019) was compared where the Move Hub's firmware may follow it.

References consulted (secondary, never authoritative): BoostBLEKit `5140015`, node-poweredup `589eebe`,
pylgbst `482923d`. "Refs" below says what they do, which is evidence, not proof.

**Status:** `open` = needs hardware evidence · `decided` = spec is contradictory but one reading is clearly
right · `confirmed` = settled by a capture (link it). Code that relies on an entry cites its ID, e.g. `// SPEC-A3`.

## A. Needs hardware evidence

| ID | Where | Problem | Refs | Working assumption | How we settle it |
|---|---|---|---|---|---|
| A1 | whole spec | Byte order of multi-byte fields is never stated in general. Only version numbers (little), MAC (big) and capability bits (big) are specified. | Little-endian throughout, except A2 | Little-endian | Attached I/O type, 0x43 mode masks, 0x47 delta |
| A2 | 3.27.1 | Byte order of the 16-bit mode/dataset pointer in Port Value (Combined) 0x46. | pylgbst reads it **big**-endian, but the same field in 0x48 little-endian | Big for 0x46, little for 0x48 | Combined setup with 2–3 entries on tilt sensor or motor |
| A3 | 3.26.2 | Value Format gives 8/16/32-bit/float but **not signedness**. | Hardcoded per device | Signed if the mode's RAW minimum is negative, otherwise unsigned | Mode dump of every device, then motor position and tilt with negative values |
| A4 | 3.32.1 | StartPower(Power) has sub-command "N/A", encoded as WriteDirectModeData mode 0. | BoostBLEKit: 0x51 mode 0. pylgbst: sub-command 0x01, which the spec does not document | 0x51 mode 0 | Send both, compare |
| A5 | 3.32.2 | StartPower(P1, P2) has sub-command 0x02 **and** says "Encoded through WriteDirectModeData". | pylgbst: plain 0x02 | Plain 0x02 | Send on AB |
| A6 | 3.38, 4 | Feedback reports a port's buffer state, not a command. Nothing says what is sent when a motor stalls before reaching its target, or whether StartSpeed (endless) "completes" at once. | pylgbst treats a bare "discarded" on the only running command as a stall | Discarded with nothing taking over = failed, not completed | Block a motor by hand during 0x0B; also 0x07 alone |
| A7 | 4.1 | Effect of commands on A or B while AB runs, and vice versa: described only as "Interrupt". One 0x82 frame can carry several ports. | pylgbst has the frame `07 00 82 10 0C 00 01` (AB discarded and idle, A in progress) | As in that frame | Overlap AB and A |
| A8 | 3.7, 3.30 | Virtual Port Setup: the spec itself says current firmware announces AB implicitly and returns an **error** to 0x61. | AB is port 0x10 from the start; pylgbst says the Move Hub rejects 0x61 | Never send 0x61 on a Move Hub; use the announced virtual port | Send 0x61 once, record the error |
| A9 | 3.7.2 | Port numbers of AB and internal sensors are not listed. 0x10 lies in the "Hub connector" range; diagram 6.7.3 uses 100. | 0x00–0x03, 0x10, 0x32, 0x3A, 0x3B, 0x3C. Firmware 1.x used 0x37–0x39 for A, B, AB and 0x01/0x02 for C, D | Discover from 0x04; do not hardcode | Startup capture |
| A10 | 3.7, 6.6.2 | No end marker for the initial burst of Attached I/O messages, so "ready" is undefined. | pylgbst waits for a fixed set of ports, 10 s limit | Ready when A, B, AB, LED, tilt, current and voltage have been announced, with a timeout | Startup capture with timestamps |
| A11 | – | Nothing on idle behaviour or connection timeouts. | pylgbst: the hub drops a fresh connection unless something is written | Always send a property request right after subscribing | Connect and stay silent; connect and write once |
| A12 | 3.8 | Generic Error carries only the command type: no port, no sub-command. When ACK (0x01) is sent is not stated. | pylgbst assigns it to the oldest unanswered command of that type | Same, and serialise requests of one type | Provoke errors with two requests outstanding |
| A13 | 3.23 | Which reply each 0x42 sub-command triggers. Text: 0x48. Diagram 6.7.2: 0x48 after Set Mode/DataSet, none after lock. 3.29.1: 0x48 with pointer 0 after reset. | pylgbst: lock and reset → 0x47, set → nothing, unlock → 0x48 | pylgbst's version | Full combined setup capture |
| A14 | 3.23.1 | Whether modes must follow the combination's order, and what happens if they do not. | pylgbst: the hub rejects other orders | Send ascending modes | Try both |
| A15 | 3.23, 3.27 | Combined mode on the Color & Distance Sensor. | pylgbst: Move Hub firmware sends **garbled** values here; only colour is right | Codec supports it; BoostKit does not offer it for this sensor until proven | Combined colour + distance at known distances |
| A16 | 3.1 | Are messages ever split over several notifications? A 0x43 with 8 combinations is 21 bytes, a 0x42 with 16 entries 22, while the default ATT payload is 20. | node-poweredup reassembles; pylgbst asserts one frame per notification | One frame per notification; reassemble by length if short, and log it | Log the negotiated write length and all sizes |
| A17 | 3.25.1 | NAME and SYMBOL are "NOT ASCIIZ", yet the stated sizes (17 and 11 bytes) are fixed maxima, implying padding. | pylgbst cuts at the first NUL | Strip from the first NUL, tolerate none | Mode dump |
| A18 | 3.32.15, 3.37 | InvertMotorDirection 0x15, SetSpeedPIDs 0x52, SetPositionPIDs 0x53 and StallEnableDisable 0x54 are new in 3.1.00. Move Hub support is unknown. | None implement them | Codec yes; BoostKit hides them until confirmed | Send harmless values (e.g. direction 0), look for error 0x05/0x06 |
| A19 | 3.5.2, 3.6.2 | Same for actions Reboot 0x07 and Reset 0x08, upstream 0x34/0x35, alerts 0x05–0x07 and properties 0x10–0x19. | pylgbst has none of them | Codec yes; API no | Request each property, expect errors |
| A20 | 3.4.4 | Does Enable Updates send the current value immediately? | pylgbst: yes for the button, and it discards that first value | Treat the first update as state, not as an event | Enable button updates, do not press |
| A21 | 3.28, 3.22 | Values sent before a mode change takes effect look like values of the new mode: 0x45 has no mode field. | node-poweredup guesses from message length | Interpret values with the mode of the last 0x47 | Switch modes quickly under load |
| A22 | 3.4.5 | Character encoding and padding of the advertising name are not stated. MAX_NAME_SIZE is 14 "chars". | node-poweredup allows 14 ASCII characters | UTF-8, limit counted in bytes. When decoding, stop at the first NUL and replace invalid bytes | Read the name; set one with an umlaut, then restore it |
| A23 | 3.4.5 | The button is TRUE/FALSE (0x01/0x00), but the hub also sends **0x02**, up to 32 ms after each 0x01 (HW-1). Meaning unknown. | Not checked for this value | Everything except 0x00 means held down; decodes as `.unknown(2)` | Hold the button for a second, compare the timing |
| A24 | 3.33 | The hub answered SetSpeedPIDs (0x52) and SetPositionPIDs (0x53) **without any parameters** with feedback 0x0A, the same as for valid commands (HW-1). Feedback therefore does not prove that a sub-command is supported. | – | Judge support by what the motor does, never by feedback alone | Send a sub-command that does not exist (e.g. 0x7F) and compare; then test each new one by its effect |
| A25 | 3.7.4 | The hub announces port **0x46** with type **0x0042**, which is not in the spec. Modes `TRIGGER`, `CANVAS`, `VAR`, neither input nor output (HW-1). Purpose unknown. | Not known to them | Report as `.unknown(0x42)`, never write to it | Not needed for Phase 1 |
| A26 | 3.26 | One Port Value (Single) message may carry several ports, but the sizes needed to split it depend on their modes. | Not checked for this | Treat everything after the port ID as the value of that port; a wrong size then fails when reading it | Never seen in HW-1. Look for it whenever several ports report at once |
| A27 | 3.20, 3.27 | A value request (0x21, type 0x00) in combined mode was answered with a complete 0x46 eight times, but once not at all within 160 ms, until a reset was sent (HW-2, motor A). | – | In combined mode, never wait for a reply to a value request; rely on notifications | Send several value requests in combined mode with 1 s between them, with and without changes in between |
| A28 | 3.38.1, 4.2 | Feedback is a bit field, but the tables cover only some combinations. Not covered, for example: idle alone, or in progress together with completed while only one command is known. | Not checked for this | Take the bits literally and never report a command as completed without the completed bit (`PortCommandTracker`) | Look for unlisted combinations in all of HW-3 |
| A29 | 3.32.3, 4.1 | What SetAccTime does while a movement is running is not described. | Not checked for this | Send it buffered (0x01), never immediately | Send both ways during a movement |
| A30 | 4.1 | "Not allowed": a command for the buffer while the buffer is full. What the hub does is not stated. | Not checked for this | BoostKit never sends one and throws `MotorError.bufferFull` | Send three in a row |
| A31 | 6.1, 3.32.21 | Whether the light has to be in the mode of a colour command. Note [M] says so for RGB, but the command names the mode itself. Also unknown: whether a port that is only an output confirms 0x41, and whether lights and tilt sensor send feedback at all. | node-poweredup and pylgbst select the mode first | Select the mode with 0x41, wait for 0x47, write, wait for feedback | HW-4 step 1: colours with and without the mode |
| A32 | 3.32.17 | What the tilt modes report. The spec lists sides only for the setting (0 bottom … 5 top). Seen in mode TILT: 0, 3, 5, 7, 9 (`hw2-2`): 3 = y positive, 5 = x negative, 7 = x positive, 9 = y negative. | pylgbst calls them horizontal, down, left, right, up. For ORINT it has two contradicting lists | Names of pylgbst for TILT, the spec's list for ORINT | HW-4 step 2: all sides of the hub |
| A33 | 6.1, 3.32.16–18 | "Set the Tilt into … mode and change the value" can mean that the command switches the mode by itself. Unknown as well: whether the settings survive switching the hub off, and the hub's default for impacts. | Not checked for this | Select the mode first, as in A31; this ends the streams of other modes, so nothing is misread either way | HW-4 steps 3 and 4 |
| A34 | – | What a motor does when the connection ends during a movement. | Not checked for this | It may go on, so BoostKit brakes it after reconnecting (D5 in `plan.md`) | HW-5 step 1: disconnect after 1 s of a 5 s movement |
| A35 | – | Whether and for how long the hub advertises itself after losing the connection. | Not checked for this | Long enough to try for 60 s, with pauses of 0.5 to 8 s | HW-5 steps 1, 3 and 4 |
| A36 | 3.5.2 | Whether the hub announces every intended end with 0x30 or 0x31. Seen only when it switched itself off (`hw1-5`), not with the button. | Not checked for this | After 0x30, 0x31 or 0x32 never reconnect; without one of them always | HW-5 step 5: hold the button |
| A37 | – | Whether every request is answered as long as the connection holds. | Not checked for this | No, so every request has a timeout | Seen in HW-5 with a weak signal |

### Results of HW-1

2026-12-19, firmware 2.0.00.0017, hardware 0.4.00.0000, LWP version 3.00, radio 7.2c. Files are in
`Tests/Fixtures/captures/`. Entries not listed here are still open.

| ID | Status | Evidence |
|---|---|---|
| A1 | confirmed | Little-endian in type IDs, mode masks, float ranges, the 0x47 delta and 32-bit positions (`hw1-3`, `hw1-4`) |
| A3 | confirmed | Motor position (RAW minimum −360) counts −1, 4, 9 …: signed. Tilt (minimum −90) passes through 0 with FE, FA, F5: signed (`hw1-4`) |
| A4 | confirmed, one oddity | 0x51 mode 0 works, and so does the undocumented 0x01. We use 0x51. The only start through 0x01 came 0.93 s late; all other motor commands were answered within 62 ms. Cause unknown, repeat in HW 3 (`hw1-4`) |
| A8 | confirmed | 0x61 → error 0x05, command not recognized (`hw1-4`) |
| A9 | confirmed | 0x00–0x03, 0x10, 0x32, 0x3A, 0x3B, 0x3C, plus 0x46 (A25) (`hw1-1`) |
| A10 | confirmed, better rule | All ten ports within 0.1 s of connecting. In all six sessions with a greeting, its reply came **after** the last port. So "ready" = reply to the greeting, with a timeout. Not tested: devices plugged in right before or after connecting |
| A11 | confirmed | Silent: after 9 s the hub announced switch-off, disconnected and turned off (`hw1-5`). After one message it stayed for the full 128 s (`hw1-6`) |
| A12 | open | Error 0x05 for unknown types and information, 0x06 for ports or modes that do not exist. Assignment with two requests outstanding is still untested (`hw1-2`) |
| A16 | open for long messages | One frame per notification throughout, but none was longer than 20 bytes, which is also the write limit |
| A17 | confirmed | NAME is always padded with NUL to 11 bytes, SYMBOL to 4 (`hw1-3`, `hw1-3b`) |
| A18 | open | 0x15, 0x52, 0x53 and 0x54 were all answered with 0x0A, which proves nothing because of A24 (`hw1-4`) |
| A19 | confirmed, except actions | Properties 0x01–0x0E and alerts 0x01–0x04 work. Properties 0x0F–0x19, alerts 0x05–0x07 and mode information 0x07 and 0x08 → error 0x05. Reboot and Reset were not tried. RSSI read once as 0 (`hw1-2`, `hw1-3`) |
| A20 | confirmed | Enabling button updates sends the current state at once (`hw1-2`) |
| A22 | confirmed, except the limit | UTF-8 comes back unchanged and without padding. **Reset gives "Move Hub", although this hub was called "LEGO Move Hub" before** (`hw1-7`) |
| C4 | partly | The voltage sensor states 0…3893 raw = 0…9600 mV, so full scale is 9.6 V (`hw1-3b`) |
| C5 | partly | MAPPING: input byte first. Output-only modes such as POWER and the LED fill only the second byte (`hw1-3`) |

### Results of HW-2

2026-12-20, same hub and firmware as HW-1. `boostctl info` sent 292 requests in 17.5 s, got no error, and showed all
ten ports; nothing looked wrong or missing (`hw2-1`). Replaying that exchange gives the same descriptions as the HW-1
mode dump (`HubSessionTests`).

| ID | Status | Evidence |
|---|---|---|
| A2 | confirmed | The pointer in 0x46 is big-endian: `00 06`, `00 02` and `00 04` with three data sets. In 0x48 it is little-endian: `07 00` (`hw2-3`, `hw2-4`) |
| A12 | confirmed | With two requests of the same type outstanding, error and reply came in the order of the requests, either way round (`hw2-2`). So the oldest unanswered request of that type is the right match. `HubSession` still sends one request at a time |
| A13 | confirmed, pylgbst's version | Lock → 0x47 with the current single mode. Each 0x41 → 0x47. Set Mode/DataSets → nothing. Unlock → 0x48 with control byte and pointers. Reset → 0x47 for mode 0, notifications off, not 0x48 with pointer 0 as 3.29.1 says. Once, one more 0x45 of mode 0 followed a reset (`hw2-3`, `hw2-4`, `hw2-5`) |
| A14 | confirmed | The hub accepts the modes and data sets in any order; the bit pointers follow the order of `setModeDataSets`. Each data set is reported when it changes, alone or with others that changed at the same time. With multi-update, data set 0 never arrived without all the others, as 3.23 says. So the order only decides which data set is the master (`hw2-3`, `hw2-4`) |
| A15 | confirmed, broken | COLOR + PROX in combined mode: the second byte is always the colour XOR 0x3F (`FF C0`, `09 36`, `00 3F`, `05 3A`, `03 3C`), so it carries no distance. Mode 8 alone delivers colour and distance together (`hw2-5`) |
| A16 | open for long messages | Still no frame over 20 bytes (`hw2-1` to `hw2-6`) |
| A21 | confirmed | Values before a 0x47 belong to the old mode, values after it to the new one: `06 00 45 3A 03 0B` (ANGLE) arrived after the request for TILT but before its 0x47. Eight setups without a pause got eight 0x47 in order and no stray values. After a 0x47 the hub usually sends the current value at once (`hw2-2`) |
| A23 | confirmed, meaning unknown | 0x02 follows each 0x01 within 2 ms, both for a 0.15 s press and a 1.56 s press. Releasing sends 0x00 only. So it does not signal a long press (`hw2-6`) |
| A26 | open | Not seen in HW-2 either |
| C2, C3 | partly | Mode 8 (SPEC 1) of the Color & Distance Sensor: colour (0xFF = none), distance (10 = nothing in range, 0 = closest), always 0xFF, and a fourth value whose meaning is unknown; it differs between notifications and replies to value requests. A red brick at 2 cm reads as 9; blue read as 0, 3 or 5 (`hw2-5`) |

### Results of HW-3

2026-12-22, same hub and firmware as HW-1. `PortCommandReplayTests` follows every command of these sessions. The hub
answered commands within 34 to 92 ms and sent no error.

| ID | Status | Evidence |
|---|---|---|
| A4 | confirmed | Three starts through 0x01 were answered within 63 ms, none late. The delay seen in HW-1 did not come back; its cause remains unknown (`hw3-1`) |
| A5 | confirmed | Plain 0x02 drives both motors, each with its own power (`hw3-2`) |
| A6 | confirmed | **Stall:** "discarded, idle" (0x0C) 1.3 to 1.6 s after the start, for movements by degrees and by time, and on the external motor. The motor then stops pushing. **Endless:** StartPower and StartSpeed complete at once (0x0A). When blocked, StartSpeed keeps pushing and nothing is reported. A buffered command after one of them starts immediately (`hw3-3`, `hw3-4`, `hw3-6`) |
| A7 | confirmed | A during AB: `07 00 82 10 0C 00 01`, and **B stops**. AB during A: `07 00 82 00 0C 10 01`. A and B on their own do not affect each other (`hw3-3`) |
| A18 | confirmed for 0x15 and 0x54, open for the PIDs | **No effect.** After InvertMotorDirection the motor turned the same way as before. After StallEnableDisable 0 a blocked motor gave up after 1.35 s, as with stall detection on. BoostKit does not offer them (`hw3-4`, `hw3-5`) |
| A24 | confirmed | The sub-command 0x7F, which does not exist, also gets 0x0A. Nothing moves (`hw3-5`) |
| A28 | confirmed as far as seen | Only combinations from the tables occurred: 0x01, 0x03, 0x05, 0x0A, 0x0C, 0x0E, 0x10 |
| A29 | confirmed | **Immediately:** the hub reports the movement as discarded (0x0E), but the motor carries on to its target, and the end is never reported. **Buffered:** 0x10, then one 0x0A for both at the end of the movement (`hw3-3`) |
| A30 | confirmed | The third command is dropped **without feedback or error**; the other two are unaffected (`hw3-3`) |
| B10 | confirmed | Absolute: from 90, a target of 180 ended at 183 (`hw3-1`) |
| B16 | **spec is wrong** | PresetEncoder(100, 200) set the virtual encoder too, to the average, 150. PresetEncoder(500) on AB set all three (`hw3-2`) |
| C6 | partly | Profile 0 works: with 2 s for each, a 3 s run at speed 50 covered 1811 degrees instead of 2425 (`hw3-1`) |
| C9 | partly | The encoder position survives a disconnect: after a turn of 360 and a new connection, going to 0 took as long as the turn (0.84 s). The position itself was not logged (`hw3-7a`, `hw3-7b`). Still unknown: whether running motors stop when the connection is lost |

Also seen: without bit 0 of the execution byte the hub sends no feedback at all (`hw3-1`). Commands for single motors
work on AB and drive both (`hw3-2`). The position of AB is the average of A and B, and 3.36 is right about the split:
360 degrees at speeds 40 and 20 turned A by 485 and B by 243 (`hw3-2`). Cancelling a `boostctl motor` command braked the
motor as decided in D2 (`hw3-7d`).

### Results of HW-4

2026-12-23 and 24, same hub and firmware as HW-1. Commands were answered within 90 ms.

| ID | Status | Evidence |
|---|---|---|
| A31 | confirmed | RGB sent in mode 0 is not shown, but remembered: it appeared when mode 1 was selected. The same with a colour number sent in mode 1. The output-only port confirms 0x41 with 0x47, and every colour command gets 0x0A (`hw4-1`, `hw4-7a`) |
| A32 | confirmed | ORINT uses the spec's numbers. The "front" is the end with motors A and B, "left" is motor A's side, "right" motor B's. TILT: 9 = front lower, 3 = back, 5 = left, 7 = right; still 0 at 16 degrees, 5 at 26 degrees. **Resting on the left side (x = −90) or on its top, the hub reports TILT 0**, although it reports 7, 9 and 3 for the other three (`hw4-2`) |
| A33 | confirmed, except the rest of the orientations | TiltImpactPreset works in mode 0 and does not change the mode. Orientation 6 makes ANGLE and TILT relative to the current position, but not ORINT; 0 undoes it. The impact settings start at threshold 127, holdoff 20 (200 ms), and are back at these values after the hub was off. Gentle taps were counted at threshold 5, none at 120. Orientations 1 to 5 were not tried, nor whether the orientation survives switching off (`hw4-3`, `hw4-4a` to `hw4-4d`) |
| A23 | confirmed again | 0x02 follows each 0x01, in all presses (`hw4-7e`) |
| C2 | confirmed for mode 8 | **Distance** of a white brick held by hand: touching 2, 1 cm 1, 2 cm 0, 3 cm 1, 5 cm 2, 8 cm 4, 12 cm 6, 20 cm 8, nothing 10. A black brick at 1 cm reads 5, so it depends on the brightness. **Fourth value** = reflected light: replies to requests carry percent (78, 84, 10, 13, 79, 6 where mode REFLT gave 83, 80, 10, 13, 77, 6), notifications about a tenth of that. So it is not a fraction of the distance, as node-poweredup uses it. The first value after switching to mode 8 can be wrong: distance 0, and 30 ms later 10 (`hw4-5c`, `hw4-7b`) |
| C3 | confirmed for this set of bricks | The sensor, at about 1 cm: white 10, green **5**, yellow 7, black 0, blue 3, red 9, orange **9**. A white brick gives 7 at 2 cm and 0 at 3 to 5 cm. BoostKit reports 5 as green (`hw4-5c`). The light shows, as described by the user: 0 off, 1 pink, 2 more saturated pink, 3 blue, 4 cyan, 5 and 6 light green, 7 yellow, 8 orange, 9 red, 10 white or pale cyan, 11 off. The names of the reference projects stay (`hw4-1`) |
| C4 | open | Plausible, 3040 raw = 7.5 V, but not compared with a multimeter (`hw4-6`) |
| C11 | confirmed | S follows changes at once, with peaks (current up to 509 raw at the start of the motor, 98 messages). L is smoothed (at most 260, 39 messages). At rest they agree (`hw4-6`) |

### Results of HW-5

2026-12-26, same hub and firmware as HW-1. Four losses out of range (`hw5-3`), two by taking the batteries out (`hw5-4`), and 30 minutes
without a loss (`hw5-6`). The Color & Distance Sensor was not plugged in for steps 1 to 4, so restoring the stream of an
external sensor is untested on hardware.

| ID | Status | Evidence |
|---|---|---|
| A34 | confirmed for `disconnect()` | The motor stopped when the connection ended, 1 s into a movement of 5 s (seen by the user, `hw5-1`). What it does when the signal is lost was not observed, so BoostKit still brakes after reconnecting; the hub answered with 0x0A, so nothing was running by then (`hw5-3`, `hw5-4`) |
| A35 | confirmed | The hub stays on for about 10 s without a connection, then turns itself off (seen by the user). Back in range within that time it was found without pressing the button; later, pressing the button was enough. The system reports a loss 0.7 to 1.2 s after the last message. Not seen: SwiftLWP giving up after 60 s (`hw5-3`, `hw5-4`) |
| A36 | confirmed for the button | Holding it for 7.9 s: 0x30, 0.33 s later 0x31, 0.5 s later the end of the connection. Commands are still executed after 0x30. SwiftLWP did not reconnect (`hw5-4`, `hw5-5`) |
| A37 | new | With a weak signal, answers took up to 1.4 s. One value request and one colour command got none within 2 s, although later commands on the same connection were answered. So a timeout does not mean that the link is gone (`hw5-3` at 129.2 s and 144.9 s) |
| C9 | confirmed | **Input formats are not kept**, even if the hub stays on: after the losses in step 3 the tilt sensor sent nothing until it was set up again. Step 2 proves nothing, because the hub had turned itself off in between. The ports are announced again every time. Everything was restored within 0.25 to 0.7 s (`hw5-3`). For motors see A34, for positions HW-3 |

Also seen: unplugging a sensor is reported as detached at once, and plugging it in again as attached (`hw5-5`). In the
soak test all 136 motor commands, 971 colour commands and 972 voltage requests were answered, none later than 0.1 s.

## B. Contradictions where one reading is clearly right

| ID | Where | Problem | Decision |
|---|---|---|---|
| B1 | 3.6 | Hub Alerts sizes are swapped: "upstream 5, downstream 6 including payload", but 3.6.4 puts the payload upstream. | Downstream 5, upstream 6. pylgbst's `06 00 03 01 04 FF` agrees |
| B2 | 4.2 | Busy/Full → "Busy/Empty + completed" concludes "1 command **discarded**". | 1 command completed, as in 4.1 |
| B3 | 6.7 diagrams | Port Information shown as 0x42, Port Mode Information Request as 0x21, and an `Info=NAME` on 0x21 that does not exist. | Use the tables: 0x43, 0x22, and NAME only via 0x22 |
| B4 | 3.23.1 | Combinations come from "sub command 0x03" of Port Information Request. | Information type 0x02 (3.20.2) |
| B5 | 3.29.1 | Control byte bits written as `0x1000 ????`. | Binary: bit 7 = multi-update, bits 0–3 = combination index |
| B6 | 3.32.5 ff. | UseProfile is "0 = do not use, 1 = use" and also two separate bits. | Bit 0 = acceleration, bit 1 = deceleration. BoostBLEKit and node-poweredup agree |
| B7 | 3.31.2 | Startup/Completion shown as bit patterns, with rows 0010 and 0011 left blank. | High nibble 0 = buffer, 1 = immediate; low nibble 0 = none, 1 = feedback. Other values are preserved, not interpreted. pylgbst has the two names swapped, which only shows when buffering |
| B8 | 3.32.18 | BumpHoldoff is "10th of ms", but the range 1…127 is given as 10 ms…1.27 s. | Unit is 10 ms |
| B9 | 3.32.12 | Parameter list repeats "Speed, MaxPower". | One of each, 18 bytes in total |
| B10 | 3.32.11 | GotoPosition: "relative to the current position" against "GOTO the position Pos". | Target is absolute in encoder coordinates, which PresetEncoder can shift. Confirm in passing |
| B11 | 3.4.2, 3.5.1, 3.24.1 | Maxima are out of date: property 0x12 (list goes to 0x19), action 0x34 (0x35), combination mask 15 (it is a 16-bit mask). | Ignore these maxima; unknown values decode as `.unknown` |
| B12 | 3.4.1, 3.4.5 | H/W Network ID allows Enable but not Disable Updates. Network ID and Family allow Set, but the payload is "Upstream". | Encode what is asked; no validation |
| B13 | 3.8.2 | Error 0x02 was "MACK" until 2019 and is now "NACK". | `nack`. Older firmware may have meant something else, so log it |
| B14 | 3.2 | The length covers the whole message, so a canonical encoder never produces 128: 126 content bytes give 127, and 127 give 129. The spec still shows 128. | Encode the shortest form, accept 128 when decoding |
| B15 | 3.4.5 | Battery temperature is "milli degC" in an Int16 with range 0…40. | Expose the raw value. Not expected on a Move Hub |
| B16 | 3.32.14 | PresetEncoder(L, R) leaves the virtual encoder alone, while PresetEncoder(Position) on AB sets all three. | Offer them as separate calls |

## C. Information the spec does not contain

| ID | Missing | Consequence |
|---|---|---|
| C1 | **Byte examples.** Only two complete frames exist (6.6.2: Attached I/O for the LED, StartPower). The rest are fragments: LED RGB payload, zero-set with checksum, version 1.7.37.1510, length encoding, tacho maths. | "Full test coverage using byte examples from the spec" is not achievable as written. See the test vector tiers in `plan.md` |
| C2 | Modes of any device: numbers, names, meaning of datasets. | Structure is queried, but *meaning* (mode 8 of the Color & Distance Sensor packs colour, distance and partial distance) has to live in BoostKit, keyed by mode name |
| C3 | Meaning of enumerated values: colour numbers 0–10, tilt orientation values reported by the sensor. | From refs and hardware |
| C4 | RAW→SI conversion formula; only a percent example is given. | Linear interpolation; check voltage with a multimeter. Refs disagree slightly (9.6 V and 9.615 V full scale) |
| C5 | Capability bits ("see separate doc") and which half of MAPPING comes first on the wire. | Keep capability bits raw; assume input byte first |
| C6 | MAX_PROFILES, and how a motor command chooses a profile: SetAccTime takes a number, UseProfile only has on/off bits. | Use profile 0 only |
| C7 | Values for PIDs, stall thresholds, and why StallEnableDisable repeats the port ID in its payload. | Send the same port in both places |
| C8 | Any timing: reply latency, maximum command rate, feedback delay. | Configurable timeouts, write-without-response with CoreBluetooth back-pressure |
| C9 | What the hub keeps after a disconnect (input formats, encoder positions, running motors). | Assume nothing is kept; set everything up again |
| C10 | Mode information type 0x06 ("used internally" in 2019, now gone) and WriteDirect header bytes such as 0x44. | Zero-set only, as given in 6.2.1 |
| C11 | What distinguishes `VLT L` from `VLT S` and `CUR L` from `CUR S`. Both pairs have the same ranges. | Use the L modes; compare in HW-4 step 6 |

## D. Noted, outside Phase 1

- 2.2: Duplo Train 2018 and 2024 share one ID; SSS 100 and 101 are both "Technic". The Boost Hub is `0x40`, unambiguous.
- 3.7.4: LED Light 0x0008 was in the 2019 list and is missing now. The list is declared incomplete, so unknown types must never fail decoding.
- 3.17: HUB command 0x18 has no defined payload.
- 3.9 H/W network commands and chapter 5 (boot loader) are not implemented. We never send Go Into Boot Mode (0x10).

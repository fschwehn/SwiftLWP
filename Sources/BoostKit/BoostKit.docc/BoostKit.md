# ``BoostKit``

Control a LEGO BOOST Move Hub with async/await.

## Overview

Create a ``MoveHub``, connect it, and ask it for its motors, sensors and light:

```swift
let hub = MoveHub()
try await hub.connect()
try await hub.motorA.run(degrees: 360, speed: 50)
await hub.disconnect()
```

A connection that is lost by accident is restored, but no command is ever repeated. See ``MoveHub`` for what happens to
calls and streams meanwhile.

## Topics

### Hub

- ``MoveHub``
- ``HubLED``
- ``HubError``

### Motors

- ``Motor``
- ``MotorPair``
- ``MotorCommandStart``
- ``MotorError``

### Sensors

- ``ColorDistanceSensor``
- ``TiltSensor``
- ``VoltageSensor``
- ``CurrentSensor``
- ``SensorError``

### Ports

- ``AttachedDevice``
- ``PortDescription``
- ``ModeDescription``

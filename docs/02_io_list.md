# I/O List and Hardware Component Selection

Project: 3-Station Conveyor Control System
Controller: OpenPLC Runtime (Raspberry Pi 4 / soft-PLC)

---

## 1. Digital Inputs

| Addr | Tag | Device | Type | Why this device |
|---|---|---|---|---|
| %IX0.0 | StartPB | Start push button | NO momentary, 22 mm green | Momentary, not maintained, so the line cannot self-start after a power cycle |
| %IX0.1 | StopPB_NC | Stop push button | **NC** momentary, 22 mm red | Normally closed so a broken wire stops the line instead of disabling the stop |
| %IX0.2 | EStop_NC | Emergency stop | **NC** latching mushroom head | NC is mandatory for a safety circuit. A cut cable must read as "pressed" |
| %IX0.3 | ResetPB | Fault reset | NO momentary, 22 mm blue | Deliberate separate control so a fault cannot clear itself |
| %IX0.4 | S1_Infeed | Infeed part sensor | Inductive proximity, PNP, 4 mm sense | Parts are metal watch-strap blanks. Inductive ignores dust and oil mist; no lens to keep clean |
| %IX0.5 | S2_Inspect | Inspect station sensor | Diffuse photoelectric, PNP | No reflector needed in a tight station; detects the part regardless of material finish |
| %IX0.6 | S3_Outfeed | Outfeed part sensor | Retro-reflective photoelectric, PNP | Long sensing range across the wider outfeed chute, with high contrast against the moving belt |
| %IX0.7 | Vision_Pass | Vision PASS verdict | Digital output from vision controller | Simple pass/fail handshake keeps the PLC logic independent of the camera vendor |
| %IX1.0 | Vision_Ready | Vision heartbeat | Digital output from vision controller | Lets the PLC detect a dead camera rather than silently passing every part |
| %IX1.1 | VFD_Fault_NC | VFD healthy relay | **NC** relay contact from drive | NC again: a dead drive or a pulled plug reads as a fault |

### Why three NC inputs

`StopPB_NC`, `EStop_NC` and `VFD_Fault_NC` are all wired normally closed. A
normally open stop button fails dangerously: if the wire breaks, the PLC reads
"not pressed" forever and the operator loses the ability to stop the machine.
Normally closed fails to the safe state.

**This logic is a control-level interlock, not a safety-rated stop.** A real
installation needs a hardwired safety relay (or safety PLC) that drops the VFD
Safe Torque Off input independently of this program. The software E-stop here
is a second layer, not the primary one.

---

## 2. Digital Outputs

| Addr | Tag | Device | Type | Notes |
|---|---|---|---|---|
| %QX0.0 | VFD_Run | VFD run command | 24 VDC to drive digital input | Drive is configured for 2-wire control, run/stop on DI1 |
| %QX0.1 | Reject_Solenoid | Diverter solenoid valve | 5/2 single solenoid, 24 VDC | Spring return, so loss of power retracts the diverter and parts pass through rather than jamming |
| %QX0.2 | Light_Green | Tower light, green | 24 VDC LED element | Running and fed |
| %QX0.3 | Light_Amber | Tower light, amber | 24 VDC LED element | Idle, ramping, or starved of parts |
| %QX0.4 | Light_Red | Tower light, red | 24 VDC LED element | Latched fault |
| %QX0.5 | Vision_Trigger | Vision trigger | 24 VDC pulse to camera input | 100 ms pulse, falling-edge triggered at the camera |

---

## 3. Analog I/O

| Addr | Tag | Signal | Range | Scaling |
|---|---|---|---|---|
| %QW0 | VFD_SpeedRef | Speed reference to VFD | 0–10000 counts | 0–100% of motor base speed. Program writes `SpeedDemand * 100` |
| %IW0 | VFD_SpeedFB | Actual speed from VFD | 0–10000 counts | Compared against the reference to detect a slipping belt or a stalled motor |

Speed reference is sent as a scaled integer rather than 0–10 V analog so the
same code works over Modbus to the drive without an analog output card.

---

## 4. Component Selection Summary

**VFD.** Sized for the gearmotor, 3-phase output, with a programmable relay
output for the healthy signal and either an analog or Modbus speed reference.
Acceleration and deceleration ramps are set in the drive, not in the PLC, so
the mechanical ramp survives a PLC stop.

**Sensors.** PNP sourcing throughout so every input card sees the same
polarity. Mixing PNP and NPN on one card is a common and avoidable field
fault.

**Vision system.** Treated as a black box with three wires: trigger in, pass
out, ready out. This keeps the PLC program portable across camera vendors and
means the camera can be swapped without touching the ladder logic.

**Reject actuator.** Spring-return single solenoid. On power loss the diverter
retracts, so the failure mode is "uninspected parts pass through" rather than
"parts crash into an extended diverter".

---

## 5. Addressing Note

Addresses above follow the OpenPLC physical I/O convention (`%IX0.0` upward).
If the program is run against Modbus-mapped remote I/O instead of local GPIO,
OpenPLC relocates these to the `%IX100.0` range. Check **Settings → Modbus**
in the OpenPLC web interface and adjust the `AT %IX...` declarations in
`src/conveyor_control.st` to match before downloading.

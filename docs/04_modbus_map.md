# Modbus TCP Register Map

Project: 3-Station Conveyor Control System
Protocol: Modbus TCP, port 502
Device: OpenPLC Runtime acting as Modbus slave
Unit ID: 1

---

## 1. Addressing

OpenPLC exposes located variables over Modbus TCP automatically. The mapping
between IEC addresses and Modbus addresses is fixed by the runtime:

| IEC type | Modbus object | Function codes | Base |
|---|---|---|---|
| `%IX` | Discrete Input | FC 02 | 0 |
| `%QX` | Coil | FC 01, 05, 15 | 0 |
| `%IW` | Input Register | FC 04 | 0 |
| `%QW` | Holding Register | FC 03, 06, 16 | 0 |

Addresses below are **zero-based protocol addresses**. Some HMI software uses
one-based addresses (40001 style); add 1 and the 4xxxx offset if so.

---

## 2. Coils — Read/Write (FC 01, 05, 15)

| Coil | IEC | Tag | Direction | Meaning |
|---|---|---|---|---|
| 0 | %QX0.0 | VFD_Run | Read | Run command active |
| 1 | %QX0.1 | Reject_Solenoid | Read | Diverter energised |
| 2 | %QX0.2 | Light_Green | Read | Running and fed |
| 3 | %QX0.3 | Light_Amber | Read | Idle, ramping or starved |
| 4 | %QX0.4 | Light_Red | Read | Latched fault |
| 5 | %QX0.5 | Vision_Trigger | Read | Trigger pulse to camera |

These are program outputs. A SCADA client should treat them as read-only;
writing to them fights the program, which rewrites them every scan.

---

## 3. Discrete Inputs — Read Only (FC 02)

| Input | IEC | Tag | Meaning |
|---|---|---|---|
| 0 | %IX0.0 | StartPB | Start pressed |
| 1 | %IX0.1 | StopPB_NC | **TRUE = not pressed** (NC wiring) |
| 2 | %IX0.2 | EStop_NC | **TRUE = healthy** (NC wiring) |
| 3 | %IX0.3 | ResetPB | Reset pressed |
| 4 | %IX0.4 | S1_Infeed | Part at infeed |
| 5 | %IX0.5 | S2_Inspect | Part at inspect station |
| 6 | %IX0.6 | S3_Outfeed | Part at outfeed |
| 7 | %IX0.7 | Vision_Pass | Vision verdict PASS |
| 8 | %IX1.0 | Vision_Ready | Vision system healthy |
| 9 | %IX1.1 | VFD_Fault_NC | **TRUE = drive healthy** (NC wiring) |

> The inverted sense on inputs 1, 2 and 9 is deliberate and is the single
> most common source of confusion when integrating an HMI to this line.
> A fresh SCADA screen that shows "E-STOP ACTIVE" on a healthy machine has
> almost certainly failed to invert these three.

---

## 4. Holding Registers — Read/Write (FC 03, 06, 16)

| Register | IEC | Tag | Direction | Range | Meaning |
|---|---|---|---|---|---|
| 0 | %QW0 | VFD_SpeedRef | Read | 0–10000 | Speed reference sent to drive |
| 1 | %QW1 | HMI_SpeedSetpoint | **Write** | 0–100 | Operator speed demand, percent |
| 2 | %QW2 | HMI_State | Read | 0–5 | Current state machine state |
| 3 | %QW3 | HMI_TotalCount | Read | 0–32000 | Parts past outfeed |
| 4 | %QW4 | HMI_PassCount | Read | 0–32000 | Parts that passed inspection |
| 5 | %QW5 | HMI_RejectCount | Read | 0–32000 | Parts diverted to reject |
| 6 | %QW6 | HMI_FaultCode | Read | see below | Active fault code |
| 7 | %QW7 | HMI_CycleTime_ms | Read | 0–60000 | Last part transit time, ms |

**Register 1 is the only register a client should write.** Values outside
0–100 are clamped by the program to the MIN_SPEED_PCT..MAX_SPEED_PCT range,
so an out-of-range write cannot stall the belt or overspeed the gearbox.

---

## 5. Input Registers — Read Only (FC 04)

| Register | IEC | Tag | Range | Meaning |
|---|---|---|---|---|
| 0 | %IW0 | VFD_SpeedFB | 0–10000 | Actual speed feedback from drive |

---

## 6. Fault Codes (Register 6)

| Code | Category | Meaning | Operator action |
|---|---|---|---|
| 0 | — | No fault | — |
| 10 | Safety | Emergency stop activated | Release E-stop, then Reset |
| 11 | Safety | VFD healthy relay dropped out | Check drive display for its own fault code |
| 12 | Process | Vision system not ready | Check camera power and heartbeat wiring |
| 20 | Jam | Jam at station 1, infeed | Clear part, then Reset |
| 21 | Jam | Jam at station 2, inspect | Clear part, then Reset |
| 22 | Jam | Jam at station 3, outfeed | Clear part and check diverter, then Reset |
| 30 | Drive | VFD failed to reach commanded speed | Check belt tension, coupling and load |

Codes are grouped by decade so a SCADA screen can colour them by category
without a lookup table: 10s safety, 20s jams, 30s drive.

---

## 7. State Values (Register 2)

| Value | State |
|---|---|
| 0 | INIT |
| 1 | IDLE |
| 2 | STARTING |
| 3 | RUNNING |
| 4 | STOPPING |
| 5 | FAULT |

---

## 8. Verifying the Map

`tests/modbus_test_harness.py` reads every register and coil above and prints
a live dashboard. Run it against the OpenPLC runtime to confirm the mapping
before connecting any real HMI.

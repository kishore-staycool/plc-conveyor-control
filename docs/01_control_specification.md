# Control Specification

Project: 3-Station Conveyor Control System
Document: Functional control specification
Status: Issue 1

---

## 1. Scope

Defines the required control behaviour of a three-station conveyor that
transports parts from an infeed, past a vision inspection station, to an
outfeed where failed parts are diverted into a reject bin.

This document is the authority. The program in `src/conveyor_control.st`
implements it, and `tests/test_plan.md` verifies it clause by clause. Every
clause below has a test case ID.

---

## 2. Line Layout

```
    [ Infeed ]        [ Inspect ]        [ Outfeed ]
       S1                 S2                 S3
        |                  |                  |
   ===============================================>  belt travel
        |                  |                  |
     part enters      camera trigger     pass straight on
                      + pass/fail        or divert to reject
                                              |
                                        [ Reject bin ]
```

Belt is driven by a single gearmotor through a VFD. There is one belt, so all
three stations move together; this is a synchronous line, not three
independently indexed stations.

---

## 3. Operating States

| State | Name | Belt | Description |
|---|---|---|---|
| 0 | INIT | Stopped | Power-up settling pass. No decisions taken. |
| 1 | IDLE | Stopped | Safe and ready. Awaiting Start. |
| 2 | STARTING | Ramping up | Run commanded, drive accelerating to setpoint. |
| 3 | RUNNING | At speed | Normal production. |
| 4 | STOPPING | Ramping down | Controlled deceleration to zero. |
| 5 | FAULT | Stopped | Latched fault. Reset required. |

### 3.1 Permitted transitions

```
  0 INIT ----safety healthy----> 1 IDLE
  1 IDLE ----Start pressed-----> 2 STARTING
  2 STARTING --ramp complete---> 3 RUNNING
  2 STARTING --Stop pressed----> 4 STOPPING
  3 RUNNING --Stop pressed-----> 4 STOPPING
  4 STOPPING --ramp complete---> 1 IDLE
  any state --fault detected---> 5 FAULT
  5 FAULT --Reset + all clear--> 0 INIT
```

No other transition is permitted. In particular there is no path from FAULT
directly to RUNNING: a reset always returns through INIT so the power-up
settling pass is repeated.

---

## 4. Requirements

### 4.1 Starting and stopping

| ID | Requirement |
|---|---|
| CS-01 | The line shall start only from IDLE, and only on a rising edge of Start. Holding Start down shall not restart the line after a stop. |
| CS-02 | Pressing Stop shall clear the run request from any state. |
| CS-03 | A stop shall ramp the speed reference to zero and hold the run command for the stop ramp time before dropping it, so a part on the belt is not thrown by the deceleration. |
| CS-04 | The line shall not self-start on power-up or on restoration of the safety circuit. The operator must press Start. |

### 4.2 Safety and interlocks

| ID | Requirement |
|---|---|
| CS-10 | Stop, emergency stop, and VFD healthy signals shall all be wired normally closed, so a broken conductor produces the safe state. |
| CS-11 | A safety fault shall stop the line from any state, including mid-ramp, without waiting for the state machine. |
| CS-12 | Emergency stop shall take priority over all other fault codes so the operator is shown the root cause. |
| CS-13 | A fault shall latch. It shall clear only on a rising edge of Reset with every fault condition physically cleared. |
| CS-14 | Speed setpoints received from the HMI shall be clamped to the range the belt can physically sustain before being sent to the drive. |

### 4.3 Jam and starvation detection

| ID | Requirement |
|---|---|
| CS-20 | Each station shall have an independent jam timer. If a part remains present at a station longer than that station's jam time while the line is RUNNING, a jam fault shall be raised naming that station. |
| CS-21 | Jam timers shall arm only while the line is RUNNING. A part resting on a sensor with the belt stopped is not a jam. |
| CS-22 | Absence of parts at the infeed for longer than the starvation time shall be indicated to the operator but shall **not** fault the line. Upstream stopping feeding is not a machine failure. |

### 4.4 Inspection and reject

| ID | Requirement |
|---|---|
| CS-30 | Arrival of a part at the inspect station shall issue a trigger pulse to the vision system. |
| CS-31 | The pass/fail verdict shall be latched at the inspect station and held while the part travels to the outfeed. |
| CS-32 | A failed part shall energise the diverter for the reject pulse time as it reaches the outfeed. |
| CS-33 | Loss of the vision ready signal while RUNNING shall raise a fault. The line shall not continue passing uninspected parts. |
| CS-34 | Total, pass and reject counts shall be maintained and published. Counters shall be resettable only from IDLE. |

### 4.5 Drive supervision

| ID | Requirement |
|---|---|
| CS-40 | The speed deviation fault shall be inhibited during the start ramp, and shall arm only once the ramp time has elapsed. |
| CS-41 | If actual speed deviates from the reference by more than the tolerance while RUNNING, a drive fault shall be raised. |

### 4.6 Operator indication

| ID | Requirement |
|---|---|
| CS-50 | Red: latched fault. Green: running and fed. Amber: idle, ramping, or running but starved. |
| CS-51 | Exactly one tower light element shall be lit at any time. |

---

## 5. Tunable Parameters

Declared at the head of the program so they can be adjusted on commissioning
without touching the logic.

| Parameter | Default | Purpose |
|---|---|---|
| JAM_TIME_S1 | 8 s | Infeed clearance allowance |
| JAM_TIME_S2 | 6 s | Inspect station clearance allowance |
| JAM_TIME_S3 | 5 s | Outfeed clearance allowance |
| STARVE_TIME | 30 s | Starvation indication delay |
| RAMP_TIME | 3 s | Drive acceleration allowance |
| STOP_RAMP_TIME | 2 s | Controlled deceleration time |
| TRIGGER_WIDTH | 100 ms | Vision trigger pulse width |
| REJECT_WIDTH | 500 ms | Diverter extend time |
| MIN_SPEED_PCT | 20 % | Below this the belt stalls under load |
| MAX_SPEED_PCT | 100 % | Gearbox rating limit |
| SPEED_TOLERANCE | 1500 counts | Permitted speed feedback error |

Jam times decrease down the line because station spacing decreases; a part
that has not cleared the outfeed in 5 s has stopped moving.

---

## 6. Scan Time

Task interval 20 ms. The shortest event the program must catch is the part
sensor edge at maximum belt speed. At 20 ms the sensor is asserted for
several scans at full speed, giving margin against a missed edge.

---

## 7. Known Limitations

1. **Single-part tracking.** The verdict latch holds one part at a time. If
   the line is loaded densely enough that a second part reaches the inspect
   station before the first clears the outfeed, the verdict is overwritten.
   A shift register indexed on belt travel would be required for dense
   loading.
2. **No safety rating.** As noted in the I/O list, the software stop is a
   control interlock. A hardwired safety relay driving the drive's Safe
   Torque Off input is required for a real machine.
3. **No recipe handling.** Speed is a single operator setpoint. Multiple
   product types with different speeds and jam times would need a recipe
   table.

# Test Plan

Project: 3-Station Conveyor Control System
Verifies: `docs/01_control_specification.md`

Every requirement clause CS-xx has at least one test case TC-xx. Record the
result and date in the table at the bottom when you run them.

---

## How to drive the inputs

There is no physical panel, so inputs are forced one of two ways:

1. **OpenPLC web interface → Monitoring.** Shows every variable live. Values
   can be watched here while the program runs.
2. **Modbus writes.** `modbus_test_harness.py` writes the speed setpoint and
   reads everything back. Discrete inputs are read-only over Modbus, so
   button and sensor cases need either the OpenPLC Editor simulation
   (debug mode, force a variable) or real wiring.

Cases marked **[auto]** are checked by `modbus_test_harness.py test`.
Cases marked **[manual]** need forced inputs.

---

## 1. Starting and Stopping

### TC-01 — Start requires a rising edge [manual]
Verifies CS-01.

1. With the line in IDLE, force `StartPB` TRUE and leave it TRUE.
2. Observe the line goes to STARTING then RUNNING.
3. Force `StopPB_NC` FALSE (Stop pressed), then TRUE again, while `StartPB`
   is still held TRUE.

**Expected:** The line stops and stays in IDLE. It must **not** restart
while Start is held. This is the test that catches a missing edge trigger,
and it is the one most student programs fail.

### TC-02 — Stop clears the run request from any state [manual]
Verifies CS-02.

Press Stop during STARTING (within the 3 s ramp) and again during RUNNING.

**Expected:** Both times the line goes to STOPPING, then IDLE.

### TC-03 — Stop ramps before dropping the run command [manual]
Verifies CS-03.

Press Stop while RUNNING and watch `VFD_SpeedRef` and `VFD_Run`.

**Expected:** `VFD_SpeedRef` goes to 0 immediately. `VFD_Run` stays TRUE for
the 2 s stop ramp, then drops. If `VFD_Run` drops in the same scan as the
reference, the ramp logic is broken.

### TC-04 — No self-start on power-up [manual]
Verifies CS-04.

Stop and restart the OpenPLC runtime while `StartPB` is forced TRUE.

**Expected:** Line comes up in INIT, moves to IDLE, and stays there.

---

## 2. Safety and Interlocks

### TC-10 — Normally closed inputs read correctly [manual]
Verifies CS-10.

With nothing pressed and the drive healthy, read `StopPB_NC`, `EStop_NC`
and `VFD_Fault_NC` in the monitoring view.

**Expected:** All three read TRUE. If any reads FALSE at rest, the wiring or
the input polarity is wrong and every downstream test will be misleading.

### TC-11 — Emergency stop works from any state [manual]
Verifies CS-11.

Force `EStop_NC` FALSE during STARTING, during RUNNING, and during STOPPING.

**Expected:** Every time: immediate FAULT, `VFD_Run` FALSE, fault code 10.

### TC-12 — Emergency stop outranks other faults [manual]
Verifies CS-12.

Create a jam (hold `S3_Outfeed` TRUE while RUNNING until fault code 22),
then force `EStop_NC` FALSE.

**Expected:** Fault code changes to 10. The operator is shown the E-stop,
not the jam.

### TC-13 — Fault latches until reset [manual]
Verifies CS-13.

Raise any fault. Release the fault condition but do not press Reset.

**Expected:** Stays in FAULT. Then press Reset.

**Expected:** Returns to INIT, then IDLE, fault code 0. Then raise a jam
again and press Reset **without** clearing the part.

**Expected:** Stays in FAULT. A reset must not clear a live condition.

### TC-14 — Speed setpoint is clamped [auto]
Verifies CS-14.

Write 0, then 500, to holding register 1.

**Expected:** `VFD_SpeedRef` never goes below MIN_SPEED_PCT × 100 while
running, and never above 10000.

---

## 3. Jam and Starvation

### TC-20 — Each jam timer is independent [manual]
Verifies CS-20.

While RUNNING, hold each part sensor TRUE in turn past its jam time:
`S1_Infeed` 8 s, `S2_Inspect` 6 s, `S3_Outfeed` 5 s.

**Expected:** Fault codes 20, 21 and 22 respectively. A single shared timer
would give the same code for all three; that is the failure this catches.

### TC-21 — Jam timers do not arm when stopped [manual]
Verifies CS-21.

With the line in IDLE, hold `S2_Inspect` TRUE for 30 s.

**Expected:** No fault. A part resting on a sensor with the belt stopped is
normal.

### TC-22 — Starvation indicates but does not fault [manual]
Verifies CS-22.

Run with `S1_Infeed` FALSE for longer than 30 s.

**Expected:** Amber light on, green light off, state stays RUNNING, fault
code stays 0. If the line faults, the starvation logic has been wired into
the fault chain by mistake.

---

## 4. Inspection and Reject

### TC-30 — Vision trigger fires on arrival [manual]
Verifies CS-30.

While RUNNING, pulse `S2_Inspect` from FALSE to TRUE.

**Expected:** `Vision_Trigger` goes TRUE for 100 ms then clears on its own,
without `S2_Inspect` changing again.

### TC-31 — Verdict is held across the transit [manual]
Verifies CS-31.

Set `Vision_Pass` FALSE, pulse `S2_Inspect`, then set `Vision_Pass` back to
TRUE before pulsing `S3_Outfeed`.

**Expected:** The part is still rejected. The verdict latched at the inspect
station must survive the camera changing its mind afterwards.

### TC-32 — Diverter energises for a failed part [manual]
Verifies CS-32.

As TC-31, then pulse `S3_Outfeed`.

**Expected:** `Reject_Solenoid` TRUE for 500 ms, reject counter increments,
pass counter does not.

### TC-33 — Loss of vision ready faults the line [manual]
Verifies CS-33.

Force `Vision_Ready` FALSE while RUNNING.

**Expected:** FAULT, code 12. The line must not keep passing uninspected
parts.

### TC-34 — Counters are consistent and reset only from IDLE [auto + manual]
Verifies CS-34.

**Expected (auto):** pass + reject always equals total.
**Expected (manual):** Reset pressed in IDLE zeroes all three. Reset pressed
in FAULT clears the fault but does not zero the counters.

---

## 5. Drive Supervision

### TC-40 — Deviation fault is inhibited during the ramp [manual]
Verifies CS-40.

Start the line with `VFD_SpeedFB` forced to 0.

**Expected:** No fault during the first 3 s. Fault code 30 only after the
ramp timer completes. A program that faults immediately on start has the
inhibit missing, and on a real machine it would be unstartable.

### TC-41 — Deviation fault triggers while running [manual]
Verifies CS-41.

While RUNNING at a stable speed, force `VFD_SpeedFB` to drop by more than
1500 counts from the reference.

**Expected:** FAULT, code 30.

---

## 6. Indication

### TC-50 — Light colours match the state [auto + manual]
Verifies CS-50.

**Expected:** Red only in FAULT. Green only when RUNNING and fed. Amber in
IDLE, STARTING, STOPPING, or RUNNING-but-starved.

### TC-51 — Exactly one element lit [auto]
Verifies CS-51.

**Expected:** In every state, exactly one of green, amber, red is TRUE.

---

## Results Record

| Case | Verifies | Result | Date | Notes |
|---|---|---|---|---|
| TC-01 | CS-01 | | | |
| TC-02 | CS-02 | | | |
| TC-03 | CS-03 | | | |
| TC-04 | CS-04 | | | |
| TC-10 | CS-10 | | | |
| TC-11 | CS-11 | | | |
| TC-12 | CS-12 | | | |
| TC-13 | CS-13 | | | |
| TC-14 | CS-14 | | | |
| TC-20 | CS-20 | | | |
| TC-21 | CS-21 | | | |
| TC-22 | CS-22 | | | |
| TC-30 | CS-30 | | | |
| TC-31 | CS-31 | | | |
| TC-32 | CS-32 | | | |
| TC-33 | CS-33 | | | |
| TC-34 | CS-34 | | | |
| TC-40 | CS-40 | | | |
| TC-41 | CS-41 | | | |
| TC-50 | CS-50 | | | |
| TC-51 | CS-51 | | | |

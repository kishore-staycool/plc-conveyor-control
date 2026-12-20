# PLC-Based 3-Station Conveyor Control System

Industrial conveyor control written in IEC 61131-3 Structured Text And LD for the
OpenPLC runtime. Three stations, VFD speed control, vision-based reject,
per-station jam detection, a latched fault state machine, and a Modbus TCP
interface for HMI/SCADA.

Built as a self-directed project to work through real industrial automation
practice rather than a textbook exercise: fail-safe wiring, a written control
specification, a test plan that verifies it clause by clause, and an
operation manual aimed at the person who actually runs the line.

---

## What it does

```
    [ Infeed ]        [ Inspect ]        [ Outfeed ]
       S1                 S2                 S3
        |                  |                  |
   ===============================================>  belt travel
        |                  |                  |
    part enters      camera trigger      pass through
                     + pass/fail         or divert
                                              |
                                        [ Reject bin ]
```

- Parts enter at the infeed and are tracked across the line.
- The vision system is triggered as each part reaches the inspect station.
- The pass/fail verdict is latched and held while the part travels.
- Failed parts are diverted at the outfeed by a pneumatic pusher.
- Total, pass and reject counts and the last transit time are published to
  the HMI.

---

## Control features

| Feature | Detail |
|---|---|
| **State machine** | 6 states: INIT, IDLE, STARTING, RUNNING, STOPPING, FAULT. No transition from FAULT directly to RUNNING. |
| **Fail-safe inputs** | Stop, emergency stop and drive-healthy are all normally closed, so a broken conductor produces the safe state. |
| **Controlled stop** | Speed ramps to zero before the run command drops, so parts are not thrown by deceleration. |
| **Per-station jam detection** | Independent timers, 8 / 6 / 5 s, armed only while the line is actually running. |
| **Starvation handling** | Indicated on the tower light but deliberately **not** a fault. Upstream stopping feeding is not a machine failure. |
| **VFD supervision** | Speed feedback compared against the reference, with the deviation check inhibited during the start ramp. |
| **Setpoint clamping** | HMI speed demand clamped to 20–100% so an operator cannot stall the belt or overspeed the gearbox. |
| **Fault prioritisation** | Safety faults outrank process faults so the operator sees the root cause, not a downstream symptom. |
| **Modbus TCP** | Full register map for HMI/SCADA integration. |

---

## Repository layout

```
src/
  conveyor_control.st          IEC 61131-3 Structured Text program
docs/
  01_control_specification.md  Functional spec. The authority for behaviour
  02_io_list.md                I/O list with component selection rationale
  03_operation_manual.md       For operators and maintenance
  04_modbus_map.md             Modbus TCP register map
  05_build_guide.md            How to build, simulate and commission
tests/
  test_plan.md                 21 test cases, each mapped to a spec clause
  modbus_test_harness.py       Live dashboard + automated Modbus checks
```

---

## Running it

Full instructions in [`docs/05_build_guide.md`](docs/05_build_guide.md).
In short:

1. Build the program in OpenPLC Editor as an ST program with a 20 ms cyclic
   task.
2. Simulate and work through the manual test cases in
   [`tests/test_plan.md`](tests/test_plan.md).
3. Upload to the OpenPLC Runtime and enable Modbus.
4. Verify the interface:

```bash
pip install pymodbus==3.6.9
python3 tests/modbus_test_harness.py monitor --host <runtime-host>
python3 tests/modbus_test_harness.py test    --host <runtime-host>
```

---

## Design decisions worth explaining

**Why normally closed stop buttons.** A normally open stop fails dangerously:
if the wire breaks, the PLC reads "not pressed" forever and the operator
loses the ability to stop the machine. Normally closed fails to the safe
state. The same reasoning applies to the emergency stop and the drive healthy
relay.

**Why starvation is not a fault.** Faults require a human to reset them.
Making "no parts arriving" a fault would mean an operator has to walk to the
panel every time upstream pauses, which trains people to ignore the fault
light. It is an indication, not a fault.

**Why the deviation check is inhibited during the ramp.** At the instant the
run command goes out, actual speed is zero and commanded speed is the
setpoint. Without the inhibit, the line faults on every start and is
unstartable.

**Why jam timers include the running state in their condition.** A part
resting on a sensor with the belt stopped is normal, not a jam. Without that
term, the line faults while it sits idle overnight.

**Why the vision verdict is latched.** The camera reports at the inspect
station but the diverter acts at the outfeed. Reading the verdict at the
outfeed would read whatever the camera happens to be showing then, which is a
different part.

---

## Limitations

1. **Single-part tracking.** The verdict latch holds one part at a time. Dense
   loading, where a second part reaches inspect before the first clears the
   outfeed, would overwrite the verdict. A shift register indexed on belt
   travel is the fix.
2. **Not safety-rated.** The software emergency stop is a control interlock.
   A real machine needs a hardwired safety relay driving the drive's Safe
   Torque Off input, independent of this program.
3. **No recipe handling.** One speed setpoint, one set of jam times. Multiple
   product types would need a recipe table.

These are stated rather than hidden because knowing where a design stops is
part of the design.

---

## Standards and tooling

- IEC 61131-3 Structured Text
- OpenPLC Editor and Runtime
- Modbus TCP
- pymodbus for the test harness

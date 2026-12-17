# Build and Commissioning Guide

How to get this program running in OpenPLC, from nothing.

> **Read this first.** Do not paste the program in, see it compile, and stop.
> You will be asked in an interview to explain a rung, a timer, or why an
> input is normally closed. Build it step by step as below and run the tests,
> so the explanation is yours.

---

## 1. Install OpenPLC Editor

The Editor writes and compiles the program. The Runtime executes it.

1. Download the OpenPLC Editor for Windows from the OpenPLC project site.
2. Install and launch it.
3. `File → New`, choose a folder, name the project `conveyor_control`.

---

## 2. Create the program

1. In the project tree, right-click → `Add POU`.
2. Name: `Conveyor_Control`. Type: **Program**. Language: **ST**.
3. Open `src/conveyor_control.st` from this repository.
4. Copy the body — everything between `END_VAR` and `END_PROGRAM` — into the
   code pane.
5. Declare the variables from the `VAR` block in the variable table above the
   code pane. The Editor uses a table, not text, for declarations:
   - Name → the tag name
   - Class → `Local`
   - Type → `BOOL`, `INT`, `TON`, `R_TRIG`, `CTU`, `TP`, `TIME` as listed
   - Location → the `%IX` / `%QX` / `%IW` / `%QW` address, for located
     variables only
   - Initial Value → for the tunable parameters

Declaring 40-odd variables by hand is tedious and is the point: you will
remember what every one of them is for.

---

## 3. Build the task

1. In the project tree, open `Res0` under the configuration.
2. Add a task: name `Main`, type `Cyclic`, interval `T#20ms`, priority 0.
3. Add an instance: name `Inst0`, type `Conveyor_Control`, task `Main`.

---

## 4. Compile

`Build → Clean Project`, then `Build → Build Project`.

**If the compiler rejects `TIME_TO_INT`:** some matiec builds only provide
`TIME_TO_DINT`. Replace that one line with:

```
HMI_CycleTime_ms := DINT_TO_INT(TIME_TO_DINT(CycleTimer.ET));
```

This is the only line in the program that is likely to be version-dependent.

Fix any other errors before going further. A program that does not compile
cannot be tested, and an error here is cheaper to find than one on a machine.

---

## 5. Simulate before downloading

The Editor has a simulation mode. Use it.

1. `Build → Generate Program for Simulation`, then start the simulation.
2. In debug mode, click a variable to force its value.
3. Work through the **[manual]** cases in `tests/test_plan.md` in order.

Start with **TC-10** (normally closed inputs read TRUE at rest). If that one
fails, everything after it is meaningless.

Then **TC-01** (start requires a rising edge). This is the case that fails
most often in a first attempt, and it is the one an interviewer is most
likely to probe.

---

## 6. Install the Runtime

For a soft-PLC on the same Windows machine, OpenPLC Runtime can be installed
under WSL or run on a Raspberry Pi on the same network.

1. Install the Runtime.
2. Open the web interface at `http://<host>:8080` (default login
   `openplc` / `openplc`; change it).
3. `Programs → Upload Program`, upload the `.st` file, compile.
4. `Settings` → enable **Modbus** → save.
5. `Start PLC`.

---

## 7. Verify the Modbus map

```bash
pip install pymodbus==3.6.9
python3 tests/modbus_test_harness.py monitor --host <runtime-host>
```

You should see a live dashboard. Confirm the three normally closed inputs
show as healthy, then run the automated checks:

```bash
python3 tests/modbus_test_harness.py test --host <runtime-host>
```

Record every result in the table at the bottom of `tests/test_plan.md`.
A filled-in results table is what separates this from a tutorial exercise.

---

## 8. Addressing on real hardware

With local GPIO on a Pi, the `%IX0.0` addresses map to the Pi's pins per the
OpenPLC pin mapping table for your board.

With Modbus remote I/O, OpenPLC relocates everything into the `%IX100.0`
range. Check `Settings → Modbus` and update the `AT %IX...` locations in the
declarations to match. Changing them in the table is a five-minute job;
discovering the mismatch with a motor connected is not.

---

## 9. Before you call it done

- [ ] Program compiles with no warnings
- [ ] Every **[manual]** test case run in simulation and recorded
- [ ] Automated Modbus checks pass
- [ ] You can explain, without notes:
  - why `StopPB_NC` is wired normally closed
  - why the start uses `R_TRIG` instead of the raw button
  - why the jam timers have `(State = 3)` in their `IN` condition
  - why starvation does not fault the line
  - why the speed deviation fault is inhibited during the ramp

That last checkbox is the one that matters in an interview.

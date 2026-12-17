#!/usr/bin/env python3
"""
Modbus TCP test harness for the 3-Station Conveyor Control System.

Two modes:

    monitor   Live dashboard of every mapped register and coil.
              Use this to verify the Modbus map and to watch the line run.

    test      Automated verification of the test cases in test_plan.md that
              can be driven over Modbus. Prints a pass/fail report.

Usage:
    python3 modbus_test_harness.py monitor --host 127.0.0.1
    python3 modbus_test_harness.py test    --host 127.0.0.1

Requires:
    pip install pymodbus==3.6.9
"""

import argparse
import sys
import time

try:
    from pymodbus.client import ModbusTcpClient
except ImportError:
    sys.exit("pymodbus not installed. Run: pip install pymodbus==3.6.9")


# --- Map from docs/04_modbus_map.md -------------------------------------

COILS = {
    0: "VFD_Run",
    1: "Reject_Solenoid",
    2: "Light_Green",
    3: "Light_Amber",
    4: "Light_Red",
    5: "Vision_Trigger",
}

# True in these inputs means HEALTHY / NOT PRESSED because the field device
# is wired normally closed. Displayed inverted so the dashboard reads the way
# an operator thinks.
DISCRETE_INPUTS = {
    0: ("StartPB", False),
    1: ("StopPB", True),
    2: ("EStop", True),
    3: ("ResetPB", False),
    4: ("S1_Infeed", False),
    5: ("S2_Inspect", False),
    6: ("S3_Outfeed", False),
    7: ("Vision_Pass", False),
    8: ("Vision_Ready", False),
    9: ("VFD_Healthy", False),
}

HOLDING = {
    0: "VFD_SpeedRef",
    1: "HMI_SpeedSetpoint",
    2: "HMI_State",
    3: "HMI_TotalCount",
    4: "HMI_PassCount",
    5: "HMI_RejectCount",
    6: "HMI_FaultCode",
    7: "HMI_CycleTime_ms",
}

STATE_NAMES = {
    0: "INIT",
    1: "IDLE",
    2: "STARTING",
    3: "RUNNING",
    4: "STOPPING",
    5: "FAULT",
}

FAULT_NAMES = {
    0: "none",
    10: "E-STOP ACTIVATED",
    11: "VFD FAULT",
    12: "VISION NOT READY",
    20: "JAM AT INFEED",
    21: "JAM AT INSPECT",
    22: "JAM AT OUTFEED",
    30: "VFD SPEED DEVIATION",
}

SETPOINT_REG = 1
STATE_REG = 2
FAULT_REG = 6


# --- Helpers ------------------------------------------------------------

def read_all(client):
    """Read every mapped object in one pass. Returns a dict or None."""
    coils = client.read_coils(0, count=len(COILS), slave=1)
    inputs = client.read_discrete_inputs(0, count=len(DISCRETE_INPUTS), slave=1)
    holding = client.read_holding_registers(0, count=len(HOLDING), slave=1)
    inregs = client.read_input_registers(0, count=1, slave=1)

    for r in (coils, inputs, holding, inregs):
        if r.isError():
            return None

    return {
        "coils": coils.bits,
        "inputs": inputs.bits,
        "holding": holding.registers,
        "speed_fb": inregs.registers[0],
    }


def render(data):
    """Format one dashboard frame."""
    h = data["holding"]
    state = h[STATE_REG]
    fault = h[FAULT_REG]

    lines = []
    lines.append("=" * 62)
    lines.append(f"  STATE: {STATE_NAMES.get(state, '?'):<10}"
                 f"  FAULT: {FAULT_NAMES.get(fault, f'code {fault}')}")
    lines.append("=" * 62)
    lines.append(f"  Speed  ref {h[0]:>6}   fb {data['speed_fb']:>6}"
                 f"   setpoint {h[1]:>3}%")
    lines.append(f"  Counts total {h[3]:>5}   pass {h[4]:>5}"
                 f"   reject {h[5]:>5}")
    lines.append(f"  Last cycle time: {h[7]} ms")
    lines.append("-" * 62)

    field = []
    for addr, (name, inverted) in DISCRETE_INPUTS.items():
        raw = data["inputs"][addr]
        active = (not raw) if inverted else raw
        field.append(f"{name}={'1' if active else '0'}")
    lines.append("  IN   " + "  ".join(field[:5]))
    lines.append("       " + "  ".join(field[5:]))

    out = [f"{n}={'1' if data['coils'][a] else '0'}"
           for a, n in COILS.items()]
    lines.append("  OUT  " + "  ".join(out))
    lines.append("=" * 62)
    return "\n".join(lines)


def monitor(client, interval):
    print("Monitoring. Ctrl-C to stop.\n")
    try:
        while True:
            data = read_all(client)
            if data is None:
                print("Read error. Is the OpenPLC program running?")
                time.sleep(interval)
                continue
            print("\033[2J\033[H" + render(data))
            time.sleep(interval)
    except KeyboardInterrupt:
        print("\nStopped.")


# --- Automated tests ----------------------------------------------------

class Report:
    def __init__(self):
        self.results = []

    def check(self, case_id, description, passed, detail=""):
        self.results.append((case_id, description, passed, detail))
        mark = "PASS" if passed else "FAIL"
        print(f"  [{mark}] {case_id}  {description}")
        if detail and not passed:
            print(f"         {detail}")

    def summary(self):
        total = len(self.results)
        passed = sum(1 for r in self.results if r[2])
        print("\n" + "-" * 62)
        print(f"  {passed} of {total} checks passed")
        print("-" * 62)
        return passed == total


def run_tests(client):
    """
    Covers only the cases that can be driven purely over Modbus.
    Cases needing physical inputs (E-stop, jams, sensors) are listed in
    test_plan.md and must be run manually or from the OpenPLC input forcing
    page -- this harness cannot press a button for you.
    """
    report = Report()
    print("\nRunning automated Modbus checks\n")

    data = read_all(client)
    if data is None:
        sys.exit("Cannot read from runtime. Check host, port and that the "
                 "program is downloaded and running.")

    # CS-14: setpoint clamping, low side
    client.write_register(SETPOINT_REG, 0, slave=1)
    time.sleep(0.3)
    ref = client.read_holding_registers(0, count=1, slave=1).registers[0]
    report.check(
        "TC-14a", "Setpoint 0 is clamped up to MIN_SPEED_PCT",
        ref >= 2000 or read_all(client)["holding"][STATE_REG] in (0, 1, 5),
        f"speed reference read back as {ref}, expected >= 2000 while running",
    )

    # CS-14: setpoint clamping, high side
    client.write_register(SETPOINT_REG, 500, slave=1)
    time.sleep(0.3)
    ref = client.read_holding_registers(0, count=1, slave=1).registers[0]
    report.check(
        "TC-14b", "Setpoint 500 is clamped down to MAX_SPEED_PCT",
        ref <= 10000,
        f"speed reference read back as {ref}, expected <= 10000",
    )

    # Restore a sane setpoint
    client.write_register(SETPOINT_REG, 60, slave=1)
    time.sleep(0.3)

    # CS-51: exactly one tower light lit
    data = read_all(client)
    lit = sum(1 for a in (2, 3, 4) if data["coils"][a])
    report.check(
        "TC-51", "Exactly one tower light element is lit",
        lit == 1,
        f"{lit} elements lit, expected 1",
    )

    # State value is in range
    state = data["holding"][STATE_REG]
    report.check(
        "TC-ST", "Reported state is a defined value",
        state in STATE_NAMES,
        f"state register reads {state}, not in 0..5",
    )

    # Fault code is a defined value
    fault = data["holding"][FAULT_REG]
    report.check(
        "TC-FC", "Reported fault code is a defined value",
        fault in FAULT_NAMES,
        f"fault register reads {fault}, not a documented code",
    )

    # Counter consistency: pass + reject == total
    h = data["holding"]
    report.check(
        "TC-34", "Pass count plus reject count equals total count",
        h[4] + h[5] == h[3],
        f"pass {h[4]} + reject {h[5]} != total {h[3]}",
    )

    # Red light agrees with fault code
    report.check(
        "TC-50", "Red tower light agrees with the fault code",
        data["coils"][4] == (fault != 0),
        f"red light {data['coils'][4]}, fault code {fault}",
    )

    # Run command agrees with state
    running_states = (2, 3, 4)
    report.check(
        "TC-RC", "Run command agrees with the reported state",
        data["coils"][0] == (state in running_states),
        f"run command {data['coils'][0]} in state "
        f"{STATE_NAMES.get(state)}",
    )

    print("\nNot covered here -- run these manually, see test_plan.md:")
    for case in ("TC-01 start edge", "TC-10 NC wiring", "TC-11 E-stop",
                 "TC-20 jam timers", "TC-30 vision trigger",
                 "TC-32 reject diverter", "TC-40 ramp inhibit"):
        print(f"  - {case}")

    return report.summary()


# --- Entry point --------------------------------------------------------

def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("mode", choices=["monitor", "test"])
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=502)
    ap.add_argument("--interval", type=float, default=0.5)
    args = ap.parse_args()

    client = ModbusTcpClient(args.host, port=args.port)
    if not client.connect():
        sys.exit(f"Cannot connect to {args.host}:{args.port}. "
                 "Is the OpenPLC runtime started?")

    try:
        if args.mode == "monitor":
            monitor(client, args.interval)
        else:
            ok = run_tests(client)
            sys.exit(0 if ok else 1)
    finally:
        client.close()


if __name__ == "__main__":
    main()

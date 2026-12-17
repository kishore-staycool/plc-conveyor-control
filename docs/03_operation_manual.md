# Operation Manual

3-Station Conveyor Control System
For: line operators and maintenance technicians

---

## 1. Controls

| Control | Colour | What it does |
|---|---|---|
| **START** | Green | Starts the belt. Only works when the tower light is amber. |
| **STOP** | Red | Stops the belt with a controlled 2-second slowdown. |
| **EMERGENCY STOP** | Red mushroom | Stops everything at once. Latches down. Twist to release. |
| **RESET** | Blue | Clears a fault after you have fixed the cause. |

---

## 2. Tower Light

| Light | Meaning | What to do |
|---|---|---|
| **Green** | Running normally, parts are coming through | Nothing |
| **Amber** | Stopped and ready, **or** running but no parts arriving | Press START, or check why upstream has stopped feeding |
| **Red** | Fault. Belt is stopped | Read the fault code on the HMI, fix it, press RESET |

---

## 3. Starting the Line

1. Check the tower light is **amber**. If it is red, go to section 5.
2. Check the reject bin is not full.
3. Check nothing is sitting on the belt or in the diverter.
4. Press **START**.
5. The belt takes about 3 seconds to reach speed. The light turns green once
   parts are flowing.

---

## 4. Stopping the Line

**Normal stop:** Press **STOP**. The belt slows over about 2 seconds and the
light turns amber. Parts already on the belt stay where they are.

**Emergency stop:** Hit the mushroom button. Everything stops immediately and
the light turns red. Use this only for a real emergency: a controlled stop is
gentler on the parts and the gearbox.

To recover from an emergency stop:

1. Make the area safe.
2. Twist the mushroom button clockwise until it pops out.
3. Press **RESET**.
4. Press **START**.

---

## 5. Fault Codes

The code appears on the HMI. Find it below, fix the cause, then press RESET.

### 10 — Emergency stop activated
Someone has hit an emergency stop button.
→ Make the area safe, twist the button to release it, press RESET.

### 11 — VFD fault
The motor drive has shut itself down.
→ Look at the drive's own display. It shows a code of its own, usually
overload, overtemperature, or a phase loss. Note that code before resetting,
because it tells maintenance the real cause. If it comes back straight away,
stop and call maintenance.

### 12 — Vision system not ready
The camera has stopped responding.
→ Check the camera has power and its ready light is on. Check the cable into
the control panel. Do not bypass this fault: with the camera down, bad parts
go through uninspected.

### 20 — Jam at infeed
A part has sat at the infeed sensor for more than 8 seconds.
→ Stop, clear the part by hand, check nothing is catching at the belt edge,
press RESET.

### 21 — Jam at inspect station
A part has sat at the inspect station for more than 6 seconds.
→ Clear the part. Check the part is not snagging on the camera bracket.
Press RESET.

### 22 — Jam at outfeed
A part has sat at the outfeed for more than 5 seconds.
→ Clear the part. **Also check the diverter is not stuck out.** A diverter
that has failed extended will jam every part that reaches it, so you will see
this fault repeat until it is fixed. Press RESET.

### 30 — Drive not reaching set speed
The motor is turning slower than commanded.
→ Usually a slipping belt, an overloaded line, or a loose coupling. Check
belt tension. Call maintenance if the belt looks correct.

---

## 6. Changing the Belt Speed

Speed is set as a percentage on the HMI, from 20% to 100%.

- The line will not accept a value below 20%. The belt stalls under load
  below that.
- Changes take effect immediately while running. You do not need to stop.
- Higher speed means a shorter window for the camera. If reject counts climb
  after you speed the line up, bring the speed back down.

---

## 7. Counters

Three counters are shown on the HMI:

- **Total** — parts that reached the outfeed
- **Pass** — parts that passed inspection
- **Reject** — parts diverted to the reject bin

A reject rate that climbs steadily usually means an upstream process has
drifted, not that the camera is wrong. Report it rather than clearing it.

To zero the counters, stop the line to amber, then press **RESET**. Counters
cannot be zeroed while running or while a fault is active.

---

## 8. Routine Checks

**Every shift**

- Reject bin not full
- Diverter moves freely, not stuck out
- Camera ready light on
- All three tower light elements work

**Weekly**

- Belt tension
- Sensor lenses at the inspect and outfeed stations wiped clean
- Emergency stop function tested: press it, confirm the belt stops and
  code 10 appears

---

## 9. What Not To Do

- **Do not bypass a sensor** to clear a jam fault. The fault is telling you
  something is physically stuck.
- **Do not jumper out the emergency stop circuit.** It is wired normally
  closed on purpose: that is what makes a cut cable stop the machine.
- **Do not reset repeatedly** to get past a fault that keeps returning. Note
  the code and call maintenance.

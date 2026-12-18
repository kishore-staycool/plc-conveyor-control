# Sysmac Studio simulation – setup and test steps

## Setup (once)
1. New Project → Controller → CPU **NX1P2-9024DT** (any NX/NJ works).
2. Programming → POUs → Programs → right-click → Add → **ST** program, name it `Conveyor_Control`.
3. Open its variable table. Enter every line of `Variables_Sysmac.tsv` (Name, Data Type, Initial Value, Comment).
   You can try pasting the rows from Excel; if the columns do not line up, type them.
4. Paste `Conveyor_Control_Sysmac.st` into the ST editor.
5. Configurations and Setup → Task Settings → assign the program to the **primary periodic task** (or a periodic task set to 20 ms).
6. Project → **Check All Programs** (F7) → fix any errors (send them to me).
7. Simulation → **Run** (Ctrl+Shift+W) → open a Watch Tab and add all the variables.

## Make it healthy first
In the Watch Tab, set these TRUE (they are normally-closed / ready signals):
`EStop_NC`, `StopPB_NC`, `VFD_Fault_NC`, `Vision_Ready`
→ `State` should go **0 → 1** (IDLE), `Light_Amber` = TRUE.

## Test cases (screenshot each for your portfolio)
| # | Do this | Expect |
|---|---|---|
| 1 | Pulse `StartPB` TRUE→FALSE | State 2 (3 s) → 3, `VFD_Run` TRUE, `VFD_SpeedRef` = 6000, green light |
| 2 | Set `HMI_SpeedSetpoint` = 5, then 500 | `VFD_SpeedRef` = 2000, then 10000 (clamped) |
| 3 | Set `StopPB_NC` FALSE, then TRUE again | State 4 (2 s) → 1, `VFD_Run` FALSE |
| 4 | Start again. Set `EStop_NC` FALSE | State 5, `FaultCode` 10, red light |
| 5 | `EStop_NC` TRUE, pulse `ResetPB` | State 0 → 1. Start needed again (no jump to RUNNING) |
| 6 | Running. Set `S2_Inspect` TRUE and leave it | After 6 s: `FaultCode` 21 |
| 7 | Running. Set `SIM_VFD_Loopback` FALSE | `FaultCode` 30 at once (**proves FIX 1**) |
| 8 | Running. `Vision_Ready` FALSE | `FaultCode` 12 |
| 9 | Running, `Vision_Pass` FALSE. Pulse `S1_Infeed`, then `S2_Inspect`, wait ≥0.1 s, then pulse `S3_Outfeed` | `Reject_Solenoid` pulses 0.5 s, `HMI_RejectCount` +1 |
| 10 | Same as 9 with `Vision_Pass` TRUE | No reject, `HMI_PassCount` +1, `HMI_CycleTime_ms` > 0 |
| 11 | Running, no `S1_Infeed` for 30 s | Amber instead of green, **no fault** (starvation is advisory) |
| 12 | In IDLE, pulse `ResetPB` | All three counters reset to 0 |

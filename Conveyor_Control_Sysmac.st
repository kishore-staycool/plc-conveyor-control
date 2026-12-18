(*
    Conveyor_Control  -  Omron Sysmac Studio port (NX1P2 / NX102 / NJ)
    --------------------------------------------------------------------
    Paste this into the ST editor of a Program (POU) named Conveyor_Control.
    Variables are NOT declared here: enter them in the program's variable
    table (see Variables_Sysmac.tsv). Sysmac has no AT %IX addressing and no
    CONFIGURATION block - I/O goes in the I/O Map, the task in Task Settings.

    Changes vs the OpenPLC version:
      FIX 1  Fault 30 (VFD speed deviation) could never fire: it required
             RampTimer.Q, which is always FALSE in RUNNING. Removed.
      FIX 2  Vision verdict was latched on the same scan the trigger fired,
             before the camera answered. Now latched on the FALLING edge of
             the trigger pulse.
      FIX 3  Transit time clamped to 32767 ms so the INT cannot wrap negative.
      SIM    SIM_VFD_Loopback: when TRUE, speed feedback follows the reference
             so the line can run in the simulator without a real drive.
*)

(* ===== SECTION 1 - SAFETY AND INPUT CONDITIONING ===== *)

SafetyOK := EStop_NC AND VFD_Fault_NC;

IF SIM_VFD_Loopback THEN
    VFD_SpeedFB := VFD_SpeedRef;
END_IF;

StartEdge(Clk := StartPB);
ResetEdge(Clk := ResetPB);
S1_RiseEdge(Clk := S1_Infeed);
S2_Edge(Clk := S2_Inspect);
S3_Edge(Clk := S3_Outfeed);

IF HMI_SpeedSetpoint < MIN_SPEED_PCT THEN
    SpeedDemand := MIN_SPEED_PCT;
ELSIF HMI_SpeedSetpoint > MAX_SPEED_PCT THEN
    SpeedDemand := MAX_SPEED_PCT;
ELSE
    SpeedDemand := HMI_SpeedSetpoint;
END_IF;

IF StartEdge.Q AND (State = 1) THEN
    RunRequest := TRUE;
END_IF;

IF (NOT StopPB_NC) OR (NOT SafetyOK) THEN
    RunRequest := FALSE;
END_IF;


(* ===== SECTION 2 - FAULT DETECTION ===== *)

JamTimer_S1(In := S1_Infeed  AND (State = 3), PT := JAM_TIME_S1);
JamTimer_S2(In := S2_Inspect AND (State = 3), PT := JAM_TIME_S2);
JamTimer_S3(In := S3_Outfeed AND (State = 3), PT := JAM_TIME_S3);

StarveTimer(In := (NOT S1_Infeed) AND (State = 3), PT := STARVE_TIME);

IF NOT EStop_NC THEN
    FaultCode := 10;
ELSIF NOT VFD_Fault_NC THEN
    FaultCode := 11;
ELSIF (State = 3) AND (NOT Vision_Ready) THEN
    FaultCode := 12;
ELSIF JamTimer_S1.Q THEN
    FaultCode := 20;
ELSIF JamTimer_S2.Q THEN
    FaultCode := 21;
ELSIF JamTimer_S3.Q THEN
    FaultCode := 22;
ELSIF (State = 3)                                             (* FIX 1 *)
      AND (ABS(VFD_SpeedFB - VFD_SpeedRef) > SPEED_TOLERANCE) THEN
    FaultCode := 30;
END_IF;

IF FaultCode <> 0 THEN
    State := 5;
END_IF;


(* ===== SECTION 3 - STATE MACHINE ===== *)

CASE State OF

    0:  (* INIT *)
        VFD_Run      := FALSE;
        VFD_SpeedRef := 0;
        RunRequest   := FALSE;
        IF SafetyOK THEN
            State := 1;
        END_IF;

    1:  (* IDLE *)
        VFD_Run      := FALSE;
        VFD_SpeedRef := 0;
        IF RunRequest THEN
            State := 2;
        END_IF;

    2:  (* STARTING *)
        VFD_Run      := TRUE;
        VFD_SpeedRef := SpeedDemand * 100;
        IF NOT RunRequest THEN
            State := 4;
        ELSIF RampTimer.Q THEN
            State := 3;
        END_IF;

    3:  (* RUNNING *)
        VFD_Run      := TRUE;
        VFD_SpeedRef := SpeedDemand * 100;
        IF NOT RunRequest THEN
            State := 4;
        END_IF;

    4:  (* STOPPING *)
        VFD_SpeedRef := 0;
        IF StopRampTimer.Q THEN
            VFD_Run := FALSE;
            State   := 1;
        END_IF;

    5:  (* FAULT - latched *)
        VFD_Run      := FALSE;
        VFD_SpeedRef := 0;
        RunRequest   := FALSE;
        IF ResetEdge.Q AND SafetyOK
           AND (NOT JamTimer_S1.Q)
           AND (NOT JamTimer_S2.Q)
           AND (NOT JamTimer_S3.Q) THEN
            FaultCode := 0;
            State     := 0;
        END_IF;

END_CASE;

RampTimer(In := (State = 2), PT := RAMP_TIME);
StopRampTimer(In := (State = 4), PT := STOP_RAMP_TIME);


(* ===== SECTION 4 - PART TRACKING, INSPECTION AND REJECT ===== *)

IF S1_RiseEdge.Q AND (State = 3) THEN
    PartInTransit := TRUE;
END_IF;

CycleTimer(In := PartInTransit, PT := T#60s);

TriggerPulse(In := S2_Edge.Q AND (State = 3), PT := TRIGGER_WIDTH);
Vision_Trigger := TriggerPulse.Q;

(* FIX 2: latch the verdict when the trigger pulse ENDS, so the camera
   has had TRIGGER_WIDTH to evaluate the part. *)
TriggerFall(Clk := TriggerPulse.Q);
IF TriggerFall.Q THEN
    RejectThisPart := NOT Vision_Pass;
END_IF;

RejectPulse(In := S3_Edge.Q AND RejectThisPart, PT := REJECT_WIDTH);
Reject_Solenoid := RejectPulse.Q;

CountReset := ResetEdge.Q AND (State = 1);
TotalCounter (CU := S3_Edge.Q,                          Reset := CountReset, PV := 32000);
PassCounter  (CU := S3_Edge.Q AND (NOT RejectThisPart), Reset := CountReset, PV := 32000);
RejectCounter(CU := S3_Edge.Q AND RejectThisPart,       Reset := CountReset, PV := 32000);

IF S3_Edge.Q THEN
    (* FIX 3: convert ns -> ms and clamp into INT range *)
    TransitMs := ULINT_TO_LINT(TimeToNanoSec(CycleTimer.ET) / 1000000);
    IF TransitMs > 32767 THEN
        TransitMs := 32767;
    END_IF;
    HMI_CycleTime_ms := LINT_TO_INT(TransitMs);
    PartInTransit    := FALSE;
    RejectThisPart   := FALSE;
END_IF;


(* ===== SECTION 5 - INDICATION AND HMI PUBLISH ===== *)

Light_Red   := (State = 5);
Light_Green := (State = 3) AND (NOT StarveTimer.Q);
Light_Amber := (State = 1) OR (State = 2) OR (State = 4)
               OR ((State = 3) AND StarveTimer.Q);

HMI_State       := State;
HMI_FaultCode   := FaultCode;
HMI_TotalCount  := TotalCounter.CV;
HMI_PassCount   := PassCounter.CV;
HMI_RejectCount := RejectCounter.CV;

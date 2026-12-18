(*
    ============================================================================
    PROGRAM : Conveyor_Control
    TARGET  : OpenPLC Runtime (IEC 61131-3 Structured Text)
    PURPOSE : 3-station conveyor line control with VFD speed control,
              vision-based reject, jam detection and fault state machine.

    Reviewed against docs/01_control_specification.md
    I/O addresses defined in docs/02_io_list.md
    ============================================================================
*)

PROGRAM Conveyor_Control
VAR
    (* ------------------------------------------------------------------
       DIGITAL INPUTS  (see docs/02_io_list.md for wiring and sensor types)
       NOTE: StopPB and EStop are wired NORMALLY CLOSED (fail-safe).
             Signal is TRUE when the circuit is healthy / not pressed.
       ------------------------------------------------------------------ *)
    StartPB         AT %IX0.0 : BOOL;   (* NO  momentary push button        *)
    StopPB_NC       AT %IX0.1 : BOOL;   (* NC  momentary push button        *)
    EStop_NC        AT %IX0.2 : BOOL;   (* NC  mushroom head, latching      *)
    ResetPB         AT %IX0.3 : BOOL;   (* NO  momentary push button        *)
    S1_Infeed       AT %IX0.4 : BOOL;   (* Inductive prox, station 1        *)
    S2_Inspect      AT %IX0.5 : BOOL;   (* Diffuse photoelectric, station 2 *)
    S3_Outfeed      AT %IX0.6 : BOOL;   (* Retro-reflective, station 3      *)
    Vision_Pass     AT %IX0.7 : BOOL;   (* Vision system PASS verdict       *)
    Vision_Ready    AT %IX1.0 : BOOL;   (* Vision system heartbeat / ready  *)
    VFD_Fault_NC    AT %IX1.1 : BOOL;   (* VFD healthy relay, NC contact    *)

    (* ------------------------------------------------------------------
       DIGITAL OUTPUTS
       ------------------------------------------------------------------ *)
    VFD_Run         AT %QX0.0 : BOOL;   (* Run command to VFD digital input *)
    Reject_Solenoid AT %QX0.1 : BOOL;   (* Pneumatic diverter, station 3    *)
    Light_Green     AT %QX0.2 : BOOL;   (* Tower light: running             *)
    Light_Amber     AT %QX0.3 : BOOL;   (* Tower light: idle / starved      *)
    Light_Red       AT %QX0.4 : BOOL;   (* Tower light: fault               *)
    Vision_Trigger  AT %QX0.5 : BOOL;   (* Trigger pulse to vision system   *)

    (* ------------------------------------------------------------------
       ANALOG I/O
       ------------------------------------------------------------------ *)
    VFD_SpeedRef    AT %QW0   : INT;    (* 0..10000 = 0..100% of base speed *)
    VFD_SpeedFB     AT %IW0   : INT;    (* Actual speed feedback from VFD   *)

    (* ------------------------------------------------------------------
       HMI / SCADA INTERFACE  (Modbus holding registers and coils)
       Mapped in docs/04_modbus_map.md
       ------------------------------------------------------------------ *)
    HMI_SpeedSetpoint   AT %QW1  : INT;    (* Operator speed demand, 0..100  *)
    HMI_State           AT %QW2  : INT;    (* Current state machine state    *)
    HMI_TotalCount      AT %QW3  : INT;    (* Parts past outfeed             *)
    HMI_PassCount       AT %QW4  : INT;    (* Parts that passed inspection   *)
    HMI_RejectCount     AT %QW5  : INT;    (* Parts diverted to reject bin   *)
    HMI_FaultCode       AT %QW6  : INT;    (* Active fault code, 0 = none    *)
    HMI_CycleTime_ms    AT %QW7  : INT;    (* Last part infeed-to-outfeed    *)

    (* ------------------------------------------------------------------
       STATE MACHINE
       0 = INIT     power-up, waiting for first scan to settle
       1 = IDLE     safe and ready, motor stopped
       2 = STARTING VFD ramping up to setpoint
       3 = RUNNING  normal production
       4 = STOPPING controlled ramp down
       5 = FAULT    latched fault, requires reset
       ------------------------------------------------------------------ *)
    State           : INT := 0;
    PrevState       : INT := -1;
    StateFirstScan  : BOOL;

    (* ------------------------------------------------------------------
       FAULT CODES  (written to HMI_FaultCode)
       0  no fault
       10 emergency stop activated
       11 VFD fault relay dropped out
       12 vision system not ready
       20 jam at station 1 (infeed)
       21 jam at station 2 (inspect)
       22 jam at station 3 (outfeed)
       30 VFD failed to reach commanded speed
       ------------------------------------------------------------------ *)
    FaultCode       : INT := 0;

    (* ---- Edge detection ---- *)
    StartEdge       : R_TRIG;
    ResetEdge       : R_TRIG;
    S2_Edge         : R_TRIG;
    S3_Edge         : R_TRIG;
    S1_RiseEdge     : R_TRIG;
    TriggerFall     : F_TRIG;   (* falling edge of vision trigger *)

    (* ---- Jam detection timers: part must clear each station in time ---- *)
    JamTimer_S1     : TON;
    JamTimer_S2     : TON;
    JamTimer_S3     : TON;

    (* ---- Other timers ---- *)
    StarveTimer     : TON;   (* no part at infeed = line starved           *)
    RampTimer       : TON;   (* allow VFD time to reach speed              *)
    TriggerPulse    : TP;    (* vision trigger one-shot                    *)
    RejectPulse     : TP;    (* diverter extend time                       *)
    CycleTimer      : TON;   (* measures infeed-to-outfeed transit         *)
    StopRampTimer   : TON;   (* controlled stop ramp down                  *)

    (* ---- Counters ---- *)
    TotalCounter    : CTU;
    PassCounter     : CTU;
    RejectCounter   : CTU;

    (* ---- Internal working variables ---- *)
    SafetyOK        : BOOL;      (* all safety circuits healthy            *)
    RunRequest      : BOOL;      (* latched operator run request           *)
    SpeedDemand     : INT;       (* clamped operator setpoint, 0..100      *)
    PartInTransit   : BOOL;      (* a part is between infeed and outfeed   *)
    RejectThisPart  : BOOL;      (* current part failed inspection         *)
    TransitMs       : DINT;      (* transit time before INT clamp          *)

    (* ---- Tunable parameters ---- *)
    JAM_TIME_S1     : TIME := T#8s;
    JAM_TIME_S2     : TIME := T#6s;
    JAM_TIME_S3     : TIME := T#5s;
    STARVE_TIME     : TIME := T#30s;
    RAMP_TIME       : TIME := T#3s;
    STOP_RAMP_TIME  : TIME := T#2s;
    TRIGGER_WIDTH   : TIME := T#100ms;
    REJECT_WIDTH    : TIME := T#500ms;
    MIN_SPEED_PCT   : INT  := 20;    (* below this the belt stalls         *)
    MAX_SPEED_PCT   : INT  := 100;
    SPEED_TOLERANCE : INT  := 1500;  (* allowed VFD feedback error, counts *)
END_VAR


(* ===========================================================================
   SECTION 1 - SAFETY AND INPUT CONDITIONING
   Evaluated every scan, before any state logic. Safety is never gated by
   the state machine: a safety fault must be able to stop the line from any
   state, including during a ramp.
   =========================================================================== *)

SafetyOK := EStop_NC AND VFD_Fault_NC;

StartEdge(CLK := StartPB);
ResetEdge(CLK := ResetPB);
S1_RiseEdge(CLK := S1_Infeed);
S2_Edge(CLK := S2_Inspect);
S3_Edge(CLK := S3_Outfeed);

(* Clamp the operator speed setpoint into a range the belt can physically
   sustain. An operator typing 0 or 500 into the HMI must not be able to
   stall the belt or overspeed the gearbox. *)
IF HMI_SpeedSetpoint < MIN_SPEED_PCT THEN
    SpeedDemand := MIN_SPEED_PCT;
ELSIF HMI_SpeedSetpoint > MAX_SPEED_PCT THEN
    SpeedDemand := MAX_SPEED_PCT;
ELSE
    SpeedDemand := HMI_SpeedSetpoint;
END_IF;

(* Run request latch: Start sets it, Stop or a safety trip clears it.
   StopPB_NC is TRUE when NOT pressed, so pressing Stop makes it FALSE. *)
IF StartEdge.Q AND (State = 1) THEN
    RunRequest := TRUE;
END_IF;

IF (NOT StopPB_NC) OR (NOT SafetyOK) THEN
    RunRequest := FALSE;
END_IF;

(* Detect entry into a new state so one-shot actions can run on first scan *)
StateFirstScan := (State <> PrevState);
PrevState := State;


(* ===========================================================================
   SECTION 2 - FAULT DETECTION
   Jam timers only arm while the line is actually moving. A part sitting on
   a sensor with the belt stopped is not a jam.
   =========================================================================== *)

JamTimer_S1(IN := S1_Infeed  AND (State = 3), PT := JAM_TIME_S1);
JamTimer_S2(IN := S2_Inspect AND (State = 3), PT := JAM_TIME_S2);
JamTimer_S3(IN := S3_Outfeed AND (State = 3), PT := JAM_TIME_S3);

(* Starvation is an advisory condition, not a fault. The line stays
   available but the amber light tells the operator upstream has stopped. *)
StarveTimer(IN := (NOT S1_Infeed) AND (State = 3), PT := STARVE_TIME);

(* Priority order matters: safety faults outrank process faults so the
   operator sees the root cause, not a downstream symptom. *)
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
ELSIF (State = 3)
      AND (ABS(VFD_SpeedFB - VFD_SpeedRef) > SPEED_TOLERANCE) THEN
    FaultCode := 30;
END_IF;

(* Any non-zero fault code forces the state machine into FAULT *)
IF FaultCode <> 0 THEN
    State := 5;
END_IF;


(* ===========================================================================
   SECTION 3 - STATE MACHINE
   =========================================================================== *)

CASE State OF

    (* ---- 0 : INIT ------------------------------------------------------
       Hold everything de-energised for one pass so inputs settle before
       any decision is made. Prevents a false jam or fault on power-up. *)
    0:
        VFD_Run      := FALSE;
        VFD_SpeedRef := 0;
        RunRequest   := FALSE;
        IF SafetyOK THEN
            State := 1;
        END_IF;

    (* ---- 1 : IDLE ------------------------------------------------------
       Safe and ready. Motor stopped, waiting for Start. *)
    1:
        VFD_Run      := FALSE;
        VFD_SpeedRef := 0;
        IF RunRequest THEN
            State := 2;
        END_IF;

    (* ---- 2 : STARTING --------------------------------------------------
       Command the VFD and give it RAMP_TIME to reach speed before the
       speed-deviation fault is allowed to arm. *)
    2:
        VFD_Run      := TRUE;
        VFD_SpeedRef := SpeedDemand * 100;
        IF NOT RunRequest THEN
            State := 4;
        ELSIF RampTimer.Q THEN
            State := 3;
        END_IF;

    (* ---- 3 : RUNNING ---------------------------------------------------
       Normal production. Speed changes from the HMI take effect live. *)
    3:
        VFD_Run      := TRUE;
        VFD_SpeedRef := SpeedDemand * 100;
        IF NOT RunRequest THEN
            State := 4;
        END_IF;

    (* ---- 4 : STOPPING --------------------------------------------------
       Controlled ramp to zero rather than dropping the run command, so the
       part on the belt is not thrown by the deceleration. *)
    4:
        VFD_SpeedRef := 0;
        IF StopRampTimer.Q THEN
            VFD_Run := FALSE;
            State   := 1;
        END_IF;

    (* ---- 5 : FAULT -----------------------------------------------------
       Latched. Motor off. Clears only on a Reset press with every fault
       condition physically cleared first. *)
    5:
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

(* Ramp timers run outside the CASE so their IN condition is evaluated
   every scan regardless of which branch executed. *)
RampTimer(IN := (State = 2), PT := RAMP_TIME);
StopRampTimer(IN := (State = 4), PT := STOP_RAMP_TIME);


(* ===========================================================================
   SECTION 4 - PART TRACKING, INSPECTION AND REJECT
   =========================================================================== *)

(* A part entering the infeed starts the transit clock *)
IF S1_RiseEdge.Q AND (State = 3) THEN
    PartInTransit := TRUE;
END_IF;

CycleTimer(IN := PartInTransit, PT := T#60s);

(* Trigger the vision system as the part arrives at the inspect station *)
TriggerPulse(IN := S2_Edge.Q AND (State = 3), PT := TRIGGER_WIDTH);
Vision_Trigger := TriggerPulse.Q;

(* Latch the verdict while the part travels from inspect to outfeed.
   Read on the falling edge of the trigger so the camera has settled. *)
TriggerFall(CLK := TriggerPulse.Q);
IF TriggerFall.Q THEN
    RejectThisPart := NOT Vision_Pass;
END_IF;

(* At the outfeed, divert or pass, then count *)
RejectPulse(IN := S3_Edge.Q AND RejectThisPart, PT := REJECT_WIDTH);
Reject_Solenoid := RejectPulse.Q;

TotalCounter(CU := S3_Edge.Q, R := ResetEdge.Q AND (State = 1), PV := 32000);
PassCounter(CU := S3_Edge.Q AND (NOT RejectThisPart),
            R := ResetEdge.Q AND (State = 1), PV := 32000);
RejectCounter(CU := S3_Edge.Q AND RejectThisPart,
              R := ResetEdge.Q AND (State = 1), PV := 32000);

(* Close out the part: record transit time and clear the tracking flags *)
IF S3_Edge.Q THEN
    TransitMs := TIME_TO_DINT(CycleTimer.ET);
    IF TransitMs > 32767 THEN
        TransitMs := 32767;
    END_IF;
    HMI_CycleTime_ms := DINT_TO_INT(TransitMs);
    PartInTransit    := FALSE;
    RejectThisPart   := FALSE;
END_IF;


(* ===========================================================================
   SECTION 5 - OPERATOR INDICATION AND HMI PUBLISH
   =========================================================================== *)

Light_Red   := (State = 5);
Light_Green := (State = 3) AND (NOT StarveTimer.Q);
Light_Amber := (State = 1) OR (State = 2) OR (State = 4)
               OR ((State = 3) AND StarveTimer.Q);

HMI_State       := State;
HMI_FaultCode   := FaultCode;
HMI_TotalCount  := TotalCounter.CV;
HMI_PassCount   := PassCounter.CV;
HMI_RejectCount := RejectCounter.CV;

END_PROGRAM


CONFIGURATION Config0
    RESOURCE Res0 ON PLC
        TASK Main(INTERVAL := T#20ms, PRIORITY := 0);
        PROGRAM Inst0 WITH Main : Conveyor_Control;
    END_RESOURCE
END_CONFIGURATION

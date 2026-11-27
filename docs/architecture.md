# Architecture

The project lives in two repositories: a public showcase with the FPGA
design, the interfaces, the protocol, the documents and the results, and a
private core with the control firmware, the design scripts and the
simulation rig. The code layout below says which part is where.

## System

```mermaid
flowchart LR
  HOST[Host PC<br/>python -m crane.host] <-->|UART 115200<br/>ASCII lines| MAIN
  subgraph PS[Zynq-7000 PS, Cortex-A9, bare metal]
    MAIN[main loop<br/>line parser, telemetry] <-->|mailbox / ring| TICK[200 Hz timer interrupt<br/>app_tick]
  end
  TICK <-->|AXI4-Lite| IO
  subgraph PL[Zynq-7000 PL]
    IO[crane_io<br/>snapshot, debounce,<br/>inhibit, watchdog]
    IO --- DEC[2 x quad_decoder]
    IO --- SPI[dac_spi_tx]
  end
  DEC --- ENC[trolley and<br/>pendulum encoders]
  IO --- SW[reference switch,<br/>overtravel switches,<br/>drive ready]
  SPI --> DAC[AD5662 + bipolar stage<br/>+/-10 V] --> DRV[servo drive<br/>force mode]
  IO -->|enable| DRV
  DRV --> AX[trolley + load]
  ESTOP[e-stop and overtravel<br/>switch chain] -.->|STO, hardwired| DRV
```

The dashed path is the machine's safety function. It does not pass through
this design: the controller can be wrong without disabling it
([safety concept](safety/safety-concept.md)).

## What runs where, and why

| Function | Where | Reason |
|---|---|---|
| Encoder decoding, snapshot of both counters and inputs | FPGA | both axes sampled in the same clock; no missed edges at any CPU load |
| Overtravel inhibit, watchdog | FPGA | must work when the software does not; they can only force zero force and drop the enable |
| DAC frame timing | FPGA | data-sheet timing independent of interrupts |
| Reference, controller, monitoring, state machine | 200 Hz interrupt | one owner of the state; deterministic order every tick |
| Protocol, telemetry formatting | main loop | slow and variable work outside the interrupt |

## Control tick (5 ms)

1. Snapshot: one register write latches both counters and the inputs.
2. Alpha-beta trackers update position and speed of trolley and load angle.
3. A pending command from the mailbox is executed (the state has one owner).
4. Supervisor step: reference, controller, monitoring, state transitions.
5. DAC code and drive enable written, watchdog kicked (only if the tick completes).
6. Every second tick a telemetry entry goes into the ring for the main loop.

## Control structure

```mermaid
flowchart LR
  P[trapezoid<br/>whole ticks] --> Z[ZV shaper<br/>2 impulses, 149 ticks] --> S[sway model<br/>expected load angle]
  Z --> FF[feedforward<br/>M a - m g alpha + c v]
  S --> FF
  Z --> E((-))
  S --> E
  T[alpha-beta trackers<br/>x, v, alpha, omega] --> E
  E --> K[state feedback K<br/>LQR or PID gains<br/>+ integral, anti-windup] --> U((+)) --> F[force, limit 23.75 N]
  FF --> U
```

Control law: `u = u_ff - K [x - x_r, v - v_r, alpha - alpha_r, omega - omega_r, integral(x - x_r)]`.
The LQR gains come from a discrete Riccati solution on the linearised model
with integral state (Bryson weights, `python/crane/design.py`, core); the PID
vector has zero angle gains and three poles at 1.2 Hz for the rigid mass.
Without the shaper the expected load angle is set to zero, because the sway
of an unshaped profile never ends in the model. The integrator starts from
zero with every MOVE, HOME and ENABLE, is kept when a move ends, and is
frozen while the output is saturated in the direction it would push further.

## State machine

```mermaid
stateDiagram-v2
  [*] --> DISABLED
  DISABLED --> IDLE: ENABLE, not referenced
  DISABLED --> READY: ENABLE, referenced
  IDLE --> HOME_SEEK: HOME
  READY --> HOME_SEEK: HOME
  HOME_SEEK --> HOME_BACKOFF: switch actuated
  HOME_BACKOFF --> HOME_CENTER: switch released, x = -0.45 m
  HOME_CENTER --> READY: reference done
  READY --> MOVING: MOVE
  MOVING --> READY: reference done
  MOVING --> STOPPING: STOP
  HOME_CENTER --> STOPPING: STOP
  STOPPING --> READY: reference done
  HOME_SEEK --> IDLE: STOP
  HOME_BACKOFF --> IDLE: STOP
  FAULT --> DISABLED: RESET
```

Not drawn: every enabled state goes to FAULT on a monitored condition, and to
DISABLED on DISABLE. Seek and back-off run a speed loop; centring, moves and
stops run the position controller.

| Command | Accepted in | Refused with |
|---|---|---|
| ENABLE | DISABLED | INTERLOCK: drive not ready, overtravel input, latched fault, FPGA fault flag |
| DISABLE | any state except DISABLED, FAULT | STATE |
| HOME | IDLE, READY | STATE |
| MOVE x | READY (so only when referenced) | STATE; RANGE if abs(x) > 0.42 m |
| STOP | MOVING, HOME_CENTER (ramp); HOME_SEEK, HOME_BACKOFF (to IDLE) | STATE |
| RESET | FAULT | INTERLOCK while an overtravel input is active |
| MODE, SHAPER | DISABLED, IDLE, READY (READY: restarts the hold at the current position) | STATE |

## Monitoring

Each condition sets a latched fault bit (`FLT_*` in `crane_types.h`), the
state goes to FAULT, the drive enable goes off and the DAC to zero force.
Limits are in `firmware/include/crane_params.h` (core), generated from the
Python design. The soft-limit monitor is armed only once the trolley is inside the
working window, because the reference switch edge lies outside it.

## Fixed-point formats

| Quantity | Format | Why |
|---|---|---|
| positions, speeds, angles, forces, gains | Q16.16, int32 | 15 um / 15 urad resolution, enough for the controller inputs |
| tracker state | counts, Q32.32, int64 | the measurement enters exactly; one trolley count (20 um) is only 1.3 LSB of Q16.16 |
| sway model state | Q2.30, int32 | the model is almost undamped; Q16.16 rounding added up to 0.02 deg |
| position integrator | Q16.46, int64 | 1 count x 5 ms is below one Q16.16 LSB |
| shaper and model coefficients | Q2.30 | |
| count to unit scale factors | Q8.24 | |

Arithmetic saturates; right shifts round to nearest with a portable
arithmetic shift (`fx.h`). Profile planning uses exact integer arithmetic
with the speed and acceleration limits as fractions.

## Interfaces

- Registers: `firmware/include/crane_io.h` and `hw/rtl/crane_io.vhd`
  (ID, CTRL, STATUS with write-1-to-clear flags, INPUTS, snapshot registers,
  DAC, DAC_SENT, WDOG with kick and clear keys).
- Host protocol: `$BODY*CS` lines, CS = XOR of the body. Commands `ENABLE`,
  `DISABLE`, `HOME`, `MOVE,<mm>`, `STOP`, `RESET`, `MODE,LQR|PID`,
  `SHAPER,ON|OFF`; replies `$ACK,<cmd>` / `$NAK,<cmd>,<reason>`; telemetry
  `$TEL,seq,state,faults,x_um,v_um_s,a_mdeg,w_mdeg_s,f_mN,xref_um` at 100 Hz.

## Code layout

| Path | Content | Repository |
|---|---|---|
| `hw/rtl`, `hw/sim` | `quad_decoder`, `dac_spi_tx`, `crane_io` (AXI4-Lite); testbench, AD5662 interface model with timing checks, mutation check | public |
| `firmware/include`, `firmware/src` | interfaces (`crane_types.h`, `crane_io.h`, `proto.h`, `fx.h`), fixed-point primitives, line protocol, FPGA driver | public |
| | trackers, reference, controller, supervisor, control tick, generated parameters | core |
| `firmware/tests` | unit tests of the public modules, register model of `crane_io` | public |
| | unit tests of the control modules | core |
| `firmware/host` | C interface of the protocol for the host tests | public |
| `firmware/sil`, `firmware/port/zynq` | C interface for the simulation rig; bare-metal glue (timer interrupt, UART), compile-checked against stubs only | core |
| `python/crane` | interface names, host tool, protocol binding, condition-monitoring analysis | public |
| | plant model, design, simulation rig, inspection runs | core |
| `python/scripts` | condition-monitoring report | public |
| | parameter generator, characterisation, inspection data | core |
| `data` | feature vectors of the condition-monitoring study | public |
| `tools/trace.py` | traceability matrix and verification summary | both |

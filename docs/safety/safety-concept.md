# Safety concept

## Position

This design is the functional controller of the trolley axis: positioning,
sway damping and fault monitoring. It is not a safety-related part of a
control system in the sense of EN ISO 13849-1, and no performance level is
claimed. The safety functions of the machine are assumed to exist outside
it and must not depend on it:

- Emergency stop acting on the drive's safe torque off (STO, IEC 61800-5-2),
  hardwired, with the brakes and stop category the crane's risk assessment
  requires (EN 60204-1, EN IEC 60204-32 for hoisting machines).
- Overtravel switches with positive-opening NC contacts in the same STO
  chain, and end buffers rated for the worst coasting speed.

The controller's monitoring reduces how often those functions are needed
and how much energy is left when they act. It is not credited as a risk
reduction measure.

## Measures in this design

| Measure | Where | Reaction |
|---|---|---|
| Watchdog, 20 ms | FPGA | drive enable off, zero force, without software |
| Overtravel inhibit, NC inputs, no debounce on activation | FPGA | force towards the active switch replaced by zero |
| Enable interlocks: drive ready, no overtravel input, no latched fault, no FPGA fault flag | firmware | ENABLE refused |
| Monitoring: soft limits, following error, overspeed, load angle, encoder errors, drive ready, homing timeout, DAC overrun | firmware | latched FAULT: enable off, zero force |
| Reference validity: encoder error drops the homing reference | firmware | MOVE refused until homed again |
| No restart after reset or RESET | FPGA, firmware | zero force and enable off until an explicit ENABLE |

Each measure has a test, see [traceability](../results/traceability.md).

## Fault reaction and its limits

Today every fault ends in stop category 0: the enable goes off and the axis
coasts. Measured in the SIL rig ([results](../results/sil-results.md)):

- reversed drive polarity: detected after 34 mm at 0.74 m/s during a move,
  159 mm total travel including coasting; during homing 0.03 m in total;
- a hard push on the load (25 N for 0.3 s): detected by the sway limit, the
  trolley then coasts 0.87 m.

So from near a soft limit the trolley can still reach the overtravel switch
and the end buffer after a detected fault. That is acceptable only with the
external safety functions above. Two improvements are on the roadmap: a
category 1 stop for faults with healthy sensors and drive, and the overspeed
check as a safety-rated speed function (SLS) in the drive if the risk
assessment requires a credited measure.

## If a credited safety function were required

The work would change in kind, not in amount: specification of the safety
function, architecture category, MTTFD, DCavg and CCF per EN ISO 13849-1,
safety-rated components (or a drive with SLS), software developed and
verified to the standard's process requirements, and validation on the
machine. The verification habits in this project (requirements trace,
static analysis, coverage, fault injection) are a starting point for that,
not a substitute.

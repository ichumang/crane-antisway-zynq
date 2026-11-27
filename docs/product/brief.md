# Product brief: anti-sway positioning axis

## Problem

On an overhead crane the load hangs on a rope and swings after every
acceleration. Operators wait for it to settle or damp it by hand with
counter-moves. Waiting costs cycle time; a swinging load near people or
racks is a hazard; manual damping depends on the operator's skill.

## Users

- Machine builders who integrate the axis controller into a crane or a
  gantry handling system.
- Commissioning and service engineers who tune, check and repair it.
- Operators, indirectly: they send moves and see the load arrive still.

## What this increment delivers

One trolley axis, lab scale (1 m travel, 0.6 kg load, 0.55 m rope), on a
Zynq-7000: FPGA I/O, bare-metal firmware, host tool. Point-to-point moves
with sway suppression, homing, monitoring, and a serial interface with
telemetry. Everything is verified in simulation; see the
[verification summary](../results/verification.md).

## Success measures

| Measure | Target (requirement) | Result in simulation |
|---|---|---|
| Time until the load is still after a 0.6 m move | < 3.5 s (SWR-10) | 2.7 s |
| Sway left when the move command ends | as low as possible | 0.16 deg (LQR alone: 6.7 deg) |
| Rope length or payload off the design value | settled < 6 s (SWR-11) | 5.1 s worst case |
| Runaway after a wiring error (reversed polarity) | detected early (SWR-13) | homing: 55 ms, 30 mm in total; during a move: 135 ms, 159 mm in total |

## Out of scope

Hoist axis, second horizontal axis, the crane's safety functions,
certification, real-time operating system, field-bus interface. The
reasons and the order in which they would come are in the
[roadmap](roadmap.md).

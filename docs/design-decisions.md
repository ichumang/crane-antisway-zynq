# Design decisions

Each entry: what was decided, why, and the evidence. Numbers come from
[results/sil-results.md](results/sil-results.md) unless marked as measured
during development.

## 1. Snapshot, inhibit and watchdog in the FPGA; the FPGA can only force zero

Both encoder counters and the inputs are latched by one register write, so
trolley position and load angle belong to the same instant. The overtravel
inhibit and the watchdog act without software. Neither can start a non-zero
output on its own: they replace the DAC code by 0x8000 and drop the drive
enable. After a limit switch is released the FPGA does not re-send the last
command; the next tick does. These are additional measures, not the safety
function (decision 10, [safety concept](safety/safety-concept.md)).

Evidence: testbench HW-07, HW-10, HW-11; mutation check (15 of 15 injected
RTL faults detected, including "zero-force check uses the requested code"
and "watchdog clear accepted with enable on").

## 2. Model-free alpha-beta trackers instead of a model-based observer

A Kalman filter or Luenberger observer needs rope length and payload, which
change in crane use. A critically damped alpha-beta tracker per encoder
needs neither. Cost: more lag than an observer with a correct model.

## 3. Tracker bandwidth set by closed-loop stability, not by noise

The lag of the trackers sits inside the LQR loop. A linear model of the
complete loop (plant, both trackers, integrator on the estimate;
`design.closed_loop`, core repository) gives the bounds: theta = 0.5 (trolley) and 0.7 (load
angle) are stable for rope length 0.65 x to 4 x; faster trackers
(theta 0.8 / 0.8) make the loop unstable (spectral radius 1.0018) although
they have less lag. Below 0.65 x rope length the loop is unstable;
this is a documented limit, kept true by a test in the core repository.

## 4. ZV input shaping plus a model of the expected sway

The reference is shaped by a zero-vibration shaper (two half-amplitude
impulses half a pendulum period apart). The same shaped acceleration drives
a model of the load angle, and the controller tracks that angle instead of
fighting it; the inverse model gives the feedforward force.

Evidence (0.6 m move): ZV + LQR settles in 2.7 s with 0.16 deg sway left
when the command ends; LQR alone 3.7 s and 6.7 deg. Over three rope lengths
and three distances ZV + LQR settled within 6 s in 9 of 9 runs, LQR alone in
7, ZV + PID in 3, PID in 1. The PID result on the 0.6 m move alone looks good
(3.8 s) only because the deceleration of that move starts about one pendulum
period after the acceleration, so the two swings cancel.
Cost of the shaper: the move ends 0.745 s later, and a STOP has the delayed
half of the motion still to run (about 150 mm at full speed).

## 5. Fixed-point formats chosen per state, checked back-to-back

Interfaces are Q16.16. Two states needed more: the tracker state (now
counts in Q32.32, measurement exact) and the sway model state (Q2.30).
Found during development with the back-to-back test (same encoder counts
into the firmware and into the double-precision design): rounding a 20 um
encoder count to Q16.16 before the tracker added speed noise of up to about
1 mm/s, and rounding the almost undamped sway model state every tick added
about 0.09 N rms to the force. After the change: at most 27 mN, at most
10 mN rms over all four modes. The profile planner, the last floating-point
code in the firmware, now uses exact integer arithmetic; a 2000-case
property test in the core repository checks it equals the exact rational
design calculation.

## 6. Overspeed monitor, added after fault injection

Injecting a reversed drive polarity in the SIL rig showed that the
following-error and speed-loop monitors were too slow for a runaway during
homing: the fault was caught by the sway limit after 310 ms at 1.7 m/s, and
the trolley coasted to 0.93 m, past the overtravel switch at 0.48 m. An
overspeed check on the estimated speed (0.1 m/s while idle or homing,
0.6 m/s while positioning, 10 ms) catches it after 55 ms at 0.22 m/s; the
trolley stops at 0.13 m. The figure in the results shows both runs.

## 7. Following-error limit from data: 70 mm

The LQR deliberately lets the trolley deviate from its reference to damp
the load, most without the shaper: up to 49 mm in normal operation (short
rope, short move). The first limit (30 mm) tripped on fault-free moves. The
limit is 70 mm for 200 ms; runaways are covered faster by decision 6.

## 8. Robustness requirement SWR-11 set after analysis

The ZV shaper is tuned to the design rope length. At 1.5 x rope length the
settle time grows from 2.7 s to 5.1 s (the LQR removes the remaining
1.2 deg). The limit in SWR-11 was set to 6 s after this result. If the
product needs a variable rope length (hoist), the next step is a shaper
that is robust to frequency error (ZVD, one more half period of delay) or
shaper and sway model scheduled on the hoist position.

## 9. Soft limits armed inside the working window

The reference switch edge (-0.45 m) is outside the soft limits (+/-0.42 m)
so that normal moves never actuate it. The soft-limit monitor is therefore
armed only once the trolley has entered the window after homing; before
that the overtravel switches still apply.

## 10. Every fault ends in stop category 0, for now

Any fault switches the drive enable off and the axis coasts. For faults
where sensors and drive can no longer be trusted (encoder, watchdog, drive
not ready) that is the right reaction. For faults with a healthy axis it
can be worse than a controlled stop: after a hard push on the load
(25 N for 0.3 s) the sway monitor trips and the trolley coasts 0.87 m. A
category 1 stop (ramp to standstill, then disable) for those faults is on
the [roadmap](product/roadmap.md).

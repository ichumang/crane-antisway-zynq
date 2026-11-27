# Requirements

Scope: one trolley axis of a lab-scale overhead crane with a load hanging on
a rope, driven by a servo drive in force (torque) mode. Design values are in
`python/crane/params.py` (core repository). IDs are referenced by the tests; the matrix in
[results/traceability.md](results/traceability.md) is generated from the
test logs.

The safety functions of the machine (emergency stop, safe torque off on the
overtravel switches) are not part of this design; see
[safety/safety-concept.md](safety/safety-concept.md).

| ID | Requirement | Verified by |
|---|---|---|
| SWR-01 | Control tick at 200 Hz: per tick one snapshot of both encoder counters and the inputs taken in the same FPGA clock, one DAC write, one watchdog kick. Register map as in `firmware/include/crane_io.h`, 32-bit accesses only. | C, VHDL |
| SWR-02 | Encoder inputs: x4 decoding, 32-bit counters, input filter against short glitches, illegal transitions (both channels changed) latched as an error flag. | VHDL |
| SWR-03 | Force command: AD5662 frame (24 bit, normal mode) within the data-sheet timing; code 0x8000 is zero force, commands limited to +/-23.75 N; a code overwritten before it was sent is flagged. | C, VHDL |
| SWR-04 | Watchdog in the FPGA: 20 ms without a kick while the drive enable is requested switches the enable off and sends zero force, without software; the trip is cleared only with the enable request off. | C, VHDL, SIL |
| SWR-05 | Overtravel inputs are NC contacts (open reads as "at limit"). Activation takes effect without debounce delay, release after the debounce time (1 ms default). Force towards an active switch is replaced by zero in the FPGA, also for a code already on the DAC. | VHDL, SIL |
| SWR-06 | Homing: seek the reference switch at 0.05 m/s, back off at 0.01 m/s; the switch edge defines x = -0.45 m; then centre at x = 0. Done within 30 s from any start position; reference error below 0.1 mm. | C, SIL |
| SWR-07 | Point-to-point moves within +/-0.42 m on a trapezoidal profile in whole ticks: speed at most 0.4 m/s, acceleration at most 1.0 m/s^2, ending exactly on the target. | C, Python |
| SWR-08 | No floating point in the firmware; saturating fixed-point arithmetic. On the same sensor data the force command stays within 50 mN of the double-precision design. | C, Python |
| SWR-09 | Control mode selectable when not moving: PID (trolley only) or LQR (trolley and load), each with or without ZV input shaping. | C, Python |
| SWR-10 | Performance, ZV + LQR, design plant, 0.6 m move: settled (error < 1 mm, sway < 0.5 deg) within 3.5 s; error < 0.5 mm after 10 s; peak force < 50 % of the drive maximum. | SIL |
| SWR-11 | Robustness with fixed parameters: rope length 0.7 to 1.5 x and payload 0.5 to 1.5 x of the design values: no fault, settled within 6 s. Linear closed loop including the trackers stable for rope length 0.7 to 3 x. | Python, SIL |
| SWR-12 | Commands are accepted only in the states of the state table ([architecture](architecture.md)). ENABLE is refused without drive ready, with an active overtravel input, a latched fault or an FPGA fault flag. MOVE only when referenced and READY, with a target within +/-0.42 m. | C, SIL |
| SWR-13 | Monitoring: overtravel input, soft limit +/-0.43 m, following error 70 mm for 200 ms, overspeed for 10 ms (0.6 m/s in position modes, 0.1 m/s idle and homing), load angle 25 deg, encoder error, watchdog trip, drive not ready for 10 ms, homing timeout, DAC overrun. Any of them: FAULT, drive enable off, zero force, latched until RESET; RESET refused while an overtravel input is active. Normal operation stays at least 15 % below each limit. | C, SIL |
| SWR-14 | STOP during a move: the reference ramps down at 1.0 m/s^2, then the position is held. | C, SIL |
| SWR-15 | Host protocol: ASCII lines with XOR checksum, ACK or NAK for every command, telemetry at 100 Hz in integer units; malformed lines are rejected. | C, Python |
| SWR-16 | Commands from the UART main loop reach the control tick through a one-slot mailbox; a second command is refused until the first has been executed. | C, Python |
| SWR-17 | An encoder error, also with the drive disabled, invalidates the homing reference; other faults keep it. | C, SIL |
| SWR-18 | The position integrator has no dead band from the fixed-point resolution; static error below 0.5 mm 10 s after a move. | C, SIL |
| SWR-19 | Start-up: the control tick does not start with a wrong FPGA image (ID register); after reset the DAC outputs zero force and the drive enable is off. | C, VHDL |

C: firmware unit tests. VHDL: GHDL testbench and mutation check.
Python: design and back-to-back tests. SIL: software-in-the-loop tests with
the firmware around the plant model.

Values that were set after first results, and why: the following-error limit
(70 mm, decision 7) and the 6 s settle limit of SWR-11 (decision 8). See
[design-decisions.md](design-decisions.md).

# Risk assessment excerpt (EN ISO 12100 method)

Hazards that the controller influences. Scope: one trolley axis with a
hanging load, operator outside the travel area during automatic moves.
Severity and probability are not rated here: that needs the real machine
and its use. Numbers: [SIL results](../results/sil-results.md).

| # | Hazard / situation | Cause | Measure in this design | Residual risk, further measures |
|---|---|---|---|---|
| H1 | Load swings into people or objects after a move | sway from acceleration | ZV + LQR: 0.16 deg left at the end of a 0.6 m move; load-angle limit 25 deg | grows with rope length off the design value (5.1 s settle at 1.5 x); keep the area clear during moves |
| H2 | Trolley runs away | drive or DAC wired with the wrong sign, e.g. after a drive exchange | overspeed monitor: 55 ms during homing, 135 ms during a move | up to 0.16 m travel including coasting; check polarity at reduced force limit after any drive work ([bring-up](../bring-up.md)); end buffers rated for at least 0.75 m/s |
| H3 | Trolley hits the end of travel | wrong target, control error | targets limited to +/-0.42 m, soft-limit monitor, FPGA inhibit at the overtravel switches | the overtravel switches in the STO chain are the safety function (outside this design) |
| H4 | Force stays applied while the software hangs | software fault, interrupt blocked | FPGA watchdog, 20 ms | none known in simulation; verify on hardware |
| H5 | Wrong position or angle feedback | cable break, noise, lost counts | input filter, illegal-transition flag: ENCODER fault and reference dropped | an encoder that stops counting without an illegal transition is caught only by following error or overspeed; a frozen angle encoder is not detected |
| H6 | Drive loses its power stage | drive fault | drive-ready input: fault within 10 ms | drive's own protection |
| H7 | Unexpected start | power-up, reset, RESET command | zero force and enable off after reset; RESET goes to DISABLED; ENABLE is a separate command with interlocks | operator procedure for ENABLE |
| H8 | Uncontrolled coasting after a fault, load still moving | stop category 0 for every fault | none yet | 0.87 m coasting after a hard push on the load; category 1 stop planned ([roadmap](../product/roadmap.md)) |
| H9 | Wrong command executed | corrupted serial line, command in the wrong state | checksum, ACK/NAK, state table | host-side confirmation of moves |
| H10 | Mismatch between FPGA image and firmware | wrong bitstream after an update | ID register checked before the tick starts | version both in the release process |

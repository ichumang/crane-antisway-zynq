# Bring-up checklist

Not executed: nothing in this project has run on hardware. Order of the first
power-up on a board, each step with what must be seen before the next.

1. **FPGA alone.** Load the bitstream, read ID (0x43524E31). DAC output at
   mid-scale (0 V after the bipolar stage), drive enable low.
2. **Inputs.** Actuate each switch by hand and read INPUTS. Unplug one
   overtravel switch: it must read as active (NC contact).
3. **Encoders.** Move trolley and load by hand, read the snapshot registers:
   sign and scale (50 000 counts/m, 10 000 counts/rev). No ENC_ERR flags.
4. **Watchdog.** Firmware running, drive enable requested, halt the CPU in
   the debugger: enable must drop within 20 ms and the DAC go to 0 V.
5. **Drive at reduced force.** Set the force limit (`design.F_LIMIT`, core
   repository) to 10 %, regenerate the header, ENABLE, HOME. Watch the first metres of the seek: if the
   trolley moves the wrong way, the overspeed fault must stop it; then fix
   the polarity before anything else.
6. **Overtravel inhibit.** With the trolley parked near a switch, actuate
   the switch by hand and command force towards it: DAC_SENT must stay 0x8000.
7. **Full force, moves.** Restore the force limit; short moves first, then
   the 0.6 m move; compare telemetry with the SIL results.
8. **Parameters.** Measure rope length, payload and friction; if they differ
   from `params.py` (core repository), regenerate the header and repeat the
   SIL tests first.

# Roadmap

## Done (this project)

- One axis: FPGA I/O peripheral, firmware, host protocol, SIL rig.
- Four control modes compared; ZV + LQR as the default.
- Monitoring with fault injection; overspeed check added from its findings.
- Back-to-back check of the fixed-point firmware against the design.
- Condition-monitoring experiment on simulated telemetry.

## Next: first hardware

| Item | Why | Exit criterion |
|---|---|---|
| Vivado block design, pin constraints, timing closure | runs only in simulation today | bitstream with no timing violations |
| Bring-up on a board ([checklist](../bring-up.md)) | nothing has run on hardware | all eight steps passed, logs kept |
| Parameter identification (friction, rope, payload) | the plant values are assumptions | SIL results repeated with measured values |
| Category 1 stop for faults with healthy sensors and drive | coasting after a sway or following fault (decision 10) | ramp to standstill, then disable; SIL fault tests extended |

## Later: product decisions first

| Item | Depends on |
|---|---|
| Rope-length scheduling of shaper and sway model, or a ZVD shaper | whether the product has a hoist axis (decision 8) |
| Second horizontal axis (gantry) | customer configuration |
| Safety-rated speed monitoring (SLS in the drive) | the machine's risk assessment |
| Field-bus interface instead of the serial protocol | the integrators' PLC platform |
| Condition monitoring on field data | access to machines in use; the simulated study only shows the method |

## Open technical items

- Speed limit as a move parameter (the inspection run of the condition
  monitoring covers only the constant-speed third of the travel).
- Static hunting of up to about 0.15 mm from integral action against
  Coulomb friction; a dead band on the integrator or friction feedforward
  would remove it at some cost in accuracy.
- Force rounding: about 10 mN rms from Q16.16 inputs; below the noise of a
  typical analog drive input, revisit with real drive data.

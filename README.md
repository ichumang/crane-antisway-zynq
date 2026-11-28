# crane-antisway-zynq

[![ci](https://github.com/ichumang/crane-antisway-zynq/actions/workflows/ci.yml/badge.svg)](https://github.com/ichumang/crane-antisway-zynq/actions/workflows/ci.yml)

Anti-sway positioning for one trolley axis of an overhead crane on a Xilinx
Zynq-7000: an FPGA I/O peripheral, fixed-point C firmware and host tools,
with the requirements, safety and verification records that go with them.

> **Status:** engineering reference, verified in simulation only. Nothing in
> this project has run on hardware. The controller is not a safety function;
> see the [safety concept](docs/safety/safety-concept.md).

## What is here and what is not

This repository is the public part of the project. Everything in it builds
and runs here:

- the FPGA peripheral in VHDL, with its testbench, an AD5662 timing model and a mutation check;
- the firmware interfaces, the line protocol, the FPGA driver and the fixed-point primitives, with unit tests;
- the host tool, tested against the firmware's own protocol code;
- the condition-monitoring study, rebuilt here from the published feature vectors;
- requirements, architecture, design decisions, safety and product documents, and the results.

The control firmware (estimators, motion reference, controller, state
machine), the design scripts and the simulation rig are in a private core
repository. Their results are published here: the
[software-in-the-loop results](docs/results/sil-results.md) and the core
column of the [traceability matrix](docs/results/traceability.md). The core
is available for review on request.

## Results

Runs in this repository (`make all`):

| Check | Result |
|---|---|
| Firmware unit tests of the public modules (C99, `-Werror`, AddressSanitizer + UBSan) | 47 checks pass |
| FPGA testbench (GHDL, AXI master, encoder stimulus, AD5662 timing model) | 38 checks pass; 15 of 15 injected RTL faults detected |
| Host tests: protocol against the firmware code, condition-monitoring study | 20 pass |
| Coverage of the public firmware sources | 91.4 % lines, 71.3 % branches |
| Condition monitoring: 1 N local drag on the rail found by the learned baseline / the isolation forest | 97 % / 30 % of runs |

From the private core repository, commit `fac659cef30d` (published results):

| Check | Result |
|---|---|
| All tests of the core | 150 C checks, 73 host tests; coverage 97.8 % lines, 86.5 % branches |
| 0.6 m move, ZV + LQR, design plant | load still after 2.7 s; 0.16 deg sway left when the command ends |
| Rope length 0.7 to 1.5 x, payload 0.5 to 1.5 x, parameters fixed | settled within 5.1 s, no fault |
| Fixed-point firmware against the double-precision design, same sensor data | force within 27 mN (10 mN rms) |
| Reversed drive polarity during homing (fault injection) | stopped after 55 ms; without the overspeed check added for it, the trolley ran past the overtravel switch |
| Requirements without a passing test, here or in the core | none ([traceability](docs/results/traceability.md)) |

Known limits: the input shaper is tuned to one rope length; every fault ends
in an uncontrolled coast (stop category 0); below 0.65 x the design rope
length the loop is unstable. All three are in the
[design decisions](docs/design-decisions.md) and the [roadmap](docs/product/roadmap.md).

![0.6 m move with four control modes](docs/results/figures/moves.png)

## Architecture

```mermaid
flowchart LR
  HOST[host tool] <-->|UART, checksummed lines| PS[Cortex-A9<br/>200 Hz control tick<br/>main loop]
  PS <-->|AXI4-Lite| PL[FPGA: crane_io<br/>encoders, snapshot,<br/>overtravel inhibit, watchdog,<br/>DAC SPI]
  PL --> DRV[servo drive, force mode] --> AX[trolley + hanging load]
  AX --> PL
```

Trapezoidal reference, zero-vibration input shaper and a model of the
expected load angle feed an LQR state controller with integral action;
alpha-beta trackers estimate speed and swing rate from the encoders. The
FPGA latches both encoders in the same clock and can force zero force and
drop the drive enable on its own. [Architecture](docs/architecture.md),
[design decisions](docs/design-decisions.md).

## Where to look

| Topic | Files |
|---|---|
| FPGA peripheral and its verification | `hw/rtl/crane_io.vhd`, `hw/sim/tb_crane_io.vhd`, `hw/sim/mutation_check.py` |
| Interfaces and register map | `firmware/include/crane_types.h`, `crane_io.h`, `proto.h` |
| Fixed-point primitives, protocol, FPGA driver | `firmware/src/fx.c`, `proto.c`, `crane_io.c` |
| Host tool tested against the firmware code | `python/crane/host.py`, `python/tests/test_protocol.py` |
| Control design and its limits | [design decisions](docs/design-decisions.md), [results](docs/results/sil-results.md) |
| Requirements and traceability | [requirements](docs/requirements.md), [traceability](docs/results/traceability.md), `tools/trace.py` |
| Safety engineering | [safety concept](docs/safety/safety-concept.md), [risk assessment](docs/safety/risk-assessment.md), [standards map](docs/safety/standards.md) |
| Product | [brief](docs/product/brief.md), [roadmap](docs/product/roadmap.md), [bring-up checklist](docs/bring-up.md) |
| Condition monitoring: physics and statistics against machine learning | `python/crane/monitoring.py`, `data/`, [results](docs/results/condition-monitoring.md) |

## Running it

Linux with gcc, make, GHDL, cppcheck and Python 3.10 or newer:

```sh
sudo apt-get install ghdl cppcheck
pip install -r requirements.txt
make all          # under a minute
```

`make all` fails if a test fails or a requirement has neither a passing test
here nor a passing test in the published core summary. Host tool for a real
device: `python -m crane.host --port /dev/ttyUSB0 ENABLE HOME "MOVE 200"`
(run from `python/`, needs pyserial).

## Not in this project

The Vivado block design and pin constraints, the bipolar output stage
behind the DAC, and the parameters of a real machine. The register
interface they connect to is defined in `firmware/include/crane_io.h` and
`hw/rtl/crane_io.vhd`.

## Tooling

Developed with AI coding assistance. All results above come from the
automated tests of this repository and of the core repository.

## License

MIT for the contents of this repository, see [LICENSE](LICENSE). Not a
safety component.

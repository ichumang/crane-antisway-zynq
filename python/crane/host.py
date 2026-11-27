"""Host side of the UART line protocol (firmware/src/proto.c).

Lines are ASCII: `$BODY*CS\\r\\n`, CS = XOR of the body bytes as two hex
digits. Host -> device: ENABLE, DISABLE, HOME, MOVE,<mm>, STOP, RESET,
MODE,LQR|PID, SHAPER,ON|OFF. Device -> host: $ACK,<cmd>, $NAK,<cmd>,<reason>
and $TEL,... at 100 Hz with integer units (um, mdeg, mN).

Command line use (needs pyserial):  python -m crane.host --port /dev/ttyUSB0 HOME "MOVE 250"
"""

from __future__ import annotations

import argparse
import sys
from dataclasses import dataclass
from functools import reduce

from .api import STATES, fault_names

ARG_COMMANDS = {"MOVE"}
FIXED = {"MODE": {"LQR", "PID"}, "SHAPER": {"ON", "OFF"}}
PLAIN = {"ENABLE", "DISABLE", "HOME", "STOP", "RESET"}


def checksum(body: str) -> int:
    return reduce(lambda c, ch: c ^ ord(ch), body, 0)


def frame(body: str) -> str:
    return f"${body}*{checksum(body):02X}\r\n"


def command_line(text: str) -> str:
    """'MOVE 250' -> '$MOVE,250*xx\\r\\n'. Raises ValueError for bad input."""
    parts = text.upper().split()
    if not parts:
        raise ValueError("empty command")
    name, args = parts[0], parts[1:]
    if name in PLAIN and not args:
        return frame(name)
    if name in ARG_COMMANDS and len(args) == 1:
        mm = int(args[0])
        if not -1000 <= mm <= 1000:
            raise ValueError("MOVE target must be within +/-1000 mm")
        return frame(f"MOVE,{mm}")
    if name in FIXED and len(args) == 1 and args[0] in FIXED[name]:
        return frame(f"{name},{args[0]}")
    raise ValueError(f"unknown command: {text!r}")


@dataclass(frozen=True)
class Telemetry:
    seq: int
    state: str
    faults: list[str]
    x_m: float
    v_m_s: float
    a_deg: float
    w_deg_s: float
    f_n: float
    x_ref_m: float


@dataclass(frozen=True)
class Reply:
    ok: bool
    command: str
    reason: str = ""


def parse_line(line: str) -> Telemetry | Reply:
    line = line.strip()
    if not line.startswith("$") or "*" not in line:
        raise ValueError("format")
    body, cs = line[1:].rsplit("*", 1)
    if len(cs) != 2 or int(cs, 16) != checksum(body):
        raise ValueError("checksum")
    f = body.split(",")
    if f[0] == "TEL" and len(f) == 10:
        v = [int(x) for x in (f[1], f[2])] + [int(f[3], 16)] + [int(x) for x in f[4:]]
        return Telemetry(seq=v[0], state=STATES[v[1]], faults=fault_names(v[2]),
                         x_m=v[3] * 1e-6, v_m_s=v[4] * 1e-6, a_deg=v[5] * 1e-3,
                         w_deg_s=v[6] * 1e-3, f_n=v[7] * 1e-3, x_ref_m=v[8] * 1e-6)
    if f[0] == "ACK" and len(f) == 2:
        return Reply(True, f[1])
    if f[0] == "NAK" and len(f) == 3:
        return Reply(False, f[1], f[2])
    raise ValueError("unknown line")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Send commands, print replies and telemetry.")
    ap.add_argument("--port", required=True)
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--seconds", type=float, default=5.0, help="listen time after the last command")
    ap.add_argument("commands", nargs="*", help='e.g. ENABLE HOME "MOVE 250"')
    args = ap.parse_args(argv)
    try:
        import serial  # pyserial, optional dependency
    except ImportError:
        print("pyserial is required: pip install pyserial", file=sys.stderr)
        return 2
    import time

    with serial.Serial(args.port, args.baud, timeout=0.1) as port:
        for c in args.commands:
            port.write(command_line(c).encode())
        end = time.monotonic() + args.seconds
        while time.monotonic() < end:
            raw = port.readline().decode(errors="replace")
            if not raw:
                continue
            try:
                print(parse_line(raw))
            except ValueError as e:
                print(f"bad line ({e}): {raw!r}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())

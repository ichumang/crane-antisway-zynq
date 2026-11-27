"""Names and bits of the firmware's public interface, read from
firmware/include/crane_types.h so the host tools cannot drift from it."""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TYPES_H = ROOT / "firmware" / "include" / "crane_types.h"


def _enum(text: str, first: str) -> list[str]:
    body = text[text.index(first):]
    body = body[:body.index("}")]
    names = re.findall(r"^\s*([A-Z][A-Z0-9_]*)\s*(?:=\s*0)?\s*,?", body, flags=re.M)
    return [n.split("_", 1)[1] for n in names if not n.endswith("_COUNT")]


_TEXT = TYPES_H.read_text()
STATES = _enum(_TEXT, "ST_DISABLED")
COMMANDS = _enum(_TEXT, "CMD_NONE")
REPLIES = _enum(_TEXT, "REPLY_OK")
PARSE = ["OK", "FORMAT", "CHECKSUM", "UNKNOWN", "ARG"]       # parse_t in proto.h
FAULTS = {m.group(1): 1 << int(m.group(2))
          for m in re.finditer(r"#define FLT_(\w+)\s+\(1u << (\d+)\)", _TEXT)}


def fault_names(mask: int) -> list[str]:
    return [name for name, bit in FAULTS.items() if mask & bit]

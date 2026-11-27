"""ctypes binding of the firmware's line protocol (proto.c via
firmware/host/proto_shim.c), so host and firmware are tested against each
other. Build: `make proto-lib`."""

from __future__ import annotations

import ctypes as C
import os
from pathlib import Path

from .api import COMMANDS, PARSE, REPLIES

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_LIB = ROOT / "build" / "libcrane_proto.so"


class Proto:
    def __init__(self, lib: str | os.PathLike | None = None):
        path = Path(lib or os.environ.get("CRANE_PROTO_LIB", DEFAULT_LIB))
        if not path.exists():
            raise FileNotFoundError(f"{path} not found - run `make proto-lib`")
        L = self.lib = C.CDLL(str(path))
        i32, u32 = C.c_int32, C.c_uint32
        L.ps_parse.argtypes = [C.c_char_p, C.POINTER(i32), C.POINTER(i32)]
        L.ps_parse.restype = i32
        L.ps_reply_line.argtypes = [i32, i32, C.c_char_p, u32]
        L.ps_reply_line.restype = u32
        L.ps_parse_error_line.argtypes = [i32, C.c_char_p, u32]
        L.ps_parse_error_line.restype = u32
        L.ps_telemetry_line.argtypes = [C.POINTER(i32), C.c_char_p, u32]
        L.ps_telemetry_line.restype = u32
        L.ps_checksum.argtypes = [C.c_char_p, u32]
        L.ps_checksum.restype = u32
        for f in (L.ps_um, L.ps_mdeg, L.ps_milli):
            f.argtypes = [i32]
            f.restype = i32

    def parse(self, line: str) -> tuple[str, str, int]:
        cmd, arg = C.c_int32(), C.c_int32()
        r = self.lib.ps_parse(line.encode(), C.byref(cmd), C.byref(arg))
        return PARSE[r], COMMANDS[cmd.value], arg.value

    def reply_line(self, cmd: str, reply: str) -> str:
        buf = C.create_string_buffer(128)
        self.lib.ps_reply_line(COMMANDS.index(cmd), REPLIES.index(reply), buf, 128)
        return buf.value.decode()

    def parse_error_line(self, result: str) -> str:
        buf = C.create_string_buffer(128)
        self.lib.ps_parse_error_line(PARSE.index(result), buf, 128)
        return buf.value.decode()

    def telemetry_line(self, fields: list[int]) -> str:
        arr = (C.c_int32 * 9)(*fields)
        buf = C.create_string_buffer(128)
        self.lib.ps_telemetry_line(arr, buf, 128)
        return buf.value.decode()

    def checksum(self, body: str) -> int:
        return self.lib.ps_checksum(body.encode(), len(body))

    def um(self, q16: int) -> int:
        return self.lib.ps_um(q16)

    def mdeg(self, q16: int) -> int:
        return self.lib.ps_mdeg(q16)

    def milli(self, q16: int) -> int:
        return self.lib.ps_milli(q16)

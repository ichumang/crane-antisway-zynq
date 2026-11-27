"""Host tool against the firmware's protocol code (proto.c through
firmware/host/proto_shim.c): what one side writes, the other must read."""

from __future__ import annotations

import pytest
from hypothesis import given, settings
from hypothesis import strategies as st

from crane import host
from crane.api import FAULTS, STATES
from crane.proto_c import Proto


@pytest.fixture(scope="module")
def proto():
    return Proto()


@pytest.mark.req("SWR-15")
@pytest.mark.parametrize("text,cmd,arg_mm", [
    ("ENABLE", "ENABLE", 0), ("HOME", "HOME", 0), ("MOVE 250", "MOVE", 250),
    ("MOVE -420", "MOVE", -420), ("MODE PID", "MODE_PID", 0), ("MODE LQR", "MODE_LQR", 0),
    ("SHAPER OFF", "SHAPER_OFF", 0), ("SHAPER ON", "SHAPER_ON", 0),
    ("STOP", "STOP", 0), ("RESET", "RESET", 0), ("DISABLE", "DISABLE", 0),
])
def test_host_lines_parse_in_firmware(proto, text, cmd, arg_mm):
    res, c, arg = proto.parse(host.command_line(text))
    assert res == "OK" and c == cmd
    assert arg == round(arg_mm * 65.536)            # mm -> Q16.16 m


@pytest.mark.req("SWR-15")
@settings(max_examples=500, deadline=None)
@given(st.text(alphabet=st.characters(min_codepoint=32, max_codepoint=126), max_size=40))
def test_parser_rejects_garbage_without_crash(proto, text):
    res, _, _ = proto.parse(text)
    if res == "OK":                                 # only a valid frame may pass
        assert text.startswith("$") and "*" in text
        body, cs = text[1:].split("*", 1)
        assert int(cs[:2], 16) == host.checksum(body)


@pytest.mark.req("SWR-15")
@settings(max_examples=200, deadline=None)
@given(st.sampled_from(["HOME", "MOVE,100", "STOP", "MODE,LQR"]), st.integers(0, 255))
def test_wrong_checksum_rejected(proto, body, cs):
    if cs != host.checksum(body):
        assert proto.parse(f"${body}*{cs:02X}")[0] == "CHECKSUM"


@pytest.mark.req("SWR-15")
@settings(max_examples=200, deadline=None)
@given(st.text(alphabet=st.characters(min_codepoint=32, max_codepoint=126), max_size=60))
def test_checksum_same_on_both_sides(proto, body):
    assert proto.checksum(body) == host.checksum(body)


@pytest.mark.req("SWR-15")
def test_replies_round_trip(proto):
    assert host.parse_line(proto.reply_line("MOVE", "RANGE")) == host.Reply(False, "MOVE", "RANGE")
    assert host.parse_line(proto.reply_line("HOME", "OK")) == host.Reply(True, "HOME")
    assert host.parse_line(proto.reply_line("ENABLE", "INTERLOCK")) == host.Reply(False, "ENABLE", "INTERLOCK")
    for err in ("FORMAT", "CHECKSUM", "UNKNOWN", "ARG"):
        assert host.parse_line(proto.parse_error_line(err)) == host.Reply(False, "LINE", err)


i32 = st.integers(min_value=-2_000_000_000, max_value=2_000_000_000)


@pytest.mark.req("SWR-15")
@settings(max_examples=300, deadline=None)
@given(st.integers(0, 2**31 - 1), st.integers(0, len(STATES) - 1),
       st.integers(0, sum(FAULTS.values())), i32, i32, i32, i32, i32, i32)
def test_telemetry_round_trip(proto, seq, state, faults, x, v, a, w, f, xr):
    tel = host.parse_line(proto.telemetry_line([seq, state, faults, x, v, a, w, f, xr]))
    assert (tel.seq, tel.state) == (seq, STATES[state])
    assert set(tel.faults) == {n for n, b in FAULTS.items() if faults & b}
    assert tel.x_m == pytest.approx(x * 1e-6) and tel.x_ref_m == pytest.approx(xr * 1e-6)
    assert tel.v_m_s == pytest.approx(v * 1e-6) and tel.f_n == pytest.approx(f * 1e-3)
    assert tel.a_deg == pytest.approx(a * 1e-3) and tel.w_deg_s == pytest.approx(w * 1e-3)


UM_RANGE = 140_737_488          # largest Q16.16 value whose micrometre count fits in int32


@pytest.mark.req("SWR-15")
@settings(max_examples=300, deadline=None)
@given(st.integers(min_value=-UM_RANGE, max_value=UM_RANGE), st.integers(-(2**20), 2**20))
def test_unit_conversion_rounds_to_nearest(proto, q16, q16_angle):
    # firmware: integer arithmetic only; reference: exact value, rounded
    assert abs(proto.um(q16) - q16 / 65536 * 1e6) <= 0.5 + 1e-6
    assert abs(proto.milli(q16) - q16 / 65536 * 1e3) <= 0.5 + 1e-6
    # angles up to +/-16 rad: the rounded deg/rad constant adds < 0.01 mdeg
    assert abs(proto.mdeg(q16_angle) - q16_angle / 65536 * 57295.7795131) <= 0.51


@pytest.mark.req("SWR-15")
def test_unit_conversion_saturates_outside_int32(proto):
    assert proto.um(2**31 - 1) == 2**31 - 1
    assert proto.um(-(2**31) + 1) <= -(2**31) + 1


def test_command_line_input_checks():
    with pytest.raises(ValueError):
        host.command_line("MOVE 2000")
    with pytest.raises(ValueError):
        host.command_line("MODE XYZ")
    with pytest.raises(ValueError):
        host.parse_line("$ACK,HOME*00")

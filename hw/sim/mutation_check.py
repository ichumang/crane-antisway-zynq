"""Mutation check for the FPGA testbench.

Each mutant is one small, plausible design error in hw/rtl. The check passes
only if tb_crane_io passes the unmodified design and fails for every mutant:
a testbench that passes a broken design proves nothing.
"""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RTL = ["quad_decoder.vhd", "dac_spi_tx.vhd", "crane_io.vhd"]
SIM = [ROOT / "hw" / "sim" / "ad5662_model.vhd", ROOT / "hw" / "sim" / "tb_crane_io.vhd"]

# (file, requirement, description, anchor, replacement)
MUTANTS = [
    ("quad_decoder.vhd", "SWR-02", "count direction inverted",
     "              cnt <= cnt + 1;", "              cnt <= cnt - 1;"),
    ("quad_decoder.vhd", "SWR-02", "illegal transition not flagged",
     "              err_r <= '1';", "              err_r <= '0';"),
    ("quad_decoder.vhd", "SWR-02", "input filter bypassed",
     "        elsif a_cnt = G_FILTER - 1 then", "        elsif true then"),
    ("dac_spi_tx.vhd", "SWR-03", "frame one bit short",
     "              bits   <= 24;", "              bits   <= 23;"),
    ("dac_spi_tx.vhd", "SWR-03", "no SYNC high time between frames",
     "              sync_r <= '1';\n              state  <= S_GAP;",
     "              sync_r <= '1';\n              state  <= S_IDLE;"),
    ("dac_spi_tx.vhd", "SWR-03", "power-down bits not zero",
     "              shreg  <= \"000000\" & \"00\" & code;",
     "              shreg  <= \"000000\" & \"01\" & code;"),
    ("crane_io.vhd", "SWR-05", "inhibit direction swapped",
     "(neg = '1' and code < C_ZERO)", "(neg = '1' and code > C_ZERO)"),
    ("crane_io.vhd", "SWR-05", "overtravel activation debounced",
     "          elsif (i = I_NEG or i = I_POS) and in_sync(i) = '1' then",
     "          elsif false then"),
    ("crane_io.vhd", "SWR-04", "watchdog clear accepted with enable on",
     "elsif s_axi_wdata = C_CLEAR and amp_req = '0' then", "elsif s_axi_wdata = C_CLEAR then"),
    ("crane_io.vhd", "SWR-04", "watchdog runs while the enable is off",
     "        if amp_req = '0' then\n          wd_cnt <= 0;",
     "        if false then\n          wd_cnt <= 0;"),
    ("crane_io.vhd", "SWR-05", "zero-force check uses the requested code",
     "elsif gated(dac_sent, wd_trip", "elsif gated(dac_req, wd_trip"),
    ("crane_io.vhd", "SWR-01", "snapshot does not latch the inputs",
     "                  snap_in <= in_db;", "                  snap_in <= snap_in;"),
    ("crane_io.vhd", "SWR-02", "write-1-to-clear on the wrong bit",
     "                if s_axi_wdata(2) = '1' then\n                  st_enc0 <= '0';",
     "                if s_axi_wdata(3) = '1' then\n                  st_enc0 <= '0';"),
    ("crane_io.vhd", "SWR-03", "DAC overrun not flagged",
     "                  st_ovr <= '1';", "                  st_ovr <= '0';"),
    ("crane_io.vhd", "SWR-01", "byte writes accepted",
     "          if s_axi_wstrb = \"1111\" then", "          if true then"),
]


def run_tb(sources: dict[str, str]) -> bool:
    ghdl = shutil.which("ghdl")
    if ghdl is None:
        raise SystemExit("ghdl not found")
    with tempfile.TemporaryDirectory() as d:
        files = []
        for name in RTL:
            path = Path(d) / name
            path.write_text(sources[name])
            files.append(str(path))
        ana = subprocess.run([ghdl, "-a", "--std=08", f"--workdir={d}", *files, *map(str, SIM)],
                             capture_output=True, text=True)
        if ana.returncode != 0:
            raise SystemExit(f"mutant does not compile:\n{ana.stderr}")
        run = subprocess.run([ghdl, "-r", "--std=08", f"--workdir={d}", "tb_crane_io"],
                             capture_output=True, cwd=d, timeout=120)
        return run.returncode == 0


def main() -> int:
    original = {name: (ROOT / "hw" / "rtl" / name).read_text() for name in RTL}
    if not run_tb(original):
        print("FAIL MUT-00 [SWR-03]: unmodified design does not pass")
        return 1
    killed = 0
    for name, req, what, old, new in MUTANTS:
        if original[name].count(old) != 1:
            print(f"FAIL MUT [{req}]: anchor not unique or missing in {name}: {what}")
            return 1
        mutated = dict(original)
        mutated[name] = original[name].replace(old, new, 1)
        passed = run_tb(mutated)
        killed += not passed
        print(f"{'PASS' if not passed else 'FAIL'} MUT [{req}]: "
              f"{name}: '{what}' {'detected' if not passed else 'NOT detected'}")
    print(f"mutation check: {killed}/{len(MUTANTS)} mutants detected")
    return 0 if killed == len(MUTANTS) else 1


if __name__ == "__main__":
    sys.exit(main())

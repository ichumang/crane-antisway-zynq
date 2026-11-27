-- tb_crane_io.vhd
--
-- Self-checking testbench for crane_io: AXI4-Lite master procedures,
-- quadrature encoder stimulus, switch inputs and an AD5662 interface model.
-- Generics are scaled down (debounce 50 clocks, watchdog 30 us) so the run
-- takes seconds; the logic is the same as with the production values.
--
-- Test IDs (referenced in docs/results/traceability.md):
--   HW-01 ID register                     HW-08 counter clear
--   HW-02 state after reset               HW-09 input conditioning
--   HW-03 DAC frames and timing           HW-10 overtravel inhibit
--   HW-04 counting, both encoders         HW-11 watchdog
--   HW-05 illegal transition flag         HW-12 DAC overrun
--   HW-06 glitch rejection                HW-13 register access rules
--   HW-07 snapshot latch

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_crane_io is
end entity tb_crane_io;

architecture sim of tb_crane_io is

  constant C_TCLK     : time := 10 ns;
  constant C_FILTER   : positive := 4;
  constant C_DEBOUNCE : positive := 50;
  constant C_WDOG     : positive := 3000;

  subtype t_addr is std_logic_vector(5 downto 0);
  subtype t_word is std_logic_vector(31 downto 0);
  constant A_ID       : t_addr := "000000";
  constant A_CTRL     : t_addr := "000100";
  constant A_STATUS   : t_addr := "001000";
  constant A_INPUTS   : t_addr := "001100";
  constant A_ENC0     : t_addr := "010000";
  constant A_ENC1     : t_addr := "010100";
  constant A_SNAP_IN  : t_addr := "011000";
  constant A_DAC      : t_addr := "011100";
  constant A_DAC_SENT : t_addr := "100000";
  constant A_WDOG     : t_addr := "100100";
  constant A_UNMAPPED : t_addr := "111100";

  constant KICK  : t_word := x"5A5A5A5A";
  constant CLEAR : t_word := x"C1EA0000";

  -- STATUS bits
  constant S_BUSY : natural := 0;
  constant S_TRIP : natural := 1;
  constant S_E0   : natural := 2;
  constant S_E1   : natural := 3;
  constant S_INHN : natural := 4;
  constant S_INHP : natural := 5;
  constant S_AMP  : natural := 6;
  constant S_OVR  : natural := 7;

  signal clk     : std_logic := '0';
  signal aresetn : std_logic := '0';
  signal awaddr  : t_addr := (others => '0');
  signal awvalid : std_logic := '0';
  signal awready : std_logic;
  signal wdata   : t_word := (others => '0');
  signal wstrb   : std_logic_vector(3 downto 0) := "1111";
  signal wvalid  : std_logic := '0';
  signal wready  : std_logic;
  signal bresp   : std_logic_vector(1 downto 0);
  signal bvalid  : std_logic;
  signal bready  : std_logic := '0';
  signal araddr  : t_addr := (others => '0');
  signal arvalid : std_logic := '0';
  signal arready : std_logic;
  signal rdata   : t_word;
  signal rresp   : std_logic_vector(1 downto 0);
  signal rvalid  : std_logic;
  signal rready  : std_logic := '0';

  signal enc0_a, enc0_b, enc1_a, enc1_b : std_logic := '0';
  signal ref_sw    : std_logic := '0';
  signal lim_neg_n : std_logic := '1';
  signal lim_pos_n : std_logic := '1';
  signal amp_ready : std_logic := '1';
  signal amp_en    : std_logic;
  signal sclk, mosi, sync_n : std_logic;

  signal dac_code    : std_logic_vector(15 downto 0);
  signal dac_pd      : std_logic_vector(1 downto 0);
  signal dac_frames  : natural;
  signal dac_aborted : natural;
  signal dac_viol    : natural;

  signal sim_done : boolean := false;

begin

  clk <= not clk after C_TCLK / 2 when not sim_done;

  dut : entity work.crane_io
    generic map (G_ENC_FILTER => C_FILTER, G_DEBOUNCE => C_DEBOUNCE,
                 G_WDOG_CYCLES => C_WDOG, G_SPI_HALF => 5)
    port map (
      s_axi_aclk => clk, s_axi_aresetn => aresetn,
      s_axi_awaddr => awaddr, s_axi_awvalid => awvalid, s_axi_awready => awready,
      s_axi_wdata => wdata, s_axi_wstrb => wstrb, s_axi_wvalid => wvalid,
      s_axi_wready => wready, s_axi_bresp => bresp, s_axi_bvalid => bvalid,
      s_axi_bready => bready, s_axi_araddr => araddr, s_axi_arvalid => arvalid,
      s_axi_arready => arready, s_axi_rdata => rdata, s_axi_rresp => rresp,
      s_axi_rvalid => rvalid, s_axi_rready => rready,
      enc0_a => enc0_a, enc0_b => enc0_b, enc1_a => enc1_a, enc1_b => enc1_b,
      ref_sw => ref_sw, lim_neg_n => lim_neg_n, lim_pos_n => lim_pos_n,
      amp_ready => amp_ready, amp_en => amp_en,
      dac_sclk => sclk, dac_mosi => mosi, dac_sync_n => sync_n);

  m_dac : entity work.ad5662_model
    port map (sclk => sclk, din => mosi, sync_n => sync_n, code => dac_code,
              pd => dac_pd, frames => dac_frames, aborted => dac_aborted, viol => dac_viol);

  p_stim : process
    variable l      : line;
    variable fails  : natural := 0;
    variable checks : natural := 0;
    variable rd     : t_word;
    variable c0, c1 : integer;
    variable n0     : natural;
    variable t0     : time;
    variable ph0    : natural range 0 to 3 := 0;
    variable ph1    : natural range 0 to 3 := 0;
    variable amp    : std_logic := '0';
    variable ok     : boolean;

    type t_ab is array (0 to 3) of std_logic_vector(1 downto 0);
    constant C_AB : t_ab := ("00", "10", "11", "01");   -- A leads B: count up

    type t_codes is array (natural range <>) of std_logic_vector(15 downto 0);
    constant C_CODES : t_codes := (x"0000", x"FFFF", x"1234", x"A5C3");

    procedure log(msg : string) is
    begin
      write(l, msg);
      writeline(output, l);
    end procedure;

    procedure check(id : string; req : string; cond : boolean; msg : string) is
    begin
      checks := checks + 1;
      if cond then
        log("PASS " & id & " [" & req & "]: " & msg);
      else
        fails := fails + 1;
        log("FAIL " & id & " [" & req & "]: " & msg);
      end if;
    end procedure;

    procedure axi_write(addr : t_addr; data : t_word;
                        strb : std_logic_vector(3 downto 0) := "1111") is
    begin
      awaddr  <= addr;
      wdata   <= data;
      wstrb   <= strb;
      awvalid <= '1';
      wvalid  <= '1';
      bready  <= '1';
      wait until rising_edge(clk) and awready = '1';
      awvalid <= '0';
      wvalid  <= '0';
      wait until rising_edge(clk) and bvalid = '1';
      bready  <= '0';
    end procedure;

    procedure axi_read(addr : t_addr; data : out t_word) is
    begin
      araddr  <= addr;
      arvalid <= '1';
      rready  <= '1';
      wait until rising_edge(clk) and arready = '1';
      arvalid <= '0';
      wait until rising_edge(clk) and rvalid = '1';
      data    := rdata;
      rready  <= '0';
    end procedure;

    function ctrl(amp_bit, snap_bit, clr_bit : std_logic) return t_word is
    begin
      return x"0000000" & '0' & clr_bit & snap_bit & amp_bit;
    end function;

    procedure snapshot(e0, e1 : out integer) is
      variable r : t_word;
    begin
      axi_write(A_CTRL, ctrl(amp, '1', '0'));
      axi_read(A_ENC0, r);
      e0 := to_integer(signed(r));
      axi_read(A_ENC1, r);
      e1 := to_integer(signed(r));
    end procedure;

    procedure enc_set(ch : natural; p : natural) is
    begin
      if ch = 0 then
        enc0_a <= C_AB(p)(1);
        enc0_b <= C_AB(p)(0);
      else
        enc1_a <= C_AB(p)(1);
        enc1_b <= C_AB(p)(0);
      end if;
    end procedure;

    procedure enc_move(ch : natural; steps : integer) is
      variable p : natural range 0 to 3;
    begin
      for i in 1 to abs(steps) loop
        if ch = 0 then
          p := ph0;
        else
          p := ph1;
        end if;
        if steps > 0 then
          p := (p + 1) mod 4;
        else
          p := (p + 3) mod 4;
        end if;
        if ch = 0 then
          ph0 := p;
        else
          ph1 := p;
        end if;
        enc_set(ch, p);
        wait for 100 ns;    -- 10 clocks per edge: above filter + synchroniser
      end loop;
    end procedure;

    procedure wait_frames(n : natural) is
    begin
      if dac_frames < n then
        wait until dac_frames >= n for 20 us;
      end if;
    end procedure;

    procedure dac_write(code : std_logic_vector(15 downto 0)) is
    begin
      axi_write(A_DAC, x"0000" & code);
    end procedure;

    procedure clocks(n : natural) is
    begin
      for i in 1 to n loop
        wait until rising_edge(clk);
      end loop;
    end procedure;

  begin
    wait for 5 * C_TCLK;
    aresetn <= '1';
    wait until rising_edge(clk);

    ---------------------------------------------------------------- HW-01
    axi_read(A_ID, rd);
    check("HW-01", "SWR-19", rd = x"43524E31", "ID register = 0x" & to_hstring(rd));

    ---------------------------------------------------------------- HW-02
    wait_frames(1);
    axi_read(A_DAC_SENT, rd);
    check("HW-02", "SWR-19", amp_en = '0' and dac_frames = 1 and dac_code = x"8000" and
          dac_pd = "00" and rd(15 downto 0) = x"8000",
          "after reset: drive enable off, one frame with zero force (0x8000), PD = 00");

    ---------------------------------------------------------------- HW-03
    ok := true;
    for i in C_CODES'range loop
      n0 := dac_frames;
      dac_write(C_CODES(i));
      axi_read(A_STATUS, rd);
      ok := ok and rd(S_BUSY) = '1';
      wait_frames(n0 + 1);
      ok := ok and dac_frames = n0 + 1 and dac_code = C_CODES(i) and dac_pd = "00";
    end loop;
    clocks(20);
    axi_read(A_STATUS, rd);
    ok := ok and rd(S_BUSY) = '0';
    axi_read(A_DAC_SENT, rd);
    check("HW-03", "SWR-03", ok and rd(15 downto 0) = x"A5C3",
          "codes 0000 FFFF 1234 A5C3 arrive unchanged in 24-bit frames, PD = 00, BUSY while sending");
    check("HW-03", "SWR-03", dac_viol = 0 and dac_aborted = 0,
          "AD5662 timing t1 t2 t3 t4 t5 t6 t8 met, no aborted frame");

    ---------------------------------------------------------------- HW-04
    enc_move(0, 1000);
    snapshot(c0, c1);
    check("HW-04", "SWR-02", c0 = 1000 and c1 = 0, "trolley +1000 edges -> ENC0 = " & integer'image(c0));
    enc_move(0, -250);
    enc_move(1, -300);
    snapshot(c0, c1);
    check("HW-04", "SWR-02", c0 = 750 and c1 = -300,
          "trolley -250, pendulum -300 -> ENC0 = " & integer'image(c0) & ", ENC1 = " & integer'image(c1));

    ---------------------------------------------------------------- HW-05
    ph0 := (ph0 + 2) mod 4;             -- A and B change together
    enc_set(0, ph0);
    wait for 100 ns;
    axi_read(A_STATUS, rd);
    snapshot(c0, c1);
    check("HW-05", "SWR-02", rd(S_E0) = '1' and rd(S_E1) = '0' and c0 = 750,
          "illegal transition: ENC0_ERR set, ENC1_ERR clear, count unchanged");
    axi_read(A_STATUS, rd);
    check("HW-05", "SWR-02", rd(S_E0) = '1', "ENC0_ERR is sticky");
    axi_write(A_STATUS, x"00000004");
    axi_read(A_STATUS, rd);
    check("HW-05", "SWR-02", rd(S_E0) = '0', "write 1 clears ENC0_ERR");
    enc_move(1, 1);
    ph1 := (ph1 + 2) mod 4;
    enc_set(1, ph1);
    wait for 100 ns;
    axi_read(A_STATUS, rd);
    check("HW-05", "SWR-02", rd(S_E1) = '1' and rd(S_E0) = '0', "illegal transition on ENC1 sets ENC1_ERR");
    axi_write(A_STATUS, x"00000008");

    ---------------------------------------------------------------- HW-06
    snapshot(c0, c1);
    n0 := c0;
    enc0_a <= not enc0_a;
    wait for 3 * C_TCLK;                -- shorter than the 4-clock filter
    enc0_a <= not enc0_a;
    wait for 100 ns;
    axi_read(A_STATUS, rd);
    snapshot(c0, c1);
    check("HW-06", "SWR-02", c0 = n0 and rd(S_E0) = '0', "3-clock glitch on A: no count, no error");

    ---------------------------------------------------------------- HW-07
    snapshot(c0, c1);
    n0 := c0;
    enc_move(0, 5);
    ref_sw <= '1';
    clocks(C_DEBOUNCE + 10);
    axi_read(A_ENC0, rd);
    ok := to_integer(signed(rd)) = n0;
    axi_read(A_SNAP_IN, rd);
    ok := ok and rd(0) = '0';
    axi_read(A_INPUTS, rd);
    check("HW-07", "SWR-01", ok and rd(0) = '1',
          "ENC0 and SNAP_IN hold the last snapshot while the live input changed");
    snapshot(c0, c1);
    axi_read(A_SNAP_IN, rd);
    check("HW-07", "SWR-01", c0 = n0 + 5 and rd(0) = '1', "next SNAP latches counter and inputs together");
    ref_sw <= '0';
    clocks(C_DEBOUNCE + 10);

    ---------------------------------------------------------------- HW-08
    axi_write(A_CTRL, ctrl(amp, '0', '1'));
    snapshot(c0, c1);
    check("HW-08", "SWR-02", c0 = 0 and c1 = 0, "ENC_CLR clears both counters");
    enc_move(0, 3);
    snapshot(c0, c1);
    check("HW-08", "SWR-02", c0 = 3, "counting continues after the clear");

    ---------------------------------------------------------------- HW-09
    for i in 1 to 5 loop                -- contact bounce, 10-clock pulses
      ref_sw <= '1';
      clocks(10);
      ref_sw <= '0';
      clocks(10);
    end loop;
    axi_read(A_INPUTS, rd);
    check("HW-09", "SWR-05", rd(0) = '0', "REF_SW bounce shorter than the debounce time is ignored");
    ref_sw <= '1';
    clocks(C_DEBOUNCE - 10);
    axi_read(A_INPUTS, rd);
    ok := rd(0) = '0';
    clocks(15);
    axi_read(A_INPUTS, rd);
    check("HW-09", "SWR-05", ok and rd(0) = '1', "stable REF_SW level accepted after the debounce time");
    ref_sw <= '0';
    lim_neg_n <= '0';
    clocks(3);
    axi_read(A_INPUTS, rd);
    check("HW-09", "SWR-05", rd(1) = '1', "overtravel NEG (pin low / wire break) active within 6 clocks");
    lim_neg_n <= '1';
    clocks(10);
    axi_read(A_INPUTS, rd);
    ok := rd(1) = '1';
    clocks(C_DEBOUNCE + 5);
    axi_read(A_INPUTS, rd);
    check("HW-09", "SWR-05", ok and rd(1) = '0', "overtravel release accepted only after the debounce time");
    lim_pos_n <= '0';
    clocks(3);
    axi_read(A_INPUTS, rd);
    check("HW-09", "SWR-05", rd(2) = '1' and rd(3) = '1', "overtravel POS active at once, AMP_READY reported");
    lim_pos_n <= '1';
    amp_ready <= '0';
    clocks(C_DEBOUNCE + 10);
    axi_read(A_INPUTS, rd);
    check("HW-09", "SWR-05", rd(2) = '0' and rd(3) = '0', "AMP_READY low reported after debounce");
    amp_ready <= '1';
    clocks(C_DEBOUNCE + 10);

    ---------------------------------------------------------------- HW-10
    lim_neg_n <= '0';
    clocks(5);
    n0 := dac_frames;
    dac_write(x"1000");                 -- towards the negative limit
    wait_frames(n0 + 1);
    axi_read(A_STATUS, rd);
    check("HW-10", "SWR-05", dac_code = x"8000" and rd(S_INHN) = '1',
          "at NEG limit: 0x1000 is sent as 0x8000, INHIBIT_NEG set");
    n0 := dac_frames;
    dac_write(x"9000");                 -- away from the limit
    wait_frames(n0 + 1);
    axi_read(A_STATUS, rd);
    check("HW-10", "SWR-05", dac_code = x"9000" and rd(S_INHN) = '0',
          "at NEG limit: 0x9000 (away from the limit) passes");
    lim_neg_n <= '1';
    clocks(C_DEBOUNCE + 10);
    n0 := dac_frames;
    dac_write(x"1000");
    wait_frames(n0 + 1);
    ok := dac_code = x"1000";
    n0 := dac_frames;
    lim_neg_n <= '0';                   -- switch reached while driving into it
    wait_frames(n0 + 1);
    axi_read(A_DAC_SENT, rd);
    check("HW-10", "SWR-05", ok and dac_frames = n0 + 1 and dac_code = x"8000" and rd(15 downto 0) = x"8000",
          "limit reached during a 0x1000 command: zero frame sent without a software write");
    n0 := dac_frames;
    lim_neg_n <= '1';
    clocks(C_DEBOUNCE + 100);
    check("HW-10", "SWR-05", dac_frames = n0 and dac_code = x"8000",
          "limit released: no frame by itself, output stays at zero");
    lim_pos_n <= '0';
    clocks(5);
    n0 := dac_frames;
    dac_write(x"F000");
    wait_frames(n0 + 1);
    ok := dac_code = x"8000";
    axi_read(A_STATUS, rd);
    ok := ok and rd(S_INHP) = '1';
    n0 := dac_frames;
    dac_write(x"7000");
    wait_frames(n0 + 1);
    check("HW-10", "SWR-05", ok and dac_code = x"7000", "at POS limit: 0xF000 blocked, 0x7000 passes");
    lim_pos_n <= '1';
    clocks(C_DEBOUNCE + 10);
    dac_write(x"8000");
    clocks(400);

    ---------------------------------------------------------------- HW-11
    amp := '1';
    axi_write(A_CTRL, ctrl(amp, '0', '0'));
    for i in 1 to 10 loop               -- 10 kicks, 10 us apart: 100 us > timeout
      clocks(1000);
      axi_write(A_WDOG, KICK);
    end loop;
    axi_read(A_STATUS, rd);
    check("HW-11", "SWR-04", amp_en = '1' and rd(S_TRIP) = '0' and rd(S_AMP) = '1',
          "kicked every 10 us: drive enable stays on beyond the 30 us timeout");
    n0 := dac_frames;
    dac_write(x"C000");
    axi_write(A_WDOG, KICK);
    t0 := now;
    wait_frames(n0 + 1);
    n0 := dac_frames;
    wait until amp_en = '0' for 50 us;
    check("HW-11", "SWR-04", amp_en = '0' and now - t0 > 29 us and now - t0 < 31 us,
          "no kick: drive enable off after " & integer'image((now - t0) / 1 ns) & " ns");
    wait_frames(n0 + 1);
    axi_read(A_STATUS, rd);
    check("HW-11", "SWR-04", dac_code = x"8000" and rd(S_TRIP) = '1' and rd(S_AMP) = '0',
          "trip sends zero force by itself, WDOG_TRIP set");
    n0 := dac_frames;
    dac_write(x"C000");
    wait_frames(n0 + 1);
    check("HW-11", "SWR-04", dac_code = x"8000", "after the trip, software writes are sent as zero");
    axi_write(A_WDOG, CLEAR);
    axi_write(A_WDOG, KICK);
    axi_read(A_STATUS, rd);
    check("HW-11", "SWR-04", rd(S_TRIP) = '1' and amp_en = '0',
          "clear key and kick with enable requested: trip stays");
    amp := '0';
    axi_write(A_CTRL, ctrl(amp, '0', '0'));
    axi_write(A_WDOG, x"C1EA0001");
    axi_read(A_STATUS, rd);
    ok := rd(S_TRIP) = '1';
    axi_write(A_WDOG, CLEAR);
    axi_read(A_STATUS, rd);
    check("HW-11", "SWR-04", ok and rd(S_TRIP) = '0', "wrong key ignored; clear key with enable off clears the trip");
    clocks(2 * C_WDOG);
    axi_read(A_STATUS, rd);
    check("HW-11", "SWR-04", rd(S_TRIP) = '0', "watchdog does not run while the drive enable is off");

    ---------------------------------------------------------------- HW-12
    n0 := dac_frames;
    dac_write(x"4000");
    dac_write(x"5000");                 -- replaces nothing: 0x4000 already started
    dac_write(x"6000");                 -- replaces 0x5000 before it was sent
    axi_read(A_STATUS, rd);
    ok := rd(S_OVR) = '1';
    wait_frames(n0 + 2);
    clocks(400);
    axi_read(A_DAC_SENT, rd);
    check("HW-12", "SWR-03", ok and dac_frames = n0 + 2 and dac_code = x"6000" and rd(15 downto 0) = x"6000",
          "code overwritten before sending sets DAC_OVERRUN; the latest code is sent");
    axi_write(A_STATUS, x"00000080");
    axi_read(A_STATUS, rd);
    check("HW-12", "SWR-03", rd(S_OVR) = '0', "write 1 clears DAC_OVERRUN");

    ---------------------------------------------------------------- HW-13
    axi_write(A_CTRL, x"00000001", "0001");
    clocks(2);
    axi_read(A_CTRL, rd);
    check("HW-13", "SWR-01", amp_en = '0' and rd(0) = '0', "CTRL byte write ignored (32-bit writes only)");
    axi_write(A_ID, x"00000000");
    axi_read(A_ID, rd);
    ok := rd = x"43524E31";
    axi_read(A_UNMAPPED, rd);
    check("HW-13", "SWR-01", ok and rd = x"00000000" and bresp = "00",
          "ID not writable, unmapped address reads 0, write response OKAY");

    -- 1 after reset + 4 (HW-03) + 7 (HW-10) + 3 (HW-11) + 2 (HW-12): no unexpected frame
    check("HW-03", "SWR-03", dac_viol = 0 and dac_aborted = 0 and dac_frames = 17,
          "whole run: " & integer'image(dac_frames) & " frames as expected, no timing violation, none aborted");

    log("tb_crane_io: " & integer'image(checks) & " checks, " & integer'image(fails) & " failures");
    if fails /= 0 then
      report "tb_crane_io FAILED" severity failure;
    end if;
    sim_done <= true;
    wait;
  end process p_stim;

end architecture sim;

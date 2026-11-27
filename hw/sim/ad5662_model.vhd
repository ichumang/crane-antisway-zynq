-- ad5662_model.vhd
--
-- Behavioural model of an AD5662 16-bit DAC serial interface, for
-- simulation only. Timing limits from the AD5662 data sheet,
-- column VDD = 2.7 V to 3.6 V, checked at the FPGA pins (no board delay):
--   t1 SCLK cycle >= 50 ns       t2/t3 SCLK high/low >= 13 ns
--   t4 SYNC low to SCLK fall >= 13 ns
--   t5 DIN setup >= 5 ns         t6 DIN hold >= 4.5 ns
--   t8 SYNC high between frames >= 50 ns
-- A frame is 24 bits, MSB first, sampled on falling SCLK edges. The DAC
-- register is updated on the 24th falling edge. SYNC going high before
-- that aborts the frame (DAC register unchanged).

library ieee;
use ieee.std_logic_1164.all;

entity ad5662_model is
  generic (
    T1 : time := 50 ns;
    T2 : time := 13 ns;
    T4 : time := 13 ns;
    T5 : time := 5 ns;
    T6 : time := 4.5 ns;
    T8 : time := 50 ns
  );
  port (
    sclk    : in  std_logic;
    din     : in  std_logic;
    sync_n  : in  std_logic;
    code    : out std_logic_vector(15 downto 0);   -- DAC register
    pd      : out std_logic_vector(1 downto 0);    -- power-down bits of the last frame
    frames  : out natural;                         -- frames that updated the register
    aborted : out natural;                         -- frames cut short by SYNC
    viol    : out natural                          -- timing / framing violations
  );
end entity ad5662_model;

architecture model of ad5662_model is
begin

  p_dac : process (sclk, din, sync_n)
    variable sh        : std_logic_vector(23 downto 0) := (others => '0');
    variable n         : natural := 0;
    variable v_frames  : natural := 0;
    variable v_aborted : natural := 0;
    variable v_viol    : natural := 0;
    variable in_frame  : boolean := false;
    variable t_fall    : time := 0 ns;
    variable t_rise    : time := 0 ns;
    variable t_sfall   : time := 0 ns;
    variable t_srise   : time := 0 ns;
    variable have_fall : boolean := false;
    variable have_rise : boolean := false;
    variable have_sr   : boolean := false;
  begin
    if sync_n'event and sync_n = '0' then
      if have_sr and (now - t_srise) < T8 then
        v_viol := v_viol + 1;                          -- t8
      end if;
      in_frame  := true;
      n         := 0;
      t_sfall   := now;
      have_fall := false;
      have_rise := false;
    end if;

    if sync_n'event and sync_n = '1' then
      if in_frame and n < 24 then
        v_aborted := v_aborted + 1;
      end if;
      in_frame := false;
      t_srise  := now;
      have_sr  := true;
    end if;

    if sclk'event and sclk = '0' and in_frame then
      if n = 0 and (now - t_sfall) < T4 then
        v_viol := v_viol + 1;                          -- t4
      end if;
      if have_fall and (now - t_fall) < T1 then
        v_viol := v_viol + 1;                          -- t1
      end if;
      if have_rise and (now - t_rise) < T2 then
        v_viol := v_viol + 1;                          -- t2
      end if;
      if din'last_event < T5 then
        v_viol := v_viol + 1;                          -- t5
      end if;
      if n < 24 then
        sh := sh(22 downto 0) & din;
        n  := n + 1;
        if n = 24 then
          code     <= sh(15 downto 0);
          pd       <= sh(17 downto 16);
          v_frames := v_frames + 1;
        end if;
      else
        v_viol := v_viol + 1;                          -- more than 24 edges
      end if;
      t_fall    := now;
      have_fall := true;
    end if;

    if sclk'event and sclk = '1' and in_frame then
      if have_fall and (now - t_fall) < T2 then
        v_viol := v_viol + 1;                          -- t3
      end if;
      t_rise    := now;
      have_rise := true;
    end if;

    if din'event and in_frame and have_fall and (now - t_fall) < T6 then
      v_viol := v_viol + 1;                            -- t6
    end if;

    frames  <= v_frames;
    aborted <= v_aborted;
    viol    <= v_viol;
  end process p_dac;

end architecture model;

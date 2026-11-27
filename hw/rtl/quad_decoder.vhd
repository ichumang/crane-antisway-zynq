-- quad_decoder.vhd
--
-- x4 decoder for an incremental encoder (A/B channels after the RS-422
-- line receiver).
--   * two-flop synchroniser per input
--   * digital filter: a level is accepted only after G_FILTER stable clocks
--   * 32-bit signed position counter, synchronous clear
--   * err pulses for one clock on an illegal transition (A and B changed
--     together), which means lost counts: too fast, noise or a broken line
--
-- Counting direction: A leading B (00 -> 10 -> 11 -> 01) counts up.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity quad_decoder is
  generic (
    G_FILTER : positive := 8
  );
  port (
    clk   : in  std_logic;
    rst_n : in  std_logic;
    a_in  : in  std_logic;
    b_in  : in  std_logic;
    clear : in  std_logic;
    count : out signed(31 downto 0);
    err   : out std_logic
  );
end entity quad_decoder;

architecture rtl of quad_decoder is

  signal a_meta, a_sync, b_meta, b_sync : std_logic := '0';
  signal a_filt, b_filt                 : std_logic := '0';
  signal a_cnt, b_cnt                   : natural range 0 to G_FILTER := 0;
  signal prev                           : std_logic_vector(1 downto 0) := "00";
  signal primed                         : std_logic := '0';
  signal cnt                            : signed(31 downto 0) := (others => '0');
  signal err_r                          : std_logic := '0';

begin

  count <= cnt;
  err   <= err_r;

  p_sync : process (clk)
  begin
    if rising_edge(clk) then
      a_meta <= a_in;
      a_sync <= a_meta;
      b_meta <= b_in;
      b_sync <= b_meta;
    end if;
  end process p_sync;

  p_filter : process (clk)
  begin
    if rising_edge(clk) then
      if rst_n = '0' then
        a_filt <= a_sync;
        b_filt <= b_sync;
        a_cnt  <= 0;
        b_cnt  <= 0;
      else
        if a_sync = a_filt then
          a_cnt <= 0;
        elsif a_cnt = G_FILTER - 1 then
          a_filt <= a_sync;
          a_cnt  <= 0;
        else
          a_cnt <= a_cnt + 1;
        end if;
        if b_sync = b_filt then
          b_cnt <= 0;
        elsif b_cnt = G_FILTER - 1 then
          b_filt <= b_sync;
          b_cnt  <= 0;
        else
          b_cnt <= b_cnt + 1;
        end if;
      end if;
    end if;
  end process p_filter;

  p_decode : process (clk)
    variable v_cur : std_logic_vector(1 downto 0);
    variable v_tr  : std_logic_vector(3 downto 0);
  begin
    if rising_edge(clk) then
      err_r <= '0';
      v_cur := a_filt & b_filt;
      if rst_n = '0' then
        cnt    <= (others => '0');
        prev   <= v_cur;
        primed <= '0';
      else
        primed <= '1';
        prev   <= v_cur;
        if clear = '1' then
          cnt <= (others => '0');
        elsif primed = '1' then
          v_tr := prev & v_cur;
          case v_tr is
            when "0010" | "1011" | "1101" | "0100" =>   -- 00>10 10>11 11>01 01>00
              cnt <= cnt + 1;
            when "0001" | "0111" | "1110" | "1000" =>   -- 00>01 01>11 11>10 10>00
              cnt <= cnt - 1;
            when "0011" | "1100" | "0110" | "1001" =>   -- both channels changed
              err_r <= '1';
            when others =>
              null;
          end case;
        end if;
      end if;
    end if;
  end process p_decode;

end architecture rtl;

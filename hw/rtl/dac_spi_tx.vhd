-- dac_spi_tx.vhd
--
-- Write-only SPI transmitter for a 16-bit AD5662-type DAC.
-- Frame: 24 bits, MSB first: 6 don't-care zeros, PD1 PD0 = 00 (normal
-- operation), 16 data bits, straight binary.
-- The DAC clocks data in on the falling SCLK edge, so SCLK idles high and
-- MOSI changes on rising edges. SYNC must stay low for all 24 falling edges,
-- otherwise the DAC discards the frame.
--
-- Timing (G_HALF system clocks per SCLK half period, 100 MHz clock):
--   G_HALF = 5 -> SCLK 10 MHz, MOSI valid 50 ns before each falling edge.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity dac_spi_tx is
  generic (
    G_HALF : positive := 5
  );
  port (
    clk    : in  std_logic;
    rst_n  : in  std_logic;
    start  : in  std_logic;
    code   : in  std_logic_vector(15 downto 0);
    busy   : out std_logic;
    sclk   : out std_logic;
    mosi   : out std_logic;
    sync_n : out std_logic
  );
end entity dac_spi_tx;

architecture rtl of dac_spi_tx is

  type t_state is (S_IDLE, S_LOW, S_HIGH, S_END, S_GAP);

  signal state  : t_state := S_IDLE;
  signal div    : natural range 0 to G_HALF - 1 := 0;
  signal shreg  : std_logic_vector(23 downto 0) := (others => '0');
  signal bits   : natural range 0 to 24 := 0;
  signal sclk_r : std_logic := '1';
  signal sync_r : std_logic := '1';

begin

  sclk   <= sclk_r;
  sync_n <= sync_r;
  mosi   <= shreg(23);
  busy   <= '0' when state = S_IDLE else '1';

  p_tx : process (clk)
    variable v_tick : boolean;
  begin
    if rising_edge(clk) then
      if rst_n = '0' then
        state  <= S_IDLE;
        div    <= 0;
        bits   <= 0;
        sclk_r <= '1';
        sync_r <= '1';
        shreg  <= (others => '0');
      else
        v_tick := false;
        if state = S_IDLE then
          div <= 0;
        elsif div = G_HALF - 1 then
          div    <= 0;
          v_tick := true;
        else
          div <= div + 1;
        end if;

        case state is
          when S_IDLE =>
            sclk_r <= '1';
            if start = '1' then
              shreg  <= "000000" & "00" & code;
              bits   <= 24;
              sync_r <= '0';            -- first bit is on MOSI before edge 1
              state  <= S_LOW;
            end if;

          when S_LOW =>                 -- half period with SCLK high, then fall
            if v_tick then
              sclk_r <= '0';            -- DAC samples MOSI here
              bits   <= bits - 1;
              state  <= S_HIGH;
            end if;

          when S_HIGH =>                -- half period with SCLK low, then rise
            if v_tick then
              sclk_r <= '1';
              if bits = 0 then
                state <= S_END;
              else
                shreg <= shreg(22 downto 0) & '0';   -- next bit after the rising edge
                state <= S_LOW;
              end if;
            end if;

          when S_END =>
            if v_tick then
              sync_r <= '1';
              state  <= S_GAP;
            end if;

          when S_GAP =>                 -- SYNC high time before the next frame
            if v_tick then
              state <= S_IDLE;
            end if;
        end case;
      end if;
    end if;
  end process p_tx;

end architecture rtl;

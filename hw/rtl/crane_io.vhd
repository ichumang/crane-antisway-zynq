-- crane_io.vhd
--
-- AXI4-Lite peripheral for one crane axis. Register map: see
-- firmware/include/crane_io.h (the C driver and this file must agree).
--
--   * two x4 quadrature decoders (trolley, pendulum) and a snapshot latch,
--     so that both counters and the inputs are sampled in the same clock
--   * debounced inputs: reference switch, overtravel switches, drive ready
--   * SPI transmitter for the force command DAC
--   * overtravel inhibit and watchdog
--
-- Overtravel inputs are NC contacts: '0' at the pin means "at limit" or a
-- broken wire. They are accepted as active at once and released only after
-- the debounce time.
--
-- The inhibit and the watchdog can only force zero force (code 0x8000) and
-- drop the drive enable. They never start a non-zero output on their own.
-- They are additional measures, not safety functions: in the safety concept
-- the overtravel switches and the emergency stop act on the drive's STO
-- input in hardware (docs/safety/safety-concept.md).
--
-- All registers accept 32-bit writes only (WSTRB = "1111"); other writes are
-- acknowledged and ignored. Unmapped addresses read 0.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity crane_io is
  generic (
    G_ENC_FILTER  : positive := 8;           -- clocks, encoder input filter
    G_DEBOUNCE    : positive := 100_000;     -- clocks, 1 ms at 100 MHz
    G_WDOG_CYCLES : positive := 2_000_000;   -- clocks, 20 ms at 100 MHz
    G_SPI_HALF    : positive := 5            -- clocks per SCLK half period
  );
  port (
    s_axi_aclk    : in  std_logic;
    s_axi_aresetn : in  std_logic;
    s_axi_awaddr  : in  std_logic_vector(5 downto 0);
    s_axi_awvalid : in  std_logic;
    s_axi_awready : out std_logic;
    s_axi_wdata   : in  std_logic_vector(31 downto 0);
    s_axi_wstrb   : in  std_logic_vector(3 downto 0);
    s_axi_wvalid  : in  std_logic;
    s_axi_wready  : out std_logic;
    s_axi_bresp   : out std_logic_vector(1 downto 0);
    s_axi_bvalid  : out std_logic;
    s_axi_bready  : in  std_logic;
    s_axi_araddr  : in  std_logic_vector(5 downto 0);
    s_axi_arvalid : in  std_logic;
    s_axi_arready : out std_logic;
    s_axi_rdata   : out std_logic_vector(31 downto 0);
    s_axi_rresp   : out std_logic_vector(1 downto 0);
    s_axi_rvalid  : out std_logic;
    s_axi_rready  : in  std_logic;

    enc0_a     : in  std_logic;     -- trolley encoder
    enc0_b     : in  std_logic;
    enc1_a     : in  std_logic;     -- pendulum encoder
    enc1_b     : in  std_logic;
    ref_sw     : in  std_logic;     -- '1' = reference switch actuated
    lim_neg_n  : in  std_logic;     -- '0' = at negative limit (or wire broken)
    lim_pos_n  : in  std_logic;     -- '0' = at positive limit (or wire broken)
    amp_ready  : in  std_logic;     -- '1' = drive ready
    amp_en     : out std_logic;     -- drive enable (functional, not STO)
    dac_sclk   : out std_logic;
    dac_mosi   : out std_logic;
    dac_sync_n : out std_logic
  );
end entity crane_io;

architecture rtl of crane_io is

  constant C_ID    : std_logic_vector(31 downto 0) := x"43524E31";
  constant C_KICK  : std_logic_vector(31 downto 0) := x"5A5A5A5A";
  constant C_CLEAR : std_logic_vector(31 downto 0) := x"C1EA0000";
  constant C_ZERO  : unsigned(15 downto 0) := x"8000";

  -- word index of each register (byte offset / 4)
  constant R_ID       : natural := 0;
  constant R_CTRL     : natural := 1;
  constant R_STATUS   : natural := 2;
  constant R_INPUTS   : natural := 3;
  constant R_ENC0     : natural := 4;
  constant R_ENC1     : natural := 5;
  constant R_SNAP_IN  : natural := 6;
  constant R_DAC      : natural := 7;
  constant R_DAC_SENT : natural := 8;
  constant R_WDOG     : natural := 9;

  -- input bits, same order as CIO_IN_* in crane_io.h
  constant I_REF : natural := 0;
  constant I_NEG : natural := 1;
  constant I_POS : natural := 2;
  constant I_RDY : natural := 3;

  alias clk   : std_logic is s_axi_aclk;
  alias rst_n : std_logic is s_axi_aresetn;

  type t_db_cnt is array (0 to 3) of natural range 0 to G_DEBOUNCE - 1;

  signal in_meta, in_sync : std_logic_vector(3 downto 0) := (others => '0');
  signal in_db            : std_logic_vector(3 downto 0) := (others => '0');
  signal db_cnt           : t_db_cnt := (others => 0);

  signal cnt0, cnt1 : signed(31 downto 0);
  signal err0, err1 : std_logic;
  signal enc_clr    : std_logic := '0';

  signal amp_req   : std_logic := '0';
  signal snap0     : signed(31 downto 0) := (others => '0');
  signal snap1     : signed(31 downto 0) := (others => '0');
  signal snap_in   : std_logic_vector(3 downto 0) := (others => '0');
  signal st_enc0   : std_logic := '0';
  signal st_enc1   : std_logic := '0';
  signal st_ovr    : std_logic := '0';
  signal wd_trip   : std_logic := '0';
  signal wd_cnt    : natural range 0 to G_WDOG_CYCLES - 1 := 0;
  signal dac_req   : unsigned(15 downto 0) := C_ZERO;   -- last code written
  signal dac_sent  : unsigned(15 downto 0) := C_ZERO;   -- code of the last frame
  signal dac_dirty : std_logic := '0';                  -- written, not yet sent
  signal inh_neg   : std_logic;
  signal inh_pos   : std_logic;

  signal spi_start : std_logic := '0';
  signal spi_code  : std_logic_vector(15 downto 0) := (others => '0');
  signal spi_busy  : std_logic;

  signal awready_r : std_logic := '0';
  signal wready_r  : std_logic := '0';
  signal bvalid_r  : std_logic := '0';
  signal arready_r : std_logic := '0';
  signal rvalid_r  : std_logic := '0';
  signal rdata_r   : std_logic_vector(31 downto 0) := (others => '0');

  -- code allowed on the DAC for a requested code
  function gated(code : unsigned(15 downto 0); trip, neg, pos : std_logic)
    return unsigned is
  begin
    if trip = '1' or (neg = '1' and code < C_ZERO) or (pos = '1' and code > C_ZERO) then
      return C_ZERO;
    end if;
    return code;
  end function;

begin

  s_axi_awready <= awready_r;
  s_axi_wready  <= wready_r;
  s_axi_bresp   <= "00";
  s_axi_bvalid  <= bvalid_r;
  s_axi_arready <= arready_r;
  s_axi_rdata   <= rdata_r;
  s_axi_rresp   <= "00";
  s_axi_rvalid  <= rvalid_r;

  amp_en  <= amp_req and not wd_trip;
  inh_neg <= '1' when in_db(I_NEG) = '1' and dac_req < C_ZERO else '0';
  inh_pos <= '1' when in_db(I_POS) = '1' and dac_req > C_ZERO else '0';

  u_enc0 : entity work.quad_decoder
    generic map (G_FILTER => G_ENC_FILTER)
    port map (clk => clk, rst_n => rst_n, a_in => enc0_a, b_in => enc0_b,
              clear => enc_clr, count => cnt0, err => err0);

  u_enc1 : entity work.quad_decoder
    generic map (G_FILTER => G_ENC_FILTER)
    port map (clk => clk, rst_n => rst_n, a_in => enc1_a, b_in => enc1_b,
              clear => enc_clr, count => cnt1, err => err1);

  u_dac : entity work.dac_spi_tx
    generic map (G_HALF => G_SPI_HALF)
    port map (clk => clk, rst_n => rst_n, start => spi_start, code => spi_code,
              busy => spi_busy, sclk => dac_sclk, mosi => dac_mosi, sync_n => dac_sync_n);

  -- logical input levels ('1' = active), two-flop synchroniser
  p_in_sync : process (clk)
  begin
    if rising_edge(clk) then
      in_meta <= amp_ready & (not lim_pos_n) & (not lim_neg_n) & ref_sw;
      in_sync <= in_meta;
    end if;
  end process p_in_sync;

  -- a new level is accepted after G_DEBOUNCE stable clocks;
  -- an overtravel switch going active is accepted at once
  p_debounce : process (clk)
  begin
    if rising_edge(clk) then
      if rst_n = '0' then
        in_db  <= in_sync;
        db_cnt <= (others => 0);
      else
        for i in 0 to 3 loop
          if in_sync(i) = in_db(i) then
            db_cnt(i) <= 0;
          elsif (i = I_NEG or i = I_POS) and in_sync(i) = '1' then
            in_db(i)  <= '1';
            db_cnt(i) <= 0;
          elsif db_cnt(i) = G_DEBOUNCE - 1 then
            in_db(i)  <= in_sync(i);
            db_cnt(i) <= 0;
          else
            db_cnt(i) <= db_cnt(i) + 1;
          end if;
        end loop;
      end if;
    end if;
  end process p_debounce;

  p_regs : process (clk)
    variable v_wr   : boolean;
    variable v_took : boolean;
    variable v_code : unsigned(15 downto 0);
    variable v_widx : natural range 0 to 15;
    variable v_ridx : natural range 0 to 15;
  begin
    if rising_edge(clk) then
      if rst_n = '0' then
        awready_r <= '0';
        wready_r  <= '0';
        bvalid_r  <= '0';
        arready_r <= '0';
        rvalid_r  <= '0';
        rdata_r   <= (others => '0');
        amp_req   <= '0';
        enc_clr   <= '0';
        snap0     <= (others => '0');
        snap1     <= (others => '0');
        snap_in   <= (others => '0');
        st_enc0   <= '0';
        st_enc1   <= '0';
        st_ovr    <= '0';
        wd_trip   <= '0';
        wd_cnt    <= 0;
        dac_req   <= C_ZERO;
        dac_sent  <= C_ZERO;
        dac_dirty <= '1';            -- send zero force once after reset
        spi_start <= '0';
        spi_code  <= (others => '0');
      else
        enc_clr   <= '0';
        spi_start <= '0';
        v_took    := false;

        -- 1. DAC frame start. A written code goes out gated; a code already
        --    on the DAC that is no longer allowed is replaced by zero.
        if spi_busy = '0' and spi_start = '0' then
          if dac_dirty = '1' then
            v_code    := gated(dac_req, wd_trip, in_db(I_NEG), in_db(I_POS));
            spi_code  <= std_logic_vector(v_code);
            spi_start <= '1';
            dac_sent  <= v_code;
            dac_dirty <= '0';
            v_took    := true;
          elsif gated(dac_sent, wd_trip, in_db(I_NEG), in_db(I_POS)) /= dac_sent then
            spi_code  <= std_logic_vector(C_ZERO);
            spi_start <= '1';
            dac_sent  <= C_ZERO;
          end if;
        end if;

        -- 2. watchdog: runs while the drive enable is requested
        if amp_req = '0' then
          wd_cnt <= 0;
        elsif wd_trip = '0' then
          if wd_cnt = G_WDOG_CYCLES - 1 then
            wd_trip <= '1';
          else
            wd_cnt <= wd_cnt + 1;
          end if;
        end if;

        -- 3. AXI write channel
        if awready_r = '0' and s_axi_awvalid = '1' and s_axi_wvalid = '1' and bvalid_r = '0' then
          awready_r <= '1';
          wready_r  <= '1';
        else
          awready_r <= '0';
          wready_r  <= '0';
        end if;

        v_wr := awready_r = '1' and s_axi_awvalid = '1' and wready_r = '1' and s_axi_wvalid = '1';
        if v_wr then
          bvalid_r <= '1';
          v_widx   := to_integer(unsigned(s_axi_awaddr(5 downto 2)));
          if s_axi_wstrb = "1111" then
            case v_widx is
              when R_CTRL =>
                amp_req <= s_axi_wdata(0);
                if s_axi_wdata(1) = '1' then
                  snap0   <= cnt0;
                  snap1   <= cnt1;
                  snap_in <= in_db;
                end if;
                enc_clr <= s_axi_wdata(2);
              when R_STATUS =>                       -- write 1 to clear
                if s_axi_wdata(2) = '1' then
                  st_enc0 <= '0';
                end if;
                if s_axi_wdata(3) = '1' then
                  st_enc1 <= '0';
                end if;
                if s_axi_wdata(7) = '1' then
                  st_ovr <= '0';
                end if;
              when R_DAC =>
                dac_req   <= unsigned(s_axi_wdata(15 downto 0));
                dac_dirty <= '1';
                if dac_dirty = '1' and not v_took then
                  st_ovr <= '1';                     -- previous code never sent
                end if;
              when R_WDOG =>
                if s_axi_wdata = C_KICK then
                  wd_cnt <= 0;
                elsif s_axi_wdata = C_CLEAR and amp_req = '0' then
                  wd_trip <= '0';
                  wd_cnt  <= 0;
                end if;
              when others =>
                null;
            end case;
          end if;
        elsif bvalid_r = '1' and s_axi_bready = '1' then
          bvalid_r <= '0';
        end if;

        -- 4. sticky encoder errors (after the clear, so no event is lost)
        if err0 = '1' then
          st_enc0 <= '1';
        end if;
        if err1 = '1' then
          st_enc1 <= '1';
        end if;

        -- 5. AXI read channel
        if arready_r = '0' and s_axi_arvalid = '1' and rvalid_r = '0' then
          arready_r <= '1';
        else
          arready_r <= '0';
        end if;

        if arready_r = '1' and s_axi_arvalid = '1' then
          rvalid_r <= '1';
          v_ridx   := to_integer(unsigned(s_axi_araddr(5 downto 2)));
          case v_ridx is
            when R_ID =>
              rdata_r <= C_ID;
            when R_CTRL =>
              rdata_r <= (0 => amp_req, others => '0');
            when R_STATUS =>
              rdata_r <= x"000000" & st_ovr & (amp_req and not wd_trip) & inh_pos & inh_neg &
                         st_enc1 & st_enc0 & wd_trip & (spi_busy or spi_start or dac_dirty);
            when R_INPUTS =>
              rdata_r <= x"0000000" & in_db;
            when R_ENC0 =>
              rdata_r <= std_logic_vector(snap0);
            when R_ENC1 =>
              rdata_r <= std_logic_vector(snap1);
            when R_SNAP_IN =>
              rdata_r <= x"0000000" & snap_in;
            when R_DAC =>
              rdata_r <= x"0000" & std_logic_vector(dac_req);
            when R_DAC_SENT =>
              rdata_r <= x"0000" & std_logic_vector(dac_sent);
            when others =>
              rdata_r <= (others => '0');
          end case;
        elsif rvalid_r = '1' and s_axi_rready = '1' then
          rvalid_r <= '0';
        end if;
      end if;
    end if;
  end process p_regs;

end architecture rtl;

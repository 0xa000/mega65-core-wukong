-- Carve stub: IEC serial bus controller (no drives on the bench).
-- Interface copied from src/vhdl/iec_serial.vhdl; fastio_rdata idles 'Z'
-- (shared tristate fastio bus), IEC lines released (inactive high),
-- irq inactive-high like the original default.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity iec_serial is
  generic (
    cpu_frequency : integer;
    with_debug : boolean := false
    );
  port (
    reset_in : in std_logic := '1';
    clock : in std_logic;
    clock81 : in std_logic;
    irq : out std_logic := '1';

    fastio_addr : in unsigned(19 downto 0);
    fastio_write : in std_logic;
    fastio_read : in std_logic;
    fastio_wdata : in unsigned(7 downto 0);
    fastio_rdata : out unsigned(7 downto 0);

    debug_state : out unsigned(11 downto 0);
    debug_usec : out unsigned(7 downto 0);
    debug_msec : out unsigned(7 downto 0);
    debug_waits : out unsigned(7 downto 0);
    iec_state_reached : out unsigned(11 downto 0);

    iec_reset_n : out std_logic := '1';
    iec_atn_en_n : out std_logic := '1';
    iec_clk_en_n : out std_logic := '1';
    iec_data_en_n : out std_logic := '1';
    iec_srq_en_n : out std_logic := '1';
    iec_clk_i : in std_logic;
    iec_data_i : in std_logic;
    iec_srq_i : in std_logic
    );
end iec_serial;

architecture stub of iec_serial is
begin
  irq <= '1';
  fastio_rdata <= (others => 'Z');
  debug_state <= (others => '0');
  debug_usec <= (others => '0');
  debug_msec <= (others => '0');
  debug_waits <= (others => '0');
  iec_state_reached <= (others => '0');
  iec_reset_n <= '1';
  iec_atn_en_n <= '1';
  iec_clk_en_n <= '1';
  iec_data_en_n <= '1';
  iec_srq_en_n <= '1';
end architecture stub;

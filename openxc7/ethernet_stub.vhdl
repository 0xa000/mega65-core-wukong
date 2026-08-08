-- Carve stub: ethernet MAC + RX/TX buffers + CPU/video debug streamer
-- (~1.5k LCs + BRAMs). No PHY on the bench; framepacker is already
-- stubbed. Interface copied from src/vhdl/ethernet.vhdl. fastio_rdata
-- idles at 'Z' (shared tristate fastio bus). eth pins parked idle,
-- irq inactive-high like the original default.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ethernet is
  generic (
    num_buffers : in integer := 4
    );
  port (
    clock : in std_logic;
    clock50mhz : in std_logic;
    clock200 : in std_logic;
    reset : in std_logic;
    irq : out std_logic := '1';
    ethernet_cs : in std_logic;

    cpu_ethernet_stream : out std_logic := '0';
    eth_remote_control : in std_logic;
    eth_load_enable : in std_logic;

    eth_mdio : inout std_logic;
    eth_mdc : out std_logic;
    eth_reset : out std_logic := '1';
    eth_rxd_in : in unsigned(1 downto 0);
    eth_txd_out : out unsigned(1 downto 0) := "11";
    eth_txen_out : out std_logic := '0';
    eth_rxdv_in : in std_logic;
    eth_rxer : in std_logic;
    eth_interrupt : in std_logic;

    fastio_addr : in unsigned(19 downto 0);
    fastio_write : in std_logic;
    fastio_read : in std_logic;
    fastio_wdata : in unsigned(7 downto 0);
    fastio_rdata : out unsigned(7 downto 0);

    buffer_moby_toggle : in std_logic;
    buffer_offset : in unsigned(11 downto 0);
    buffer_address : out unsigned(11 downto 0);
    buffer_rdata : in unsigned(7 downto 0);

    instruction_strobe : in std_logic;
    raster_number : in unsigned(11 downto 0);
    vicii_raster : in unsigned(11 downto 0);
    badline_toggle : in std_logic;
    debug_vector : in unsigned(63 downto 0);
    d031_write_toggle : in std_logic;
    cpu_arrest : out std_logic := '0';

    eth_keycode_toggle : out std_logic;
    eth_keycode : out unsigned(15 downto 0)
    );
end ethernet;

architecture stub of ethernet is
begin
  irq <= '1';
  cpu_ethernet_stream <= '0';
  eth_mdio <= 'Z';
  eth_mdc <= '0';
  eth_reset <= '1';
  eth_txd_out <= "11";
  eth_txen_out <= '0';
  fastio_rdata <= (others => 'Z');
  buffer_address <= (others => '0');
  cpu_arrest <= '0';
  eth_keycode_toggle <= '0';
  eth_keycode <= (others => '0');
end architecture stub;

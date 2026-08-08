-- Carve stub: quad SID + filters + coefficient ROMs (~5k LCs, several
-- BRAMs, carry-heavy). Sound tie-off approved for bring-up (FINDINGS #27).
-- Interface copied from src/vhdl/multisid.vhdl. data_o must idle at 'Z':
-- it participates in the iomapper's shared tristate fastio bus (the real
-- multisid drives data_buf <= 'Z' when not selected), and the tribuf
-- -merge -logic conversion treats a constant-'Z' driver as never-driving.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity multisid is
  port (
    cpuclock, phi0_1mhz, reset_high, w : in std_logic;
    leftsid_cs, rightsid_cs, frontsid_cs, backsid_cs, filter_cs : in std_logic;
    leftsid_out, rightsid_out, frontsid_out, backsid_out : out signed(17 downto 0);
    supersid_w1_cs, supersid_w2_cs, supersid_w3_cs, supersid_w4_cs : in std_logic;
    reg_loopback_cs : in std_logic;
    data_i : in std_logic_vector(7 downto 0);
    data_o : out std_logic_vector(7 downto 0);
    sid_mode : in unsigned(4 downto 0);
    address : in unsigned(11 downto 0);
    potl_x, potr_x, potl_y, potr_y : in unsigned(7 downto 0);
    leftsid_combined, rightsid_combined : out signed(17 downto 0)
    );
end entity multisid;

architecture rtl of multisid is
begin
  leftsid_out <= (others => '0');
  rightsid_out <= (others => '0');
  frontsid_out <= (others => '0');
  backsid_out <= (others => '0');
  leftsid_combined <= (others => '0');
  rightsid_combined <= (others => '0');
  data_o <= (others => 'Z');
end architecture rtl;

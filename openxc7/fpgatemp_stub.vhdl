-- Synthesis stub for fpgatemp: the real one reads die temperature via the
-- XADC primitive, and the openXC7 nextpnr chipdb has no XADC bel to place
-- ("Unable to place cell ... no Bels remaining of type 'XADC'").
-- Reports a constant ~40 degC (XADC code (40+273.15)*4096/503.975 = 2545).
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity fpgatemp is
	 Generic ( DELAY_CYCLES : natural := 480 );
    Port ( clk : in  STD_LOGIC;
           rst : in  STD_LOGIC;
           temp : out  STD_LOGIC_VECTOR (11 downto 0));
end fpgatemp;

architecture stub of fpgatemp is
begin
  temp <= x"9F1";
end architecture stub;

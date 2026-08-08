-- Carve stub: I2C touch-panel controller (~1.5k LCs incl. its i2c_master).
-- The Wukong has no touch panel. Interface copied from src/vhdl/touch.vhdl;
-- outputs tied to the entity's own port defaults, I2C lines released.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity touch is
  generic ( clock_frequency : integer );
  port (
    clock50mhz : in std_logic;
    sda : inout std_logic;
    scl : inout std_logic;
    touch_enabled : in std_logic := '1';

    x_invert : in std_logic := '0';
    y_invert : in std_logic := '0';
    x_mult : in unsigned(15 downto 0) := to_unsigned(2048,16);
    y_mult : in unsigned(15 downto 0) := to_unsigned(2048,16);
    x_delta : in unsigned(15 downto 0) := to_unsigned(0,16);
    y_delta : in unsigned(15 downto 0) := to_unsigned(0,16);

    scan_count : inout unsigned(7 downto 0) := x"00";
    b0 : out unsigned(7 downto 0) := x"00";
    b1 : out unsigned(7 downto 0) := x"00";
    b2 : out unsigned(7 downto 0) := x"00";
    b3 : out unsigned(7 downto 0) := x"00";
    b4 : out unsigned(7 downto 0) := x"00";
    b5 : out unsigned(7 downto 0) := x"00";
    touch_byte : out unsigned(7 downto 0) := x"BD";
    touch_byte_num : in unsigned(7 downto 0);

    gesture_event_id : out unsigned(3 downto 0) := x"0";
    gesture_event : out unsigned(3 downto 0) := x"0";
    gesture_timeout_out : out unsigned(7 downto 0) := x"00";

    touch1_active : buffer std_logic := '0';
    touch1_status : out std_logic_vector(1 downto 0) := "11";
    x1 : out unsigned(9 downto 0) := to_unsigned(0,10);
    y1 : out unsigned(9 downto 0) := to_unsigned(0,10);

    touch2_active : out std_logic := '0';
    touch2_status : out std_logic_vector(1 downto 0) := "11";
    x2 : out unsigned(9 downto 0) := to_unsigned(0,10);
    y2 : out unsigned(9 downto 0) := to_unsigned(0,10)
    );
end entity;

architecture stub of touch is
begin
  sda <= 'Z';
  scl <= 'Z';
  scan_count <= x"00";
  b0 <= x"00"; b1 <= x"00"; b2 <= x"00";
  b3 <= x"00"; b4 <= x"00"; b5 <= x"00";
  touch_byte <= x"BD";
  gesture_event_id <= x"0";
  gesture_event <= x"0";
  gesture_timeout_out <= x"00";
  touch1_active <= '0';
  touch1_status <= "11";
  x1 <= to_unsigned(0,10);
  y1 <= to_unsigned(0,10);
  touch2_active <= '0';
  touch2_status <= "11";
  x2 <= to_unsigned(0,10);
  y2 <= to_unsigned(0,10);
end architecture stub;

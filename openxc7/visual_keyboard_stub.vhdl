-- Carve stub: on-screen-keyboard overlay (~1.5k LCs + oskmem). PASS-THROUGH:
-- video pipeline element, so RGB + strobe are registered through together
-- (alignment preserved; OSK simply never appears). Interface copied from
-- src/vhdl/visual_keyboard.vhdl.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity visual_keyboard is
  port (
    pixelclock : in std_logic;

    ycounter_in : in integer range 0 to 2047;
    xcounter_in : in integer range 0 to 4095;

    lcd_display_enable : in std_logic;
    pixel_strobe_in : in std_logic;
    vgared_in : in  unsigned (7 downto 0);
    vgagreen_in : in  unsigned (7 downto 0);
    vgablue_in : in  unsigned (7 downto 0);

    pixel_strobe_out : out std_logic;
    vgared_out : out  unsigned (7 downto 0);
    vgagreen_out : out  unsigned (7 downto 0);
    vgablue_out : out  unsigned (7 downto 0);

    selected_row : in integer range 0 to 255 := 255;
    accessible_key : in unsigned(6 downto 0) := to_unsigned(127,7);
    dim_shift : in std_logic := '0';

    osk_debug_display : in std_logic := '0';
    visual_keyboard_enable : in std_logic := '0';
    keyboard_at_top : in std_logic;
    alternate_keyboard : in std_logic;
    instant_at_top : in std_logic;
    zoom_en_osk : in std_logic := '1';
    zoom_en_always : in std_logic := '1';

    osk_ystart : out unsigned(11 downto 0) := (others => '1');

    key1 : in unsigned(7 downto 0);
    key2 : in unsigned(7 downto 0);
    key3 : in unsigned(7 downto 0);
    key4 : in unsigned(7 downto 0);

    matrix_fetch_address : in unsigned(11 downto 0);
    matrix_rdata : out unsigned(7 downto 0);

    touch1_valid : in std_logic;
    touch1_x : in unsigned(13 downto 0);
    touch1_y : in unsigned(11 downto 0);
    touch1_key : out unsigned(7 downto 0) := x"FF";
    touch2_valid : in std_logic;
    touch2_x : in unsigned(13 downto 0);
    touch2_y : in unsigned(11 downto 0);
    touch2_key : out unsigned(7 downto 0) := x"FF"
    );
end visual_keyboard;

architecture stub of visual_keyboard is
begin
  process(pixelclock)
  begin
    if rising_edge(pixelclock) then
      pixel_strobe_out <= pixel_strobe_in;
      vgared_out <= vgared_in;
      vgagreen_out <= vgagreen_in;
      vgablue_out <= vgablue_in;
    end if;
  end process;

  osk_ystart <= (others => '1');
  matrix_rdata <= (others => '0');
  touch1_key <= x"FF";
  touch2_key <= x"FF";
end architecture stub;

-- Carve stub: matrix-mode "rain" compositor + terminal emulator (~0.9k LCs
-- + uart_charrom/termmem). PASS-THROUGH: RGB and x/y counters registered
-- through together on pixelclock (matrix debug console simply won't
-- display). terminal_emulator handshake kept permanently ready so the
-- monitor never blocks on it. Interface copied from src/vhdl/rain.vhdl.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity matrix_rain_compositor is
  port (
    clk : in std_logic;

    pal_mode : in std_logic;

    matrix_mode_enable : in std_logic;

    secure_mode_flag : in std_logic;

    monitor_char_in : in unsigned(7 downto 0);
    monitor_char_valid : in std_logic;
    terminal_emulator_ready : out std_logic := '1';
    terminal_emulator_ack : out std_logic := '1';

    pixelclock  : in  std_logic;
    pixel_y_scale_200 : in unsigned(3 downto 0);
    pixel_y_scale_400 : in unsigned(3 downto 0);
    ycounter_in : in unsigned(11 downto 0);
    ycounter_out : out unsigned(11 downto 0) := (others => '0');
    xcounter_in : in integer range 0 to 4095;
    xcounter_out : out integer;
    lcd_in_letterbox : in std_logic;

    osk_ystart : in unsigned(11 downto 0);
    visual_keyboard_enable : in std_logic;
    keyboard_at_top : in std_logic;

    matrix_fetch_address : out unsigned(11 downto 0) := x"000";
    matrix_rdata : in unsigned(7 downto 0);

    seed   : in  unsigned(15 downto 0);

    external_frame_x_zero : in std_logic;
    external_frame_y_zero : in std_logic;
    vgared_in : in unsigned(7 downto 0);
    vgagreen_in : in unsigned(7 downto 0);
    vgablue_in : in unsigned(7 downto 0);

    vgared_out : out unsigned(7 downto 0);
    vgagreen_out : out unsigned(7 downto 0);
    vgablue_out : out unsigned(7 downto 0)
    );
end matrix_rain_compositor;

architecture stub of matrix_rain_compositor is
begin
  process(pixelclock)
  begin
    if rising_edge(pixelclock) then
      vgared_out <= vgared_in;
      vgagreen_out <= vgagreen_in;
      vgablue_out <= vgablue_in;
      ycounter_out <= ycounter_in;
      xcounter_out <= xcounter_in;
    end if;
  end process;

  terminal_emulator_ready <= '1';
  terminal_emulator_ack <= '1';
  matrix_fetch_address <= x"000";
end architecture stub;

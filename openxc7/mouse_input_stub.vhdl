-- Carve stub: 1351/Amiga mouse decoder (~0.9k LCs). Joystick lines are
-- PASSED THROUGH unchanged (the real module filters them when a mouse is
-- detected); only mouse/paddle POT decoding is lost. POT outputs tied to
-- the entity's own idle defaults. Interface copied from
-- src/vhdl/mouse_input.vhdl.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity mouse_input is
  port (
    clk : in std_logic;
    phi_in_ntsc : in std_logic;

    amiga_mouse_enable_a : in std_logic;
    amiga_mouse_enable_b : in std_logic;
    amiga_mouse_assume_a : in std_logic;
    amiga_mouse_assume_b : in std_logic;

    pot_drain : buffer std_logic;
    fa_potx : in std_logic;
    fa_poty : in std_logic;
    fb_potx : in std_logic;
    fb_poty : in std_logic;

    fa_fire : in std_logic;
    fa_left : in std_logic;
    fa_right : in std_logic;
    fa_up : in std_logic;
    fa_down : in std_logic;

    fb_fire : in std_logic;
    fb_left : in std_logic;
    fb_right : in std_logic;
    fb_up : in std_logic;
    fb_down : in std_logic;

    fa_left_out : out std_logic :='1';
    fa_right_out : out std_logic :='1';
    fa_up_out : out std_logic :='1';
    fa_down_out : out std_logic :='1';

    fb_left_out : out std_logic :='1';
    fb_right_out : out std_logic :='1';
    fb_up_out : out std_logic :='1';
    fb_down_out : out std_logic :='1';

    mouse_debug : out unsigned(7 downto 0);

    pota_x : out unsigned(7 downto 0) := x"33";
    pota_y : out unsigned(7 downto 0) := x"44";
    potb_x : out unsigned(7 downto 0) := x"55";
    potb_y : out unsigned(7 downto 0) := x"66"
    );
end mouse_input;

architecture stub of mouse_input is
begin
  pot_drain <= '0';
  fa_left_out  <= fa_left;
  fa_right_out <= fa_right;
  fa_up_out    <= fa_up;
  fa_down_out  <= fa_down;
  fb_left_out  <= fb_left;
  fb_right_out <= fb_right;
  fb_up_out    <= fb_up;
  fb_down_out  <= fb_down;
  mouse_debug <= x"00";
  pota_x <= x"FF";
  pota_y <= x"FF";
  potb_x <= x"FF";
  potb_y <= x"FF";
end architecture stub;

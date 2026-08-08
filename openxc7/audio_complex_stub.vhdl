-- Carve stub: audio mixer + PDM/PCM/I2S transceivers (~2k LCs, DSP-heavy).
-- Sound tie-off approved for bring-up (FINDINGS #27). Interface copied from
-- src/vhdl/audio_complex.vhdl. audio_mix_rdata is a plain selected output
-- (no tristate bus), safe to tie high like the port default.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity audio_complex is
  generic ( clock_frequency : integer );
  port (
    cpuclock : in std_logic;

    audio_mix_reg : in unsigned(7 downto 0) := x"FF";
    audio_mix_write : in std_logic := '0';
    audio_mix_wdata : in unsigned(15 downto 0) := x"FFFF";
    audio_mix_rdata : out unsigned(15 downto 0) := x"FFFF";
    audio_loopback : out signed(15 downto 0) := x"FFFF";

    volume_knob1 : in unsigned(15 downto 0) := x"FFFF";
    volume_knob2 : in unsigned(15 downto 0) := x"FFFF";
    volume_knob3 : in unsigned(15 downto 0) := x"FFFF";
    volume_knob1_target : in unsigned(3 downto 0) := "1111";
    volume_knob2_target : in unsigned(3 downto 0) := "1111";
    volume_knob3_target : in unsigned(3 downto 0) := "1111";

    fm_left : in signed(15 downto 0);
    fm_right : in signed(15 downto 0);

    leftsid_audio_combined : in signed(17 downto 0);
    rightsid_audio_combined : in signed(17 downto 0);

    pcm_left : in signed(15 downto 0);
    pcm_right : in signed(15 downto 0);
    cpu_pcm_enable : in std_logic := '0';
    cpu_pcm_bypass : in std_logic := '0';
    cpu_pcm_left : in signed(15 downto 0) := x"0000";
    cpu_pcm_right : in signed(15 downto 0) := x"0000";
    pwm_mode_select : in std_logic := '1';

    i2s_master_clk : out std_logic := '0';
    i2s_master_sync : out std_logic := '0';

    i2s_speaker_data_out : out std_logic := '1';

    pcm_modem_clk : out std_logic := '0';
    pcm_modem_sync : out std_logic := '0';
    pcm_modem_clk_in : in std_logic;
    pcm_modem_sync_in : in std_logic;

    pcm_modem1_data_in : in std_logic := '0';
    pcm_modem1_data_out : out std_logic := '0';
    pcm_modem2_data_in : in std_logic := '0';
    pcm_modem2_data_out : out std_logic := '0';

    i2s_slave_clk : in std_logic := '0';
    i2s_slave_sync : in std_logic := '0';

    pcm_bluetooth_data_in : in std_logic := '0';
    pcm_bluetooth_data_out : out std_logic := '0';
    pcm_bluetooth_clk_in : in std_logic := '0';
    pcm_bluetooth_sync_in : in std_logic := '0';

    ampPWM_l : out std_logic;
    ampPWM_r : out std_logic;
    pcspeaker_left : out std_logic;
    pcspeaker_right : out std_logic;
    audio_left : out std_logic_vector(19 downto 0);
    audio_right : out std_logic_vector(19 downto 0);

    micData0 : in std_logic;
    micData1 : in std_logic;
    micClk : out std_logic;
    micLRSel : out std_logic := '0';
    headphone_mic : in std_logic
    );
end entity;

architecture stub of audio_complex is
begin
  audio_mix_rdata <= x"FFFF";
  audio_loopback <= (others => '0');
  i2s_master_clk <= '0';
  i2s_master_sync <= '0';
  i2s_speaker_data_out <= '0';
  pcm_modem_clk <= '0';
  pcm_modem_sync <= '0';
  pcm_modem1_data_out <= '0';
  pcm_modem2_data_out <= '0';
  pcm_bluetooth_data_out <= '0';
  ampPWM_l <= '0';
  ampPWM_r <= '0';
  pcspeaker_left <= '0';
  pcspeaker_right <= '0';
  audio_left <= (others => '0');
  audio_right <= (others => '0');
  micClk <= '0';
  micLRSel <= '0';
end architecture stub;

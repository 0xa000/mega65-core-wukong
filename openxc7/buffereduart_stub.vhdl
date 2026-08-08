-- Carve stub: 8-channel buffered UART (~2.9k LCs + 4KB RAM). Nothing on
-- the bench uses the extra serial ports (the debug monitor has its own
-- UART). Interface copied from src/vhdl/buffereduart.vhdl; fastio_rdata
-- and irq idle at 'Z' (shared tristate lines), TX lines idle high.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity buffereduart is
  port (
    clock : in std_logic;
    reset : in std_logic;
    irq : out std_logic := 'Z';
    buffereduart_cs : in std_logic;

    uart_rx : in std_logic_vector(7 downto 0) := (others => '1');
    uart_tx : out std_logic_vector(7 downto 0) := (others => '1');
    uart_ringindicate : in std_logic_vector(7 downto 0);

    fastio_addr : in unsigned(19 downto 0);
    fastio_write : in std_logic;
    fastio_read : in std_logic;
    fastio_wdata : in unsigned(7 downto 0);
    fastio_rdata : out unsigned(7 downto 0)
    );
end buffereduart;

architecture stub of buffereduart is
begin
  irq <= 'Z';
  uart_tx <= (others => '1');
  fastio_rdata <= (others => 'Z');
end architecture stub;

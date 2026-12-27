-- SPDX-License-Identifier: GPL-3.0-or-later
-- The CD FIFOs on Agilex 5, in place of rtl/cd/CDDA_FIFO.vhd, CDSUBC_FIFO.vhd and SCSI_FIFO.vhd (same names and
-- ports, no altera_mf): the first two were scfifo, SCSI_FIFO a dcfifo whose two clocks are both the core's clk_sys.

library ieee;
use ieee.std_logic_1164.all;

package tgfx_fifo_a5_pkg is
	component tgfx_a5_fifo
		generic (WIDTH : integer; WIDTHU : integer; WORDS : integer; DC : integer);
		port (
			clock : in  std_logic;
			aclr  : in  std_logic;
			sclr  : in  std_logic;
			data  : in  std_logic_vector(WIDTH-1 downto 0);
			wrreq : in  std_logic;
			rdreq : in  std_logic;
			q     : out std_logic_vector(WIDTH-1 downto 0);
			empty : out std_logic;
			full  : out std_logic);
	end component;
end package;


library ieee;
use ieee.std_logic_1164.all;
use work.tgfx_fifo_a5_pkg.all;

entity CDDA_FIFO is
	port (
		clock : in  std_logic;
		data  : in  std_logic_vector(31 downto 0);
		rdreq : in  std_logic;
		sclr  : in  std_logic;
		wrreq : in  std_logic;
		empty : out std_logic;
		full  : out std_logic;
		q     : out std_logic_vector(31 downto 0)
	);
end entity;

architecture a5 of CDDA_FIFO is
begin
	fifo : tgfx_a5_fifo
		generic map (WIDTH => 32, WIDTHU => 12, WORDS => 4096, DC => 0)
		port map (clock => clock, aclr => '0', sclr => sclr, data => data, wrreq => wrreq, rdreq => rdreq,
		          q => q, empty => empty, full => full);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use work.tgfx_fifo_a5_pkg.all;

entity CDSUBC_FIFO is
	port (
		clock : in  std_logic;
		data  : in  std_logic_vector(7 downto 0);
		rdreq : in  std_logic;
		sclr  : in  std_logic;
		wrreq : in  std_logic;
		empty : out std_logic;
		full  : out std_logic;
		q     : out std_logic_vector(7 downto 0)
	);
end entity;

architecture a5 of CDSUBC_FIFO is
begin
	fifo : tgfx_a5_fifo
		generic map (WIDTH => 8, WIDTHU => 9, WORDS => 490, DC => 0)
		port map (clock => clock, aclr => '0', sclr => sclr, data => data, wrreq => wrreq, rdreq => rdreq,
		          q => q, empty => empty, full => full);
end architecture;


library ieee;
use ieee.std_logic_1164.all;
use work.tgfx_fifo_a5_pkg.all;

entity SCSI_FIFO is
	port (
		aclr    : in  std_logic := '0';
		data    : in  std_logic_vector(7 downto 0);
		rdclk   : in  std_logic;
		rdreq   : in  std_logic;
		wrclk   : in  std_logic;
		wrreq   : in  std_logic;
		q       : out std_logic_vector(7 downto 0);
		rdempty : out std_logic;
		wrfull  : out std_logic
	);
end entity;

architecture a5 of SCSI_FIFO is
begin
	fifo : tgfx_a5_fifo
		generic map (WIDTH => 8, WIDTHU => 12, WORDS => 4096, DC => 1)
		port map (clock => wrclk, aclr => aclr, sclr => '0', data => data, wrreq => wrreq, rdreq => rdreq,
		          q => q, empty => rdempty, full => wrfull);
end architecture;

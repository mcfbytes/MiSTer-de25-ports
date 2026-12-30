-- SPDX-License-Identifier: MIT
-- rtl/mem/dual_port_ram.vhd (Josh Bassett, the licence below) for the DE25-Nano: the same entity on de25/rtl/dual_port_ram_a5.sv.
-- Both ports must be on one clock (every instance of this core is); clock_b is not connected.
--   __   __     __  __     __         __
--  /\ "-.\ \   /\ \/\ \   /\ \       /\ \
--  \ \ \-.  \  \ \ \_\ \  \ \ \____  \ \ \____
--   \ \_\\"\_\  \ \_____\  \ \_____\  \ \_____\
--    \/_/ \/_/   \/_____/   \/_____/   \/_____/
--   ______     ______       __     ______     ______     ______
--  /\  __ \   /\  == \     /\ \   /\  ___\   /\  ___\   /\__  _\
--  \ \ \/\ \  \ \  __<    _\_\ \  \ \  __\   \ \ \____  \/_/\ \/
--   \ \_____\  \ \_____\ /\_____\  \ \_____\  \ \_____\    \ \_\
--    \/_____/   \/_____/ \/_____/   \/_____/   \/_____/     \/_/
--
-- https://joshbassett.info
-- https://twitter.com/nullobject
-- https://github.com/nullobject
--
-- Copyright (c) 2020 Josh Bassett
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in all
-- copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
-- SOFTWARE.

-- 2022-05-24 Changed to use word count instead of address width
-- and renamed ports to match quartus IP naming
-- 2026-11-24 Arcade-Toaplan1 Phase 4: input clock enables cen_a/cen_b (default '1'), so a port runs on
-- clk_sys with an enable instead of a fabric clock; q holds between enables

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

--use work.common.all;
use work.math.all;

entity dual_port_ram is
  generic (
    LEN         : natural := 8192;
    DATA_WIDTH  : natural := 8
  );
  port (
    -- port A
    clock_a  : in std_logic;
    cen_a    : in std_logic := '1';
    address_a : in unsigned(ilog2(LEN)-1 downto 0);
    data_a  : in std_logic_vector(DATA_WIDTH-1 downto 0) := (others => '0');
    q_a : out std_logic_vector(DATA_WIDTH-1 downto 0);
    wren_a   : in std_logic := '0';

    -- port B
    clock_b  : in std_logic;
    cen_b    : in std_logic := '1';
    address_b : in unsigned(ilog2(LEN)-1 downto 0);
    data_b  : in std_logic_vector(DATA_WIDTH-1 downto 0) := (others => '0');
    q_b : out std_logic_vector(DATA_WIDTH-1 downto 0);
    wren_b   : in std_logic := '0'
  );
end dual_port_ram;

architecture arch of dual_port_ram is
  component a5_toaplan1_dpram is
    generic (ABITS : natural; DW : natural);
    port (
      clock : in std_logic;
      cen_a : in std_logic;
      address_a : in std_logic_vector(ABITS-1 downto 0);
      data_a : in std_logic_vector(DW-1 downto 0);
      wren_a : in std_logic;
      q_a : out std_logic_vector(DW-1 downto 0);
      cen_b : in std_logic;
      address_b : in std_logic_vector(ABITS-1 downto 0);
      data_b : in std_logic_vector(DW-1 downto 0);
      wren_b : in std_logic;
      q_b : out std_logic_vector(DW-1 downto 0)
    );
  end component;
begin
  ram : a5_toaplan1_dpram
  generic map (ABITS => ilog2(LEN), DW => DATA_WIDTH)
  port map (
    clock => clock_a,
    cen_a => cen_a,
    address_a => std_logic_vector(address_a),
    data_a => data_a,
    wren_a => wren_a,
    q_a => q_a,
    cen_b => cen_b,
    address_b => std_logic_vector(address_b),
    data_b => data_b,
    wren_b => wren_b,
    q_b => q_b
  );
end architecture arch;

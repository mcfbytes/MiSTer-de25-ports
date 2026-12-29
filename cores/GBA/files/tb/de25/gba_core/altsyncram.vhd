-- SPDX-License-Identifier: GPL-3.0-or-later
-- altsyncram as upstream's SyncRamDualByteEnable uses it: a port reads its own new data, and 'X' in the bytes a write
-- leaves out (NEW_DATA_NO_NBE_READ).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package altera_mf_components is
   component altsyncram
      generic
      (
         address_reg_b, clock_enable_input_a, clock_enable_input_b, clock_enable_output_a, clock_enable_output_b,
         indata_reg_b, intended_device_family, lpm_type : string;
         numwords_a, numwords_b : natural;
         operation_mode, outdata_aclr_a, outdata_aclr_b, outdata_reg_a, outdata_reg_b, power_up_uninitialized,
         read_during_write_mode_port_a, read_during_write_mode_port_b, init_file : string;
         widthad_a, widthad_b, width_a, width_b, width_byteena_a, width_byteena_b : natural;
         wrcontrol_wraddress_reg_b : string
      );
      port
      (
         address_a : in std_logic_vector(widthad_a-1 downto 0);
         address_b : in std_logic_vector(widthad_b-1 downto 0);
         clock0, clock1, clocken0, clocken1 : in std_logic;
         data_a : in std_logic_vector(width_a-1 downto 0);
         data_b : in std_logic_vector(width_b-1 downto 0);
         wren_a, wren_b : in std_logic;
         q_a : out std_logic_vector(width_a-1 downto 0);
         q_b : out std_logic_vector(width_b-1 downto 0);
         byteena_a : in std_logic_vector(width_byteena_a-1 downto 0);
         byteena_b : in std_logic_vector(width_byteena_b-1 downto 0)
      );
   end component;
end package;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity altsyncram is
   generic
   (
      address_reg_b, clock_enable_input_a, clock_enable_input_b, clock_enable_output_a, clock_enable_output_b,
      indata_reg_b, intended_device_family, lpm_type : string;
      numwords_a, numwords_b : natural;
      operation_mode, outdata_aclr_a, outdata_aclr_b, outdata_reg_a, outdata_reg_b, power_up_uninitialized,
      read_during_write_mode_port_a, read_during_write_mode_port_b, init_file : string;
      widthad_a, widthad_b, width_a, width_b, width_byteena_a, width_byteena_b : natural;
      wrcontrol_wraddress_reg_b : string
   );
   port
   (
      address_a : in std_logic_vector(widthad_a-1 downto 0);
      address_b : in std_logic_vector(widthad_b-1 downto 0);
      clock0, clock1, clocken0, clocken1 : in std_logic;
      data_a : in std_logic_vector(width_a-1 downto 0);
      data_b : in std_logic_vector(width_b-1 downto 0);
      wren_a, wren_b : in std_logic;
      q_a : out std_logic_vector(width_a-1 downto 0) := (others => '0');
      q_b : out std_logic_vector(width_b-1 downto 0) := (others => '0');
      byteena_a : in std_logic_vector(width_byteena_a-1 downto 0);
      byteena_b : in std_logic_vector(width_byteena_b-1 downto 0)
   );
end entity;

architecture sim of altsyncram is
   type mem_t is array (0 to numwords_a-1) of std_logic_vector(width_a-1 downto 0);
begin
   process (clock0)
      variable mem : mem_t := (others => (others => '0'));
      variable a, b : integer;
      variable qa, qb : std_logic_vector(width_a-1 downto 0);
   begin
      if rising_edge(clock0) then
         assert wren_b = '0' report "altsyncram model: port B writes" severity failure;
         a := to_integer(unsigned(address_a)); b := to_integer(unsigned(address_b));
         qa := mem(a); qb := mem(b);
         if wren_a = '1' then
            for i in 0 to width_byteena_a-1 loop
               if byteena_a(i) = '1' then
                  mem(a)(8*i+7 downto 8*i) := data_a(8*i+7 downto 8*i);
                  qa(8*i+7 downto 8*i)     := data_a(8*i+7 downto 8*i);
               else
                  qa(8*i+7 downto 8*i)     := (others => 'X');
               end if;
            end loop;
         end if;
         q_a <= qa; q_b <= qb;
      end if;
   end process;
end architecture;

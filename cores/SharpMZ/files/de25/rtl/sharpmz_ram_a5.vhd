-- SPDX-License-Identifier: GPL-3.0-or-later
-- dpram and dprom on Agilex 5, in place of rtl/dpram.vhd and rtl/dprom.vhd: upstream's names, generics, ports and
-- defaults around sharpmz_a5_tdp. Every instance has one clock on both ports, so clock_b is not used (de25/NOTES.md).

library ieee;
use ieee.std_logic_1164.all;

package sharpmz_ram_a5_pkg is
    function contents_of(init_file : string) return natural;

    component sharpmz_a5_tdp
        generic (
            AW       : natural;
            DW       : natural;
            CONTENTS : natural
        );
        port (
            clk    : in  std_logic;
            en_a   : in  std_logic;
            addr_a : in  std_logic_vector(AW-1 downto 0);
            d_a    : in  std_logic_vector(DW-1 downto 0);
            we_a   : in  std_logic;
            q_a    : out std_logic_vector(DW-1 downto 0);
            en_b   : in  std_logic;
            addr_b : in  std_logic_vector(AW-1 downto 0);
            d_b    : in  std_logic_vector(DW-1 downto 0);
            we_b   : in  std_logic;
            q_b    : out std_logic_vector(DW-1 downto 0)
        );
    end component;
end package;

package body sharpmz_ram_a5_pkg is
    -- The number of an init file in sharpmz_ram_a5.sv. A name not known here gives 99, which stops the build there.
    function contents_of(init_file : string) return natural is
    begin
        if init_file = "" then
            return 0;
        elsif init_file = "./software/mif/combined_mainmemory.mif" then
            return 1;
        elsif init_file = "./software/mif/combined_mrom.mif" then
            return 2;
        elsif init_file = "./software/mif/combined_cgrom.mif" then
            return 3;
        elsif init_file = "./software/mif/combined_keymap.mif" then
            return 4;
        elsif init_file = "./software/mif/ascii_conv.mif" then
            return 5;
        end if;
        return 99;
    end function;
end package body;

library ieee;
use ieee.std_logic_1164.all;
use work.sharpmz_ram_a5_pkg.all;

entity dpram is
    generic (
        init_file     : string  := "";
        widthad_a     : natural;
        width_a       : natural := 8;
        widthad_b     : natural;                                         -- must equal widthad_a, and width_b width_a:
        width_b       : natural := 8;                                    -- other widths do not fit the port map below
        outdata_reg_a : string  := "UNREGISTERED";
        outdata_reg_b : string  := "UNREGISTERED"
    );
    port (
        clock_a       : in  std_logic;
        clocken_a     : in  std_logic := '1';
        address_a     : in  std_logic_vector(widthad_a-1 downto 0);
        data_a        : in  std_logic_vector(width_a-1 downto 0);
        wren_a        : in  std_logic := '1';
        q_a           : out std_logic_vector(width_a-1 downto 0);

        clock_b       : in  std_logic;
        clocken_b     : in  std_logic := '1';
        address_b     : in  std_logic_vector(widthad_b-1 downto 0);
        data_b        : in  std_logic_vector(width_b-1 downto 0);
        wren_b        : in  std_logic := '1';
        q_b           : out std_logic_vector(width_b-1 downto 0)
    );
end entity;

architecture a5 of dpram is
    constant CONTENTS_N : natural := contents_of(init_file);
begin
    assert CONTENTS_N /= 99 report "sharpmz_ram_a5.vhd: unknown init_file " & init_file severity failure;
    ram : sharpmz_a5_tdp
        generic map (AW => widthad_a, DW => width_a, CONTENTS => CONTENTS_N)
        port map (
            clk    => clock_a,
            en_a   => clocken_a,
            addr_a => address_a,
            d_a    => data_a,
            we_a   => wren_a,
            q_a    => q_a,
            en_b   => clocken_b,
            addr_b => address_b,
            d_b    => data_b,
            we_b   => wren_b,
            q_b    => q_b
        );
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use work.sharpmz_ram_a5_pkg.all;

entity dprom is
    generic (
        init_file     : string  := "";
        widthad_a     : natural;
        width_a       : natural := 8;
        outdata_reg_a : string  := "UNREGISTERED";
        outdata_reg_b : string  := "UNREGISTERED"
    );
    port (
        address_a     : in  std_logic_vector(widthad_a-1 downto 0);
        clock_a       : in  std_logic;
        data_a        : in  std_logic_vector(width_a-1 downto 0) := (others => '0');
        wren_a        : in  std_logic := '0';
        q_a           : out std_logic_vector(width_a-1 downto 0);

        address_b     : in  std_logic_vector(widthad_a-1 downto 0);
        clock_b       : in  std_logic;
        data_b        : in  std_logic_vector(width_a-1 downto 0);
        wren_b        : in  std_logic;
        q_b           : out std_logic_vector(width_a-1 downto 0)
    );
end entity;

architecture a5 of dprom is
    constant CONTENTS_N : natural := contents_of(init_file);
begin
    assert CONTENTS_N /= 99 report "sharpmz_ram_a5.vhd: unknown init_file " & init_file severity failure;
    ram : sharpmz_a5_tdp
        generic map (AW => widthad_a, DW => width_a, CONTENTS => CONTENTS_N)
        port map (
            clk    => clock_a,
            en_a   => '1',
            addr_a => address_a,
            d_a    => data_a,
            we_a   => wren_a,
            q_a    => q_a,
            en_b   => '1',
            addr_b => address_b,
            d_b    => data_b,
            we_b   => wren_b,
            q_b    => q_b
        );
end architecture;

-- rtl/MC6847/VideoRam.vhd for the DE25-Nano: tb/de25/atom_vhdl.py holds the edits and checks this copy
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;

entity VideoRam is

    port (
        clka  : in  std_logic;
        wea   : in  std_logic;
        addra : in  std_logic_vector(12 downto 0);
        dina  : in  std_logic_vector(7 downto 0);
        douta : out std_logic_vector(7 downto 0);
        clkb  : in  std_logic;
        web   : in  std_logic;
        addrb : in  std_logic_vector(12 downto 0);
        dinb  : in  std_logic_vector(7 downto 0);
        doutb : out std_logic_vector(7 downto 0)
        );
end VideoRam;

architecture BEHAVIORAL of VideoRam is

    component a5_spram_sz is
        generic (addr_width : integer; data_width : integer; numwords : integer; mem_init_file : string; mem_name : string);
        port (
            clock   : in  std_logic;
            address : in  std_logic_vector(addr_width-1 downto 0);
            data    : in  std_logic_vector(data_width-1 downto 0);
            enable  : in  std_logic;
            wren    : in  std_logic;
            q       : out std_logic_vector(data_width-1 downto 0);
            cs      : in  std_logic
            );
    end component;

    component a5_dpram_difclk is
        generic (addr_width_a : integer; data_width_a : integer; addr_width_b : integer; data_width_b : integer;
                 mem_init_file : string);
        port (
            clock0    : in  std_logic;
            address_a : in  std_logic_vector(addr_width_a-1 downto 0);
            data_a    : in  std_logic_vector(data_width_a-1 downto 0);
            enable_a  : in  std_logic;
            wren_a    : in  std_logic;
            q_a       : out std_logic_vector(data_width_a-1 downto 0);
            cs_a      : in  std_logic;
            clock1    : in  std_logic;
            address_b : in  std_logic_vector(addr_width_b-1 downto 0);
            data_b    : in  std_logic_vector(data_width_b-1 downto 0);
            enable_b  : in  std_logic;
            wren_b    : in  std_logic;
            q_b       : out std_logic_vector(data_width_b-1 downto 0);
            cs_b      : in  std_logic
            );
    end component;

    signal ram_q  : std_logic_vector(7 downto 0);
    signal wea_d  : std_logic := '0';
    signal dina_d : std_logic_vector(7 downto 0) := (others => '0');

begin

    -- port A's copy: a write reads back its own data, which a one-port M20K does not promise
    ram_a : a5_spram_sz
    generic map (13, 8, 8192, " ", "MEM")
    port map (clock => clka, address => addra, data => dina, enable => '1', wren => wea, q => ram_q, cs => '1');

    process (clka)
    begin
        if rising_edge(clka) then
            wea_d  <= wea;
            dina_d <= dina;
        end if;
    end process;
    douta <= dina_d when wea_d = '1' else ram_q;

    -- port B's copy: written by port A, read on clkb. web and dinb are not used: the core holds web at 0
    ram_b : a5_dpram_difclk
    generic map (13, 8, 13, 8, " ")
    port map (clock0 => clka, address_a => addra, data_a => dina, enable_a => '1', wren_a => wea, q_a => open, cs_a => '1',
              clock1 => clkb, address_b => addrb, data_b => dinb, enable_b => '1', wren_b => '0', q_b => doutb, cs_b => '1');

end BEHAVIORAL;




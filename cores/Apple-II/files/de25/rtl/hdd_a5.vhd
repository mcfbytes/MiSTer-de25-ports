-- Made from rtl/hdd.vhd by tb/de25/apple2_vhdl.py --write: edit that list, not this file.
-------------------------------------------------------------------------------
--
-- HDD interface
--
-- This is a ProDOS HDD interface based on the AppleWin interface.
-- Currently, the CPU must be halted during command execution.
--
-- Steven A. Wilson
--
-------------------------------------------------------------------------------
-- Registers (per AppleWin source/Harddisk.cpp)
-- C0F0         (r)   EXECUTE AND RETURN STATUS
-- C0F1         (r)   STATUS (or ERROR)
-- C0F2         (r/w) COMMAND
-- C0F3         (r/w) UNIT NUMBER
-- C0F4         (r/w) LOW BYTE OF MEMORY BUFFER
-- C0F5         (r/w) HIGH BYTE OF MEMORY BUFFER
-- C0F6         (r/w) LOW BYTE OF BLOCK NUMBER
-- C0F7         (r/w) HIGH BYTE OF BLOCK NUMBER
-- C0F8         (r)   NEXT BYTE
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hdd is
  port (
    CLK_14M        : in std_logic;
    IO_SELECT      : in std_logic;      -- e.g., C600 - C6FF ROM
    DEVICE_SELECT  : in std_logic;      -- e.g., C0E0 - C0EF I/O locations
    RESET          : in std_logic;
    A              : in std_logic_vector(15 downto 0);
    RD             : in std_logic; -- 6502 RD/WR
    D_IN           : in std_logic_vector(7 downto 0);  -- From 6502
    D_OUT          : out std_logic_vector(7 downto 0);  -- To 6502
    sector         : out std_logic_vector(15 downto 0); -- Sector number to read/write
    hdd_read       : out std_logic;
    hdd_write      : out std_logic;
    hdd_mounted    : in std_logic;
    hdd_protect    : in std_logic;
    ram_addr       : in std_logic_vector(8 downto 0);  -- Address for sector buffer
    ram_di         : in std_logic_vector(7 downto 0);  -- Data to sector buffer
    ram_do         : out std_logic_vector(7 downto 0); -- Data from sector buffer
    ram_we         : in std_logic              -- Sector buffer write enable
    );
end hdd;

architecture rtl of hdd is
  signal rom_dout : unsigned(7 downto 0);

  -- Interface registers
  signal reg_status: unsigned(7 downto 0);
  signal reg_command: unsigned(7 downto 0);
  signal reg_unit: unsigned(7 downto 0);
  signal reg_mem_l: unsigned(7 downto 0);
  signal reg_mem_h: unsigned(7 downto 0);
  signal reg_block_l: unsigned(7 downto 0);
  signal reg_block_h: unsigned(7 downto 0);

  -- Internal sector buffer offset counter; incremented by
  -- access to C0F8 and reset when a command is written to
  -- C0F2.
  signal sec_addr: unsigned (8 downto 0);
  signal increment_sec_addr: std_logic;
  signal select_d: std_logic;

  -- Sector buffer: de25/rtl/ram_a5.sv; port A is the 6502's, port B the host's
  component a5_tdp is
    generic (ABITS : integer; BYTES : integer; BSIZE : integer);
    port (
      clock     : in std_logic;
      address_a : in std_logic_vector(8 downto 0);
      data_a    : in std_logic_vector(7 downto 0);
      wren_a    : in std_logic;
      byteena_a : in std_logic_vector(0 downto 0);
      q_a       : out std_logic_vector(7 downto 0);
      address_b : in std_logic_vector(8 downto 0);
      data_b    : in std_logic_vector(7 downto 0);
      wren_b    : in std_logic;
      byteena_b : in std_logic_vector(0 downto 0);
      q_b       : out std_logic_vector(7 downto 0)
      );
  end component;
  signal buf_addr : std_logic_vector(8 downto 0);
  signal buf_q    : std_logic_vector(7 downto 0);
  signal buf_we   : std_logic;
  signal buf_sel  : std_logic := '0';   -- the last clock read C0F8
  signal d_out_r  : unsigned(7 downto 0);
  signal rom_addr : unsigned(7 downto 0);

  -- ProDOS constants
  constant PRODOS_COMMAND_STATUS   : unsigned(7 downto 0) := X"00";
  constant PRODOS_COMMAND_READ     : unsigned(7 downto 0) := X"01";
  constant PRODOS_COMMAND_WRITE    : unsigned(7 downto 0) := X"02";
  constant PRODOS_COMMAND_FORMAT   : unsigned(7 downto 0) := X"03";
  constant PRODOS_STATUS_NO_DEVICE : unsigned(7 downto 0) := X"28";
  constant PRODOS_STATUS_PROTECT   : unsigned(7 downto 0) := X"2B";

begin
  sector <= std_logic_vector(reg_block_h & reg_block_l);

  rom_addr <= unsigned(A(7 downto 0));
  buf_addr <= std_logic_vector(sec_addr);
  buf_we   <= '1' when reset = '0' and DEVICE_SELECT = '1' and RD = '0' and A(3 downto 0) = X"8" else '0';
  D_OUT    <= buf_q when buf_sel = '1' else std_logic_vector(d_out_r);

  cpu_interface : process (CLK_14M)
  begin
    if rising_edge(CLK_14M) then
      d_out_r <= X"FF";
      buf_sel <= '0';
      hdd_read <= '0';
      hdd_write <= '0';
      if reset = '1' then
        reg_status <= X"00";
        reg_command <= X"00";
        reg_unit <= X"00";
        reg_mem_l <= X"00";
        reg_mem_h <= X"00";
        reg_block_l <= X"00";
        reg_block_h <= X"00";
      else
        select_d <= DEVICE_SELECT;
        if DEVICE_SELECT = '1' then
          if RD = '1' then
            case A(3 downto 0) is
              when X"0" =>
                sec_addr <= "000000000";
                case reg_command is
                  when PRODOS_COMMAND_STATUS =>
                    if hdd_mounted = '1' and reg_unit = X"70" then
                      reg_status <= X"00";
                      d_out_r <= X"00";
                    else
                      reg_status <= X"01";
                      d_out_r <= PRODOS_STATUS_NO_DEVICE;
                    end if;
                  when PRODOS_COMMAND_READ =>
                    if hdd_mounted = '1' and reg_unit = X"70" then
                      hdd_read <= '1';
                      reg_status <= X"00";
                      d_out_r <= X"00";
                    else
                      reg_status <= X"01";
                      d_out_r <= PRODOS_STATUS_NO_DEVICE;
                    end if;
                  when PRODOS_COMMAND_WRITE =>
                    if hdd_mounted = '0' or reg_unit /= X"70" then
                      d_out_r <= PRODOS_STATUS_NO_DEVICE;
                      reg_status <= X"01";
                    elsif hdd_protect = '1' then
                      d_out_r <= PRODOS_STATUS_PROTECT;
                    else
                      d_out_r <= X"00";
                      reg_status <= X"00";
                      hdd_write <= '1';
                    end if;
                    when others => null;
                end case;
              when X"1" =>
                d_out_r <= reg_status;
              when X"2" => d_out_r <= reg_command;
              when X"3" => d_out_r <= reg_unit;
              when X"4" => d_out_r <= reg_mem_l;
              when X"5" => d_out_r <= reg_mem_h;
              when X"6" => d_out_r <= reg_block_l;
              when X"7" => d_out_r <= reg_block_h;
              when X"8" =>
                buf_sel <= '1';
                increment_sec_addr <= '1';
              when others => null;
            end case;
          else -- RD = '0'; 6502 is writing
            case A(3 downto 0) is
              when X"2" =>
                if D_IN = X"02" then
                  sec_addr <= "000000000";
                end if;
                reg_command <= unsigned(D_IN);
              when X"3" => reg_unit <= unsigned(D_IN);
              when X"4" => reg_mem_l <= unsigned(D_IN);
              when X"5" => reg_mem_h <= unsigned(D_IN);
              when X"6" => reg_block_l <= unsigned(D_IN);
              when X"7" => reg_block_h <= unsigned(D_IN);
              when X"8" =>
                increment_sec_addr <= '1';
              when others => null;
            end case;
          end if; -- RD/WR
        elsif DEVICE_SELECT = '0' and select_d = '1' then
          if increment_sec_addr = '1' then
            sec_addr <= sec_addr + 1;
            increment_sec_addr <= '0';
          end if;
        elsif IO_SELECT = '1' then -- Firmware ROM read
          if RD = '1' then
            d_out_r <= rom_dout;
          end if;
        end if; -- DEVICE_SELECT/IO_SELECT
      end if; -- RESET
    end if;
  end process; -- cpu_interface

  -- Dual-ported RAM holding the contents of the sector
  sec_storage : a5_tdp
    generic map (ABITS => 9, BYTES => 1, BSIZE => 8)
    port map (
      clock     => CLK_14M,
      address_a => buf_addr,
      data_a    => D_IN,
      wren_a    => buf_we,
      byteena_a => "1",
      q_a       => buf_q,
      address_b => ram_addr,
      data_b    => ram_di,
      wren_b    => ram_we,
      byteena_b => "1",
      q_b       => ram_do
      );

  rom : entity work.hdd_rom port map (
    addr => rom_addr,
    clk  => CLK_14M,
    dout => rom_dout);
end rtl;

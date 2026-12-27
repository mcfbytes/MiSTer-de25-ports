-- The DE25-Nano copy of rtl/HUC6280/psg.vhd: the CH record is split by the process that writes it, and the LFO's 4-bit
-- literal is five bits wide (tb/de25/tgfx_de10_same.sh compares the rest; de25/NOTES.md, "VHDL").
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.STD_LOGIC_UNSIGNED.ALL;
use IEEE.NUMERIC_STD.ALL;

entity psg is
	port (
		CLK 	: in std_logic;
		CLKEN	: in std_logic;
		RESET_N	: in std_logic;

		-- CPU Interface
		DI		: in std_logic_vector(7 downto 0);
		A 		: in std_logic_vector(3 downto 0);
		WE		: in std_logic;

		-- DAC Interface
		DAC_LATCH	: in std_logic;
		LDATA		: out std_logic_vector(23 downto 0);
		RDATA		: out std_logic_vector(23 downto 0)
	);
end psg;

architecture rtl of psg is

-- R0 - Channel Selection
signal CHSEL	: integer range 0 to 7;
-- R1 - Main Volume Adjustement
signal LMAL		: std_logic_vector(3 downto 0);
signal RMAL		: std_logic_vector(3 downto 0);

-- R2-R7 - Channel specific registers
type wavedata_t is array(0 to 31) of std_logic_vector(4 downto 0);
-- written by the CPU interface process
type chana_t is
	record
		FREQ		: std_logic_vector(11 downto 0);
		DDA		: std_logic;
		CHON		: std_logic;
		AL			: std_logic_vector(4 downto 0);
		LAL		: std_logic_vector(3 downto 0);
		RAL		: std_logic_vector(3 downto 0);
		NG_FREQ	: std_logic_vector(4 downto 0);
		NE			: std_logic;
		WF_DATA	: wavedata_t;
		WF_RES	: std_logic;
		WF_INC	: std_logic;
		DA_OUT	: std_logic_vector(4 downto 0);
		LFO_FREQ	: std_logic_vector(7 downto 0);
		LFCTL		: std_logic_vector(1 downto 0);
		LFTRG		: std_logic;
	end record;
type chanarraya_t is array(0 to 5) of chana_t;
signal CHA		: chanarraya_t;
-- written by the generator process
type chanb_t is
	record
		WF_ADDR	: std_logic_vector(4 downto 0);
		WF_CNT	: std_logic_vector(12 downto 0);
		LFSR		: std_logic_vector(17 downto 0);
		NG_CNT	: std_logic_vector(11 downto 0);
		WF_OUT	: std_logic_vector(4 downto 0);
		NG_OUT	: std_logic_vector(4 downto 0);
		GL_OUT	: std_logic_vector(4 downto 0);
		LFO_CNT	: std_logic_vector(7 downto 0);
	end record;
type chanarrayb_t is array(0 to 5) of chanb_t;
signal CHB		: chanarrayb_t;
-- written by the LFO process
type chanc_t is
	record
		LFO_ADD 	: std_logic_vector(11 downto 0);
	end record;
type chanarrayc_t is array(0 to 5) of chanc_t;
signal CHC		: chanarrayc_t;

-- Channels mixing
signal LACC		: std_logic_vector(23 downto 0);
signal RACC		: std_logic_vector(23 downto 0);

signal VT_ADDR	: std_logic_vector(11 downto 0);
signal VT_DATA	: std_logic_vector(23 downto 0);

type mix_t is ( MIX_WAIT, MIX_NEXT, MIX_LREAD, MIX_LNEXT, MIX_RREAD, MIX_RNEXT, MIX_END );
signal MIX		: mix_t;
signal MIX_CNT	: std_logic_vector(2 downto 0);

signal LDATA_FF	: std_logic_vector(23 downto 0);
signal RDATA_FF	: std_logic_vector(23 downto 0);

begin

-- CPU Interface
process( CLK )
begin
	if rising_edge( CLK ) then

		for i in 0 to 5 loop
			CHA(i).WF_RES <= '0';
			CHA(i).WF_INC <= '0';
		end loop;

		if RESET_N = '0' then

			CHSEL <= 0;
			LMAL <= (others => '0');
			RMAL <= (others => '0');

			for i in 0 to 5 loop
				CHA(i).FREQ <= (others => '0');
				CHA(i).DDA <= '0';
				CHA(i).CHON <= '0';
				CHA(i).LAL <= (others => '0');
				CHA(i).RAL <= (others => '0');
				CHA(i).NG_FREQ <= (others => '0');
				CHA(i).NE <= '0';
				CHA(i).DA_OUT <= (others => '0');
				CHA(i).LFO_FREQ <= (others => '0');
				CHA(i).LFCTL <= "00";
				CHA(i).LFTRG <= '0';
			end loop;
		else
			if WE = '1' then
				case A is
				when "0000" =>
					CHSEL <= conv_integer(DI(2 downto 0));

				when "0001" =>
					LMAL <= DI(7 downto 4);
					RMAL <= DI(3 downto 0);

				when "0010" =>
					CHA(CHSEL).FREQ(7 downto 0) <= DI;

				when "0011" =>
					CHA(CHSEL).FREQ(11 downto 8) <= DI(3 downto 0);

				when "0100" =>
					CHA(CHSEL).CHON <= DI(7);
					CHA(CHSEL).DDA <= DI(6);
					CHA(CHSEL).AL <= DI(4 downto 0);
					if CHA(CHSEL).DDA = '1' and DI(6) = '0' then
						CHA(CHSEL).WF_RES <= '1';
					end if;

				when "0101" =>
					CHA(CHSEL).LAL <= DI(7 downto 4);
					CHA(CHSEL).RAL <= DI(3 downto 0);

				when "0110" =>
					if CHA(CHSEL).DDA = '0' then
						CHA(CHSEL).WF_DATA(conv_integer(CHB(CHSEL).WF_ADDR)) <= DI(4 downto 0);
					end if;
					if CHA(CHSEL).CHON = '1' then
						CHA(CHSEL).DA_OUT <= DI(4 downto 0);
					end if;
					if CHA(CHSEL).DDA = '0' and CHA(CHSEL).CHON = '0' then
						CHA(CHSEL).WF_INC <= '1';
					end if;

				when "0111" =>
					if CHSEL = 4 or CHSEL =5 then
						CHA(CHSEL).NE <= DI(7);
						CHA(CHSEL).NG_FREQ <= DI(4 downto 0);
					end if;

				when "1000" =>
					CHA(1).LFO_FREQ <= DI;

				when "1001" =>
					CHA(1).LFCTL <= DI(1 downto 0);
					CHA(1).LFTRG <= DI(7);

				when others => null;
				end case;
			end if;
		end if;
	end if;
end process;


process( CLK ) begin
	if rising_edge( CLK ) then
		for i in 0 to 5 loop
			if RESET_N = '0' then
				CHB(i).GL_OUT <= (others => '0');
				CHB(i).WF_CNT <= (others => '0');
				CHB(i).LFSR <= (others => '0');
				CHB(i).NG_CNT <= (others => '0');
				CHB(i).LFO_CNT <= (others => '0');
			else
				if CHA(i).WF_RES = '1' then
					CHB(i).WF_ADDR <= (others => '0');
				end if;
				if CHA(i).WF_INC = '1' then
					CHB(i).WF_ADDR <= CHB(i).WF_ADDR + 1;
				end if;

				if CHA(i).LFCTL /= "00" then
					CHB(i).WF_OUT <= CHA(i).WF_DATA(conv_integer(CHB(i).WF_ADDR));

					if CHA(i).LFTRG = '1' then
						CHB(i).WF_ADDR <= (others => '0');
						CHB(i).WF_CNT <= (CHA(i).FREQ - 1) & "1";
						CHB(i).LFO_CNT <= CHA(i).LFO_FREQ - 1;
					else
						if CLKEN = '1' then
							CHB(i).LFO_CNT <= CHB(i).LFO_CNT - 1;
							if CHB(i).LFO_CNT = 0 then
								CHB(i).LFO_CNT <= CHA(i).LFO_FREQ - 1;
								CHB(i).WF_CNT <= CHB(i).WF_CNT - 1;
								if CHB(i).WF_CNT = 0 then
									CHB(i).WF_CNT <= (CHA(i).FREQ - 1) & "1";
									CHB(i).WF_ADDR <= CHB(i).WF_ADDR + 1;
								end if;
							end if;
						end if;
					end if;
				elsif CHA(i).CHON = '0' then
					CHB(i).WF_CNT <= (CHA(i).FREQ - 1 + CHC(i).LFO_ADD) & "1";
				elsif CHA(i).DDA = '0' then
					CHB(i).WF_OUT <= CHA(i).WF_DATA(conv_integer(CHB(i).WF_ADDR));

					if CLKEN = '1' then
						CHB(i).WF_CNT <= CHB(i).WF_CNT - 1;
						if CHB(i).WF_CNT = 0 then
							CHB(i).WF_CNT <= (CHA(i).FREQ - 1 + CHC(i).LFO_ADD) & "1";
							CHB(i).WF_ADDR <= CHB(i).WF_ADDR + 1;
						end if;
					end if;
				end if;

				if CHA(i).NE = '0' then
				if CHA(i).NG_FREQ = "11111" then
						CHB(i).NG_CNT <= "000000111111";
					else
						CHB(i).NG_CNT <= ( not(CHA(i).NG_FREQ) - 1) & "1111111";
					end if;
				else
					if CHB(i).LFSR(0) = '0' then
						CHB(i).NG_OUT <= "00000";
					else
						CHB(i).NG_OUT <= "11111";
					end if;

					if CLKEN = '1' then
						CHB(i).NG_CNT <= CHB(i).NG_CNT - 1;
						if CHB(i).NG_CNT = 0 then
							if CHA(i).NG_FREQ = "11111" then
								CHB(i).NG_CNT <= "000000111111";
							else
								CHB(i).NG_CNT <= ( not(CHA(i).NG_FREQ) - 1) & "1111111";
							end if;
							if CHB(i).LFSR = 0 then
								CHB(i).LFSR(0) <= '1';
							else
								CHB(i).LFSR <= (CHB(i).LFSR(0) xor CHB(i).LFSR(1) xor CHB(i).LFSR(11) xor CHB(i).LFSR(12) xor CHB(i).LFSR(17)) & CHB(i).LFSR(17 downto 1);
							end if;
						end if;
					end if;
				end if;

				if CHA(i).CHON = '0' then
					CHB(i).GL_OUT <= "10000";		-- Not zero; this should be midpoint in the range to reduce 'pop' sound
				elsif CHA(i).DDA = '1' then
					CHB(i).GL_OUT <= CHA(i).DA_OUT;
				elsif CHA(i).NE = '1' then
					CHB(i).GL_OUT <= CHB(i).NG_OUT;
				else
					CHB(i).GL_OUT <= CHB(i).WF_OUT;
				end if;
			end if;
		end loop;
	end if;
end process;

process( CLK )
	variable DATA: std_logic_vector(4 downto 0);
begin
	if rising_edge( CLK ) then
		if RESET_N = '0' then
			for i in 0 to 5 loop
				CHC(i).LFO_ADD <= (others => '0');
			end loop;
		else
			DATA := CHA(1).WF_DATA(conv_integer(CHB(1).WF_ADDR)) xor "01000";
			CHC(0).LFO_ADD(11 downto 8) <= DATA(4) & DATA(4) & DATA(4) & DATA(4);
			case CHA(1).LFCTL is
			when "01" =>   CHC(0).LFO_ADD(7 downto 0) <= DATA(4) & DATA(4) & DATA(4) & DATA;
			when "10" =>   CHC(0).LFO_ADD(7 downto 0) <= DATA(4) & DATA & "00";
			when "11" =>   CHC(0).LFO_ADD(7 downto 0) <= DATA(3 downto 0) & "0000";
			when others => CHC(0).LFO_ADD <= (others => '0');
			end case;
		end if;
	end if;
end process;

-- Channels mixing
VT : entity work.dpram generic map (12,24,"HUC6280/voltab.mif")
port map (
	clock		=> CLK,
	address_a=> VT_ADDR,
	q_a		=> VT_DATA
);

process( CLK )
begin
	if rising_edge( CLK ) then
		if RESET_N = '0' then
			LDATA_FF <= (others => '0');
			RDATA_FF <= (others => '0');
			MIX <= MIX_WAIT;
		else
			case MIX is
			when MIX_WAIT =>
				LACC <= (others => '0');
				RACC <= (others => '0');
				MIX_CNT <= (others => '0');
				VT_ADDR <= (others => '1');
				if DAC_LATCH = '1' then
					MIX <= MIX_NEXT;
				end if;

			when MIX_NEXT =>
				VT_ADDR <= CHB(conv_integer(MIX_CNT)).GL_OUT
					& ( "1011101" - CHA(conv_integer(MIX_CNT)).AL - (CHA(conv_integer(MIX_CNT)).LAL & "1") - (LMAL & "1") );
				MIX <= MIX_LREAD;

			when MIX_LREAD =>
				MIX <= MIX_LNEXT;

			when MIX_LNEXT =>
				LACC <= LACC + VT_DATA;
				VT_ADDR <= CHB(conv_integer(MIX_CNT)).GL_OUT
					& ( "1011101" - CHA(conv_integer(MIX_CNT)).AL - (CHA(conv_integer(MIX_CNT)).RAL & "1") - (RMAL & "1") );
				MIX <= MIX_RREAD;

			when MIX_RREAD =>
				MIX <= MIX_RNEXT;

			when MIX_RNEXT =>
				RACC <= RACC + VT_DATA;
				if MIX_CNT = "101" then
					MIX <= MIX_END;
				else
					MIX_CNT <= MIX_CNT + 1;
					MIX <= MIX_NEXT;
				end if;

			when MIX_END =>
				LDATA_FF <= LACC;
				RDATA_FF <= RACC;
				MIX <= MIX_WAIT;

			when others => null;
			end case;
		end if;
	end if;
end process;

LDATA <= LDATA_FF;
RDATA <= RDATA_FF;

end rtl;


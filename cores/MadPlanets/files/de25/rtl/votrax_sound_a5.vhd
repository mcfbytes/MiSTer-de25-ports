-- Made by tb/de25/mp_copies.py from rtl/votrax_sound.vhd: do not edit (de25/NOTES.md, "Copies").
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity VotraxSound is
    generic (
        CLK_HZ  : integer := 50_000_000
    );
    port (
        clk : in std_logic;
        reset_n : in std_logic;
        phoneme : in std_logic_vector(5 downto 0);
        inflection : in std_logic_vector(1 downto 0);
        stb: in std_logic;
        ar : out std_logic;
        clk_dac : in std_logic_vector(7 downto 0);
        audio_out : out signed(15 downto 0);
        audio_valid : out std_logic
    );
end entity VotraxSound;

architecture RTL of VotraxSound is
    type inc_t is array (0 to 255) of unsigned(31 downto 0);
    -- floor(sc_hz * 2**32 / (18 * 50000000)), sc_hz = 950000 + (max(dac, 64) - 160) * 5500
    constant INC_ROM : inc_t := (
        x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6",
        x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6",
        x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6",
        x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6",
        x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6",
        x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6",
        x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6",
        x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6", x"001EBAA6",
        x"001EBAA6", x"001F212D", x"001F87B4", x"001FEE3B", x"002054C2", x"0020BB49", x"002121D0", x"00218857",
        x"0021EEDE", x"00225565", x"0022BBEC", x"00232273", x"002388FA", x"0023EF81", x"00245608", x"0024BC8F",
        x"00252316", x"0025899D", x"0025F024", x"002656AB", x"0026BD32", x"002723B9", x"00278A40", x"0027F0C7",
        x"0028574E", x"0028BDD6", x"0029245D", x"00298AE4", x"0029F16B", x"002A57F2", x"002ABE79", x"002B2500",
        x"002B8B87", x"002BF20E", x"002C5895", x"002CBF1C", x"002D25A3", x"002D8C2A", x"002DF2B1", x"002E5938",
        x"002EBFBF", x"002F2646", x"002F8CCD", x"002FF354", x"003059DB", x"0030C062", x"003126E9", x"00318D70",
        x"0031F3F7", x"00325A7E", x"0032C105", x"0033278C", x"00338E13", x"0033F49A", x"00345B21", x"0034C1A8",
        x"0035282F", x"00358EB6", x"0035F53D", x"00365BC4", x"0036C24B", x"003728D2", x"00378F59", x"0037F5E0",
        x"00385C67", x"0038C2EE", x"00392975", x"00398FFC", x"0039F683", x"003A5D0A", x"003AC392", x"003B2A19",
        x"003B90A0", x"003BF727", x"003C5DAE", x"003CC435", x"003D2ABC", x"003D9143", x"003DF7CA", x"003E5E51",
        x"003EC4D8", x"003F2B5F", x"003F91E6", x"003FF86D", x"00405EF4", x"0040C57B", x"00412C02", x"00419289",
        x"0041F910", x"00425F97", x"0042C61E", x"00432CA5", x"0043932C", x"0043F9B3", x"0044603A", x"0044C6C1",
        x"00452D48", x"004593CF", x"0045FA56", x"004660DD", x"0046C764", x"00472DEB", x"00479472", x"0047FAF9",
        x"00486180", x"0048C807", x"00492E8E", x"00499515", x"0049FB9C", x"004A6223", x"004AC8AA", x"004B2F31",
        x"004B95B8", x"004BFC3F", x"004C62C6", x"004CC94E", x"004D2FD5", x"004D965C", x"004DFCE3", x"004E636A",
        x"004EC9F1", x"004F3078", x"004F96FF", x"004FFD86", x"0050640D", x"0050CA94", x"0051311B", x"005197A2",
        x"0051FE29", x"005264B0", x"0052CB37", x"005331BE", x"00539845", x"0053FECC", x"00546553", x"0054CBDA",
        x"00553261", x"005598E8", x"0055FF6F", x"005665F6", x"0056CC7D", x"00573304", x"0057998B", x"00580012",
        x"00586699", x"0058CD20", x"005933A7", x"00599A2E", x"005A00B5", x"005A673C", x"005ACDC3", x"005B344A",
        x"005B9AD1", x"005C0158", x"005C67DF", x"005CCE66", x"005D34ED", x"005D9B74", x"005E01FB", x"005E6882",
        x"005ECF0A", x"005F3591", x"005F9C18", x"0060029F", x"00606926", x"0060CFAD", x"00613634", x"00619CBB",
        x"00620342", x"006269C9", x"0062D050", x"006336D7", x"00639D5E", x"006403E5", x"00646A6C", x"0064D0F3",
        x"0065377A", x"00659E01", x"00660488", x"00666B0F", x"0066D196", x"0067381D", x"00679EA4", x"0068052B",
        x"00686BB2", x"0068D239", x"006938C0", x"00699F47", x"006A05CE", x"006A6C55", x"006AD2DC", x"006B3963");

    signal inc_sc01       : unsigned(31 downto 0);
    signal phase_sc01     : unsigned(31 downto 0) := (others => '0');
    signal sclock      : std_logic := '0';
    signal cclock      : std_logic := '0';

    signal sc01_audio    : signed(17 downto 0);
    signal sc01_av       : std_logic;

    signal rc_amp         : signed(18 downto 0); -- *1.5 intermediate

begin
    assert CLK_HZ = 50_000_000 report "INC_ROM is for CLK_HZ 50000000" severity failure;

    -- ================================================================
    -- DDS: SC01 sample tick generator
    -- ================================================================
    process (clk)
        variable sum : unsigned(32 downto 0);
        variable toggle : std_logic := '0';
    begin
        if rising_edge(clk) then
            if reset_n = '0' then
                phase_sc01 <= (others => '0');
                sclock <= '0';
                cclock <= '0';
                toggle := '0';
            else
                sum := ('0' & phase_sc01) + ('0' & inc_sc01);
                phase_sc01 <= sum(31 downto 0);
                sclock <= sum(32);
                cclock <= '0';
                if sum(32) = '1' then
                    toggle := not toggle;
                    if toggle = '1' then
                        cclock <= '1';
                    end if;
                end if;
            end if;
        end if;
    end process;

    -- ================================================================
    -- Clock DAC → DDS increment + speech_clock for resampler
    -- DEN_SC01 = 18 * CLK_HZ, auto-computed from generic
    -- ================================================================
    process (clk)
    begin
        if rising_edge(clk) then
            if reset_n = '0' then
                inc_sc01 <= (others => '0');
            else
                inc_sc01 <= INC_ROM(to_integer(unsigned(clk_dac)));
            end if;
        end if;
    end process;

    -- ================================================================
    -- SC01-A core
    -- ================================================================
    U_SC01A : entity work.sc01a
        generic map (
            IS_SC01A => 0
        )
        port map (
            clk        => clk,
            reset_n    => reset_n,
            p          => phoneme,
            inflection => inflection,
            stb        => stb,
            ar         => ar,
            sclock_en  => sclock,
            cclock_en  => cclock,
            audio_out  => sc01_audio,
            audio_valid => sc01_av
        );

    -- ================================================================
    -- Output
    -- ================================================================

    -- x1.5 gain (rc_out + rc_out>>1), saturate to 16-bit
    rc_amp <= resize(sc01_audio, 19) + resize(shift_right(sc01_audio, 1), 19);

    audio_out <= to_signed( 32767, 16) when rc_amp >  65535 else
                      to_signed(-32768, 16) when rc_amp < -65536 else
                      rc_amp(16 downto 1);
    audio_valid <= sc01_av;

end architecture RTL;

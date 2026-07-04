----------------------------------------------------------------------------------
-- Module: red_detector
-- Engineer: Tuna (KTU Bitirme Projesi)
--
-- Description:
--   RGB444 piksel akisindan k\xc4\xb1rm\xc4\xb1z\xc4\xb1 pikselleri tespit eder.
--   Her piksel icin 3 kosul:
--     1. R > G + R_G_MARGIN  (kirmizi yeqilden belirgin yuksek)
--     2. R > B + R_B_MARGIN  (kirmizi maviden belirgin yuksek)
--     3. R > R_MIN_INTENSITY (siyah/koyu pikselleri reddet)
--
--   Cikis tek pixel gecikmeli (1 cycle latency) registered binary mask.
--   Pixel valid sinyali de senkronize edilir, dolayisiyla downstream modul
--   ayni clock domain'de centroid hesaplayabilir.
--
--   Referans projedeki ov7670_capture modulunun cikisina dogrudan baglanir.
--   ov7670_capture'da:
--     dout(11 downto 8) = R (4-bit)
--     dout(7  downto 4) = G (4-bit)
--     dout(3  downto 0) = B (4-bit)
--     we = '1' her gecerli piksel icin (1 cycle yuksek)
--
-- Generic parametreler kalibrasyonla ayarlanir.
-- Ilk denemede:
--   R_MIN_INTENSITY = 8   (15'in yarisi, orta-yuksek kirmizi)
--   R_G_MARGIN      = 3   (R en az G+3 olsun)
--   R_B_MARGIN      = 3   (R en az B+3 olsun)
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity red_detector is
    generic (
        R_MIN_INTENSITY : integer range 0 to 15 := 8;
        R_G_MARGIN      : integer range 0 to 15 := 3;
        R_B_MARGIN      : integer range 0 to 15 := 3
    );
    Port (
        clk         : in  STD_LOGIC;
        rst         : in  STD_LOGIC;
        -- Giris: RGB444 piksel ve valid sinyali (ov7670_capture'dan)
        pixel_rgb   : in  STD_LOGIC_VECTOR(11 downto 0);
        pixel_valid : in  STD_LOGIC;
        -- Cikis: 1-bit kirmizi maske ve valid (1 cycle gecikmeli)
        is_red      : out STD_LOGIC;
        red_valid   : out STD_LOGIC
    );
end red_detector;

architecture Behavioral of red_detector is

    -- Kombinasyonel test sonucu
    signal r_channel : unsigned(3 downto 0);
    signal g_channel : unsigned(3 downto 0);
    signal b_channel : unsigned(3 downto 0);
    signal cond_min  : std_logic;
    signal cond_rg   : std_logic;
    signal cond_rb   : std_logic;
    signal is_red_c  : std_logic;

begin

    -- RGB444 kanallari ayikla
    r_channel <= unsigned(pixel_rgb(11 downto 8));
    g_channel <= unsigned(pixel_rgb(7  downto 4));
    b_channel <= unsigned(pixel_rgb(3  downto 0));

    -- 3 kosulu kombinasyonel olarak test et
    cond_min <= '1' when r_channel > to_unsigned(R_MIN_INTENSITY, 4) else '0';
    cond_rg  <= '1' when r_channel > (g_channel + to_unsigned(R_G_MARGIN, 4)) else '0';
    cond_rb  <= '1' when r_channel > (b_channel + to_unsigned(R_B_MARGIN, 4)) else '0';

    -- Hepsi saglaniyorsa kirmizi
    is_red_c <= cond_min and cond_rg and cond_rb;

    -- 1 cycle register: timing kapanis i\xc3\xa7in ve downstream senkronizasyon icin
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                is_red    <= '0';
                red_valid <= '0';
            else
                is_red    <= is_red_c and pixel_valid;
                red_valid <= pixel_valid;
            end if;
        end if;
    end process;

end Behavioral;

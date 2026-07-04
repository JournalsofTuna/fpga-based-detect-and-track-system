----------------------------------------------------------------------------------
-- Module: pixel_counter
-- Engineer: Tuna (KTU Bitirme Projesi)
--
-- Description:
--   OV7670 kameradan gelen vsync/href sinyallerini kullanarak her piksel icin
--   (x, y) koordinati uretir. Bu koordinatlar centroid hesabi icin kullanilir.
--
--   Calisma mantigi:
--     - VSYNC dusus kenari        -> yeni frame basliyor, x=0, y=0
--     - HREF yukselis kenari       -> yeni satir basliyor, x=0
--     - HREF dusus kenari          -> satir bitti, y = y + 1
--     - pixel_valid='1' her geldigi cycle'da x = x + 1
--
--   QVGA modu (320x240) icin:
--     x: 0..319  (9-bit yeterli, 10-bit kullaniyoruz emniyet payi icin)
--     y: 0..239  (8-bit yeterli, 9-bit kullaniyoruz emniyet payi icin)
--
--   ONEMLI: OV7670'in vsync polaritesi register ayarina gore degisir. Bu
--           modul "vsync='1' aktif, dusus kenarinda frame baslar" varsayar.
--           Eger sistem ters calisirsa polariteyi top_level'da NOT'la.
--
--   Cikis koordinati pixel_valid ile ayni cycle'da gecerlidir (kombinasyonel
--   degil, kayitli). Red_detector 1 cycle gecikme yarattigi icin downstream
--   modulde hizalama yapilmasi gerekecek.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity pixel_counter is
    generic (
        -- Maksimum x ve y degerleri. QVGA icin (319, 239); simulasyonda kucuk degerler
        -- verilebilir ki testler hizli olsun.
        MAX_X : integer := 319;
        MAX_Y : integer := 239
    );
    Port (
        clk         : in  STD_LOGIC;                       -- pclk (kamera saati)
        rst         : in  STD_LOGIC;                       -- senkron reset
        vsync       : in  STD_LOGIC;                       -- OV7670 vsync
        href        : in  STD_LOGIC;                       -- OV7670 href
        pixel_valid : in  STD_LOGIC;                       -- ov7670_capture.we
        x_coord     : out STD_LOGIC_VECTOR(9 downto 0);    -- 0..319 (QVGA)
        y_coord     : out STD_LOGIC_VECTOR(8 downto 0);    -- 0..239 (QVGA)
        frame_end   : out STD_LOGIC                        -- VSYNC yukselis = frame bitti pulsi (1 cycle)
    );
end pixel_counter;

architecture Behavioral of pixel_counter is

    signal x_reg        : unsigned(9 downto 0) := (others => '0');
    signal y_reg        : unsigned(8 downto 0) := (others => '0');
    signal vsync_prev   : std_logic := '0';
    signal href_prev    : std_logic := '0';
    signal frame_end_r  : std_logic := '0';

begin

    x_coord   <= std_logic_vector(x_reg);
    y_coord   <= std_logic_vector(y_reg);
    frame_end <= frame_end_r;

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                x_reg       <= (others => '0');
                y_reg       <= (others => '0');
                vsync_prev  <= '0';
                href_prev   <= '0';
                frame_end_r <= '0';
            else
                -- Kenar dedektorleri icin onceki degerleri sakla
                vsync_prev <= vsync;
                href_prev  <= href;

                -- Varsayilan: frame_end pulsi sadece 1 cycle yuksek
                frame_end_r <= '0';

                -- VSYNC yukselis kenari -> frame bitti, bir sonraki frame icin reset
                -- Burada yukselis kenari "frame bitti" demektir (vsync aktif yuksek)
                if vsync = '1' and vsync_prev = '0' then
                    x_reg       <= (others => '0');
                    y_reg       <= (others => '0');
                    frame_end_r <= '1';   -- downstream module "frame bitti" sinyali

                -- HREF yukselis kenari -> yeni satir basliyor, x=0
                elsif href = '1' and href_prev = '0' then
                    x_reg <= (others => '0');

                -- HREF dusus kenari -> satir bitti, y artir
                elsif href = '0' and href_prev = '1' then
                    if y_reg < to_unsigned(MAX_Y, 9) then
                        y_reg <= y_reg + 1;
                    end if;
                    -- not: x burada artirmiyoruz, bir sonraki HREF yukselisinde sifirlanacak

                -- Piksel valid: x artir
                elsif pixel_valid = '1' then
                    if x_reg < to_unsigned(MAX_X, 10) then
                        x_reg <= x_reg + 1;
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;

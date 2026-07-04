----------------------------------------------------------------------------------
-- Module: Address_Generator (modifiye edilmis surum)
--
-- Description:
--   320x240 QVGA goruntuyu 640x480 VGA monitorde tam ekran goruntuler.
--   Her QVGA pikseli 2x2 olarak gosterilir (zoom yok, sadece tekrar).
--
--   Mantik: VGA monitorun yatay ve dikey sayaclarini tutar:
--     - Yatay sayac (h_pos): 0..639 (her clk25 cycle'da artar enable iken)
--     - Dikey sayac (v_pos): 0..479 (her satir sonunda artar)
--   QVGA adresi:
--     addr = (v_pos / 2) * 320 + (h_pos / 2)
--
--   vsync='0' geldiginde butun sayaclar sifirlanir (yeni VGA frame'i basliyor).
--
--   rez_160x120 ve rez_320x240 portlari geri uyumluluk icin tutuluyor ama
--   bu surum sadece 320x240 modunu destekliyor (tam ekran).
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity Address_Generator is
    Port (
        CLK25       : in  STD_LOGIC;
        enable      : in  STD_LOGIC;
        rez_160x120 : in  STD_LOGIC;   -- (kullanilmiyor, geri uyumluluk icin)
        rez_320x240 : in  STD_LOGIC;   -- (kullanilmiyor, geri uyumluluk icin)
        vsync       : in  STD_LOGIC;
        address     : out STD_LOGIC_VECTOR (18 downto 0)
    );
end Address_Generator;

architecture Behavioral of Address_Generator is
    -- VGA monitor pozisyon sayaclari
    signal h_pos : unsigned(9 downto 0) := (others => '0');  -- 0..639
    signal v_pos : unsigned(9 downto 0) := (others => '0');  -- 0..479

    -- Adres hesabi: (v_pos / 2) * 320 + (h_pos / 2)
    signal addr_calc : unsigned(18 downto 0);

begin

    -- Kombinasyonel adres hesabi
    -- v_pos / 2 -> 8-bit (0..239), 320 ile carp -> 17-bit
    -- h_pos / 2 -> 9-bit (0..319), toplama -> 18-bit
    -- 19-bit yeterli (320*240 = 76800 < 2^17, emniyet payi)
    addr_calc <= resize(
                    (resize(v_pos(9 downto 1), 19) * to_unsigned(320, 10)) +
                    resize(h_pos(9 downto 1), 19),
                    19
                 );

    address <= std_logic_vector(addr_calc);

    process(CLK25)
    begin
        if rising_edge(CLK25) then
            if vsync = '0' then
                -- Yeni VGA frame, sayaclari sifirla
                h_pos <= (others => '0');
                v_pos <= (others => '0');
            elsif enable = '1' then
                -- Aktif piksel: h_pos artir
                if h_pos = to_unsigned(639, 10) then
                    h_pos <= (others => '0');
                    -- Satir sonu, v_pos artir
                    if v_pos = to_unsigned(479, 10) then
                        v_pos <= (others => '0');
                    else
                        v_pos <= v_pos + 1;
                    end if;
                else
                    h_pos <= h_pos + 1;
                end if;
            end if;
            -- enable='0' iken sayaclar sabit kalir (blanking bolgesi)
        end if;
    end process;

end Behavioral;

----------------------------------------------------------------------------------
-- Module: stability_tracker
-- Engineer: Tuna (KTU Bitirme Projesi)
--
-- Description:
--   Her yeni centroid degeri geldiginde onceki centroid ile karsilastirir.
--   Eger yeni centroid +/-TOLERANCE piksel araliginda ise sayaci artirir,
--   degilse sayaci 1'e dusurur (yeni stabil baslangic). Sayaç STABLE_FRAMES
--   degerine ulastiginda target_locked='1' bir cycle yuksek pulsi cikar.
--
--   QVGA + 30 fps senaryosunda:
--     TOLERANCE     = 3   (+/-3 piksel kamera gurultusunu yutar)
--     STABLE_FRAMES = 90  (3 saniye)
--
--   pause girisi: servo hareket ederken stabilite takibi durur. pause='1'
--   geldiginde sayaç sifirlanir, target_locked uretilmez. Servo bitince
--   pause dusurulur, yeni sayim baslar.
--
--   pixel_count=0 (hedef goruntudede yok) durumunda sayaç sifirlanir.
--
--   Cikis ayrica son stabil centroid'i de saklar; servo_controller bu
--   degeri kullanarak hangi yone donecegini belirler.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity stability_tracker is
    generic (
        -- Piksel toleransi (her iki yon icin de gecerli)
        TOLERANCE     : integer := 3;
        -- Stabilite sayisi (frame). 30 fps icin 3 saniye = 90 frame
        STABLE_FRAMES : integer := 90
    );
    Port (
        clk            : in  STD_LOGIC;
        rst            : in  STD_LOGIC;
        -- Giris: yeni centroid (centroid_calculator'dan)
        centroid_valid : in  STD_LOGIC;
        x_centroid     : in  STD_LOGIC_VECTOR(9 downto 0);
        y_centroid     : in  STD_LOGIC_VECTOR(8 downto 0);
        pixel_count    : in  STD_LOGIC_VECTOR(16 downto 0);
        -- Kontrol: servo hareket ederken stabilite takibini durdur
        pause          : in  STD_LOGIC;
        -- Cikis: hedef kilitlendi pulsi ve son kilitli centroid degerleri
        target_locked  : out STD_LOGIC;
        locked_x       : out STD_LOGIC_VECTOR(9 downto 0);
        locked_y       : out STD_LOGIC_VECTOR(8 downto 0);
        -- Debug: sayacin anlik degeri (8-bit)
        stable_count_dbg : out STD_LOGIC_VECTOR(7 downto 0)
    );
end stability_tracker;

architecture Behavioral of stability_tracker is

    -- Son centroid degerleri (karsilastirma referansi)
    signal last_x : unsigned(9 downto 0) := (others => '0');
    signal last_y : unsigned(8 downto 0) := (others => '0');

    -- Stabilite sayaci
    -- 90 icin 7-bit yeter (max 127), 8-bit emniyet payi
    signal stable_count : unsigned(7 downto 0) := (others => '0');

    -- Cikis register'lari
    signal target_locked_r : std_logic := '0';
    signal locked_x_r      : unsigned(9 downto 0) := (others => '0');
    signal locked_y_r      : unsigned(8 downto 0) := (others => '0');

begin

    target_locked <= target_locked_r;
    locked_x      <= std_logic_vector(locked_x_r);
    locked_y      <= std_logic_vector(locked_y_r);
    stable_count_dbg <= std_logic_vector(stable_count);

    process(clk)
        variable new_x       : unsigned(9 downto 0);
        variable new_y       : unsigned(8 downto 0);
        variable cnt         : unsigned(16 downto 0);
        variable x_in_range  : boolean;
        variable y_in_range  : boolean;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                last_x          <= (others => '0');
                last_y          <= (others => '0');
                stable_count    <= (others => '0');
                target_locked_r <= '0';
                locked_x_r      <= (others => '0');
                locked_y_r      <= (others => '0');
            else
                -- Varsayilan: target_locked pulsi 1 cycle sonra dusurulur
                target_locked_r <= '0';

                -- Pause aktifse sayaci sifirla, hicbir karsilastirma yapma
                if pause = '1' then
                    stable_count <= (others => '0');

                -- Yeni centroid geldiyse karsilastir
                elsif centroid_valid = '1' then
                    new_x := unsigned(x_centroid);
                    new_y := unsigned(y_centroid);
                    cnt   := unsigned(pixel_count);

                    -- Hedef yoksa sadece sayaci sifirla (last_x/y'yi koruyuruz)
                    -- Bu sayede 1-2 frame'lik kisa kayiplar saymayi sifirlamaz,
                    -- kirmizi geri geldiginde yine yakin olan centroid'le devam eder
                    if cnt = 0 then
                        stable_count <= (others => '0');
                    else
                        -- Tolerans kontrolu (unsigned guvenli)
                        -- x in range: |new_x - last_x| <= TOLERANCE
                        x_in_range :=
                            (new_x <= last_x + to_unsigned(TOLERANCE, 10)) and
                            (new_x + to_unsigned(TOLERANCE, 10) >= last_x);

                        y_in_range :=
                            (new_y <= last_y + to_unsigned(TOLERANCE, 9)) and
                            (new_y + to_unsigned(TOLERANCE, 9) >= last_y);

                        -- last_x/last_y'yi her zaman guncelle (son centroid referansi)
                        last_x <= new_x;
                        last_y <= new_y;

                        if x_in_range and y_in_range then
                            -- Stabil: sayaci artir
                            if stable_count = to_unsigned(STABLE_FRAMES - 1, 8) then
                                -- Hedef kilitlendi
                                target_locked_r <= '1';
                                locked_x_r      <= new_x;
                                locked_y_r      <= new_y;
                                stable_count    <= (others => '0');
                            else
                                stable_count <= stable_count + 1;
                            end if;
                        else
                            -- Hareket var: sayaci 1'e dusur (yeni stabil baslangic)
                            stable_count <= to_unsigned(1, 8);
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;
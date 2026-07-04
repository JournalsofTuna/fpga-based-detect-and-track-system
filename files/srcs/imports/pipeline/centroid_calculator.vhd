----------------------------------------------------------------------------------
-- Module: centroid_calculator
-- Engineer: Tuna (KTU Bitirme Projesi)
--
-- Description:
--   Bir frame boyunca k\xc4\xb1rm\xc4\xb1z\xc4\xb1 piksellerin x/y koordinatlar\xc4\xb1n\xc4\xb1 toplar ve
--   frame sonunda ortalama (centroid) hesaplar.
--
--   Calisma:
--     - is_red='1' her geldiginde: x_sum += x_coord, y_sum += y_coord, count += 1
--     - frame_end='1' (vsync yukselis) geldiginde:
--         1. x_sum / count bolme baslat (divider)
--         2. divider done -> x_centroid kayit
--         3. y_sum / count bolme baslat
--         4. divider done -> y_centroid kayit
--         5. centroid_valid pulsi cikart, sum/count'lari sifirla
--
--   Kaynak: tek divider instance, sirali kullanim. Frame'ler arasi 33ms,
--           biz ~70 cycle (~700ns) kullaniyoruz, yeterli zaman var.
--
--   Sum boyutu hesabi:
--     QVGA: 320x240 = 76,800 piksel max
--     x_max = 319, y_max = 239
--     x_sum max = 319 * 76,800 = 24,499,200 (~25M) -> 25-bit yeter, 32-bit kullaniyoruz
--     y_sum max = 239 * 76,800 = 18,355,200 (~18.5M) -> 25-bit yeter, 32-bit kullaniyoruz
--     count max = 76,800 -> 17-bit yeter, 32-bit kullaniyoruz
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity centroid_calculator is
    Port (
        clk            : in  STD_LOGIC;
        rst            : in  STD_LOGIC;
        -- Giris: kirmizi piksel ve koordinatlari (red_detector + pixel_counter)
        is_red         : in  STD_LOGIC;
        x_coord        : in  STD_LOGIC_VECTOR(9 downto 0);
        y_coord        : in  STD_LOGIC_VECTOR(8 downto 0);
        frame_end      : in  STD_LOGIC;
        -- Cikis: hesaplanan centroid ve valid pulsi
        x_centroid     : out STD_LOGIC_VECTOR(9 downto 0);   -- 0..319
        y_centroid     : out STD_LOGIC_VECTOR(8 downto 0);   -- 0..239
        pixel_count    : out STD_LOGIC_VECTOR(16 downto 0);  -- 0..76800
        centroid_valid : out STD_LOGIC                       -- 1 cycle pulsi, yeni centroid hazir
    );
end centroid_calculator;

architecture Behavioral of centroid_calculator is

    component divider
        generic (WIDTH : integer := 32);
        Port (
            clk      : in  STD_LOGIC;
            rst      : in  STD_LOGIC;
            start    : in  STD_LOGIC;
            dividend : in  STD_LOGIC_VECTOR(31 downto 0);
            divisor  : in  STD_LOGIC_VECTOR(31 downto 0);
            quotient : out STD_LOGIC_VECTOR(31 downto 0);
            done     : out STD_LOGIC
        );
    end component;

    -- Toplama register'lari (frame icinde birikir)
    signal x_sum_reg  : unsigned(31 downto 0) := (others => '0');
    signal y_sum_reg  : unsigned(31 downto 0) := (others => '0');
    signal count_reg  : unsigned(31 downto 0) := (others => '0');

    -- Bolme sirasinda kullanilan snapshot kopyalari (sum'lar reset edilirken bolme devam etsin)
    signal x_sum_snap : std_logic_vector(31 downto 0) := (others => '0');
    signal y_sum_snap : std_logic_vector(31 downto 0) := (others => '0');
    signal count_snap : std_logic_vector(31 downto 0) := (others => '0');

    -- Divider sinyalleri
    signal div_start    : std_logic := '0';
    signal div_dividend : std_logic_vector(31 downto 0) := (others => '0');
    signal div_quotient : std_logic_vector(31 downto 0);
    signal div_done     : std_logic;

    -- Centroid kayit register'lari
    signal x_cent_reg : unsigned(9 downto 0) := (others => '0');
    signal y_cent_reg : unsigned(8 downto 0) := (others => '0');
    signal cent_valid_reg : std_logic := '0';

    -- FSM
    type state_t is (ACCUMULATE, START_X_DIV, WAIT_X_DIV, START_Y_DIV, WAIT_Y_DIV, FINISH_FRAME);
    signal state : state_t := ACCUMULATE;

begin

    x_centroid     <= std_logic_vector(x_cent_reg);
    y_centroid     <= std_logic_vector(y_cent_reg);
    -- ONEMLI: pixel_count, snapshot'tan gelir. Boylece centroid_valid='1'
    --         iken pixel_count ayni frame'in degerini gosterir, anlik count_reg
    --         degil. count_reg yeni frame icin zaten sifirlanmis olabilir.
    pixel_count    <= count_snap(16 downto 0);
    centroid_valid <= cent_valid_reg;

    -- Tek divider instance, FSM ile sirali kullanim
    div_inst: divider
        generic map (WIDTH => 32)
        port map (
            clk      => clk,
            rst      => rst,
            start    => div_start,
            dividend => div_dividend,
            divisor  => count_snap,
            quotient => div_quotient,
            done     => div_done
        );

    main_proc: process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                x_sum_reg      <= (others => '0');
                y_sum_reg      <= (others => '0');
                count_reg      <= (others => '0');
                x_cent_reg     <= (others => '0');
                y_cent_reg     <= (others => '0');
                cent_valid_reg <= '0';
                div_start      <= '0';
                state          <= ACCUMULATE;
            else
                -- Varsayilan: tek-cycle pulsi sinyalleri sifirla
                div_start      <= '0';
                cent_valid_reg <= '0';

                -- AKKUMULASYON: her cycle is_red kontrol et (FSM state'inden bagimsiz)
                -- Boylece ACCUMULATE state'inde de bolme sirasinda da yeni
                -- frame'in pikselleri birikmeye baslayabilir. Ama snapshot
                -- alindigi icin onceki frame'in bolmesi etkilenmez.
                if is_red = '1' then
                    x_sum_reg <= x_sum_reg + resize(unsigned(x_coord), 32);
                    y_sum_reg <= y_sum_reg + resize(unsigned(y_coord), 32);
                    count_reg <= count_reg + 1;
                end if;

                case state is

                    when ACCUMULATE =>
                        -- Frame bitti, snapshot al ve bolmeyi tetikle
                        if frame_end = '1' then
                            -- Snapshot: bolme i\xc3\xa7in ge\xc3\xa7erli degerleri kilitle
                            x_sum_snap <= std_logic_vector(x_sum_reg);
                            y_sum_snap <= std_logic_vector(y_sum_reg);
                            count_snap <= std_logic_vector(count_reg);

                            -- Yeni frame icin sum/count sifirla
                            -- (eger is_red ayni cycle'da geldiyse onun ekledigi
                            --  degeri kaybediyoruz ama bu 1 piksellik hata tolere edilebilir)
                            x_sum_reg <= (others => '0');
                            y_sum_reg <= (others => '0');
                            count_reg <= (others => '0');

                            state <= START_X_DIV;
                        end if;

                    when START_X_DIV =>
                        -- count_snap=0 ise (hicbir kirmizi piksel yok) bolme yapma
                        if unsigned(count_snap) = 0 then
                            x_cent_reg     <= (others => '0');
                            y_cent_reg     <= (others => '0');
                            cent_valid_reg <= '1';
                            state          <= ACCUMULATE;
                        else
                            div_dividend <= x_sum_snap;
                            div_start    <= '1';
                            state        <= WAIT_X_DIV;
                        end if;

                    when WAIT_X_DIV =>
                        if div_done = '1' then
                            -- x_centroid sonucunu kaydet (en alt 10 bit yeterli, 0..319)
                            x_cent_reg <= unsigned(div_quotient(9 downto 0));
                            state      <= START_Y_DIV;
                        end if;

                    when START_Y_DIV =>
                        div_dividend <= y_sum_snap;
                        div_start    <= '1';
                        state        <= WAIT_Y_DIV;

                    when WAIT_Y_DIV =>
                        if div_done = '1' then
                            y_cent_reg <= unsigned(div_quotient(8 downto 0));
                            state      <= FINISH_FRAME;
                        end if;

                    when FINISH_FRAME =>
                        -- Centroid hazir, 1 cycle valid pulsi
                        cent_valid_reg <= '1';
                        state          <= ACCUMULATE;

                end case;
            end if;
        end if;
    end process;

end Behavioral;

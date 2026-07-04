----------------------------------------------------------------------------------
-- Module: servo_controller
-- Engineer: Tuna (KTU Bitirme Projesi)
--
-- Description:
--   stability_tracker'dan target_locked='1' pulsi geldiginde:
--     1. locked_x ve locked_y'yi al
--     2. Frame merkezinden hatayi hesapla (signed)
--     3. Hata b\xc3\xbcy\xc3\xbckl\xc3\xbcgune gore pulse suresi hesapla
--     4. Pan ve tilt servolari paralel olarak hareket ettir
--     5. Hareket bittiginde busy='0' yap (stability_tracker yeniden calisir)
--
--   Hata -> sure formulu:
--     duration_ms = |error| * COEFFICIENT
--   Generic ile ayarlanabilir (kalibrasyon).
--
--   Yön mantigi:
--     x_error > 0 -> cisim merkezin saginda -> servo saga donsun  (mode = DIR_B)
--     x_error < 0 -> cisim merkezin solunda  -> servo sola donsun (mode = DIR_A)
--     y_error > 0 -> cisim merkezin asaginda -> servo asaga donsun (mode = DIR_B)
--     y_error < 0 -> cisim merkezin yukarisinda -> servo yukari (mode = DIR_A)
--
--   FSM:
--     IDLE -> target_locked geldi -> COMPUTE
--     COMPUTE -> hata ve sure hesapla -> MOVING
--     MOVING -> sayaci say, sure bitince -> IDLE
--   Pan ve tilt sayaclari ayri ve paralel. busy = (pan_busy OR tilt_busy)
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity servo_controller is
    generic (
        CLK_FREQ_HZ          : integer := 100_000_000;
        FRAME_CENTER_X       : integer := 160;   -- QVGA 320/2
        FRAME_CENTER_Y       : integer := 120;   -- QVGA 240/2
        -- Hata x katsayi = ms cinsinden sure
        -- Ornek: COEFFICIENT_X=5 -> 100 piksel hata = 500 ms donus
        -- Kalibrasyon ile ayarlanir
        COEFFICIENT_X_MS     : integer := 5;
        COEFFICIENT_Y_MS     : integer := 5;
        -- Maksimum hareket suresi (emniyet sinirlamasi, ms)
        -- CR servo acisi bilmedigi icin tehlikeli buyuk donuse engel
        MAX_DURATION_MS      : integer := 1000
    );
    Port (
        clk           : in  STD_LOGIC;    -- ana saat (pclk veya clk100)
        pwm_clk       : in  STD_LOGIC;    -- PWM saati: SABIT 100 MHz, kameradan bagimsiz
        rst           : in  STD_LOGIC;
        -- Stability tracker'dan girisler
        target_locked : in  STD_LOGIC;
        locked_x      : in  STD_LOGIC_VECTOR(9 downto 0);
        locked_y      : in  STD_LOGIC_VECTOR(8 downto 0);
        -- Servo PWM cikislari
        pan_pwm       : out STD_LOGIC;
        tilt_pwm      : out STD_LOGIC;
        -- Durum cikislari
        busy          : out STD_LOGIC;    -- '1' = hareket ediyor, stability pause edilmeli
        pause_out     : out STD_LOGIC     -- = busy (stability_tracker'a yonlendirme)
    );
end servo_controller;

architecture Behavioral of servo_controller is

    component cr_servo_pulse_gen
        generic (
            CLK_FREQ_HZ    : integer := 100_000_000;
            STOP_PULSE_US  : integer := 1500;
            DIR_A_PULSE_US : integer := 1000;
            DIR_B_PULSE_US : integer := 2000;
            PWM_FREQ_HZ    : integer := 50
        );
        Port (
            clk     : in  STD_LOGIC;
            rst     : in  STD_LOGIC;
            mode    : in  STD_LOGIC_VECTOR(1 downto 0);
            pwm_out : out STD_LOGIC
        );
    end component;

    -- 1 ms = (CLK_FREQ_HZ / 1000) cycle, FSM saatine gore (clk girisi)
    constant MS_TO_CYCLES : integer := CLK_FREQ_HZ / 1000;

    -- Sayac genisligi: max 1000 ms * 100,000 = 100,000,000 cycle < 2^27
    -- 28-bit emniyet payi
    signal pan_counter   : unsigned(27 downto 0) := (others => '0');
    signal tilt_counter  : unsigned(27 downto 0) := (others => '0');
    signal pan_target    : unsigned(27 downto 0) := (others => '0');
    signal tilt_target   : unsigned(27 downto 0) := (others => '0');

    signal pan_mode      : std_logic_vector(1 downto 0) := "00";
    signal tilt_mode     : std_logic_vector(1 downto 0) := "00";
    signal pan_busy      : std_logic := '0';
    signal tilt_busy     : std_logic := '0';

    -- Cross-clock synchronizer (clk domain'inden pwm_clk domain'ine)
    -- 2-flop synchronizer her bit icin: pan_mode (2 bit) + tilt_mode (2 bit) = 4 bit
    -- Mode sinyalleri yavas degisir (frame rate ~30 Hz), metastability riski cok dusuk
    signal pan_mode_sync1  : std_logic_vector(1 downto 0) := "00";
    signal pan_mode_sync2  : std_logic_vector(1 downto 0) := "00";
    signal tilt_mode_sync1 : std_logic_vector(1 downto 0) := "00";
    signal tilt_mode_sync2 : std_logic_vector(1 downto 0) := "00";

begin

    busy      <= pan_busy or tilt_busy;
    pause_out <= pan_busy or tilt_busy;

    -- ============ CROSS-CLOCK SYNCHRONIZER (clk -> pwm_clk) ============
    -- pan_mode ve tilt_mode FSM'de (clk domain) hesaplaniyor, pulse_gen
    -- pwm_clk domain'inde calisiyor. 2-flop synchronizer metastability'yi onler.
    sync_proc: process(pwm_clk)
    begin
        if rising_edge(pwm_clk) then
            pan_mode_sync1  <= pan_mode;
            pan_mode_sync2  <= pan_mode_sync1;
            tilt_mode_sync1 <= tilt_mode;
            tilt_mode_sync2 <= tilt_mode_sync1;
        end if;
    end process;

    -- ============ PWM JENERATORLERI (pwm_clk = sabit 50 MHz / clk_camera) ============
    -- Pan servo PWM jeneratoru
    pan_pwm_inst: cr_servo_pulse_gen
        generic map (
            CLK_FREQ_HZ => 50_000_000   -- SABIT, pwm_clk = clk_camera = 50 MHz
        )
        port map (
            clk     => pwm_clk,
            rst     => rst,
            mode    => pan_mode_sync2,
            pwm_out => pan_pwm
        );

    -- Tilt servo PWM jeneratoru
    tilt_pwm_inst: cr_servo_pulse_gen
        generic map (
            CLK_FREQ_HZ => 50_000_000   -- SABIT, pwm_clk = clk_camera = 50 MHz
        )
        port map (
            clk     => pwm_clk,
            rst     => rst,
            mode    => tilt_mode_sync2,
            pwm_out => tilt_pwm
        );

    -- Ana kontrol prosesi
    process(clk)
        variable x_int     : integer;
        variable y_int     : integer;
        variable x_err     : integer;
        variable y_err     : integer;
        variable x_abs     : integer;
        variable y_abs     : integer;
        variable x_dur_ms  : integer;
        variable y_dur_ms  : integer;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                pan_counter  <= (others => '0');
                tilt_counter <= (others => '0');
                pan_target   <= (others => '0');
                tilt_target  <= (others => '0');
                pan_mode     <= "00";
                tilt_mode    <= "00";
                pan_busy     <= '0';
                tilt_busy    <= '0';
            else
                -- Yeni hedef kilitlendi: hata hesabi ve hareket baslat
                -- ONEMLI: busy iken yeni target_locked'i kabul etmiyoruz.
                --         Stability_tracker pause aktifken zaten uretmemeli ama
                --         emniyet i\xc3\xa7in burada da filtreliyoruz.
                if target_locked = '1' and pan_busy = '0' and tilt_busy = '0' then

                    x_int := to_integer(unsigned(locked_x));
                    y_int := to_integer(unsigned(locked_y));
                    x_err := x_int - FRAME_CENTER_X;
                    y_err := y_int - FRAME_CENTER_Y;

                    -- Mutlak deger
                    if x_err < 0 then
                        x_abs := -x_err;
                    else
                        x_abs := x_err;
                    end if;
                    if y_err < 0 then
                        y_abs := -y_err;
                    else
                        y_abs := y_err;
                    end if;

                    -- Sure hesabi (ms)
                    x_dur_ms := x_abs * COEFFICIENT_X_MS;
                    y_dur_ms := y_abs * COEFFICIENT_Y_MS;

                    -- Emniyet sinirlamasi
                    if x_dur_ms > MAX_DURATION_MS then
                        x_dur_ms := MAX_DURATION_MS;
                    end if;
                    if y_dur_ms > MAX_DURATION_MS then
                        y_dur_ms := MAX_DURATION_MS;
                    end if;

                    -- Pan kanali
                    if x_abs = 0 then
                        -- Hata yok, pan hareket etmiyor
                        pan_mode <= "00";
                        pan_busy <= '0';
                    else
                        pan_target  <= to_unsigned(x_dur_ms * MS_TO_CYCLES, 28);
                        pan_counter <= (others => '0');
                        pan_busy    <= '1';
                        if x_err > 0 then
                            pan_mode <= "10";   -- saga don (DIR_B)
                        else
                            pan_mode <= "01";   -- sola don (DIR_A)
                        end if;
                    end if;

                    -- Tilt kanali (paralel)
                    if y_abs = 0 then
                        tilt_mode <= "00";
                        tilt_busy <= '0';
                    else
                        tilt_target  <= to_unsigned(y_dur_ms * MS_TO_CYCLES, 28);
                        tilt_counter <= (others => '0');
                        tilt_busy    <= '1';
                        if y_err > 0 then
                            tilt_mode <= "10";  -- asagiya don (DIR_B)
                        else
                            tilt_mode <= "01";  -- yukariya don (DIR_A)
                        end if;
                    end if;

                else
                    -- Hareket halindeyse sayaclari isle

                    -- Pan sayaci
                    if pan_busy = '1' then
                        if pan_counter >= pan_target then
                            pan_busy <= '0';
                            pan_mode <= "00";   -- dur
                        else
                            pan_counter <= pan_counter + 1;
                        end if;
                    end if;

                    -- Tilt sayaci (paralel)
                    if tilt_busy = '1' then
                        if tilt_counter >= tilt_target then
                            tilt_busy <= '0';
                            tilt_mode <= "00";  -- dur
                        else
                            tilt_counter <= tilt_counter + 1;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;

----------------------------------------------------------------------------------
-- Module: cr_servo_pulse_gen
-- Engineer: Tuna (KTU Bitirme Projesi)
--
-- Description:
--   Continuous-rotation (CR) servo icin 3 modlu PWM jeneratoru.
--   PWM frekansi sabit 50 Hz (20 ms periyot).
--   Pulse genisligi:
--     Mode 0 (STOP)   : 1.5 ms = 150,000 cycle  -> servo durur (dead band)
--     Mode 1 (DIR_A)  : 1.0 ms = 100,000 cycle  -> bir yone tam hiz
--     Mode 2 (DIR_B)  : 2.0 ms = 200,000 cycle  -> ters yone tam hiz
--
--   Mode girisi 2-bit:
--     "00" = STOP
--     "01" = DIR_A (negatif/sol/yukari)
--     "10" = DIR_B (pozitif/sag/asagi)
--     "11" = STOP (guvenli default)
--
--   Mode degisikligi periyot icindeki bir sonraki sayac sifirlamada gecerli olur
--   (jitter onleme degil, sade tasarim).
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity cr_servo_pulse_gen is
    generic (
        CLK_FREQ_HZ    : integer := 100_000_000;
        -- NOT: 1500 us teorik dead band, ama bu CR servonun gercek dur noktasi
        --      sabah testinde 1530 us civari oldugu bulundu (pan_angle=13 -> dur).
        --      Eger servo hala donuyorsa 1525-1540 araliginda dene.
        STOP_PULSE_US  : integer := 1530;
        -- DIR_A: sol/yukari yon. Bu CR servoda sol y\xc3\xb6n daha zayifti:
        --        1000 us'de duraklayarak donuyordu, 900 us'e dusuruldu (kalibrasyon).
        DIR_A_PULSE_US : integer := 1250;
        -- DIR_B: sag/asagi yon. 2000 us = simetrik.
        DIR_B_PULSE_US : integer := 1750;
        PWM_FREQ_HZ    : integer := 50
    );
    Port (
        clk     : in  STD_LOGIC;
        rst     : in  STD_LOGIC;
        mode    : in  STD_LOGIC_VECTOR(1 downto 0);  -- "00"=stop, "01"=A, "10"=B
        pwm_out : out STD_LOGIC
    );
end cr_servo_pulse_gen;

architecture Behavioral of cr_servo_pulse_gen is

    constant PERIOD_CYCLES : integer := CLK_FREQ_HZ / PWM_FREQ_HZ;
    constant STOP_CYCLES   : integer := (CLK_FREQ_HZ / 1_000_000) * STOP_PULSE_US;
    constant DIR_A_CYCLES  : integer := (CLK_FREQ_HZ / 1_000_000) * DIR_A_PULSE_US;
    constant DIR_B_CYCLES  : integer := (CLK_FREQ_HZ / 1_000_000) * DIR_B_PULSE_US;

    -- 100 MHz @ 20 ms periyot = 2,000,000 < 2^21, 22-bit emniyet
    signal counter     : unsigned(21 downto 0) := (others => '0');
    signal pulse_width : unsigned(21 downto 0) := to_unsigned(STOP_CYCLES, 22);

begin

    -- Mode girisini pulse genisligine cevir (kombinasyonel)
    process(mode)
    begin
        case mode is
            when "01"   => pulse_width <= to_unsigned(DIR_A_CYCLES, 22);
            when "10"   => pulse_width <= to_unsigned(DIR_B_CYCLES, 22);
            when others => pulse_width <= to_unsigned(STOP_CYCLES, 22);
        end case;
    end process;

    -- Periyot sayaci ve PWM ciktisi
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                counter <= (others => '0');
                pwm_out <= '0';
            else
                if counter >= to_unsigned(PERIOD_CYCLES - 1, 22) then
                    counter <= (others => '0');
                else
                    counter <= counter + 1;
                end if;

                if counter < pulse_width then
                    pwm_out <= '1';
                else
                    pwm_out <= '0';
                end if;
            end if;
        end if;
    end process;

end Behavioral;
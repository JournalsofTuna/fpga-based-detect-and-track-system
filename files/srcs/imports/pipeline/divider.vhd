----------------------------------------------------------------------------------
-- Module: divider
-- Engineer: Tuna (KTU Bitirme Projesi)
--
-- Description:
--   32-bit unsigned tamsayi b\xc3\xb6lme: dividend / divisor -> quotient.
--   Shift-and-subtract algoritmasi kullanir; her cycle 1 bit cozer.
--   32 cycle sonra sonuc hazirdir.
--
--   Protokol:
--     - start='1' geldigi cycle'da dividend/divisor yakalanir, hesap baslar.
--     - done='1' bir cycle yuksek olur sonu\xc3\xa7 hazir oldugunda.
--     - quotient cikisi done='1' iken gecerlidir, sonra korunur.
--     - Divisor=0 durumunda quotient=0 dondurulur (NaN olmasin).
--
--   Bu modul iki kez sirali kullanilir: once x_sum/pixel_count, sonra
--   y_sum/pixel_count. Ucuncu parti (centroid_calculator) bu siralamayi
--   yonetir.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity divider is
    generic (
        WIDTH : integer := 32
    );
    Port (
        clk      : in  STD_LOGIC;
        rst      : in  STD_LOGIC;
        start    : in  STD_LOGIC;
        dividend : in  STD_LOGIC_VECTOR(WIDTH-1 downto 0);
        divisor  : in  STD_LOGIC_VECTOR(WIDTH-1 downto 0);
        quotient : out STD_LOGIC_VECTOR(WIDTH-1 downto 0);
        done     : out STD_LOGIC
    );
end divider;

architecture Behavioral of divider is

    type state_t is (IDLE, COMPUTE, FINISH);
    signal state : state_t := IDLE;

    signal remainder    : unsigned(WIDTH-1 downto 0) := (others => '0');
    signal quotient_reg : unsigned(WIDTH-1 downto 0) := (others => '0');
    signal dividend_reg : unsigned(WIDTH-1 downto 0) := (others => '0');
    signal divisor_reg  : unsigned(WIDTH-1 downto 0) := (others => '0');
    signal bit_index    : integer range 0 to WIDTH := 0;
    signal done_reg     : std_logic := '0';

begin

    quotient <= std_logic_vector(quotient_reg);
    done     <= done_reg;

    process(clk)
        variable shifted_rem : unsigned(WIDTH-1 downto 0);
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state        <= IDLE;
                remainder    <= (others => '0');
                quotient_reg <= (others => '0');
                bit_index    <= 0;
                done_reg     <= '0';
            else
                case state is

                    when IDLE =>
                        done_reg <= '0';
                        if start = '1' then
                            -- Bolen=0 ozel durum
                            if unsigned(divisor) = 0 then
                                quotient_reg <= (others => '0');
                                state        <= FINISH;
                            else
                                dividend_reg <= unsigned(dividend);
                                divisor_reg  <= unsigned(divisor);
                                remainder    <= (others => '0');
                                quotient_reg <= (others => '0');
                                bit_index    <= WIDTH - 1;
                                state        <= COMPUTE;
                            end if;
                        end if;

                    when COMPUTE =>
                        -- Her cycle 1 bit cozeriz: en yuksek bitten baslayarak
                        -- remainder'i sola kaydir, dividend'in mevcut bitini al
                        shifted_rem := remainder(WIDTH-2 downto 0) & dividend_reg(bit_index);

                        if shifted_rem >= divisor_reg then
                            remainder              <= shifted_rem - divisor_reg;
                            quotient_reg(bit_index) <= '1';
                        else
                            remainder              <= shifted_rem;
                            quotient_reg(bit_index) <= '0';
                        end if;

                        if bit_index = 0 then
                            state <= FINISH;
                        else
                            bit_index <= bit_index - 1;
                        end if;

                    when FINISH =>
                        done_reg <= '1';
                        state    <= IDLE;

                end case;
            end if;
        end if;
    end process;

end Behavioral;

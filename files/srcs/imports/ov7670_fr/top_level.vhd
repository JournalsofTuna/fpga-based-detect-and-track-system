----------------------------------------------------------------------------------
-- Engineer: Mike Field <hamster@snap.net.nz>
-- Modified by: Tuna (KTU Bitirme Projesi)
--
-- Module Name: top_level - Behavioral
-- Description: Top level module of the Basys 3 OV7670 design with target tracking
--
-- DEGISIKLIKLER:
--   1. QVGA modu otomatik aktif (BTNL/BTNR kullanilmiyor)
--   2. Target tracking pipeline eklendi:
--      red_detector -> pixel_counter -> centroid_calculator
--                                    -> stability_tracker
--                                    -> servo_controller -> pan/tilt PWM
--   3. Iki yeni cikis pini: pan_pwm (JA1), tilt_pwm (JA2)
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity top_level is
    Port ( clk100          : in  STD_LOGIC;
           btnl            : in  STD_LOGIC;
           btnc            : in  STD_LOGIC;
           btnr            : in  STD_LOGIC;
           config_finished : out STD_LOGIC;

           vga_hsync : out  STD_LOGIC;
           vga_vsync : out  STD_LOGIC;
           vga_r     : out  STD_LOGIC_vector(3 downto 0);
           vga_g     : out  STD_LOGIC_vector(3 downto 0);
           vga_b     : out  STD_LOGIC_vector(3 downto 0);

           ov7670_pclk  : in  STD_LOGIC;
           ov7670_xclk  : out STD_LOGIC;
           ov7670_vsync : in  STD_LOGIC;
           ov7670_href  : in  STD_LOGIC;
           ov7670_data  : in  STD_LOGIC_vector(7 downto 0);
           ov7670_sioc  : out STD_LOGIC;
           ov7670_siod  : inout STD_LOGIC;
           ov7670_pwdn  : out STD_LOGIC;
           ov7670_reset : out STD_LOGIC;

           -- ============ YENI: Servo PWM cikislari ============
           pan_pwm      : out STD_LOGIC;   -- JA pin 1 (J1)
           tilt_pwm     : out STD_LOGIC;   -- JA pin 2 (L2)

           -- ============ DEBUG LED'ler (LED1..LED7) ============
           led_debug    : out STD_LOGIC_VECTOR(7 downto 1)
           );
end top_level;

architecture Behavioral of top_level is

    -- ============ MEVCUT COMPONENT'LAR (degismedi) ============
	COMPONENT VGA
	PORT(
		CLK25 : IN std_logic;
        rez_160x120 : IN std_logic;
        rez_320x240 : IN std_logic;
		Hsync : OUT std_logic;
		Vsync : OUT std_logic;
		Nblank : OUT std_logic;
		clkout : OUT std_logic;
		activeArea : OUT std_logic;
		Nsync : OUT std_logic
		);
	END COMPONENT;

	COMPONENT ov7670_controller
	PORT(
		clk : IN std_logic;
		resend : IN std_logic;
		siod : INOUT std_logic;
		config_finished : OUT std_logic;
		sioc : OUT std_logic;
		reset : OUT std_logic;
		pwdn : OUT std_logic;
		xclk : OUT std_logic
		);
	END COMPONENT;

	COMPONENT debounce
	PORT(
		clk : IN std_logic;
		i : IN std_logic;
		o : OUT std_logic
		);
	END COMPONENT;

	COMPONENT frame_buffer
    PORT (
        clka : IN STD_LOGIC;
        wea : IN STD_LOGIC_VECTOR(0 DOWNTO 0);
        addra : IN STD_LOGIC_VECTOR(16 DOWNTO 0);
        dina : IN STD_LOGIC_VECTOR(11 DOWNTO 0);
        clkb : IN STD_LOGIC;
        addrb : IN STD_LOGIC_VECTOR(16 DOWNTO 0);
        doutb : OUT STD_LOGIC_VECTOR(11 DOWNTO 0)
    );
	END COMPONENT;

	COMPONENT ov7670_capture
	PORT(
        rez_160x120 : IN std_logic;
        rez_320x240 : IN std_logic;
		pclk : IN std_logic;
		vsync : IN std_logic;
		href : IN std_logic;
		d : IN std_logic_vector(7 downto 0);
		addr : OUT std_logic_vector(18 downto 0);
		dout : OUT std_logic_vector(11 downto 0);
		we : OUT std_logic
		);
	END COMPONENT;

	COMPONENT RGB
	PORT(
		Din : IN std_logic_vector(11 downto 0);
		Nblank : IN std_logic;
		R : OUT std_logic_vector(7 downto 0);
		G : OUT std_logic_vector(7 downto 0);
		B : OUT std_logic_vector(7 downto 0)
		);
	END COMPONENT;

	component clocking
	port (
        CLK_100 : in     std_logic;
        CLK_50  : out    std_logic;
        CLK_25  : out    std_logic);
	end component;

	COMPONENT Address_Generator
	PORT(
		CLK25       : IN  std_logic;
        rez_160x120 : IN std_logic;
        rez_320x240 : IN std_logic;
		enable      : IN  std_logic;
        vsync       : in  STD_LOGIC;
		address     : OUT std_logic_vector(18 downto 0)
		);
	END COMPONENT;

    -- ============ YENI: TARGET TRACKING COMPONENT'LARI ============

    COMPONENT red_detector
        generic (
            R_MIN_INTENSITY : integer range 0 to 15 := 8;
            R_G_MARGIN      : integer range 0 to 15 := 3;
            R_B_MARGIN      : integer range 0 to 15 := 3
        );
        Port (
            clk         : in  STD_LOGIC;
            rst         : in  STD_LOGIC;
            pixel_rgb   : in  STD_LOGIC_VECTOR(11 downto 0);
            pixel_valid : in  STD_LOGIC;
            is_red      : out STD_LOGIC;
            red_valid   : out STD_LOGIC
        );
    END COMPONENT;

    COMPONENT pixel_counter
        generic (
            MAX_X : integer := 319;
            MAX_Y : integer := 239
        );
        Port (
            clk         : in  STD_LOGIC;
            rst         : in  STD_LOGIC;
            vsync       : in  STD_LOGIC;
            href        : in  STD_LOGIC;
            pixel_valid : in  STD_LOGIC;
            x_coord     : out STD_LOGIC_VECTOR(9 downto 0);
            y_coord     : out STD_LOGIC_VECTOR(8 downto 0);
            frame_end   : out STD_LOGIC
        );
    END COMPONENT;

    COMPONENT centroid_calculator
        Port (
            clk            : in  STD_LOGIC;
            rst            : in  STD_LOGIC;
            is_red         : in  STD_LOGIC;
            x_coord        : in  STD_LOGIC_VECTOR(9 downto 0);
            y_coord        : in  STD_LOGIC_VECTOR(8 downto 0);
            frame_end      : in  STD_LOGIC;
            x_centroid     : out STD_LOGIC_VECTOR(9 downto 0);
            y_centroid     : out STD_LOGIC_VECTOR(8 downto 0);
            pixel_count    : out STD_LOGIC_VECTOR(16 downto 0);
            centroid_valid : out STD_LOGIC
        );
    END COMPONENT;

    COMPONENT stability_tracker
        generic (
            TOLERANCE     : integer := 3;
            STABLE_FRAMES : integer := 90
        );
        Port (
            clk            : in  STD_LOGIC;
            rst            : in  STD_LOGIC;
            centroid_valid : in  STD_LOGIC;
            x_centroid     : in  STD_LOGIC_VECTOR(9 downto 0);
            y_centroid     : in  STD_LOGIC_VECTOR(8 downto 0);
            pixel_count    : in  STD_LOGIC_VECTOR(16 downto 0);
            pause          : in  STD_LOGIC;
            target_locked  : out STD_LOGIC;
            locked_x       : out STD_LOGIC_VECTOR(9 downto 0);
            locked_y       : out STD_LOGIC_VECTOR(8 downto 0);
            stable_count_dbg : out STD_LOGIC_VECTOR(7 downto 0)
        );
    END COMPONENT;

    COMPONENT servo_controller
        generic (
            CLK_FREQ_HZ      : integer := 100_000_000;
            FRAME_CENTER_X   : integer := 160;
            FRAME_CENTER_Y   : integer := 120;
            COEFFICIENT_X_MS : integer := 5;
            COEFFICIENT_Y_MS : integer := 5;
            MAX_DURATION_MS  : integer := 1000
        );
        Port (
            clk           : in  STD_LOGIC;
            pwm_clk       : in  STD_LOGIC;
            rst           : in  STD_LOGIC;
            target_locked : in  STD_LOGIC;
            locked_x      : in  STD_LOGIC_VECTOR(9 downto 0);
            locked_y      : in  STD_LOGIC_VECTOR(8 downto 0);
            pan_pwm       : out STD_LOGIC;
            tilt_pwm      : out STD_LOGIC;
            busy          : out STD_LOGIC;
            pause_out     : out STD_LOGIC
        );
    END COMPONENT;

    -- ============ MEVCUT SINYALLER (degismedi) ============
    signal clk_camera : std_logic;
    signal clk_vga    : std_logic;
    signal wren       : std_logic_vector(0 downto 0);
    signal resend     : std_logic;
    signal nBlank     : std_logic;
    signal vSync      : std_logic;
    signal nSync      : std_logic;

    signal wraddress  : std_logic_vector(18 downto 0);
    signal wrdata     : std_logic_vector(11 downto 0);

    signal rdaddress  : std_logic_vector(18 downto 0);
    signal rddata     : std_logic_vector(11 downto 0);
    signal red,green,blue : std_logic_vector(7 downto 0);
    signal activeArea : std_logic;

    signal rez_160x120 : std_logic;
    signal rez_320x240 : std_logic;
    signal size_select : std_logic_vector(1 downto 0);
    signal rd_addr, wr_addr : std_logic_vector(16 downto 0);

    -- ============ YENI: TARGET TRACKING SINYALLERI ============
    -- Red detector cikislari
    signal tt_is_red       : std_logic;
    signal tt_red_valid    : std_logic;

    -- Pixel counter cikislari
    signal tt_x_coord      : std_logic_vector(9 downto 0);
    signal tt_y_coord      : std_logic_vector(8 downto 0);
    signal tt_frame_end    : std_logic;

    -- Centroid calculator cikislari
    signal tt_x_centroid     : std_logic_vector(9 downto 0);
    signal tt_y_centroid     : std_logic_vector(8 downto 0);
    signal tt_pixel_count    : std_logic_vector(16 downto 0);
    signal tt_centroid_valid : std_logic;

    -- Stability tracker cikislari
    signal tt_target_locked : std_logic;
    signal tt_locked_x      : std_logic_vector(9 downto 0);
    signal tt_locked_y      : std_logic_vector(8 downto 0);
    signal tt_stable_count_dbg : std_logic_vector(7 downto 0);

    -- Servo controller cikislari
    signal tt_busy      : std_logic;
    signal tt_pause     : std_logic;

    -- Pipeline reset (btnc reset olarak kullanilir)
    signal tt_rst : std_logic;

    -- ============ STARTUP RESET ============
    -- Sistem aciks aldiktan sonra pipeline icin ilk N cycle reset tutulur.
    -- Bu, register'lar undefined state'den temiz baslangic yapsin diye.
    -- 100,000 cycle @ ov7670_pclk (~24 MHz) = ~4 ms reset suresi
    signal startup_counter : unsigned(16 downto 0) := (others => '0');
    signal startup_done    : std_logic := '0';

    -- ============ DEBUG PULSE STRETCHER'lar ============
    -- 1-cycle pulse'lari gozle gorulebilir suren yuksek tutar.
    -- ~24 MHz pclk'da 2,400,000 cycle = ~100 ms LED yanma suresi
    constant STRETCH_CYCLES   : integer := 2_400_000;
    signal stretch_is_red      : unsigned(22 downto 0) := (others => '0');
    signal stretch_frame_end   : unsigned(22 downto 0) := (others => '0');
    signal stretch_centroid    : unsigned(22 downto 0) := (others => '0');
    signal stretch_locked      : unsigned(22 downto 0) := (others => '0');
    signal led_is_red          : std_logic;
    signal led_frame_end       : std_logic;
    signal led_centroid_valid  : std_logic;
    signal led_target_locked   : std_logic;

    -- Pipeline icin sinyaller (tt_*) signal declarations buraya alindi
    -- (varolan declarations yukarida)
begin

    -- ============ MEVCUT BAGLANTILAR (degismedi) ============
    vga_r <= red(7 downto 4);
    vga_g <= green(7 downto 4);
    vga_b <= blue(7 downto 4);

    -- QVGA modu otomatik aktif (BTNL/BTNR kullanilmiyor)
    rez_160x120 <= '0';
    rez_320x240 <= '1';

    -- ============ STARTUP RESET PROSESI ============
    -- Power-on reset: ilk ~4 ms tt_rst='1', sonra '0'
    -- ov7670_pclk yoksa (kamera baglanmadan) sayma olmaz, pipeline reset'te kalir
    startup_proc: process(ov7670_pclk)
    begin
        if rising_edge(ov7670_pclk) then
            if startup_done = '0' then
                if startup_counter = to_unsigned(100_000, 17) then
                    startup_done <= '1';
                else
                    startup_counter <= startup_counter + 1;
                end if;
            end if;
        end if;
    end process;

    -- Pipeline reset: startup tamamlanmadi ise '1', tamamlandi ise '0'
    tt_rst <= not startup_done;

    your_instance_name : clocking
        port map (
            CLK_100 => CLK100,
            CLK_50  => CLK_camera,
            CLK_25  => CLK_vga
        );

    vga_vsync <= vsync;

    Inst_VGA: VGA PORT MAP(
        CLK25       => clk_vga,
        rez_160x120 => rez_160x120,
        rez_320x240 => rez_320x240,
        clkout      => open,
        Hsync       => vga_hsync,
        Vsync       => vsync,
        Nblank      => nBlank,
        Nsync       => nsync,
        activeArea  => activeArea
    );

    Inst_debounce: debounce PORT MAP(
        clk => clk_vga,
        i   => btnc,
        o   => resend
    );

    Inst_ov7670_controller: ov7670_controller PORT MAP(
        clk             => clk_camera,
        resend          => resend,
        config_finished => config_finished,
        sioc            => ov7670_sioc,
        siod            => ov7670_siod,
        reset           => ov7670_reset,
        pwdn            => ov7670_pwdn,
        xclk            => ov7670_xclk
    );

    -- size_select sabitlendi: "01" = QVGA modu (17-bit adres uzayi)
    size_select <= "01";

    with size_select select
        rd_addr <= rdaddress(18 downto 2) when "00",
                   rdaddress(16 downto 0) when "01",
                   rdaddress(16 downto 0) when "10",
                   rdaddress(16 downto 0) when "11";

    with size_select select
        wr_addr <= wraddress(18 downto 2) when "00",
                   wraddress(16 downto 0) when "01",
                   wraddress(16 downto 0) when "10",
                   wraddress(16 downto 0) when "11";

    Inst_frame_buffer: frame_buffer PORT MAP(
        addrb => rd_addr,
        clkb  => clk_vga,
        doutb => rddata,
        clka  => ov7670_pclk,
        addra => wr_addr,
        dina  => wrdata,
        wea   => wren
    );

    Inst_ov7670_capture: ov7670_capture PORT MAP(
        pclk        => ov7670_pclk,
        rez_160x120 => rez_160x120,
        rez_320x240 => rez_320x240,
        vsync       => ov7670_vsync,
        href        => ov7670_href,
        d           => ov7670_data,
        addr        => wraddress,
        dout        => wrdata,
        we          => wren(0)
    );

    Inst_RGB: RGB PORT MAP(
        Din    => rddata,
        Nblank => activeArea,
        R      => red,
        G      => green,
        B      => blue
    );

    Inst_Address_Generator: Address_Generator PORT MAP(
        CLK25       => clk_vga,
        rez_160x120 => rez_160x120,
        rez_320x240 => rez_320x240,
        enable      => activeArea,
        vsync       => vsync,
        address     => rdaddress
    );

    -- ============================================================
    -- ============ YENI: TARGET TRACKING PIPELINE ================
    -- ============================================================
    --
    -- Veri akisi:
    --   ov7670_capture (wrdata, wren) -> red_detector  -> is_red
    --                                                     |
    --   ov7670_vsync + ov7670_href + wren -> pixel_counter -> x,y,frame_end
    --                                                     |
    --   is_red + x + y + frame_end       -> centroid_calculator -> centroid
    --                                                     |
    --   centroid + busy(pause)           -> stability_tracker -> target_locked
    --                                                     |
    --   target_locked + locked_x/y       -> servo_controller -> pan_pwm, tilt_pwm
    --
    -- Pipeline tum kamera saatinde (ov7670_pclk, ~24 MHz) calisir.
    -- Servo_controller'in CLK_FREQ_HZ generic'i pclk frekansina gore ayarlanmalidir.

    -- Pipeline tum kamera saatinde (ov7670_pclk, ~24 MHz) calisir.
    -- tt_rst artik startup_proc tarafindan kontrol ediliyor (yukarida).

    Inst_red_detector: red_detector
        generic map (
            R_MIN_INTENSITY => 2,            -- Kalibre: 8'den 2'ye dusuruldu, AGC kararsa bile yakala
            R_G_MARGIN      => 3,
            R_B_MARGIN      => 3
        )
        port map (
            clk         => ov7670_pclk,
            rst         => tt_rst,
            pixel_rgb   => wrdata,        -- ov7670_capture'dan piksel
            pixel_valid => wren(0),       -- ov7670_capture'dan valid
            is_red      => tt_is_red,
            red_valid   => tt_red_valid
        );

    Inst_pixel_counter: pixel_counter
        generic map (
            MAX_X => 319,                 -- QVGA
            MAX_Y => 239
        )
        port map (
            clk         => ov7670_pclk,
            rst         => tt_rst,
            vsync       => ov7670_vsync,
            href        => ov7670_href,
            pixel_valid => wren(0),
            x_coord     => tt_x_coord,
            y_coord     => tt_y_coord,
            frame_end   => tt_frame_end
        );

    Inst_centroid_calculator: centroid_calculator
        port map (
            clk            => ov7670_pclk,
            rst            => tt_rst,
            is_red         => tt_is_red,
            x_coord        => tt_x_coord,
            y_coord        => tt_y_coord,
            frame_end      => tt_frame_end,
            x_centroid     => tt_x_centroid,
            y_centroid     => tt_y_centroid,
            pixel_count    => tt_pixel_count,
            centroid_valid => tt_centroid_valid
        );

    -- ============ STABILITY TRACKER YERINE BASIT THRESHOLD MANTIGI ============
    -- Eski tasarim: 3sn stabilite kontrolu (debug surecinde tikandi)
    -- Yeni tasarim: her frame sonu, eger kirmizi piksel sayisi > 100 ise
    --                ve servo bos ise -> servo'ya komut ver
    --
    -- 100 piksel ~= 10x10 alan, kucuk gurultuleri reddeder ama gercek
    -- bir hedef (kirmizi balon vs.) her zaman gecer.
    --
    -- Hareket sirasinda servo busy='1', target_locked tekrar uretilmez.
    tt_target_locked <= '1' when (tt_centroid_valid = '1' and
                                   unsigned(tt_pixel_count) > to_unsigned(100, 17) and
                                   tt_busy = '0') else '0';

    -- locked_x ve locked_y direkt centroid degerinden gelir
    tt_locked_x <= tt_x_centroid;
    tt_locked_y <= tt_y_centroid;

    Inst_servo_controller: servo_controller
        generic map (
            CLK_FREQ_HZ      => 24_000_000,   -- FSM saati: ov7670_pclk ~24 MHz
            FRAME_CENTER_X   => 160,
            FRAME_CENTER_Y   => 120,
            COEFFICIENT_X_MS => 8,            -- 4->8: daha uzun adim, ak\xc4\xb1ci hareket
            COEFFICIENT_Y_MS => 8,
            MAX_DURATION_MS  => 500           -- 300->500: max sure yukseldi
        )
        port map (
            clk           => ov7670_pclk,     -- FSM ve sayaclar pclk'da
            pwm_clk       => clk_camera,      -- PWM uretecek saat: clk_camera = 50 MHz
            rst           => tt_rst,
            target_locked => tt_target_locked,
            locked_x      => tt_locked_x,
            locked_y      => tt_locked_y,
            pan_pwm       => pan_pwm,         -- TOP CIKISI
            tilt_pwm      => tilt_pwm,        -- TOP CIKISI
            busy          => tt_busy,
            pause_out     => tt_pause
        );

    -- ============ DEBUG LED PULSE STRETCHER ============
    -- Her pulse geldiginde sayaç max degere ayarlanir, sonra geri sayar
    -- Sayaç > 0 oldugu surece LED yanik
    stretcher_proc: process(ov7670_pclk)
    begin
        if rising_edge(ov7670_pclk) then
            -- is_red stretcher: her kirmizi piksel sayaci reset eder
            if tt_is_red = '1' then
                stretch_is_red <= to_unsigned(STRETCH_CYCLES, 23);
            elsif stretch_is_red > 0 then
                stretch_is_red <= stretch_is_red - 1;
            end if;

            -- frame_end stretcher
            if tt_frame_end = '1' then
                stretch_frame_end <= to_unsigned(STRETCH_CYCLES, 23);
            elsif stretch_frame_end > 0 then
                stretch_frame_end <= stretch_frame_end - 1;
            end if;

            -- centroid_valid stretcher
            if tt_centroid_valid = '1' then
                stretch_centroid <= to_unsigned(STRETCH_CYCLES, 23);
            elsif stretch_centroid > 0 then
                stretch_centroid <= stretch_centroid - 1;
            end if;

            -- target_locked stretcher (daha uzun yansin: 1 sn)
            if tt_target_locked = '1' then
                stretch_locked <= to_unsigned(STRETCH_CYCLES * 10, 23);
            elsif stretch_locked > 0 then
                stretch_locked <= stretch_locked - 1;
            end if;
        end if;
    end process;

    led_is_red         <= '1' when stretch_is_red    > 0 else '0';
    led_frame_end      <= '1' when stretch_frame_end > 0 else '0';
    led_centroid_valid <= '1' when stretch_centroid  > 0 else '0';
    led_target_locked  <= '1' when stretch_locked    > 0 else '0';

    -- LED bagantilari (LED1..LED7)
    led_debug(1) <= led_is_red;                  -- LED1: kirmizi piksel algilandi mi
    led_debug(2) <= led_frame_end;               -- LED2: frame_end pulslari geliyor mu
    led_debug(3) <= led_centroid_valid;          -- LED3: centroid hesaplandi mi
    led_debug(4) <= led_target_locked;           -- LED4: hedef kilitlendi mi (artik basit threshold)
    led_debug(5) <= tt_busy;                     -- LED5: servo hareket ediyor mu
    -- DEBUG: locked_x'in bit'lerini g\xc3\xb6r
    led_debug(6) <= tt_locked_x(7);              -- LED6: locked_x[7] = x>=128 mi (sag yarida)
    led_debug(7) <= tt_locked_x(6);              -- LED7: locked_x[6] = x>=64 mi

end Behavioral;
// Simulation top: the whole emu (Sorcerer.sv) with the HPS side as plain ports.
// sim_stubs.sv's hps_io reads the inputs below by hierarchical name (sim_top.<port>).
module sim_top
(
	input             clk_sys,        // 50.549 MHz on hardware
	input             reset,

	// hps_io
	input      [31:0] status,
	input      [10:0] ps2_key,
	input       [3:0] img_mounted,
	input             img_readonly,
	input      [31:0] img_size,
	input       [3:0] sd_ack,
	input      [13:0] sd_buff_addr,
	input       [7:0] sd_buff_dout,
	input             sd_buff_wr,
	output      [3:0] sd_rd,
	output      [3:0] sd_wr,
	output     [31:0] sd_lba,
	output      [5:0] sd_blk_cnt,
	output      [7:0] sd_buff_din,
	input             ioctl_download,
	input       [7:0] ioctl_index,
	input             ioctl_wr,
	input      [26:0] ioctl_addr,
	input       [7:0] ioctl_dout,
	output            ioctl_wait,

	// DDR3 (sim_main.cpp models it)
	input             ddram_busy,
	output      [7:0] ddram_burstcnt,
	output     [28:0] ddram_addr,
	input      [63:0] ddram_dout,
	input             ddram_dout_ready,
	output            ddram_rd,
	output     [63:0] ddram_din,
	output      [7:0] ddram_be,
	output            ddram_we,

	input             uart_rxd,
	input       [7:0] uart_mode,
	output            uart_txd,

	// video / audio
	output            clk12,
	output      [7:0] vga_r,
	output            vga_hs,
	output            vga_vs,
	output            vga_de,
	output     [15:0] audio_l,
	output            led_user,

	// debug peeks (combinational, for text dumps and traces)
	input      [10:0] vram_raddr,
	output      [7:0] vram_rdata,
	input      [15:0] ram_raddr,
	output      [7:0] ram_rdata,
	output      [7:0] pcg_rdata,      // character RAM at vram_raddr[9:0]
	output      [7:0] srom_rdata,     // the snapshot's ROMs at ram_raddr
	output            snap_on,
	output    [211:0] cpu_regs,
	output     [15:0] cpu_pc,
	output     [15:0] cpu_iy,
	output      [7:0] cpu_acc,
	output    [127:0] cpu_rf,
	output            cpu_mreq_n,
	output            cpu_ramen,
	output      [7:0] cpu_ramq,
	output            cpu_cen_now,
	output     [15:0] cpu_addr,
	output            cpu_m1_n,
	output            cpu_iorq_n,
	output            cpu_wr_n,
	output            cpu_rd_n,
	output      [7:0] cpu_dout,
	output            cpu_cen,
	output      [7:0] cpu_din,
	output            cass_bit,
	output            uart_rx_line,
	output            uart_full,
	output      [7:0] uart_data,
	output            uart_fe,
	output      [1:0] motor,
	output            turbo,
	output            tape_moving,
	output     [27:0] tape_size,
	output            deck_play,
	output     [24:0] file_pos,
	output     [24:0] wav_pos,
	output            is_wav,
	output            wav_valid
);

wire [45:0] hps_bus;
wire [3:0]  adc_bus;
wire [15:0] sdram_dq;

emu emu
(
	.CLK_50M(clk_sys),
	.RESET(reset),
	.HPS_BUS(hps_bus),
	.CLK_VIDEO(),
	.CE_PIXEL(),
	.VIDEO_ARX(),
	.VIDEO_ARY(),
	.VGA_R(),
	.VGA_G(),
	.VGA_B(),
	.VGA_HS(),
	.VGA_VS(),
	.VGA_DE(),
	.VGA_F1(),
	.VGA_SL(),
	.VGA_SCALER(),
	.VGA_DISABLE(),
	.HDMI_WIDTH(12'd0),
	.HDMI_HEIGHT(12'd0),
	.HDMI_FREEZE(),
	.HDMI_BLACKOUT(),
	.HDMI_BOB_DEINT(),
	.LED_USER(led_user),
	.LED_POWER(),
	.LED_DISK(),
	.BUTTONS(),
	.CLK_AUDIO(1'b0),
	.AUDIO_L(audio_l),
	.AUDIO_R(),
	.AUDIO_S(),
	.AUDIO_MIX(),
	.ADC_BUS(adc_bus),
	.SD_SCK(),
	.SD_MOSI(),
	.SD_MISO(1'b0),
	.SD_CS(),
	.SD_CD(1'b0),
	.DDRAM_CLK(),
	.DDRAM_BUSY(ddram_busy),
	.DDRAM_BURSTCNT(ddram_burstcnt),
	.DDRAM_ADDR(ddram_addr),
	.DDRAM_DOUT(ddram_dout),
	.DDRAM_DOUT_READY(ddram_dout_ready),
	.DDRAM_RD(ddram_rd),
	.DDRAM_DIN(ddram_din),
	.DDRAM_BE(ddram_be),
	.DDRAM_WE(ddram_we),
	.SDRAM_CLK(),
	.SDRAM_CKE(),
	.SDRAM_A(),
	.SDRAM_BA(),
	.SDRAM_DQ(sdram_dq),
	.SDRAM_DQML(),
	.SDRAM_DQMH(),
	.SDRAM_nCS(),
	.SDRAM_nCAS(),
	.SDRAM_nRAS(),
	.SDRAM_nWE(),
	.UART_CTS(1'b0),
	.UART_RTS(),
	.UART_RXD(uart_rxd),
	.UART_TXD(uart_txd),
	.UART_DTR(),
	.UART_DSR(1'b0),
	.USER_IN(7'h7F),
	.USER_OUT(),
	.OSD_STATUS(1'b0)
);

assign sd_rd       = emu.sd_rd;
assign sd_wr       = emu.sd_wr;
assign sd_lba      = emu.disk_lba;
assign sd_blk_cnt  = emu.disk_blk_cnt;
assign sd_buff_din = emu.sd_buff_din[0];
assign ioctl_wait  = emu.ioctl_wait;
assign clk12       = emu.clk12;
// the screen is taken before video_mixer (the core's pixels with the tape overlay, one per clk12)
assign vga_r  = emu.ov_r;
assign vga_hs = emu.hs;
assign vga_vs = emu.vs;
assign vga_de = ~(emu.hbl | emu.vbl);

assign vram_rdata = emu.sorcerer.vram[vram_raddr];
assign ram_rdata  = emu.ram.mem[ram_raddr];
assign pcg_rdata  = emu.sorcerer.charram[vram_raddr[9:0]];
assign srom_rdata = emu.sorcerer.snap_rom[ram_raddr[13:0]];
assign snap_on    = emu.snap_on;
assign cpu_regs   = emu.sorcerer.cpu_reg;
assign cpu_pc     = emu.sorcerer.cpu_reg[79:64];
assign cpu_iy     = emu.sorcerer.cpu_reg[207:192];
assign cpu_acc    = emu.sorcerer.cpu_reg[7:0];
assign cpu_rf     = emu.sorcerer.cpu_reg[207:80];
assign cpu_mreq_n = emu.sorcerer.mreq_n;
assign cpu_ramen  = emu.sorcerer.ramen;
assign cpu_ramq   = emu.sorcerer.RAM_DOUT;
assign cpu_cen_now = emu.sorcerer.cpu_cen;   // T80 REG: ..., IY on top of the register file dump
assign cpu_addr   = emu.sorcerer.cpu_addr;
assign cpu_m1_n   = emu.sorcerer.m1_n;
assign cpu_iorq_n = emu.sorcerer.iorq_n;
assign cpu_wr_n   = emu.sorcerer.wr_n;
assign cpu_rd_n   = emu.sorcerer.rd_n;
assign cpu_dout   = emu.sorcerer.cpu_dout;
assign cpu_cen    = emu.sorcerer.cen2;
assign cpu_din    = emu.sorcerer.cpu_din;
assign cass_bit   = emu.sorcerer.decoder[2];
assign uart_rx_line = emu.sorcerer.uart.rx;
assign uart_full = emu.sorcerer.uart.gen_uart_rx.full;
assign uart_data = emu.sorcerer.uart.gen_uart_rx.rx_data;
assign uart_fe = emu.sorcerer.uart.gen_uart_rx.fe;
assign motor = emu.motor;
assign turbo = emu.turbo;
assign tape_moving = emu.tape_moving;
assign tape_size = emu.tape_size;
assign deck_play = emu.deck_play;
assign file_pos = emu.file_pos;
assign wav_pos = emu.wav_pos;
assign is_wav = emu.is_wav;
assign wav_valid = emu.wav_valid;

endmodule

//============================================================================
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//
//============================================================================

module emu
(
	//Master input clock
	input         CLK_50M,

	//Async reset from top-level module.
	//Can be used as initial reset.
	input         RESET,

	//Must be passed to hps_io module
	inout  [48:0] HPS_BUS,

	//Base video clock. Usually equals to CLK_SYS.
	output        CLK_VIDEO,

	//Multiple resolutions are supported using different CE_PIXEL rates.
	//Must be based on CLK_VIDEO
	output        CE_PIXEL,

	//Video aspect ratio for HDMI. Most retro systems have ratio 4:3.
	//if VIDEO_ARX[12] or VIDEO_ARY[12] is set then [11:0] contains scaled size instead of aspect ratio.
	output [12:0] VIDEO_ARX,
	output [12:0] VIDEO_ARY,

	output  [7:0] VGA_R,
	output  [7:0] VGA_G,
	output  [7:0] VGA_B,
	output        VGA_HS,
	output        VGA_VS,
	output        VGA_DE,    // = ~(VBlank | HBlank)
	output        VGA_F1,
	output [1:0]  VGA_SL,
	output        VGA_SCALER, // Force VGA scaler
	output        VGA_DISABLE, // analog out is off

	input  [11:0] HDMI_WIDTH,
	input  [11:0] HDMI_HEIGHT,
	output        HDMI_FREEZE,
	output        HDMI_BLACKOUT,
	output        HDMI_BOB_DEINT,

`ifdef MISTER_FB
	// Use framebuffer in DDRAM
	// FB_FORMAT:
	//    [2:0] : 011=8bpp(palette) 100=16bpp 101=24bpp 110=32bpp
	//    [3]   : 0=16bits 565 1=16bits 1555
	//    [4]   : 0=RGB  1=BGR (for 16/24/32 modes)
	//
	// FB_STRIDE either 0 (rounded to 256 bytes) or multiple of pixel size (in bytes)
	output        FB_EN,
	output  [4:0] FB_FORMAT,
	output [11:0] FB_WIDTH,
	output [11:0] FB_HEIGHT,
	output [31:0] FB_BASE,
	output [13:0] FB_STRIDE,
	input         FB_VBL,
	input         FB_LL,
	output        FB_FORCE_BLANK,

`ifdef MISTER_FB_PALETTE
	// Palette control for 8bit modes.
	// Ignored for other video modes.
	output        FB_PAL_CLK,
	output  [7:0] FB_PAL_ADDR,
	output [23:0] FB_PAL_DOUT,
	input  [23:0] FB_PAL_DIN,
	output        FB_PAL_WR,
`endif
`endif

	output        LED_USER,  // 1 - ON, 0 - OFF.

	// b[1]: 0 - LED status is system status OR'd with b[0]
	//       1 - LED status is controled solely by b[0]
	// hint: supply 2'b00 to let the system control the LED.
	output  [1:0] LED_POWER,
	output  [1:0] LED_DISK,

	// I/O board button press simulation (active high)
	// b[1]: user button
	// b[0]: osd button
	output  [1:0] BUTTONS,

	input         CLK_AUDIO, // 24.576 MHz
	output [15:0] AUDIO_L,
	output [15:0] AUDIO_R,
	output        AUDIO_S,   // 1 - signed audio samples, 0 - unsigned
	output  [1:0] AUDIO_MIX, // 0 - no mix, 1 - 25%, 2 - 50%, 3 - 100% (mono)

	//ADC
	inout   [3:0] ADC_BUS,

	//SD-SPI
	output        SD_SCK,
	output        SD_MOSI,
	input         SD_MISO,
	output        SD_CS,
	input         SD_CD,

	//High latency DDR3 RAM interface
	//Use for non-critical time purposes
	output        DDRAM_CLK,
	input         DDRAM_BUSY,
	output  [7:0] DDRAM_BURSTCNT,
	output [28:0] DDRAM_ADDR,
	input  [63:0] DDRAM_DOUT,
	input         DDRAM_DOUT_READY,
	output        DDRAM_RD,
	output [63:0] DDRAM_DIN,
	output  [7:0] DDRAM_BE,
	output        DDRAM_WE,

	//SDRAM interface with lower latency
	output        SDRAM_CLK,
	output        SDRAM_CKE,
	output [12:0] SDRAM_A,
	output  [1:0] SDRAM_BA,
	inout  [15:0] SDRAM_DQ,
	output        SDRAM_DQML,
	output        SDRAM_DQMH,
	output        SDRAM_nCS,
	output        SDRAM_nCAS,
	output        SDRAM_nRAS,
	output        SDRAM_nWE,

`ifdef MISTER_DUAL_SDRAM
	//Secondary SDRAM
	//Set all output SDRAM_* signals to Z ASAP if SDRAM2_EN is 0
	input         SDRAM2_EN,
	output        SDRAM2_CLK,
	output [12:0] SDRAM2_A,
	output  [1:0] SDRAM2_BA,
	inout  [15:0] SDRAM2_DQ,
	output        SDRAM2_nCS,
	output        SDRAM2_nCAS,
	output        SDRAM2_nRAS,
	output        SDRAM2_nWE,
`endif

	input         UART_CTS,
	output        UART_RTS,
	input         UART_RXD,
	output        UART_TXD,
	output        UART_DTR,
	input         UART_DSR,

	// Open-drain User port.
	// 0 - D+/RX
	// 1 - D-/TX
	// 2..6 - USR2..USR6
	// Set USER_OUT to 1 to read from USER_IN.
	input   [6:0] USER_IN,
	output  [6:0] USER_OUT,

	input         OSD_STATUS
);

///////// Default values for ports not used in this core /////////

assign USER_OUT = '1;
assign {UART_RTS, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;


assign VGA_F1 = 0;
assign VGA_SCALER  = 0;
assign VGA_DISABLE = 0;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;

wire [13:0] audio;

assign AUDIO_S = 0;
assign AUDIO_MIX = 2'b11;

assign BUTTONS = 0;

//////////////////////////////////////////////////////////////////

wire [1:0] ar = status[122:121];

assign VIDEO_ARX = (!ar) ? 12'd4 : (ar - 1'd1);
assign VIDEO_ARY = (!ar) ? 12'd3 : 12'd0;

`include "build_id.v" 
// OSD after osd-standard.md / tape-standard.md: media and Load ROM on the top page, then
// Memory, the pages, Changes pending and Apply and reset. FDC and Memory wait for the reset
// (cfg); everything else acts at once. Status bits: 0 reset, 1 Unload PAC, 2 TV mode,
// [4:3] free (was Noise), [6:5] FDC, [8:7] Memory, 9 Tape speed, 10 Rewind tape,
// 11 Tape overlay, 12 Tape audio, [122:121] Aspect ratio.
// Menumask: 0 changes pending, 1 no FDC (disks A, B), 2 not DreamDisk (disks C, D),
// 3 not Micropolis (DiskBoot ROM).
localparam CONF_STR = {
	"Sorcerer;;",
	"-;",
	"F2,TA*WAV,Tape;",
	"F3,ROMBIN,Load PAC;",
	"F1,BIN,Load BIN;",
	"D1S0,DSK,Disk A;",
	"D1S1,DSK,Disk B;",
	"D2S2,DSK,Disk C;",
	"D2S3,DSK,Disk D;",
	"F5,ROM,Load ROM;",
	"-;",
	"O[8:7],Memory,56K,48K,32K;",
	"-;",
	"P1,Machine;",
	"P2,Video;",
	"P4,Audio;",
	"P5,Advanced;",
	"-;",
	"h0-,Changes pending;",
	"R[0],Apply and reset;",

	"P1O[6:5],FDC,None,Micropolis,DreamDisk;",
	"P1O[9],Tape speed,3x,Normal;",
	"P1-;",
	"P1T[1],Unload PAC;",
	"P1T[10],Rewind tape;",

	"P2O[2],TV Mode,PAL,NTSC;",
	"P2-;",
	"P2O[122:121],Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"P2-;",
	"P2O[11],Tape overlay,On,Off;",

	"P4O[12],Tape audio,Off,On;",

	"P5D3FC4,DAT,DiskBoot ROM;",

	"v,15;",
	"V,v",`BUILD_DATE
};


wire ioctl_download;
wire [26:0] ioctl_addr;
wire ioctl_wr;
wire [15:0] ioctl_index;
wire [15:0] ioctl_dout;
wire ioctl_wait;
wire quick_clear_busy;
wire diskboot_ready;
wire tape_wait;                      // tape image download into DDR3
wire wav_loaded, wav_tape;           // WAV player
wire adc_tape, adc_act;              // line-in
wire file_line;                      // .TAPE player's UART line
wire tape_moving;                    // the deck plays and the tape moves

wire [3:0] img_mounted;
wire       img_readonly;
wire [63:0] img_size;
wire [31:0] sd_lba[4];
wire [5:0]  sd_blk_cnt[4];
wire [3:0]  sd_rd;
wire [3:0]  sd_wr;
wire [3:0]  sd_ack;
wire [13:0] sd_buff_addr;
wire [7:0]  sd_buff_dout;
wire [7:0]  sd_buff_din[4];
wire        sd_buff_wr;

localparam [15:0] IOCTL_ROM      = 16'd0;
localparam [15:0] IOCTL_QUICK    = 16'd1;
localparam [15:0] IOCTL_TAPE     = 16'd2;
localparam [15:0] IOCTL_PAC      = 16'd3;
localparam [15:0] IOCTL_DISKBOOT = 16'd4;
localparam [15:0] IOCTL_MONITOR  = 16'd5;

wire [21:0] gamma_bus;
wire forced_scandoubler;
wire   [1:0] buttons;
wire [127:0] status;
wire  [10:0] ps2_key;
// the settings the machine runs with, taken from the OSD at every reset (Apply and reset, the
// board's reset, a ROM or PAC load, the core starting)
reg  [127:0] cfg = 0;
wire        reset;
always @(posedge clk_sys) if (reset) cfg <= status;
wire        pending = status[8:5] != cfg[8:5];   // FDC, Memory

wire  [1:0] fdc_mode = cfg[6:5];                 // 0 None, 1 Micropolis, 2 DreamDisk
wire        fdc_dreamdisk = fdc_mode == 2'd2;
wire        fdc_micropolis = fdc_mode == 2'd1;
wire        fdc_none = !fdc_dreamdisk && !fdc_micropolis;
wire  [1:0] memory_mode = cfg[8:7];
wire [15:0] ram_top_exclusive = memory_mode == 2'd1 ? 16'hC000 :
                                memory_mode == 2'd2 ? 16'h8000 : 16'hE000;
// rows that don't apply follow the OSD values at once
wire        osd_dd = status[6:5] == 2'd2, osd_mp = status[6:5] == 2'd1;
wire [15:0] status_menumask = {12'd0, !osd_mp, !osd_dd, !osd_dd && !osd_mp, pending};

assign ioctl_wait = (ioctl_download && (ioctl_index == IOCTL_QUICK) && quick_clear_busy) || tape_wait;

hps_io #(.CONF_STR(CONF_STR), .VDNUM(4)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),
	.EXT_BUS(),
	.gamma_bus(gamma_bus),

	.forced_scandoubler(forced_scandoubler),

	.buttons(buttons),
	.status(status),
	.status_menumask(status_menumask),
	
	.ps2_key(ps2_key),

	.img_mounted(img_mounted),
	.img_readonly(img_readonly),
	.img_size(img_size),
	.sd_lba(sd_lba),
	.sd_blk_cnt(sd_blk_cnt),
	.sd_rd(sd_rd),
	.sd_wr(sd_wr),
	.sd_ack(sd_ack),
	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din(sd_buff_din),
	.sd_buff_wr(sd_buff_wr),
	
    .ioctl_download(ioctl_download),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout),
    .ioctl_wr(ioctl_wr),
    .ioctl_index(ioctl_index),
    .ioctl_wait(ioctl_wait)
);

///////////////////////   CLOCKS   ///////////////////////////////

wire clk_sys,clk12;
pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_sys),
	.outclk_1(clk12)
);

reg rom_loaded = 0;
reg pac_load_reset = 0;
reg [3:0] pac_reset_cnt = 0;
assign reset = RESET | status[0] | buttons[1] | ~rom_loaded | pac_load_reset;

wire [1:0] col = status[4:3];

///// VIDEO ////
//
//

wire HBlank;
wire HSync;
wire VBlank;
wire VSync;
wire [7:0] video;

////////////////////////////////////////////////////////////
// Keyboard
////////////////////////////////////////////////////////////

reg         key_strobe;
wire        key_pressed;
wire        key_extended;
wire  [7:0] key_code;
wire        upcase;

assign key_extended = ps2_key[8];
assign key_pressed  = ps2_key[9];
assign key_code     = ps2_key[7:0];

// Simple strobe on any change of ps2_key[10]
always @(posedge clk12) begin
    reg old_state;
    old_state <= ps2_key[10];
    if(old_state != ps2_key[10]) begin
       key_strobe <= ~key_strobe;
    end
end

wire        uart_en = 1'b0;

// cassette input: the WAV player while it plays, else the line-in (ADC) once it hears a
// signal, else UART_RXD (a cassette interface on the user port)
always @(posedge clk12) begin
	cass_in[0] <= wav_loaded ? wav_tape : adc_act ? adc_tape : UART_RXD;
	cass_in[1] <= cass_in[0];
end

`ifdef USE_EXPANSION
assign MOTOR_CTRL = cass_motor ? 1'b0 : 1'bZ;
assign UART_TXD = uart_tx;
assign UART_RTS = 1'b0;
assign EXP7 = 1'bZ;
`else
assign UART_TXD = uart_en ? uart_tx : ~cass_motor;
`endif

always @(posedge clk_sys) begin
    reg ioctl_downlD;

    ioctl_downlD <= ioctl_download;
    pac_load_reset <= |pac_reset_cnt;

    if (ioctl_downlD & ~ioctl_download) begin
        rom_loaded <= 1;
        // A new PAC, monitor or DiskBoot ROM changes the memory map under the running
        // program (DiskBoot maps BC00-BFFF over the stack the monitor put at BD90), so reset.
        if (ioctl_index == IOCTL_PAC || ioctl_index == IOCTL_MONITOR || ioctl_index == IOCTL_DISKBOOT) pac_reset_cnt <= 4'hF;
    end else if (pac_reset_cnt) begin
        pac_reset_cnt <= pac_reset_cnt - 1'd1;
    end
end

wire [16:0] ram_addr;
wire        ram_rd, ram_wr;
wire  [7:0] ram_dout, ram_din;

wire        disk_req;
wire        disk_write;
wire        disk_write_commit;
wire        disk_ack;
wire        disk_wait;
wire  [1:0] disk_drive;
wire        disk_side;
wire  [6:0] disk_track;
wire  [3:0] disk_sector;
wire        disk_sector_1024;
wire  [9:0] disk_buf_addr;
wire  [7:0] disk_buf_dout;
wire        disk_buf_cpu_wr;
wire  [7:0] disk_buf_cpu_din;
reg   [3:0] disk_mounted = 0;
reg   [7:0] disk_buf[2048];
reg   [8:0] disk_base = 0;
reg         disk_ack_tgl = 0;
reg         disk_busy = 0;
reg         disk_rd = 0;
reg         disk_start = 0;
reg   [1:0] disk_gap = 0;
reg   [1:0] disk_last_block = 0;
reg         disk_hps_ack_seen = 0;
reg         disk_data_ready = 0;
reg         disk_wait_idle = 0;
reg         disk_req_meta = 0;
reg         disk_req_sync = 0;
reg         disk_req_last = 0;
reg         disk_req_pending = 0;
reg         disk_commit_meta = 0;
reg         disk_commit_sync = 0;
reg         disk_commit_last = 0;
reg         disk_commit_pending = 0;
reg         disk_writeback_busy = 0;
reg         disk_writeback_start = 0;
reg         disk_writeback_wait_idle = 0;
reg         disk_wr = 0;
reg   [1:0] disk_active_drive = 0;
reg  [31:0] disk_offset = 0;
reg  [31:0] disk_lba = 0;
wire  [3:0] core_disk_mounted = disk_mounted;
wire  [1:0] disk_req_host_drive = disk_drive;
wire [10:0] disk_buf_rd_addr = {2'b00, disk_base} + {1'b0, disk_buf_addr};
wire [10:0] disk_buf_wr_addr = sd_buff_addr[10:0];
wire [10:0] disk_buf_cpu_wr_addr = {2'b00, disk_base} + {1'b0, disk_buf_addr};
wire  [5:0] disk_blk_cnt = {4'd0, disk_last_block};
reg  [10:0] disk_end_addr = 0;

assign sd_wr = disk_wr ? (4'b0001 << disk_active_drive) : 4'b0000;
assign sd_buff_din[0] = disk_buf[sd_buff_addr[10:0]];
assign sd_buff_din[1] = disk_buf[sd_buff_addr[10:0]];
assign sd_buff_din[2] = disk_buf[sd_buff_addr[10:0]];
assign sd_buff_din[3] = disk_buf[sd_buff_addr[10:0]];
assign sd_lba[0] = disk_lba;
assign sd_lba[1] = disk_lba;
assign sd_lba[2] = disk_lba;
assign sd_lba[3] = disk_lba;
assign sd_blk_cnt[0] = disk_blk_cnt;
assign sd_blk_cnt[1] = disk_blk_cnt;
assign sd_blk_cnt[2] = disk_blk_cnt;
assign sd_blk_cnt[3] = disk_blk_cnt;
assign sd_rd = disk_rd ? (4'b0001 << disk_active_drive) : 4'b0000;
assign disk_ack = disk_ack_tgl;
assign disk_buf_dout = disk_buf[disk_buf_rd_addr];

always @(posedge clk_sys) begin
	reg [18:0] sector_linear;
	reg  [7:0] dream_track_side;
	reg [31:0] sector_offset;
	reg [10:0] sector_end_addr;

	disk_req_meta <= disk_req;
	disk_req_sync <= disk_req_meta;
	disk_req_last <= disk_req_sync;
	disk_commit_meta <= disk_write_commit;
	disk_commit_sync <= disk_commit_meta;
	disk_commit_last <= disk_commit_sync;
	if (disk_gap != 0) disk_gap <= disk_gap - 1'd1;
	if (disk_req_sync ^ disk_req_last) begin
		disk_req_pending <= 1;
	end
	if (disk_commit_sync ^ disk_commit_last) disk_commit_pending <= 1;

	if (img_mounted[0]) disk_mounted[0] <= 1;
	if (img_mounted[1]) disk_mounted[1] <= 1;
	if (img_mounted[2]) disk_mounted[2] <= 1;
	if (img_mounted[3]) disk_mounted[3] <= 1;

	if (disk_busy && sd_ack[disk_active_drive] && sd_buff_wr) begin
		disk_buf[disk_buf_wr_addr] <= sd_buff_dout;
		if (sd_buff_addr[10:0] == disk_end_addr)
			disk_data_ready <= 1;
	end
	if (disk_buf_cpu_wr) disk_buf[disk_buf_cpu_wr_addr] <= disk_buf_cpu_din;

	if (disk_start) begin
		disk_start <= 0;
		disk_rd <= 1;
	end

	if (disk_wait_idle && !sd_ack[disk_active_drive]) begin
		disk_wait_idle <= 0;
		disk_gap <= 2'd3;
	end

	if (~disk_busy && ~disk_start && !disk_wait_idle && (disk_gap == 0) && disk_req_pending && !sd_ack[disk_req_host_drive]) begin
		disk_req_pending <= 0;
		disk_active_drive <= disk_req_host_drive;
		if (disk_sector_1024) begin
			dream_track_side = {disk_track, 1'b0} + {7'd0, disk_side};
			sector_offset = 32'h00000200 +
			                ({24'd0, dream_track_side} << 12) +
			                ({24'd0, dream_track_side} << 10) +
			                ({24'd0, dream_track_side} << 8) +
			                (({28'd0, disk_sector} - 32'd1) << 10);
			sector_end_addr = {2'b00, sector_offset[8:0]} + 11'd1023;
		end else begin
			sector_linear = ({12'd0, disk_track} << 4) + {15'd0, disk_sector};
			sector_offset = sector_linear * 18'd270;
			sector_end_addr = {2'b00, sector_offset[8:0]} + 11'd269;
		end
		disk_offset <= sector_offset;
		disk_lba <= sector_offset[31:9];
		disk_base <= sector_offset[8:0];
		disk_end_addr <= sector_end_addr;
		disk_last_block <= sector_end_addr[10:9];
		disk_busy <= 1;
		disk_hps_ack_seen <= 0;
		disk_data_ready <= 0;
		disk_start <= 1;
	end else if (disk_busy && sd_ack[disk_active_drive]) begin
		disk_rd <= 0;
		disk_hps_ack_seen <= 1;
	end else if (disk_busy && disk_hps_ack_seen && disk_data_ready) begin
		disk_busy <= 0;
		disk_wait_idle <= 1;
		disk_ack_tgl <= ~disk_ack_tgl;
	end

	if (!disk_busy) begin
		disk_hps_ack_seen <= 0;
	end

	if (disk_writeback_start) begin
		disk_writeback_start <= 0;
		disk_wr <= 1;
	end

	if (disk_writeback_wait_idle && !sd_ack[disk_active_drive]) begin
		disk_writeback_wait_idle <= 0;
		disk_writeback_busy <= 0;
		disk_ack_tgl <= ~disk_ack_tgl;
	end

	if (!disk_busy && !disk_writeback_busy && !disk_writeback_start &&
	    !disk_writeback_wait_idle && disk_commit_pending &&
	    !sd_ack[disk_active_drive]) begin
		disk_commit_pending <= 0;
		disk_writeback_busy <= 1;
		disk_writeback_start <= 1;
	end else if (disk_writeback_busy && sd_ack[disk_active_drive]) begin
		disk_wr <= 0;
		disk_writeback_wait_idle <= 1;
	end
end

reg   [1:0] cass_in;
wire        cass_out;
wire        cass_motor;
wire        uart_tx;
wire        ledb;
wire  [1:0] motor;
wire        baud1200;
reg   [1:0] baud_s = 0;
always @(posedge clk_sys) baud_s <= {baud_s[0], baud1200};
wire        cpu_tick, uart16_tick;

assign LED_USER = ledb | tape_moving;
assign LED_DISK = 0;
assign LED_POWER = 0;

///////////////////////   TAPE   /////////////////////////////////
// The Tape image (.TAPE byte stream or .WAV recording) goes to DDR3 and plays while a motor
// relay is on (port FE bits 4, 5), from where it stopped: Rewind tape or a new image starts it
// over. A WAV drives the cassette input through the core's data separator; a .TAPE feeds the
// UART's receive line at the monitor's baud rate (rtl/sorc_tapefile.sv). Turbo (Tape speed 3x,
// read at each motor start): the CPU, its UART clocks and the tape run 3x while the deck plays
// (tape-standard.md).

wire tape_dl = ioctl_download && ioctl_index == IOCTL_TAPE;
reg  tape_dl_d = 0;
always @(posedge clk_sys) tape_dl_d <= tape_dl;
wire tape_rewind = tape_dl || tape_dl_d || status[10];   // also the cycle after the download, with the size known

// a .WAV starts with RIFF
reg  is_wav = 0;
always @(posedge clk_sys) if (tape_dl && ioctl_wr && ioctl_addr < 4)
	case (ioctl_addr[1:0])
		2'd0: is_wav <= ioctl_dout[7:0] == "R";
		2'd1: is_wav <= is_wav && ioctl_dout[7:0] == "I";
		2'd2: is_wav <= is_wav && ioctl_dout[7:0] == "F";
		2'd3: is_wav <= is_wav && ioctl_dout[7:0] == "F";
	endcase

// CPU and UART enables, from the clk12 toggles to one clk_sys pulse each
reg [2:0] cpu_tick_s = 0, uart16_tick_s = 0;
always @(posedge clk_sys) begin
	cpu_tick_s    <= {cpu_tick_s[1:0], cpu_tick};
	uart16_tick_s <= {uart16_tick_s[1:0], uart16_tick};
end
wire tape_cpu_ce = cpu_tick_s[2] ^ cpu_tick_s[1];
wire tape_uart16 = uart16_tick_s[2] ^ uart16_tick_s[1];

reg  [1:0] motor_s = 0;
always @(posedge clk_sys) motor_s <= {motor_s[0], |motor};
wire deck_play = motor_s[1];

wire [27:0] tape_size;
wire [24:0] tape_rd_addr, wav_rd_addr, file_rd_addr;
wire        tape_rd_ack, wav_rd_req, file_rd_req;
wire  [7:0] tape_rd_data;
wire        tape_loaded = tape_size != 0 && !tape_dl;
assign      wav_loaded  = tape_loaded && is_wav;
wire        file_loaded = tape_loaded && !is_wav;

tape_ddr_buf tape_ddr_buf
(
	.clock           (clk_sys           ),
	.dl              (tape_dl           ),
	.dlA             (ioctl_addr        ),
	.dlD             (ioctl_dout[7:0]   ),
	.dlW             (ioctl_wr && tape_dl),
	.dlWait          (tape_wait         ),
	.size            (tape_size         ),
	.rd_addr         (is_wav ? wav_rd_addr : file_rd_addr),
	.rd_req          (is_wav ? wav_rd_req  : file_rd_req ),
	.rd_ack          (tape_rd_ack       ),
	.rd_data         (tape_rd_data      ),
	.DDRAM_CLK       (DDRAM_CLK         ),
	.DDRAM_BUSY      (DDRAM_BUSY        ),
	.DDRAM_BURSTCNT  (DDRAM_BURSTCNT    ),
	.DDRAM_ADDR      (DDRAM_ADDR        ),
	.DDRAM_DOUT      (DDRAM_DOUT        ),
	.DDRAM_DOUT_READY(DDRAM_DOUT_READY  ),
	.DDRAM_RD        (DDRAM_RD          ),
	.DDRAM_DIN       (DDRAM_DIN         ),
	.DDRAM_BE        (DDRAM_BE          ),
	.DDRAM_WE        (DDRAM_WE          )
);

wire        wav_running, wav_valid;
wire [24:0] wav_pos;
wire [31:0] wav_rate, wav_len;
wire  [2:0] wav_align;

sorc_wav sorc_wav
(
	.clock    (clk_sys          ),
	.rewind   (tape_rewind      ),
	.ce       (tape_cpu_ce      ),
	.play     (deck_play        ),
	.size     (wav_loaded ? tape_size[24:0] : 25'd0),
	.rd_addr  (wav_rd_addr      ),
	.rd_req   (wav_rd_req       ),
	.rd_ack   (tape_rd_ack && is_wav),
	.rd_data  (tape_rd_data     ),
	.tape     (wav_tape         ),
	.running  (wav_running      ),
	.eot      (                 ),
	.pos      (wav_pos          ),
	.valid    (wav_valid        ),
	.rate     (wav_rate         ),
	.data_len (wav_len          ),
	.align    (wav_align        )
);

wire        file_running;
wire [24:0] file_pos;

sorc_tapefile sorc_tapefile
(
	.clock    (clk_sys          ),
	.rewind   (tape_rewind      ),
	.uart16   (tape_uart16      ),
	.play     (deck_play        ),
	.baud1200 (baud_s[1]        ),
	.size     (file_loaded ? tape_size[24:0] : 25'd0),
	.rd_addr  (file_rd_addr     ),
	.rd_req   (file_rd_req      ),
	.rd_ack   (tape_rd_ack && !is_wav),
	.rd_data  (tape_rd_data     ),
	.line     (file_line        ),
	.running  (file_running     ),
	.eot      (                 ),
	.pos      (file_pos         )
);

assign tape_moving = deck_play && (wav_running || file_running);

// Tape audio (P4): the tape signal at half level over the machine's sound while the deck plays
// or the line-in hears a tape
wire        tape_snd = wav_loaded ? wav_tape : adc_act ? adc_tape : file_line;
wire        tape_hear = status[12] && (tape_moving || adc_act);
wire [13:0] audio_out = tape_hear ? {1'b0, audio[13:1]} + (tape_snd ? 14'h1000 : 14'h0000) : audio;
assign AUDIO_L = {audio_out, 2'b00};
assign AUDIO_R = {audio_out, 2'b00};

// Tape speed is read when the deck starts; turbo lasts while it plays
reg  fast = 0, deck_play_d = 0;
always @(posedge clk_sys) begin
	deck_play_d <= deck_play;
	if (deck_play && !deck_play_d) fast <= !status[9];
end
wire turbo = fast && tape_moving;

// tape from the line-in ADC (a real cassette)

ltc2308_tape ltc2308_tape
(
	.reset   (1'b0    ),
	.clk     (CLK_50M ),
	.ADC_BUS (ADC_BUS ),
	.dout    (adc_tape),
	.active  (adc_act ),
	.adc_sync(        ),
	.adc_data(        )
);

sorcerer sorcerer (
	.RESET(reset),
	.CLK12(clk12),
	.HSYNC(HSync),
	.VSYNC(VSync),
	.HBLANK(HBlank),
	.VBLANK(VBlank),
	.VIDEO(video),
	.AUDIO(audio),
	.CASS_IN(cass_in[1]),
	.CASS_OUT(cass_out),
	.CASS_CTRL(cass_motor),
	.MOTOR(motor),
	.BAUD1200(baud1200),
	.PAL(~status[2]),
	.ALTTIMINGS(1'b1),
	.TURBO(turbo),
	.CPU_TICK(cpu_tick),
	.UART16_TICK(uart16_tick),

	.KEY_STROBE(key_strobe),
	.KEY_PRESSED(key_pressed),
	.KEY_EXTENDED(key_extended),
	.KEY_CODE(key_code),
	.UPCASE(upcase),

	.RAM_TOP_EXCLUSIVE(ram_top_exclusive),
	.RAM_ADDR(ram_addr),
	.RAM_RD(ram_rd),
	.RAM_WR(ram_wr),
	.RAM_DOUT(ram_dout),
	.RAM_DIN(ram_din),

	.UART_RX(UART_RXD),
	.UART_TX(uart_tx),

	.DL(ioctl_download),
	.DL_WAIT((ioctl_download && ioctl_index != IOCTL_DISKBOOT && ioctl_index != IOCTL_TAPE) || quick_clear_busy),
	.DL_CLK(clk_sys),
	.DL_ADDR(ioctl_addr[15:0]),
	.DL_DATA(ioctl_dout),
	.DL_WE(ioctl_wr),
	.DL_ROM(ioctl_index == IOCTL_ROM || ioctl_index == IOCTL_MONITOR),
	.DL_QUICK(ioctl_index == IOCTL_QUICK),
	.DL_PAC(ioctl_index == IOCTL_PAC),
	.DL_DISKBOOT(ioctl_index == IOCTL_DISKBOOT),
	.DL_CLEAR_BUSY(quick_clear_busy),
	.DISKBOOT_READY(diskboot_ready),
	.TAPE_RX_ACTIVE(file_loaded),
	.TAPE_RX_BIT(file_line),

	.DISK_MOUNTED(core_disk_mounted),
	.DISK_READONLY(img_readonly),
	.DISK_REQ(disk_req),
	.DISK_WRITE(disk_write),
	.DISK_WRITE_COMMIT(disk_write_commit),
	.DISK_ACK(disk_ack),
	.DISK_WAIT(disk_wait),
	.DISK_DRIVE(disk_drive),
	.DISK_SIDE(disk_side),
	.DISK_TRACK(disk_track),
	.DISK_SECTOR(disk_sector),
	.DISK_SECTOR_1024(disk_sector_1024),
	.DISK_BUF_ADDR(disk_buf_addr),
	.DISK_BUF_DOUT(disk_buf_dout),
	.DISK_BUF_WR(disk_buf_cpu_wr),
	.DISK_BUF_DIN(disk_buf_cpu_din),

	.FDC_MICROPOLIS(fdc_micropolis),
	.FDC_DREAMDISK(fdc_dreamdisk),
	.UNL_PAC(status[1]),
	.LED(ledb)
);

dpram #(
    .data_width_g (8),
    .addr_width_g (16)
) ram (
    .clock     (clk_sys),
    .ram_cs    (ram_rd),
    .wren_a    (ram_wr),
    .address_a (ram_addr),
    .data_a    (ram_din),
    .q_a       (ram_dout)
);

///////////////////   VIDEO   ////////////////////
wire rotate_ccw = 0;
wire no_rotate = 1'b1;
wire flip = ~no_rotate;
wire video_rotated;

//screen_rotate screen_rotate (.*);

assign VGA_SL = 0;
assign CLK_VIDEO = clk12;
assign CE_PIXEL = 1'b1;

assign VGA_DE = ~(HBlank | VBlank);
assign VGA_HS = HSync;
assign VGA_VS = VSync;

// tape status bar (rtl/sorc_tape_overlay.sv)
wire [40:0] tape_status;
wire        tape_status_req, tape_status_ack;

sorc_tape_status sorc_tape_status
(
	.clk      (clk_sys          ),
	.rewind   (tape_rewind      ),
	.loaded   (tape_loaded      ),
	.is_wav   (is_wav           ),
	.wav_valid(wav_valid        ),
	.wav_rate (wav_rate         ),
	.wav_len  (wav_len          ),
	.wav_align(wav_align        ),
	.size     (tape_size[24:0]  ),
	.position (is_wav ? wav_pos : file_pos),
	.baud1200 (baud_s[1]        ),
	.moving   (tape_moving      ),
	.fast     (turbo            ),
	.cpu_ce   (tape_cpu_ce      ),
	.status   (tape_status      ),
	.req      (tape_status_req  ),
	.ack      (tape_status_ack  )
);

wire [7:0] mono = video ? 8'hFF : 8'h00;

sorc_tape_overlay sorc_tape_overlay
(
	.clk      (clk12            ),
	.ce_pix   (1'b1             ),
	.enable   (!status[11]      ),
	.status   (tape_status      ),
	.req      (tape_status_req  ),
	.ack      (tape_status_ack  ),
	.hblank   (HBlank           ),
	.vblank   (VBlank           ),
	.r_in     (mono             ),
	.g_in     (mono             ),
	.b_in     (mono             ),
	.r_out    (VGA_R            ),
	.g_out    (VGA_G            ),
	.b_out    (VGA_B            )
);

/*
arcade_video #(256,24) arcade_video
(
	.*,
	.clk_video(clk_sys),
	.RGB_in({ video, video, video }),
	.HBlank(HBlank),
	.VBlank(VBlank),
	.HSync(HSync),
	.VSync(VSync),
	.fx(0)
);
*/
endmodule

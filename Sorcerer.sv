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
	`include "sys/emu_ports.vh"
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


`include "build_id.v" 
// OSD after osd-standard.md / tape-standard.md: media and Load ROM on the top page, then
// Memory, the pages, Changes pending and Apply and reset. FDC and Memory wait for the reset
// (cfg); everything else acts at once. Status bits: 0 reset, 1 Unload PAC, 2 TV mode,
// [4:3] free (was Noise), [6:5] FDC, [8:7] Memory, 9 Tape speed, 10 Rewind tape,
// 11 Tape overlay, 12 Tape audio, [14:13] Scale, [17:15] Scandoubler Fx, 18 Keyboard (PC, Sorcerer),
// 19 Swap Alt/Win keys, [122:121] Aspect ratio.
// Menumask: 0 changes pending, 1 no FDC (disks A, B), 2 not DreamDisk (disks C, D),
// 3 not Micropolis (DiskBoot ROM).
localparam CONF_STR = {
	"Sorcerer;UART1200:300;",
	"-;",
	"F2,TA*WAV,Tape;",
	"F3,ROMBIN,Load PAC;",
	"F1,BINSNP,Load BIN/SNP;",
	"H1S0,DSK,Disk A;",
	"h1-;",
	"H1S1,DSK,Disk B;",
	"h1-;",
	"H2S2,DSK,Disk C;",
	"h2-;",
	"H2S3,DSK,Disk D;",
	"h2-;",
	"-;",
	"O[8:7],Memory,56K,48K,32K;",
	"-;",
	"P1,Machine;",
	"P2,Video;",
	"P3,Input;",
	"P4,Audio;",
	"P5,Advanced;",
	"-;",
	"h0-,Changes pending;",
	"R[0],Apply and reset;",

	"P1O[6:5],FDC,None,Micropolis,DreamDisk;",
	"P1O[9],Tape speed,6x,Normal;",
	"P1-;",
	"P1T[1],Unload PAC;",
	"P1T[10],Rewind tape;",

	"P2O[2],TV Mode,PAL,NTSC;",
	"P2-;",
	"P2O[122:121],Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"P2O[14:13],Scale,Normal,V-Integer,Narrower HV-Integer,Wider HV-Integer;",
	"P2O[17:15],Scandoubler Fx,None,HQ2x,CRT 25%,CRT 50%,CRT 75%;",
	"P2-;",
	"P2O[11],Tape overlay,On,Off;",

	"P3O[18],Keyboard,PC,Sorcerer;",
	"P3O[19],Swap Alt/Win keys,No,Yes;",

	"P4O[12],Tape audio,Off,On;",

	"P5FC5,ROM,Monitor ROM;",
	"H3P5FC4,DAT,DiskBoot ROM;",   // masks before the page: Main strips H/D, then P
	"h3P5-;",
	"I,Tape ready (rewound),Tape format not supported,Snapshots need 48K memory,Not a Sorcerer snapshot;",

	"v,15;",
	"V,v",`BUILD_DATE
};


wire ioctl_download;
wire [26:0] ioctl_addr;
wire ioctl_wr;
wire [15:0] ioctl_index;
wire  [7:0] ioctl_dout;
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

// Main sends the F row's number in ioctl_index[5:0] and which of the row's extensions the file
// has in [15:6] (a .WAV on "F2,TA*WAV" is 2 + (1 << 6)): compare the row number only
wire  [5:0] ioctl_slot = ioctl_index[5:0];
// Slot 0 is the boot files Main loads at start: boot.rom / boot0.rom (part 0) and boot1.rom
// (part 1, ioctl_index[7:6]), the DreamDisk monitor
wire        dl_boot0 = ioctl_slot == 6'd0 && ioctl_index[7:6] == 2'd0;
wire        dl_boot1 = ioctl_slot == 6'd0 && ioctl_index[7:6] == 2'd1;
localparam [5:0] IOCTL_ROM      = 6'd0;
localparam  [5:0] IOCTL_QUICK    = 6'd1;
localparam  [5:0] IOCTL_TAPE     = 6'd2;
localparam  [5:0] IOCTL_PAC      = 6'd3;
localparam  [5:0] IOCTL_DISKBOOT = 6'd4;
localparam  [5:0] IOCTL_MONITOR  = 6'd5;

// Load BIN/SNP: .BIN is extension 0 of the row, .SNP 1
wire        snap_dl = ioctl_download && ioctl_slot == IOCTL_QUICK && ioctl_index[6];

wire [21:0] gamma_bus;
wire forced_scandoubler;
wire   [1:0] buttons;
wire [127:0] status;
wire  [10:0] ps2_key;
wire         upcase;                  // the Sorcerer's Shift Lock, shown on the Caps Lock LED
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

assign ioctl_wait = (ioctl_download && (ioctl_slot == IOCTL_QUICK) && quick_clear_busy) || tape_wait;

wire  [7:0] uart_mode;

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
	.info_req(info_req),
	.info(info),
	
	.ps2_key(ps2_key),
	.uart_mode(uart_mode),
	.ps2_kbd_led_use(3'b001),           // Caps Lock LED = the Sorcerer's Shift Lock
	.ps2_kbd_led_status({2'b00, upcase}),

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
reg dd_mon_loaded = 0;               // boot1.rom (DreamDisk monitor) came at start
reg mon_custom = 0;                  // a Monitor ROM was loaded: boot.rom keeps its hands off 0000-0FFF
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

reg         key_strobe = 0;
wire        key_pressed;
wire        key_extended;
wire  [7:0] key_code;

// Swap Alt/Win keys (OSD standard): Left/Right Alt (Graphic/Repeat) and the Win keys trade places
wire  [8:0] key_raw = ps2_key[8:0];
wire  [8:0] key_sw  = !status[19]       ? key_raw :
                      key_raw == 9'h011 ? 9'h11F : key_raw == 9'h11F ? 9'h011 :
                      key_raw == 9'h111 ? 9'h127 : key_raw == 9'h127 ? 9'h111 : key_raw;
// Key events go through a small queue that gives every key at least 41 ms down: the monitor
// scans the keyboard every few ms, and a key pressed and let go in less than a scan is lost.
// Remote keyboards (the MiSTer remote API, phone apps) send a tap's press and release almost
// together; a person's keys are down longer, so their typing never waits here. A release waits
// only if it is for the last key pressed and that press is under 41 ms old; the events behind
// it wait with it, so the order holds. One clk12 pulse on key_strobe per event.
reg   [9:0] kq[8];                     // {pressed, extended, code}
reg   [2:0] kq_w = 0, kq_r = 0;
reg   [9:0] kev = 0;
reg   [8:0] kq_last = 0;               // the last key pressed out of the queue
reg  [18:0] kq_since = 0;              // clk12 since then, up to 2^19 - 1 (41.5 ms)
wire  [9:0] kq_head = kq[kq_r];
always @(posedge clk12) begin
    reg old_state;
    old_state <= ps2_key[10];
    if (old_state != ps2_key[10]) begin
        kq[kq_w] <= {ps2_key[9], key_sw};
        kq_w <= kq_w + 1'd1;
    end
    if (~&kq_since) kq_since <= kq_since + 1'd1;
    key_strobe <= 0;
    if (kq_r != kq_w && !key_strobe && (kq_head[9] || kq_head[8:0] != kq_last || &kq_since)) begin
        kev <= kq_head;
        key_strobe <= 1;
        kq_r <= kq_r + 1'd1;
        if (kq_head[9]) begin kq_last <= kq_head[8:0]; kq_since <= 0; end
    end
end
assign key_pressed  = kev[9];
assign key_extended = kev[8];
assign key_code     = kev[7:0];

// Serial port: the Sorcerer's RS-232 (the 6402 UART when port FE bit 7 selects RS-232) to the
// MiSTer UART, once a UART mode is set in the MiSTer menu. The Sorcerer's own speeds, 1200
// and 300 baud (port FE bit 6); set the same in the menu.
wire        ser_on = uart_mode != 8'd0;
wire        rs232_sel;
reg   [1:0] ser_rxs = 2'b11;
always @(posedge clk12) ser_rxs <= {ser_rxs[0], ser_on ? UART_RXD : 1'b1};

// cassette input: the WAV player while it plays, else the line-in (ADC) once it hears a signal
always @(posedge clk12) begin
	cass_in[0] <= wav_loaded ? wav_tape : adc_act ? adc_tape : 1'b0;
	cass_in[1] <= cass_in[0];
end

`ifdef USE_EXPANSION
assign MOTOR_CTRL = cass_motor ? 1'b0 : 1'bZ;
assign UART_TXD = uart_tx;
assign UART_RTS = 1'b0;
assign EXP7 = 1'bZ;
`else
assign UART_TXD = ser_on && rs232_sel ? uart_tx : 1'b1;
`endif

always @(posedge clk_sys) begin
    reg ioctl_downlD;

    ioctl_downlD <= ioctl_download;
    pac_load_reset <= |pac_reset_cnt;

    if (ioctl_download && ioctl_slot == IOCTL_MONITOR) mon_custom <= 1;

    if (snap_bad) pac_reset_cnt <= 4'hF;
    else if (ioctl_downlD & ~ioctl_download) begin
        // boot.rom (monitor, character ROM, decode PROM) starts the machine; Main sends a
        // remembered Monitor ROM (FC5) before it, so that load must not start it yet
        if (dl_boot0) rom_loaded <= 1;
        if (dl_boot1) dd_mon_loaded <= 1;
        // A new PAC, monitor or DiskBoot ROM changes the memory map under the running
        // program (DiskBoot maps BC00-BFFF over the stack the monitor put at BD90), so reset.
        if (ioctl_slot == IOCTL_PAC || ioctl_slot == IOCTL_MONITOR || ioctl_slot == IOCTL_DISKBOOT) pac_reset_cnt <= 4'hF;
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
reg   [3:0] disk_readonly = 0;          // img_readonly is only valid at that drive's img_mounted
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
wire  [5:0] disk_blk_cnt = {4'd0, disk_last_block};
reg  [10:0] disk_end_addr = 0;

assign sd_wr = disk_wr ? (4'b0001 << disk_active_drive) : 4'b0000;
// Sector buffer: a block RAM, port A for hps_io (sd_buff), port B for the FDC (CPU side). Both
// read registered: hps_io expects that, and the FDC samples the data long after it sets the address.
wire  [7:0] disk_buf_hps_q;
disk_buf_ram disk_buf
(
	.clock    (clk_sys),
	.wren_a   (disk_busy && sd_ack[disk_active_drive] && sd_buff_wr),
	.address_a(sd_buff_addr[10:0]),
	.data_a   (sd_buff_dout),
	.q_a      (disk_buf_hps_q),
	.wren_b   (disk_buf_cpu_wr),
	.address_b(disk_buf_rd_addr),
	.data_b   (disk_buf_cpu_din),
	.q_b      (disk_buf_dout)
);
assign sd_buff_din[0] = disk_buf_hps_q;
assign sd_buff_din[1] = disk_buf_hps_q;
assign sd_buff_din[2] = disk_buf_hps_q;
assign sd_buff_din[3] = disk_buf_hps_q;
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

	if (img_mounted[0]) begin disk_mounted[0] <= 1; disk_readonly[0] <= img_readonly; end
	if (img_mounted[1]) begin disk_mounted[1] <= 1; disk_readonly[1] <= img_readonly; end
	if (img_mounted[2]) begin disk_mounted[2] <= 1; disk_readonly[2] <= img_readonly; end
	if (img_mounted[3]) begin disk_mounted[3] <= 1; disk_readonly[3] <= img_readonly; end

	if (disk_busy && sd_ack[disk_active_drive] && sd_buff_wr) begin
		if (sd_buff_addr[10:0] == disk_end_addr)
			disk_data_ready <= 1;
	end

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
// UART's receive line at the monitor's baud rate (rtl/sorc_tapefile.sv). Turbo (Tape speed 6x,
// read at each motor start): the CPU, its UART clocks and the tape run 6x while the deck plays
// (tape-standard.md).

wire tape_dl = ioctl_download && ioctl_slot == IOCTL_TAPE;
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

// .SNP snapshots
wire         snap_hold, snap_pac, snap_mon, snap_bad, snap_no_ram, snap_on;
wire   [7:0] snap_we, snap_data;
wire  [15:0] snap_addr;
wire [211:0] snap_regs;
sorc_snap sorc_snap
(
	.clk   (clk_sys              ),
	.dl    (snap_dl              ),
	.wr    (ioctl_wr             ),
	.din   (ioctl_dout[7:0]      ),
	.ram_ok(ram_top_exclusive >= 16'hC000),
	.hold  (snap_hold            ),
	.we    (snap_we              ),
	.addr  (snap_addr            ),
	.data  (snap_data            ),
	.regs  (snap_regs            ),
	.pac   (snap_pac             ),
	.mon   (snap_mon             ),
	.bad   (snap_bad             ),
	.no_ram(snap_no_ram          )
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
	.RX_DATA(rx_data),
	.RX_TICK(rx_tick),
	.PAC_LOADED(pac_loaded),

	.KEY_STROBE(key_strobe),
	.KEY_PRESSED(key_pressed),
	.KEY_EXTENDED(key_extended),
	.KEY_CODE(key_code),
	.KBD_PC(!status[18]),
	.BS_CTRLH(!snap_on && (mon_custom || (fdc_dreamdisk && dd_mon_loaded))),
	.UPCASE(upcase),

	.RAM_TOP_EXCLUSIVE(ram_top_exclusive),
	.RAM_ADDR(ram_addr),
	.RAM_RD(ram_rd),
	.RAM_WR(ram_wr),
	.RAM_DOUT(ram_dout),
	.RAM_DIN(ram_din),

	.UART_RX(ser_rxs[1]),
	.RS232_SEL(rs232_sel),
	.UART_TX(uart_tx),

	.DL(ioctl_download),
	.DL_WAIT((ioctl_download && ioctl_slot != IOCTL_DISKBOOT && ioctl_slot != IOCTL_TAPE) || quick_clear_busy),
	.DL_CLK(clk_sys),
	.DL_ADDR(ioctl_addr[15:0]),
	.DL_DATA(ioctl_dout),
	.DL_WE(ioctl_wr),
	.DL_ROM(ioctl_slot == IOCTL_MONITOR || (dl_boot0 && !(mon_custom && ioctl_addr[15:12] == 4'd0))),
	.DL_MON_ALT(dl_boot1),
	.MON_ALT(fdc_dreamdisk && dd_mon_loaded && !mon_custom),
	.DL_QUICK(ioctl_slot == IOCTL_QUICK && !ioctl_index[6]),
	.DL_PAC(ioctl_slot == IOCTL_PAC),
	.DL_DISKBOOT(ioctl_slot == IOCTL_DISKBOOT),
	.DL_CLEAR_BUSY(quick_clear_busy),
	.SNAP_HOLD(snap_hold),
	.SNAP_WE(snap_we),
	.SNAP_ADDR(snap_addr),
	.SNAP_DATA(snap_data),
	.SNAP_REGS(snap_regs),
	.SNAP_PAC(snap_pac),
	.SNAP_MON(snap_mon),
	.SNAP_ON(snap_on),
	.DISKBOOT_READY(diskboot_ready),
	.TAPE_RX_ACTIVE(file_loaded),
	.TAPE_RX_BIT(file_line),

	.DISK_MOUNTED(core_disk_mounted),
	.DISK_READONLY(disk_readonly),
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
///////////////////////   VIDEO OUT   ////////////////////////////
// After video-standard.md. The machine draws one pixel per clk12 (12.637 MHz): 64 x 8 = 512
// pixels a line, 30 x 8 = 240 lines. clk_sys is exactly 4x clk12 from the same PLL, so it is
// CLK_VIDEO (video_mixer needs at least 4 clocks a pixel) and ce_pix marks each clk12 pixel.
// The tape overlay is drawn before the mixer, on ce_pix.

reg pix_t = 0;
always @(posedge clk12) pix_t <= ~pix_t;

reg       pix_t_d = 0, ce_pix = 0;
reg       vid = 0, hbl = 1, vbl = 1, hs = 0, vs = 0;
always @(posedge clk_sys) begin
	pix_t_d <= pix_t;
	ce_pix  <= pix_t != pix_t_d;
	vid <= |video;
	hbl <= HBlank;
	vbl <= VBlank;
	hs  <= HSync;
	vs  <= VSync;
end

wire [7:0] mono = vid ? 8'hFF : 8'h00;
wire [7:0] ov_r, ov_g, ov_b;

wire [1:0] ar  = status[122:121];
wire [2:0] sfx = status[17:15];                  // 0 None, 1 HQ2x, 2-4 CRT 25/50/75%
wire [2:0] sl  = sfx ? sfx - 3'd1 : 3'd0;
wire       scandoubler = sfx != 3'd0 || forced_scandoubler;
assign VGA_SL = sl[1:0];

video_mixer #(.LINE_LENGTH(530), .GAMMA(1)) video_mixer
(
	.CLK_VIDEO(clk_sys),
	.CE_PIXEL(CE_PIXEL),
	.ce_pix(ce_pix),
	.scandoubler(scandoubler),
	.hq2x(sfx == 3'd1),
	.gamma_bus(gamma_bus),
	.R(ov_r),
	.G(ov_g),
	.B(ov_b),
	.HSync(hs),
	.VSync(vs),
	.HBlank(hbl),
	.VBlank(vbl),
	.HDMI_FREEZE(HDMI_FREEZE),
	.freeze_sync(),
	.VGA_R(VGA_R),
	.VGA_G(VGA_G),
	.VGA_B(VGA_B),
	.VGA_VS(VGA_VS),
	.VGA_HS(VGA_HS),
	.VGA_DE(vga_de)
);
assign CLK_VIDEO = clk_sys;

// Original aspect (video-standard.md, Sizes 2): 512 pixels at 12.637 MHz over 240 lines.
//   NTSC: PAR = 6.1364 / 12.637 = 0.4856, 512 x 0.4856 : 240 = 6552:6325 ~ 4012:3873 (1.036)
//   PAL:  PAR = 7.3750 / 12.637 = 0.5836, 512 x 0.5836 : 240 = 10738:8625 ~ 869:698 (1.245)
// (TV Mode switches the video standard at the next frame, so this follows status at once.)
wire        tv_pal = ~status[2];
wire [11:0] arx_orig = tv_pal ? 12'd869 : 12'd4012;
wire [11:0] ary_orig = tv_pal ? 12'd698 : 12'd3873;
wire        vga_de;

video_freak video_freak
(
	.CLK_VIDEO(clk_sys),
	.CE_PIXEL(CE_PIXEL),
	.VGA_VS(VGA_VS),
	.HDMI_WIDTH(HDMI_WIDTH),
	.HDMI_HEIGHT(HDMI_HEIGHT),
	.VGA_DE(VGA_DE),
	.VIDEO_ARX(VIDEO_ARX),
	.VIDEO_ARY(VIDEO_ARY),
	.VGA_DE_IN(vga_de),
	.ARX((!ar) ? arx_orig : {10'd0, ar - 2'd1}),
	.ARY((!ar) ? ary_orig : 12'd0),
	.CROP_SIZE(12'd0),                           // 240 lines: no border to crop (rule 8)
	.CROP_OFF(5'd0),
	.SCALE({1'b0, status[14:13]})
);

// Next-step hint (tape-standard.md rules 25-28) from the tape's own first header
// (rtl/sorc_tape_hdr.sv): a .TAPE is read as it downloads, a WAV through the bytes the UART
// receives while it plays (so a WAV has no hint before its first play). While the deck is
// stopped:
//   at the start of a .TAPE   BASIC (loads at 01D5, type C2, or    TYPE CLOAD
//                             starts at C858, in the BASIC PAC)
//                             a start address in the header       TYPE LOG (loads and starts it)
//                             no start address                    TYPE LO
//   after a BASIC file        TYPE RUN, until Return is pressed
//   after a file with no start address   TYPE GO <its load address>, until Return (not for 0001
//                             boot sectors, 01B7 BASIC images or loads at BC00 and up)
// with LOAD THE BASIC PAC above it when the tape is BASIC and no PAC is plugged in (with the PAC
// the machine starts in BASIC, where CLOAD is typed). Nothing at any other position.
// tools/sweep.py --hint types exactly these commands for every tape in the test corpus.
wire  [7:0] rx_data;
wire        rx_tick, pac_loaded;
reg   [2:0] rx_tick_s = 0;
always @(posedge clk_sys) rx_tick_s <= {rx_tick_s[1:0], rx_tick};
wire        rx_stb = rx_tick_s[2] ^ rx_tick_s[1];

wire        fh_found, fh_valid, fh_done;      // .TAPE, read at download
wire [24:0] fh_end;
wire  [7:0] fh_type;
wire [15:0] fh_len, fh_load, fh_go;
sorc_tape_hdr tape_hdr_file
(
	.clk(clk_sys), .clear(tape_dl && !tape_dl_d),
	.din(ioctl_dout[7:0]), .stb(tape_dl && ioctl_wr),
	.found(fh_found), .valid(fh_valid), .done(fh_done), .end_at(fh_end),
	.ftype(fh_type), .len(fh_len), .load(fh_load), .go(fh_go)
);

wire        wh_valid, wh_done;                // WAV, read from the UART while it plays
wire  [7:0] wh_type;
wire [15:0] wh_len, wh_load, wh_go;
sorc_tape_hdr tape_hdr_wav
(
	.clk(clk_sys), .clear(tape_rewind),
	.din(rx_data), .stb(rx_stb && wav_loaded && deck_play),
	.found(), .valid(wh_valid), .done(wh_done), .end_at(),
	.ftype(wh_type), .len(wh_len), .load(wh_load), .go(wh_go)
);

wire        h_valid = is_wav ? wh_valid : fh_valid;
wire  [7:0] h_type  = is_wav ? wh_type  : fh_type;
wire [15:0] h_load  = is_wav ? wh_load  : fh_load;
wire [15:0] h_go    = is_wav ? wh_go    : fh_go;
wire        h_basic = h_load == 16'h01D5 || h_type == 8'hC2 || h_go == 16'hC858;   // C858: BASIC's entry
wire  [1:0] h_cmd   = h_basic ? 2'd0 : h_go != 0 ? 2'd1 : 2'd2;
wire        h_pac   = h_basic;
// the first file has gone by: a .TAPE's position is past its end, a WAV's UART saw it all
wire        h_past  = is_wav ? wh_done : (fh_done && file_pos >= fh_end);
wire        h_start = !is_wav && file_pos == 0;

// RUN is shown until Return; a new tape or a rewind shows it again
reg         ret_seen = 0, ps2_old = 0;
always @(posedge clk_sys) begin
	ps2_old <= ps2_key[10];
	if (tape_rewind || !h_past) ret_seen <= 0;
	else if (ps2_old != ps2_key[10] && ps2_key[9] && ps2_key[7:0] == 8'h5A) ret_seen <= 1;
end

wire        hint_run   = h_basic && h_past && !ret_seen;
wire        hint_go    = h_cmd == 2'd2 && h_past && !ret_seen &&
                         h_load != 16'h0001 && h_load != 16'h01B7 && h_load < 16'hBC00;
wire  [4:0] tape_hint = (!tape_loaded || deck_play || !h_valid) ? 5'd0 :
                        h_start  ? {2'b10, h_pac && !pac_loaded, h_cmd} :
                        hint_run ? {2'b10, 1'b0, 2'd3} :
                        hint_go  ? 5'd30 : 5'd0;

// Disk hint, in the same box when there is no tape hint: what a disk system still needs before
// it reaches CP/M. Shown from a reset until the first sector is read, Return is pressed (the
// command has been typed, or the user is doing something else) or a tape is mounted.
//   Micropolis (boots from the Exidy monitor with GO BC00, the DiskBoot ROM's address)
//     no DiskBoot ROM          LOAD DISKBOOT ROM / THEN TYPE GO BC00
//     no disk in A             MOUNT DISK A / THEN TYPE GO BC00
//     ready                    TYPE GO BC00
//   DreamDisk (SCUAMON boots drive A by itself, also when a disk is mounted while it waits)
//     no SCUAMON (boot1.rom or Monitor ROM)   LOAD MONITOR ROM
//     no disk in A             MOUNT DISK A
// Nothing while a PAC is plugged in (the machine starts in it).
reg         disk_used = 0;
always @(posedge clk_sys)
	if (reset) disk_used <= 0;
	else if (sd_rd != 0 || tape_loaded || (ps2_old != ps2_key[10] && ps2_key[9] && ps2_key[7:0] == 8'h5A))
		disk_used <= 1;
wire        dd_mon = dd_mon_loaded || mon_custom;
wire  [4:0] disk_hint = (disk_used || pac_loaded) ? 5'd0 :
                        fdc_micropolis ? (!diskboot_ready  ? 5'd26 : !disk_mounted[0] ? 5'd25 : 5'd24) :
                        fdc_dreamdisk  ? (!dd_mon ? 5'd28 : !disk_mounted[0] ? 5'd27 : 5'd0) : 5'd0;
wire  [4:0] hint = snap_on ? 5'd0 : tape_hint[4] ? tape_hint : disk_hint;   // a snapshot runs already

// "Tape ready (rewound)" when an image is mounted, or "Tape format not supported" for a .TAPE
// with no header in it, or a WAV the player cannot read; asked once the header had time
// to be read (20 ms after the download)
reg         info_req = 0;
reg   [7:0] info = 0;
reg  [20:0] info_wait = 0;
always @(posedge clk_sys) begin
	info_req <= 0;
	if (snap_no_ram | snap_bad) begin
		info <= snap_bad ? 8'd4 : 8'd3;
		info_req <= 1;
	end
	else if (tape_dl) info_wait <= 21'h1FFFFF;
	else if (info_wait != 0) begin
		info_wait <= info_wait - 1'd1;
		if (info_wait == 1) begin
			info <= (is_wav ? wav_valid : fh_found) ? 8'd1 : 8'd2;
			info_req <= 1;
		end
	end
end

// tape status bar (rtl/sorc_tape_overlay.sv)
wire [61:0] tape_status;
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
	.hint     (hint             ),
	.addr     (h_load           ),
	.status   (tape_status      ),
	.req      (tape_status_req  ),
	.ack      (tape_status_ack  )
);

sorc_tape_overlay sorc_tape_overlay
(
	.clk      (clk_sys          ),
	.ce_pix   (ce_pix           ),
	.enable   (!status[11]      ),
	.status   (tape_status      ),
	.req      (tape_status_req  ),
	.ack      (tape_status_ack  ),
	.hblank   (hbl              ),
	.vblank   (vbl              ),
	.r_in     (mono             ),
	.g_in     (mono             ),
	.b_in     (mono             ),
	.r_out    (ov_r             ),
	.g_out    (ov_g             ),
	.b_out    (ov_b             )
);

endmodule

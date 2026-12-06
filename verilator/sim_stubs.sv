// Simulation stand-ins for the MiSTer framework parts that emu (Sorcerer.sv) instantiates.
// The real core (emu + rtl/sorcerer.v) is simulated unchanged; only these are replaced:
//   pll    : clk_sys = CLK_50M input, clk12 = clk_sys / 4 (hardware: 50.549 / 12.637 MHz)
//   hps_io : outputs come from sim_top's input ports (driven by sim_main.cpp)
//   T80s   : the VHDL T80s replaced by t80sv (SystemVerilog T80, same ports incl. REG/DIR)

module pll (
	input  refclk,
	input  rst,
	output outclk_0,
	output outclk_1
);
reg [1:0] div = 0;
always @(posedge refclk) div <= div + 1'd1;
assign outclk_0 = refclk;
assign outclk_1 = div[1];
endmodule

module hps_io #(parameter CONF_STR = "", parameter VDNUM = 1)
(
	input              clk_sys,
	inout       [45:0] HPS_BUS,
	inout       [35:0] EXT_BUS,
	output      [21:0] gamma_bus,
	output             forced_scandoubler,
	output       [1:0] buttons,
	output     [127:0] status,
	input       [15:0] status_menumask,
	input              info_req,
	input        [7:0] info,
	output      [10:0] ps2_key,
	output       [7:0] uart_mode,
	input        [2:0] ps2_kbd_led_use,
	input        [2:0] ps2_kbd_led_status,

	output       [3:0] img_mounted,
	output             img_readonly,
	output      [63:0] img_size,
	input       [31:0] sd_lba[4],
	input        [5:0] sd_blk_cnt[4],
	input        [3:0] sd_rd,
	input        [3:0] sd_wr,
	output       [3:0] sd_ack,
	output      [13:0] sd_buff_addr,
	output       [7:0] sd_buff_dout,
	input        [7:0] sd_buff_din[4],
	output             sd_buff_wr,

	output             ioctl_download,
	output      [15:0] ioctl_index,
	output             ioctl_wr,
	output      [26:0] ioctl_addr,
	output       [7:0] ioctl_dout,
	input              ioctl_wait
);
assign gamma_bus = 0;
assign forced_scandoubler = 0;
assign buttons = 0;
assign status = {96'd0, sim_top.status};
assign ps2_key = sim_top.ps2_key;
assign uart_mode = sim_top.uart_mode;
assign img_mounted = sim_top.img_mounted;
assign img_readonly = sim_top.img_readonly;
assign img_size = {32'd0, sim_top.img_size};
assign sd_ack = sim_top.sd_ack;
assign sd_buff_addr = sim_top.sd_buff_addr;
assign sd_buff_dout = sim_top.sd_buff_dout;
assign sd_buff_wr = sim_top.sd_buff_wr;
assign ioctl_download = sim_top.ioctl_download;
assign ioctl_index = {8'd0, sim_top.ioctl_index};
assign ioctl_wr = sim_top.ioctl_wr;
assign ioctl_addr = sim_top.ioctl_addr;
assign ioctl_dout = sim_top.ioctl_dout;
reg info_req_d = 0;
always @(posedge clk_sys) begin info_req_d <= info_req; if (info_req && !info_req_d) $display("OSD info %0d", info); end
endmodule

module T80s #(
	parameter Mode    = 0,
	parameter T2Write = 1,
	parameter IOWait  = 1
) (
	input          RESET_n,
	input          CLK,
	input          CEN,
	input          WAIT_n,
	input          INT_n,
	input          NMI_n,
	input          BUSRQ_n,
	output         M1_n,
	output         MREQ_n,
	output         IORQ_n,
	output         RD_n,
	output         WR_n,
	output         RFSH_n,
	output         HALT_n,
	output         BUSAK_n,
	input          OUT0,
	output  [15:0] A,
	input    [7:0] DI,
	output   [7:0] DO,
	output [211:0] REG,
	input          DIRSet,
	input  [211:0] DIR
);
t80sv #(.MODE(Mode), .T2WRITE(T2Write), .IOWAIT(IOWait), .BUS(0)) u (
	.clk(CLK), .reset_n(RESET_n), .cen(CEN), .cen_p(1'b0), .cen_n(1'b0), .wait_n(WAIT_n), .int_n(INT_n), .nmi_n(NMI_n),
	.busrq_n(BUSRQ_n), .di(DI), .out0(OUT0), .r800_mode(1'b0), .dirset(DIRSet), .dir(DIR), .i8080(1'b0), .i8085(1'b0),
	.rim_d(8'h00), .a(A), .dout(DO), .m1_n(M1_n), .mreq_n(MREQ_n), .iorq_n(IORQ_n), .rd_n(RD_n), .wr_n(WR_n),
	.rfsh_n(RFSH_n), .halt_n(HALT_n), .busak_n(BUSAK_n), .inte(), .stop(), .reg_o(REG), .sod(), .doe(), .bus_oe(),
	.dbin(), .sync(), .vait(), .hlda()
);
endmodule

// the line-in ADC: no signal
module ltc2308_tape #(parameter HIST_LOW = 16, HIST_HIGH = 64, ADC_RATE = 48000, CLK_RATE = 50000000, NUM_CH = 1)
(
	input         reset,
	input         clk,
	inout  [3:0]  ADC_BUS,
	output        dout,
	output        active,
	output        adc_sync,
	output [(NUM_CH*12)-1:0] adc_data
);
assign dout = 1'b1;
assign active = 1'b0;
assign adc_sync = 1'b0;
assign adc_data = 0;
endmodule

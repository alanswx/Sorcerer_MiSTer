//-------------------------------------------------------------------------------------------------
// Disk sector buffer: 2 KB true dual-port block RAM, both ports read and write, reads registered
// (one clock). Quartus does not infer a single-clock true dual-port RAM from the behavioural
// model ("unsupported read-during-write behavior") and builds it from logic, so the FPGA build
// instantiates altsyncram as sys/sd_card.sv does; Verilator uses the behavioural model.
//-------------------------------------------------------------------------------------------------
module disk_buf_ram
(
	input  wire        clock,

	input  wire [10:0] address_a,
	input  wire  [7:0] data_a,
	input  wire        wren_a,
	output wire  [7:0] q_a,

	input  wire [10:0] address_b,
	input  wire  [7:0] data_b,
	input  wire        wren_b,
	output wire  [7:0] q_b
);

`ifdef VERILATOR

reg [7:0] mem[2048];
reg [7:0] qa, qb;
assign q_a = qa;
assign q_b = qb;
always @(posedge clock) begin
	qa <= mem[address_a];
	if (wren_a) mem[address_a] <= data_a;
end
always @(posedge clock) begin
	qb <= mem[address_b];
	if (wren_b) mem[address_b] <= data_b;
end

`else

altsyncram ram
(
	.clock0    (clock),
	.address_a (address_a),
	.data_a    (data_a),
	.wren_a    (wren_a),
	.q_a       (q_a),

	.clock1    (clock),
	.address_b (address_b),
	.data_b    (data_b),
	.wren_b    (wren_b),
	.q_b       (q_b),

	.aclr0(1'b0),
	.aclr1(1'b0),
	.addressstall_a(1'b0),
	.addressstall_b(1'b0),
	.byteena_a(1'b1),
	.byteena_b(1'b1),
	.clocken0(1'b1),
	.clocken1(1'b1),
	.clocken2(1'b1),
	.clocken3(1'b1),
	.eccstatus(),
	.rden_a(1'b1),
	.rden_b(1'b1)
);
defparam
	ram.numwords_a = 2048,
	ram.widthad_a  = 11,
	ram.width_a    = 8,
	ram.numwords_b = 2048,
	ram.widthad_b  = 11,
	ram.width_b    = 8,
	ram.address_reg_b = "CLOCK1",
	ram.clock_enable_input_a = "BYPASS",
	ram.clock_enable_input_b = "BYPASS",
	ram.clock_enable_output_a = "BYPASS",
	ram.clock_enable_output_b = "BYPASS",
	ram.indata_reg_b = "CLOCK1",
	ram.intended_device_family = "Cyclone V",
	ram.lpm_type = "altsyncram",
	ram.operation_mode = "BIDIR_DUAL_PORT",
	ram.outdata_aclr_a = "NONE",
	ram.outdata_aclr_b = "NONE",
	ram.outdata_reg_a = "UNREGISTERED",
	ram.outdata_reg_b = "UNREGISTERED",
	ram.power_up_uninitialized = "FALSE",
	ram.read_during_write_mode_port_a = "NEW_DATA_NO_NBE_READ",
	ram.read_during_write_mode_port_b = "NEW_DATA_NO_NBE_READ",
	ram.width_byteena_a = 1,
	ram.width_byteena_b = 1,
	ram.wrcontrol_wraddress_reg_b = "CLOCK1";

`endif

endmodule

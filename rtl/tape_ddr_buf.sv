//-------------------------------------------------------------------------------------------------
// Tape image buffer in the HPS DDR3 (core area from 0x30000000): the OSD download is written
// byte by byte, and the players read it back through a byte port with a one-word (64-bit) cache.
// The req/ack port lets a player wait for the DDR3, so its latency never stretches a pulse as
// long as the player asks for the next byte before it needs it.
//
// From tape_ddr.sv (ZXP3 for MiSTer, used in the Lynx48 core): the DDR3 write path and the read
// cache, without the TZX player.
//-------------------------------------------------------------------------------------------------
module tape_ddr_buf
(
	input  wire        clock,

	// download (hps_io)
	input  wire        dl,
	input  wire [26:0] dlA,
	input  wire [ 7:0] dlD,
	input  wire        dlW,
	output reg         dlWait = 1'b0,
	output reg  [27:0] size = 28'd0,      // bytes loaded

	// byte port
	input  wire [24:0] rd_addr,
	input  wire        rd_req,
	output wire        rd_ack,
	output wire [ 7:0] rd_data,

	// DDR3
	output wire        DDRAM_CLK,
	input  wire        DDRAM_BUSY,
	output wire [ 7:0] DDRAM_BURSTCNT,
	output wire [28:0] DDRAM_ADDR,
	input  wire [63:0] DDRAM_DOUT,
	input  wire        DDRAM_DOUT_READY,
	output wire        DDRAM_RD,
	output wire [63:0] DDRAM_DIN,
	output wire [ 7:0] DDRAM_BE,
	output wire        DDRAM_WE
);

reg [27:3] ramA;
reg [63:0] ramD;
reg [ 7:0] ramBE;
reg        ramWE = 1'b0;
reg        ramRD = 1'b0;

assign DDRAM_CLK      = clock;
assign DDRAM_BURSTCNT = 8'd1;
assign DDRAM_ADDR     = { 4'b0011, ramA };
assign DDRAM_DIN      = ramD;
assign DDRAM_BE       = ramBE;
assign DDRAM_WE       = ramWE;
assign DDRAM_RD       = ramRD;

reg [27:3] cacheA;
reg [63:0] cacheD;
reg        cacheV = 1'b0;
reg        reading = 1'b0;

wire [27:0] rdA = { 3'b000, rd_addr };
wire        hit = cacheV && cacheA == rdA[27:3];

assign rd_ack  = rd_req && hit && !dl;
assign rd_data = cacheD[{ rdA[2:0], 3'b000 } +: 8];

always @(posedge clock) begin
	if(!DDRAM_BUSY) begin
		if(ramWE) dlWait <= 1'b0;
		ramWE <= 1'b0;
		ramRD <= 1'b0;
	end

	if(dl) begin
		cacheV <= 1'b0;
		if(dlW) begin
			ramA   <= { 1'b0, dlA[26:3] };
			ramD   <= {8{ dlD }};
			ramBE  <= 8'd1 << dlA[2:0];
			ramWE  <= 1'b1;
			dlWait <= 1'b1;
			size   <= { 1'b0, dlA } + 1'd1;
		end
	end
	else if(rd_req && !ramWE && !ramRD && !reading && !hit) begin
		ramA    <= rdA[27:3];
		cacheA  <= rdA[27:3];
		cacheV  <= 1'b0;
		ramRD   <= 1'b1;
		reading <= 1'b1;
	end

	if(reading && DDRAM_DOUT_READY) begin
		cacheD  <= DDRAM_DOUT;
		cacheV  <= 1'b1;
		reading <= 1'b0;
	end
end

endmodule

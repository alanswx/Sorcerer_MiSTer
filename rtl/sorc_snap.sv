//-------------------------------------------------------------------------------------------------
// .SNP snapshots (JSorcerer's format, also MAME's): 65564 bytes, a 28 byte register header and the
// 64 KB the CPU sees. The parser holds the CPU in reset from the first byte, writes the memory
// image as it arrives, and lets go once it is all there: the core then loads the registers.
//   header: I L' H' E' D' C' B' F' A' L H E D C B IYl IYh IXl IXh IFF R F A SPl SPh IM PCl PCh
//   IFF: bit 2 IFF2; IFF1 is bit 1 where JSorcerer and MAME read it, bit 0 where JSorcerer writes it
// The image holds the ROMs too: the core keeps C000-EFFF apart (see snap_rom in sorcerer.v).
//-------------------------------------------------------------------------------------------------
module sorc_snap
(
	input  wire         clk,
	input  wire         dl,        // a .SNP is downloading
	input  wire         wr,
	input  wire   [7:0] din,
	input  wire         ram_ok,    // RAM up to BFFF: the snapshots' stack is at BB90

	output reg          hold = 0,  // the CPU in reset, the memory bus is the loader's
	output reg    [7:0] we = 0,    // write strobe, 8 clocks (2 of clk12); [7] is its first clock
	output reg   [15:0] addr = 0,
	output reg    [7:0] data = 0,
	output wire [211:0] regs,      // as the T80's DIR
	output reg          pac = 0,   // it has a ROM PAC at C000 (JP at DFFA, as MAME tests)
	output reg          mon = 0,   // it has a monitor at E000 (JP at E000)

	output reg          bad = 0,   // pulse: wrong length, the memory is spoilt: reset the machine
	output reg          no_ram = 0 // pulse: refused, nothing was touched
);

localparam [16:0] SIZE = 17'h1001C;

reg         dl_d = 0;
reg  [16:0] cnt = 0;
reg   [4:0] tail = 0;
reg   [7:0] h[28];
wire [16:0] mem = cnt - 17'd28;

always @(posedge clk) begin
	dl_d   <= dl;
	we     <= {1'b0, we[7:1]};
	bad    <= 0;
	no_ram <= 0;

	if (dl && !dl_d) begin
		cnt    <= 0;
		tail   <= 0;
		pac    <= 0;
		mon    <= 0;
		hold   <= ram_ok;
		no_ram <= !ram_ok;
	end
	else if (dl && wr && hold) begin
		if (cnt <= SIZE) cnt <= cnt + 1'd1;      // stops at SIZE + 1: too long
		if (cnt < 28) h[cnt[4:0]] <= din;
		else if (cnt < SIZE) begin
			addr <= mem[15:0];
			data <= din;
			we   <= 8'hFF;
			if (mem[15:0] == 16'hDFFA) pac <= din == 8'hC3;
			if (mem[15:0] == 16'hE000) mon <= din == 8'hC3;
		end
	end

	// after the last write. A bad file resets the machine, and the reset covers the end of hold
	if (!dl && dl_d && hold) tail <= 5'd31;
	else if (tail != 0) begin
		tail <= tail - 1'd1;
		if (tail == 5'd28 && cnt != SIZE) bad <= 1;
		if (tail == 5'd18) hold <= 0;
	end
end

assign regs = {
	h[19][2], |h[19][1:0], h[25][1:0],           // IFF2, IFF1, IM
	h[16], h[15], h[2],  h[1],  h[4],  h[3],  h[6],  h[5],    // IY, HL', DE', BC'
	h[18], h[17], h[10], h[9],  h[12], h[11], h[14], h[13],   // IX, HL, DE, BC
	h[27], h[26], h[24], h[23],                  // PC, SP
	h[20], h[0], h[7], h[8], h[21], h[22]        // R, I, F', A', F, A
};

endmodule

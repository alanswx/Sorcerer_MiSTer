//-------------------------------------------------------------------------------------------------
// Sorcerer tape header reader, for the tape overlay's next-step hint (tape-standard.md rules
// 25-28). It reads a tape's byte stream (the Software Internals Manual format, as
// tools/sorc_tape.py parses it): a leader of 00s, 01, the 16-byte header and its CRC, a second
// leader, an optional 01, then the data in 256-byte blocks, each followed by its CRC
// (crc = ~(byte - crc)).
//
// Fed with a .TAPE image as it downloads (byte index = file offset) or with the bytes the
// UART receives while a WAV plays. Only the first file on the tape counts.
//
//   found   a header has been read (its CRC may still be bad)
//   valid   ... and its CRC is right: the fields below can be trusted
//   done    every data byte of the first file (blocks and their CRCs) has gone by
//   end_at  the byte count at that point (a .TAPE: the file offset where the file ends)
//-------------------------------------------------------------------------------------------------
module sorc_tape_hdr
(
	input  wire        clk,
	input  wire        clear,
	input  wire  [7:0] din,
	input  wire        stb,

	output reg         found = 0,
	output reg         valid = 0,
	output reg         done = 0,
	output reg  [24:0] end_at = 0,
	output reg   [7:0] ftype = 0,
	output reg  [15:0] len = 0,
	output reg  [15:0] load = 0,
	output reg  [15:0] go = 0
);

localparam S_LEAD = 3'd0, S_HDR = 3'd1, S_LEAD2 = 3'd2, S_DATA = 3'd3, S_IDLE = 3'd4;

reg   [2:0] state = S_LEAD;
reg   [4:0] zeros = 0;                 // leader zeros seen (saturates at 20)
reg   [4:0] idx = 0;                   // header byte
reg   [7:0] crc = 0;
reg  [24:0] count = 0;                 // bytes seen
reg  [16:0] left = 0;                  // data bytes and block CRCs still to come

wire  [7:0] crc_next = ~(din - crc);
// data bytes plus one CRC per (partial) 256-byte block
wire [16:0] data_total = {1'b0, len} + {9'd0, len[15:8]} + (len[7:0] != 0);

always @(posedge clk) begin
	if (clear) begin
		state <= S_LEAD; zeros <= 0; idx <= 0; crc <= 0; count <= 0; left <= 0;
		found <= 0; valid <= 0; done <= 0; end_at <= 0;
		ftype <= 0; len <= 0; load <= 0; go <= 0;
	end
	else if (stb) begin
		count <= count + 1'd1;
		case (state)
			S_LEAD:
				if (din == 8'h00) begin if (zeros != 5'd20) zeros <= zeros + 1'd1; end
				else if (din == 8'h01 && zeros == 5'd20) begin state <= S_HDR; idx <= 0; crc <= 0; end
				else zeros <= 0;

			S_HDR: begin
				if (idx != 5'd16) crc <= crc_next;
				case (idx)
					5'd6:  ftype <= din;
					5'd7:  len[7:0] <= din;
					5'd8:  len[15:8] <= din;
					5'd9:  load[7:0] <= din;
					5'd10: load[15:8] <= din;
					5'd11: go[7:0] <= din;
					5'd12: go[15:8] <= din;
					default: ;
				endcase
				if (idx == 5'd16) begin
					found <= 1;
					valid <= din == crc;
					state <= S_LEAD2;
				end
				idx <= idx + 1'd1;
			end

			S_LEAD2:
				if (din != 8'h00) begin
					// a 01 starts the data; anything else is already the first data byte
					left <= data_total - (din != 8'h01);
					state <= S_DATA;
					if (data_total == 0 || (din != 8'h01 && data_total == 1)) begin
						done <= 1; end_at <= count + 1'd1; state <= S_IDLE;
					end
				end

			S_DATA: begin
				left <= left - 1'd1;
				if (left == 1) begin done <= 1; end_at <= count + 1'd1; state <= S_IDLE; end
			end

			default: ;
		endcase
	end
end

endmodule

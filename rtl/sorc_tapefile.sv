//-------------------------------------------------------------------------------------------------
// Sorcerer .TAPE player (the JSorcerer format, used by gyurco's MiST core and the Year-Based
// collection): the file is the byte stream the cassette UART receives, leader zeros, 01, the
// 16-byte header and its CRC, then the data blocks (Software Internals Manual).
//
// Each byte goes out on the UART's receive line as a real tape would deliver it after the data
// separator: a start bit, 8 data bits LSB first and 2 stop bits, timed by the UART's own 16x
// receive enable (uart16). That enable follows the monitor's baud setting (port FE bit 6,
// 300 / 1200 baud) and the CPU clock, so turbo speeds the tape and the UART up together and the
// monitor reads exactly the bytes in the file. The tape only moves while play (a motor relay)
// is on; it stops between bytes when the motor stops, like a real deck.
//
// The file holds only the bytes, but a recording also has the idle tone the monitor writes before
// each file: after switching the motor on, LO and SAVE both wait 3.2 s (the loop after E29B)
// before they read or write. So each time the motor starts the player first sends 4 s of mark
// (4 x the baud rate in bit times, so it follows the baud rate and turbo), as MAME's .TAPE
// loader puts 2000 idle bits before the data; a file with a short leader would otherwise pass
// by before the monitor listens.
//-------------------------------------------------------------------------------------------------
module sorc_tapefile
(
	input  wire        clock,
	input  wire        rewind,
	input  wire        uart16,          // one pulse per UART receive clock (16 x the bit rate)
	input  wire        play,
	input  wire        baud1200,        // port FE bit 6: idle lead-in length
	input  wire [24:0] size,            // image length, 0 = none

	output reg  [24:0] rd_addr,
	output reg         rd_req = 1'b0,
	input  wire        rd_ack,
	input  wire [ 7:0] rd_data,

	output reg         line = 1'b1,     // to the UART receive input (idle = mark)
	output wire        running,
	output wire        eot,
	output reg  [24:0] pos = 25'd0      // bytes sent
);

reg  [7:0] cur;
reg        have = 1'b0;                 // the next byte is fetched
reg  [9:0] shift;                       // start, 8 data bits (stop bits are the idle level)
reg  [3:0] bitn = 4'd0;                 // bits left in the current frame (0: between bytes)
reg  [3:0] sub = 4'd0;                  // 16 enables per bit
reg [12:0] idle = 13'd0;                // lead-in bits left
reg        play_d = 1'b0;

assign eot     = pos >= size;
assign running = play && (bitn != 0 || have || idle != 0);

always @(posedge clock) begin
	if(!have && !rd_req && pos + (bitn != 0) < size) begin
		rd_addr <= pos + (bitn != 0);
		rd_req  <= 1'b1;
	end
	if(rd_req && rd_ack) begin
		rd_req <= 1'b0;
		cur    <= rd_data;
		have   <= 1'b1;
	end

	play_d <= play;

	if(rewind) begin
		pos <= 25'd0; have <= 1'b0; rd_req <= 1'b0; bitn <= 4'd0; sub <= 4'd0; line <= 1'b1; idle <= 13'd0;
	end
	else if(play && !play_d) begin
		if(bitn == 0 && pos < size) idle <= baud1200 ? 13'd4800 : 13'd1200;
	end
	else if(play && uart16) begin
		sub <= sub + 1'd1;
		if(sub == 4'd15) begin
			if(bitn != 0) begin
				line  <= shift[0];
				shift <= { 1'b1, shift[9:1] };
				bitn  <= bitn - 1'd1;
				if(bitn == 4'd1) pos <= pos + 1'd1;
			end
			else if(idle != 0) begin
				line <= 1'b1;
				idle <= idle - 1'd1;
			end
			else if(have) begin
				// start bit now, then 8 data bits and 2 stop bits (the 1s shifted in)
				line  <= 1'b0;
				shift <= { 2'b11, cur };
				bitn  <= 4'd10;
				have  <= 1'b0;
			end
			else line <= 1'b1;
		end
	end
end

endmodule

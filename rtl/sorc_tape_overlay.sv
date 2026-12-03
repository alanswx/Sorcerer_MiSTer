//-------------------------------------------------------------------------------------------------
// Tape status bar over the picture (OSD "Tape overlay"), after the MiSTer tape standard
// (tape-standard.md rules 19-24). While the deck plays, the bottom-left corner shows
//
//     TAPE > 0:09/ 1:22 x6
//     [=========---------]
//
// elapsed / total time in tape time (what the tape would take at normal speed), the turbo
// factor while turbo is on and a 64-step progress bar. It disappears when the deck stops.
//
//   sorc_tape_status (clk_sys): times and fill, packed into one word, handed to the video clock
//                                with a toggle handshake
//   sorc_tape_overlay (video clock): draws the box into the picture
//
// Times: a WAV's total is its data length / (rate x frame size); a .TAPE's is 11 bits per byte at
// the monitor's baud rate (port FE bit 6 when the deck starts). Elapsed time counts CPU clock
// enables while the tape moves: 2 106 333 a second at normal speed, the same count of tape time
// at 6x (the enables come 6x as fast). Both saturate at 99:59.
//-------------------------------------------------------------------------------------------------
module sorc_tape_status
(
	input  wire        clk,             // clk_sys
	input  wire        rewind,          // new image or Rewind tape
	input  wire        loaded,
	input  wire        is_wav,
	input  wire        wav_valid,       // the WAV header has been read
	input  wire [31:0] wav_rate,
	input  wire [31:0] wav_len,
	input  wire  [2:0] wav_align,
	input  wire [24:0] size,            // image bytes
	input  wire [24:0] position,        // bytes played (player pos)
	input  wire        baud1200,        // port FE bit 6
	input  wire        moving,          // the tape moves (deck plays, not at the end)
	input  wire        fast,            // turbo active
	input  wire        cpu_ce,          // CPU clock enable pulses (clk_sys)

	output reg  [40:0] status = 0,      // {show, fast, fill[6:0], elapsed[15:0], total[15:0]}
	output reg         req = 0,
	input  wire        ack
);

localparam [31:0] CPU_HZ = 32'd2106333;

function automatic [15:0] bcd_tick(input [15:0] t);     // m1 m0 s1 s0 + 1 s, saturating
	reg [15:0] n;
	begin
		n = t;
		if (t == 16'h9959) bcd_tick = t;
		else begin
			if (t[3:0] != 4'd9) n[3:0] = t[3:0] + 4'd1;
			else begin
				n[3:0] = 0;
				if (t[7:4] != 4'd5) n[7:4] = t[7:4] + 4'd1;
				else begin
					n[7:4] = 0;
					if (t[11:8] != 4'd9) n[11:8] = t[11:8] + 4'd1;
					else begin n[11:8] = 0; n[15:12] = t[15:12] + 4'd1; end
				end
			end
			bcd_tick = n;
		end
	end
endfunction

// total time: divide by repeated subtraction (a few thousand cycles, once per image / baud change)
reg  [39:0] num, den;
reg  [15:0] total = 0, tcount = 0;
reg         tbusy = 0;
reg         baud_d = 0, valid_d = 0, loaded_d = 0;
wire [39:0] wav_bps = wav_rate * {29'd0, wav_align};          // bytes a second

// elapsed
reg  [21:0] frac = 0;
reg  [15:0] elapsed = 0;

// fill: one step per 1/64 of the image
reg   [6:0] fill = 0;
reg  [24:0] thresh = 0;
wire [24:0] step = size[24:6] == 0 ? 25'd1 : {6'd0, size[24:6]};

always @(posedge clk) begin
	baud_d <= baud1200; valid_d <= wav_valid; loaded_d <= loaded;

	// start a division when the image, its header or the baud rate changes
	if (rewind || (loaded && !loaded_d) || (wav_valid && !valid_d) || (baud1200 != baud_d)) begin
		tbusy <= loaded && (!is_wav || wav_valid);
		tcount <= 0; total <= 0;
		if (is_wav) begin num <= {8'd0, wav_len}; den <= wav_bps == 0 ? 40'd1 : wav_bps; end
		else        begin num <= {15'd0, size} * 40'd11; den <= baud1200 ? 40'd1200 : 40'd300; end
	end
	else if (tbusy) begin
		if (num >= den) begin num <= num - den; tcount <= bcd_tick(tcount); end
		else begin tbusy <= 0; total <= tcount; end
	end

	if (rewind) begin
		frac <= 0; elapsed <= 0; fill <= 0; thresh <= step;
	end
	else begin
		if (moving && cpu_ce) begin
			if (frac == CPU_HZ[21:0] - 1'd1) begin frac <= 0; elapsed <= bcd_tick(elapsed); end
			else frac <= frac + 1'd1;
		end
		if (position >= thresh && fill != 7'd64) begin fill <= fill + 1'd1; thresh <= thresh + step; end
	end

	if (req == ack) begin
		status <= {moving && loaded, fast, fill, elapsed, total};
		req <= ~req;
	end
end

endmodule

//-------------------------------------------------------------------------------------------------
module sorc_tape_overlay
(
	input  wire        clk,             // video clock
	input  wire        ce_pix,
	input  wire        enable,          // OSD Tape overlay On
	input  wire [40:0] status,          // from sorc_tape_status
	input  wire        req,
	output reg         ack = 0,
	input  wire        hblank,
	input  wire        vblank,
	input  wire  [7:0] r_in, g_in, b_in,
	output reg   [7:0] r_out, g_out, b_out     // combinational: no delay against the syncs
);

// hold the last word taken across the clock domains
reg  [2:0] req_s = 0;
reg [40:0] st = 0;
always @(posedge clk) begin
	req_s <= {req_s[1:0], req};
	if (req_s[2] != ack) begin st <= status; ack <= req_s[2]; end
end
wire        show    = st[40];
wire        fast    = st[39];
wire  [6:0] fill    = st[38:32];
wire [15:0] elapsed = st[31:16];
wire [15:0] total   = st[15:0];

// measure the active picture
reg  [10:0] x = 0, y = 0, width = 512, height = 240;
reg         hb_d = 1, vb_d = 1;
always @(posedge clk) if (ce_pix) begin
	hb_d <= hblank; vb_d <= vblank;
	if (!hblank) x <= x + 1'd1;
	if (hblank && !hb_d) begin
		if (!vblank) begin y <= y + 1'd1; width <= x; end
		x <= 0;
	end
	if (vblank && !vb_d) begin height <= y; y <= 0; end
end

// box: 21 characters + 4 px margins, two rows (text, bar); x doubled on wide pictures
wire        dx = width >= 11'd512;
wire        dy = height >= 11'd300;
wire [10:0] box_w = dx ? 11'd352 : 11'd176;            // (21 x 8 + 8) << dx
wire [10:0] box_h = dy ? 11'd56 : 11'd28;              // text 8 + gap 4 + bar 8 + margins 8
wire [10:0] box_x = 11'd4;
wire [10:0] box_y = height - box_h - 11'd4;
wire [10:0] lx = (x - box_x) >> dx;                    // box-local, unscaled
wire [10:0] ly = (y - box_y) >> dy;
wire        in_box = enable && show && x >= box_x && x < box_x + box_w && y >= box_y && y < box_y + box_h;

// text: "TAPE > m:ss/ m:ss x6"
function automatic [4:0] glyph_of(input [4:0] col);
	case (col)
		5'd0: glyph_of = 5'd11;  5'd1: glyph_of = 5'd12;  5'd2: glyph_of = 5'd13;  5'd3: glyph_of = 5'd14; // TAPE
		5'd5: glyph_of = 5'd15;                                                                             // play
		5'd7:  glyph_of = total[15:12] == 0 && elapsed[15:12] == 0 ? 5'd10 : {1'b0, elapsed[15:12]};
		5'd8:  glyph_of = {1'b0, elapsed[11:8]};
		5'd9:  glyph_of = 5'd16;                                                                            // :
		5'd10: glyph_of = {1'b0, elapsed[7:4]};
		5'd11: glyph_of = {1'b0, elapsed[3:0]};
		5'd12: glyph_of = 5'd17;                                                                            // /
		5'd13: glyph_of = total[15:12] == 0 ? 5'd10 : {1'b0, total[15:12]};
		5'd14: glyph_of = {1'b0, total[11:8]};
		5'd15: glyph_of = 5'd16;
		5'd16: glyph_of = {1'b0, total[7:4]};
		5'd17: glyph_of = {1'b0, total[3:0]};
		5'd19: glyph_of = fast ? 5'd18 : 5'd10;                                                             // x
		5'd20: glyph_of = fast ? 5'd6 : 5'd10;                                                              // 6
		default: glyph_of = 5'd10;                                                                          // space
	endcase
endfunction

// 0-9, space, T A P E, play triangle, colon, slash, x
function automatic [7:0] font(input [4:0] g, input [2:0] row);
	reg [63:0] f;
	begin
		case (g)
			5'd0:  f = 64'h3C666E7666663C00;
			5'd1:  f = 64'h1838181818187E00;
			5'd2:  f = 64'h3C66060C30607E00;
			5'd3:  f = 64'h3C66061C06663C00;
			5'd4:  f = 64'h0C1C3C6C7E0C0C00;
			5'd5:  f = 64'h7E607C0606663C00;
			5'd6:  f = 64'h1C30607C66663C00;
			5'd7:  f = 64'h7E060C1830303000;
			5'd8:  f = 64'h3C66663C66663C00;
			5'd9:  f = 64'h3C66663E060C3800;
			5'd11: f = 64'h7E18181818181800;   // T
			5'd12: f = 64'h183C66667E666600;   // A
			5'd13: f = 64'h7C66667C60606000;   // P
			5'd14: f = 64'h7E60607860607E00;   // E
			5'd15: f = 64'h6070787C78706000;   // play
			5'd16: f = 64'h0018180000181800;   // :
			5'd17: f = 64'h02060C1830604000;   // /
			5'd18: f = 64'h0000663C183C6600;   // x
			default: f = 64'h0;
		endcase
		font = f[63 - row*8 -: 8];
	end
endfunction

wire [10:0] tx = lx - 11'd4;             // text area origin inside the margin
wire [10:0] ty = ly - 11'd4;
wire  [4:0] col = tx[7:3];
wire  [7:0] frow = font(glyph_of(col), ty[2:0]);
wire        text_on = ty < 11'd8 && tx < 11'd168 && frow[3'd7 - tx[2:0]];
// bar: 128 px (64 steps of 2) from x 4, rows 16..23
wire        bar_area = ly >= 11'd16 && ly < 11'd24 && lx >= 11'd4 && lx < 11'd132;
wire        bar_fill = bar_area && ((lx - 11'd4) >> 1) < {4'd0, fill};

always @(*) begin
	if (in_box) begin
		if (text_on)       begin r_out <= 8'hFF; g_out <= 8'hFF; b_out <= 8'hFF; end
		else if (bar_fill) begin r_out <= 8'h20; g_out <= 8'hC0; b_out <= 8'h20; end
		else if (bar_area) begin r_out <= 8'h40; g_out <= 8'h40; b_out <= 8'h40; end
		else               begin r_out <= 8'h00; g_out <= 8'h00; b_out <= 8'h00; end
	end
	else begin r_out <= r_in; g_out <= g_in; b_out <= b_in; end
end

endmodule

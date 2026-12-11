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
//
// Next-step hint (rules 25-28): while the deck is stopped the same box can show the command to
// type, worked out in Sorcerer.sv from the tape's own header (rtl/sorc_tape_hdr.sv):
//
//     TYPE CLOAD <-'            LOAD THE BASIC PAC
//                               THEN TYPE LOG <-'
//
// hint = {on, message}: 0-7 the tape's {needs the BASIC PAC first, command: 0 CLOAD, 1 LOG,
// 2 LO, 3 RUN}, 8-12 the disk systems', 14 TYPE GO <addr> (Sorcerer.sv). The box shrinks to the text.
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
	input  wire  [4:0] hint,            // next-step hint, shown while the bar is not
	input  wire [15:0] addr,            // the address in TYPE GO <addr>

	output reg  [61:0] status = 0,      // {addr, hint[4:0], show, fast, fill[6:0], elapsed[15:0], total[15:0]}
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
		status <= {addr, hint, moving && loaded, fast, fill, elapsed, total};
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
	input  wire [61:0] status,          // from sorc_tape_status
	input  wire        req,
	output reg         ack = 0,
	input  wire        hblank,
	input  wire        vblank,
	input  wire  [7:0] r_in, g_in, b_in,
	output reg   [7:0] r_out, g_out, b_out     // combinational: no delay against the syncs
);

// hold the last word taken across the clock domains
reg  [2:0] req_s = 0;
reg [61:0] st = 0;
always @(posedge clk) begin
	req_s <= {req_s[1:0], req};
	if (req_s[2] != ack) begin st <= status; ack <= req_s[2]; end
end
wire        show    = st[40];
wire        fast    = st[39];
wire  [6:0] fill    = st[38:32];
wire [15:0] elapsed = st[31:16];
wire [15:0] total   = st[15:0];
wire        hint_on = st[45] && !show;
wire  [3:0] msg     = st[44:41];
wire [15:0] go_addr = st[61:46];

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

// hint text, up to 20 characters a line ("~" is the Return arrow): line A (if any), line B
localparam W = 20;
function automatic [8*W-1:0] hint_a(input [3:0] m);
	case (m)
		4'd4, 4'd5, 4'd6, 4'd7: hint_a = "LOAD THE BASIC PAC  ";
		4'd9:                   hint_a = "MOUNT DISK A        ";
		4'd10:                  hint_a = "LOAD DISKBOOT ROM   ";
		default:                hint_a = "                    ";
	endcase
endfunction
function automatic [8*W-1:0] hint_b(input [3:0] m);
	case (m)
		4'd0:  hint_b = "TYPE CLOAD ~        ";
		4'd1:  hint_b = "TYPE LOG ~          ";
		4'd2:  hint_b = "TYPE LO ~           ";
		4'd3:  hint_b = "TYPE RUN ~          ";
		4'd4:  hint_b = "THEN TYPE CLOAD ~   ";
		4'd5:  hint_b = "THEN TYPE LOG ~     ";
		4'd6:  hint_b = "THEN TYPE LO ~      ";
		4'd7:  hint_b = "THEN TYPE RUN ~     ";
		4'd8:  hint_b = "TYPE GO BC00 ~      ";
		4'd9, 4'd10:
		       hint_b = "THEN TYPE GO BC00 ~ ";
		4'd11: hint_b = "MOUNT DISK A        ";
		4'd14: hint_b = "TYPE GO #### ~      ";   // # = the address, a hex digit each
		default: hint_b = "LOAD MONITOR ROM    ";
	endcase
endfunction
// characters in the wider line
function automatic [4:0] hint_len(input [3:0] m);
	case (m)
		4'd0: hint_len = 12;  4'd1: hint_len = 10;  4'd2: hint_len = 9;   4'd3: hint_len = 10;
		4'd4, 4'd5, 4'd6, 4'd7: hint_len = 18;
		4'd8: hint_len = 14;  4'd9: hint_len = 19;  4'd10: hint_len = 19; 4'd11: hint_len = 12;
		4'd14: hint_len = 14;
		default: hint_len = 16;
	endcase
endfunction
wire        line_a = msg[3] ? (msg == 4'd9 || msg == 4'd10) : msg[2];

// box: 21 characters + 4 px margins, two rows (text, bar); x doubled on wide pictures.
// The hint's box fits its text: one or two lines of `chars` characters.
wire  [4:0] chars = !hint_on ? 5'd21 : hint_len(msg);
wire        two   = !hint_on || line_a;                // a second row: the bar or line B
wire        dx = width >= 11'd512;
wire        dy = height >= 11'd300;
wire [10:0] box_w = ({3'd0, chars, 3'd0} + 11'd8) << dx;
wire [10:0] box_h = (two ? 11'd28 : 11'd16) << dy;     // text 8 (+ gap 4 + bar or line 8) + margins 8
wire [10:0] box_x = 11'd4;
wire [10:0] box_y = height - box_h - 11'd4;
wire [10:0] lx = (x - box_x) >> dx;                    // box-local, unscaled
wire [10:0] ly = (y - box_y) >> dy;
wire        in_box = enable && (show || hint_on) && x >= box_x && x < box_x + box_w && y >= box_y && y < box_y + box_h;

function automatic [5:0] glyph_ascii(input [7:0] ch);
	case (ch)
		"T": glyph_ascii = 6'd11; "A": glyph_ascii = 6'd12; "P": glyph_ascii = 6'd13; "E": glyph_ascii = 6'd14;
		"L": glyph_ascii = 6'd19; "O": glyph_ascii = 6'd20; "D": glyph_ascii = 6'd21; "H": glyph_ascii = 6'd22;
		"B": glyph_ascii = 6'd23; "S": glyph_ascii = 6'd24; "I": glyph_ascii = 6'd25; "C": glyph_ascii = 6'd26;
		"Y": glyph_ascii = 6'd27; "N": glyph_ascii = 6'd28; "R": glyph_ascii = 6'd29; "G": glyph_ascii = 6'd30;
		"U": glyph_ascii = 6'd31; "~": glyph_ascii = 6'd32; "M": glyph_ascii = 6'd33; "K": glyph_ascii = 6'd34;
		"0": glyph_ascii = 6'd0;  "F": glyph_ascii = 6'd35;
		default: glyph_ascii = 6'd10;
	endcase
endfunction

function automatic [5:0] hex_glyph(input [3:0] n);
	case (n)
		4'hA: hex_glyph = 6'd12;  4'hB: hex_glyph = 6'd23;  4'hC: hex_glyph = 6'd26;
		4'hD: hex_glyph = 6'd21;  4'hE: hex_glyph = 6'd14;  4'hF: hex_glyph = 6'd35;
		default: hex_glyph = {2'd0, n};
	endcase
endfunction

function automatic [5:0] hint_glyph(input row, input [4:0] col);
	reg [8*W-1:0] line;
	begin
		line = (row == 0 && line_a) ? hint_a(msg) : hint_b(msg);
		hint_glyph = col >= W ? 6'd10 :
		             line[8*(W - 1 - col) +: 8] == "#" ? hex_glyph(go_addr[4'd15 - {col[1:0], 2'b00} -: 4]) :
		             glyph_ascii(line[8*(W - 1 - col) +: 8]);
	end
endfunction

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

// 0-9, space, T A P E, play triangle, colon, slash, x, then the hint's letters and Return arrow
function automatic [7:0] font(input [5:0] g, input [2:0] row);
	reg [63:0] f;
	begin
		case (g)
			6'd0:  f = 64'h3C666E7666663C00;
			6'd1:  f = 64'h1838181818187E00;
			6'd2:  f = 64'h3C66060C30607E00;
			6'd3:  f = 64'h3C66061C06663C00;
			6'd4:  f = 64'h0C1C3C6C7E0C0C00;
			6'd5:  f = 64'h7E607C0606663C00;
			6'd6:  f = 64'h1C30607C66663C00;
			6'd7:  f = 64'h7E060C1830303000;
			6'd8:  f = 64'h3C66663C66663C00;
			6'd9:  f = 64'h3C66663E060C3800;
			6'd11: f = 64'h7E18181818181800;   // T
			6'd12: f = 64'h183C66667E666600;   // A
			6'd13: f = 64'h7C66667C60606000;   // P
			6'd14: f = 64'h7E60607860607E00;   // E
			6'd15: f = 64'h6070787C78706000;   // play
			6'd16: f = 64'h0018180000181800;   // :
			6'd17: f = 64'h02060C1830604000;   // /
			6'd18: f = 64'h0000663C183C6600;   // x
			6'd19: f = 64'h6060606060607E00;   // L
			6'd20: f = 64'h3C66666666663C00;   // O
			6'd21: f = 64'h786C6666666C7800;   // D
			6'd22: f = 64'h6666667E66666600;   // H
			6'd23: f = 64'h7C66667C66667C00;   // B
			6'd24: f = 64'h3C66603C06663C00;   // S
			6'd25: f = 64'h3C18181818183C00;   // I
			6'd26: f = 64'h3C66606060663C00;   // C
			6'd27: f = 64'h6666663C18181800;   // Y
			6'd28: f = 64'h66767E7E6E666600;   // N
			6'd29: f = 64'h7C66667C786C6600;   // R
			6'd30: f = 64'h3C66606E66663C00;   // G
			6'd31: f = 64'h6666666666663C00;   // U
			6'd32: f = 64'h02022262FE602000;   // Return arrow
			6'd33: f = 64'hC6EEFED6C6C6C600;   // M
			6'd34: f = 64'h666C7870786C6600;   // K
			6'd35: f = 64'h7E60607860606000;   // F
			default: f = 64'h0;
		endcase
		font = f[63 - row*8 -: 8];
	end
endfunction

wire [10:0] tx = lx - 11'd4;             // text area origin inside the margin
wire [10:0] ty = ly - 11'd4;
wire  [4:0] col = tx[7:3];
wire        row1 = ty >= 11'd12 && ty < 11'd20;      // the second row: bar, or the hint's line B
wire  [5:0] g = hint_on ? hint_glyph(row1, col) : {1'b0, glyph_of(col)};
wire  [7:0] frow = font(g, row1 ? ty[2:0] - 3'd4 : ty[2:0]);
wire        text_on = (ty < 11'd8 || (hint_on && line_a && row1)) && tx < {3'd0, chars, 3'd0} && frow[3'd7 - tx[2:0]];
// bar: 128 px (64 steps of 2) from x 4, rows 16..23
wire        bar_area = !hint_on && ly >= 11'd16 && ly < 11'd24 && lx >= 11'd4 && lx < 11'd132;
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

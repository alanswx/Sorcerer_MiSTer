// Headless Verilator simulator for the Exidy Sorcerer MiSTer core (the whole emu in Sorcerer.sv).
// clk_sys runs at the hardware rate (50.549 MHz); the core's own PLL stub divides it to clk12.
//
//   ./obj_dir/Vsim_top --do 'wait:>' --do 'shot:mon.png'
//   ./obj_dir/Vsim_top --pac basic.bin --do 'wait:READY' --do 'type:PRINT 2+2\n' --do 'wait: 4' --do 'text:out.txt'
//
// Actions (--do, run in order; each waits for the previous one):
//   wait:TEXT          wait until TEXT appears on the screen (screen RAM F080-F7FF)
//   gone:TEXT          wait until TEXT is no longer on the screen
//   frames:N           run N frames
//   type:TEXT          type TEXT on the keyboard (\n Return, \e Esc, \s Stop (Del), \b Backspace,
//                      \c Caps Lock); characters are typed as on the --kbd layout
//   shot:FILE.png      save the current frame
//   text:FILE          write the screen as text (64x30)
//   bin:FILE           OSD Load BIN/SNP (index 1)    tape:FILE OSD Tape (.tape or .wav, index 2)
//   pac:FILE           OSD Load PAC (index 3)      mon:FILE  OSD Load Monitor (index 5)
//   diskboot:FILE      OSD Load DiskBoot (index 4) disk:N:FILE mount FILE as drive N (0-3)
//   diskro:N:FILE      the same, write protected
//   snapchk:FILE.snp   load a snapshot and compare the registers and memory with the file at the restart
//   play:FILE.wav      play a WAV into UART_RXD (serial input) in real time; playend waits for its end
//   serial:BAUD        set a UART mode at BAUD (0 = none); the core's serial output prints as [ser] lines
//   sersend:TEXT       send TEXT on the serial input, 8N1 (\\n = CR)
//   goif:ADDR          if the monitor prompt is the last thing on the screen, type GO ADDR
//   tapeend            run until the deck has played and stopped; speed:normal|6x; rewind
//   reset              OSD Reset
//   pc                 print the CPU PC
//   peek:ADDR:LEN      hex dump main RAM (ADDR may be IY+d)
// The run fails (exit 2) when an action times out (--timeout frames per action, default 600).
#include "Vsim_top.h"
#include "verilated.h"
#include <zlib.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <string>
#include <vector>

static Vsim_top* top;
static uint64_t cycles = 0;
static const double CLK_HZ = 50549450.0;

// ---------------------------------------------------------------- files
static std::vector<uint8_t> read_file(const std::string& p) {
  std::vector<uint8_t> d; FILE* f = fopen(p.c_str(), "rb");
  if (!f) { fprintf(stderr, "cannot open %s\n", p.c_str()); exit(1); }
  fseek(f, 0, SEEK_END); d.resize(ftell(f)); fseek(f, 0, SEEK_SET);
  if (fread(d.data(), 1, d.size(), f) != d.size()) { fprintf(stderr, "short read %s\n", p.c_str()); exit(1); }
  fclose(f); return d;
}

// ---------------------------------------------------------------- PNG
static void put32(std::vector<uint8_t>& v, uint32_t x) {
  v.push_back(x >> 24); v.push_back(x >> 16); v.push_back(x >> 8); v.push_back(x);
}
static void chunk(FILE* f, const char* type, const std::vector<uint8_t>& data) {
  std::vector<uint8_t> b; put32(b, data.size());
  b.insert(b.end(), type, type + 4); b.insert(b.end(), data.begin(), data.end());
  uint32_t crc = crc32(0, b.data() + 4, b.size() - 4);
  put32(b, crc); fwrite(b.data(), 1, b.size(), f);
}
static bool write_png(const std::string& path, int w, int h, const std::vector<uint8_t>& g) {
  FILE* f = fopen(path.c_str(), "wb"); if (!f) return false;
  static const uint8_t sig[8] = {137, 80, 78, 71, 13, 10, 26, 10}; fwrite(sig, 1, 8, f);
  std::vector<uint8_t> ihdr; put32(ihdr, w); put32(ihdr, h);
  ihdr.push_back(8); ihdr.push_back(0); ihdr.push_back(0); ihdr.push_back(0); ihdr.push_back(0);
  chunk(f, "IHDR", ihdr);
  std::vector<uint8_t> raw; raw.reserve((w + 1) * h);
  for (int y = 0; y < h; y++) { raw.push_back(0); raw.insert(raw.end(), &g[y * w], &g[y * w] + w); }
  uLongf zl = compressBound(raw.size()); std::vector<uint8_t> z(zl);
  compress2(z.data(), &zl, raw.data(), raw.size(), 6); z.resize(zl);
  chunk(f, "IDAT", z); chunk(f, "IEND", {}); fclose(f); return true;
}

// ---------------------------------------------------------------- video (one pixel per clk12 while DE)
static const int FB_W = 640, FB_H = 320;
static std::vector<uint8_t> fb(FB_W * FB_H), last_fb(FB_W * FB_H);
static int vx = 0, vy = 0, frame = 0, last_w = 0, last_h = 0, cur_w = 0;
static bool prev_de = false, prev_vs = false;

static void video_pixel() {
  bool de = top->vga_de;
  if (de) {
    if (vx < FB_W && vy < FB_H) fb[vy * FB_W + vx] = top->vga_r;
    vx++;
  } else if (prev_de) {               // end of an active line
    if (vx > cur_w) cur_w = vx;
    vy++; vx = 0;
  }
  prev_de = de;
  if (top->vga_vs && !prev_vs) {      // new frame
    if (vy > 0) {
      last_w = std::min(cur_w, FB_W); last_h = std::min(vy, FB_H);
      last_fb = fb;
    }
    std::fill(fb.begin(), fb.end(), 0);
    vx = vy = cur_w = 0; frame++;
  }
  prev_vs = top->vga_vs;
}

static void save_shot(const std::string& p) {
  if (!last_w || !last_h) { fprintf(stderr, "no frame yet\n"); return; }
  std::vector<uint8_t> g(last_w * last_h);
  for (int y = 0; y < last_h; y++) memcpy(&g[y * last_w], &last_fb[y * FB_W], last_w);
  write_png(p, last_w, last_h, g);
  printf("[%6d] shot %s (%dx%d)\n", frame, p.c_str(), last_w, last_h);
}

// ---------------------------------------------------------------- audio (AUDIO_L at 48 kHz)
static FILE* wavf = nullptr; static uint32_t wav_n = 0; static double audio_acc = 0;
static void wav_hdr(FILE* f, uint32_t n) {
  auto w32 = [&](uint32_t x) { fwrite(&x, 4, 1, f); }; auto w16 = [&](uint16_t x) { fwrite(&x, 2, 1, f); };
  fwrite("RIFF", 1, 4, f); w32(36 + n * 2); fwrite("WAVEfmt ", 1, 8, f); w32(16); w16(1); w16(1);
  w32(48000); w32(96000); w16(2); w16(16); fwrite("data", 1, 4, f); w32(n * 2);
}

// ---------------------------------------------------------------- screen text
static std::string screen_text() {   // 30 lines of 64, F080-F7FF
  std::string s;
  for (int r = 0; r < 30; r++) {
    for (int c = 0; c < 64; c++) {
      top->vram_raddr = 0x080 + r * 64 + c; top->eval();
      uint8_t ch = top->vram_rdata;
      s += (ch >= 0x20 && ch < 0x7F) ? (char)ch : (ch >= 0x80 ? '#' : '.');
    }
    while (!s.empty() && s.back() == ' ') s.pop_back();
    s += '\n';
  }
  return s;
}

// ---------------------------------------------------------------- keyboard (PS/2 set 2, rtl/sorcerer.v matrix)
static void tick();
struct Key { uint8_t code; bool ext, press; int gap; };
static std::deque<Key> keyq;
static int key_wait = 0, ps2_toggle = 0;

static bool key_tap = false;        // --tap: each key let go at once, as the remote API does
static bool kbd_sorcerer = false;   // --kbd sorcerer: OSD Keyboard Sorcerer (positional); default PC
// the PC keystroke (PS/2 set 2) for a character, as someone at a US PC keyboard types it (OSD
// Keyboard PC), or with --kbd sorcerer the key in the Sorcerer's place (MAME's matrix)
static bool char_code(char c, uint8_t& code, bool& shift, bool& ext) {
  static const uint8_t lc[26] = {0x1C,0x32,0x21,0x23,0x24,0x2B,0x34,0x33,0x43,0x3B,0x42,0x4B,0x3A,
                                 0x31,0x44,0x4D,0x15,0x2D,0x1B,0x2C,0x3C,0x2A,0x1D,0x22,0x35,0x1A};
  static const uint8_t dc[10] = {0x45,0x16,0x1E,0x26,0x25,0x2E,0x36,0x3D,0x3E,0x46};
  shift = ext = false;
  if (c >= 'A' && c <= 'Z') { code = lc[c - 'A']; shift = true; return true; }
  if (c >= 'a' && c <= 'z') { code = lc[c - 'a']; return true; }
  if (c >= '0' && c <= '9') { code = dc[c - '0']; return true; }
  switch (c) {
    case ' ':  code = 0x29; return true;
    case '\n': code = 0x5A; return true;
    case ',':  code = 0x41; return true;  case '<': code = 0x41; shift = true; return true;
    case '.':  code = 0x49; return true;  case '>': code = 0x49; shift = true; return true;
    case '/':  code = 0x4A; return true;  case '?': code = 0x4A; shift = true; return true;
    case '[':  code = 0x54; return true;  case '{': code = 0x54; shift = true; return true;
    case ']':  code = 0x5B; return true;  case '}': code = 0x5B; shift = true; return true;
    case '\\': code = 0x5D; return true;  case '|': code = 0x5D; shift = true; return true;
  }
  if (!kbd_sorcerer) {   // US PC legends
    const char* sh = ")!@#$%^&*(";
    if (const char* p = strchr(sh, c)) { if (c) { code = dc[p - sh]; shift = true; return true; } }
    switch (c) {
      case ';':  code = 0x4C; return true;  case ':': code = 0x4C; shift = true; return true;
      case '\'': code = 0x52; return true;  case '"': code = 0x52; shift = true; return true;
      case '-':  code = 0x4E; return true;  case '_': code = 0x4E; shift = true; return true;
      case '=':  code = 0x55; return true;  case '+': code = 0x55; shift = true; return true;
      case '`':  code = 0x0E; return true;  case '~': code = 0x0E; shift = true; return true;
    }
    return false;
  }
  // Sorcerer shifted digits (MAME sorcerer.cpp): 1! 2" 3# 4$ 5% 6& 7' 8( 9)
  const char* sh = "!\"#$%&'()";
  if (const char* p = strchr(sh, c)) { if (c) { code = dc[p - sh + 1]; shift = true; return true; } }
  switch (c) {
    case ';':  code = 0x4C; return true;  case '+': code = 0x4C; shift = true; return true;
    case ':':  code = 0x0E; return true;  case '*': code = 0x0E; shift = true; return true;  // core: ` = :*
    case '@':  code = 0x52; return true;  case '`': code = 0x52; shift = true; return true;  // core: ' = @`
    case '-':  code = 0x4E; return true;  case '=': code = 0x4E; shift = true; return true;
    case '^':  code = 0x55; return true;  case '~': code = 0x55; shift = true; return true;
    case '_':  code = 0x66; shift = true; return true;   // Shift + Backspace
  }
  return false;
}

static const int KEY_HOLD = 3, KEY_GAP = 3;   // frames
static void queue_text(const std::string& t) {
  for (size_t i = 0; i < t.size(); i++) {
    char c = t[i];
    uint8_t code; bool shift, ext;
    if (c == '\\' && i + 1 < t.size()) {
      char e = t[++i];
      if (e == 'n') c = '\n';
      else if (e == 'e') { keyq.push_back({0x76, false, true, KEY_HOLD}); keyq.push_back({0x76, false, false, KEY_GAP}); continue; }
      else if (e == 'c') { keyq.push_back({0x58, false, true, KEY_HOLD}); keyq.push_back({0x58, false, false, KEY_GAP}); continue; }   // \c: Caps Lock (Shift Lock)
      else if (e == 'b') { keyq.push_back({0x66, false, true, KEY_HOLD}); keyq.push_back({0x66, false, false, KEY_GAP}); continue; }   // \b: Backspace
      else if (e == 'B') { keyq.push_back({0x66, false, true, 0}); keyq.push_back({0x66, false, false, KEY_GAP}); continue; }   // \B: Backspace tapped in no time (remote API)
      else if (e == 'h') { keyq.push_back({0x14, false, true, KEY_HOLD}); keyq.push_back({0x33, false, true, KEY_HOLD}); keyq.push_back({0x33, false, false, KEY_HOLD}); keyq.push_back({0x14, false, false, KEY_GAP}); continue; }   // \h: Ctrl+H
      else if (e == 's') { keyq.push_back({0x71, true, true, KEY_HOLD}); keyq.push_back({0x71, true, false, KEY_GAP}); continue; }
      else c = e;
    }
    if (!char_code(c, code, shift, ext)) { fprintf(stderr, "cannot type '%c'\n", c); continue; }
    if (shift) keyq.push_back({0x12, false, true, KEY_HOLD});   // as tools/mister_type.py: Shift, key, let go, Shift up
    keyq.push_back({code, ext, true, key_tap ? 0 : KEY_HOLD});
    keyq.push_back({code, ext, false, shift ? KEY_HOLD : 0});   // a person lets go of Shift after the key
    if (shift) keyq.push_back({0x12, false, false, 0});
    keyq.back().gap = (c == '\n') ? 20 : KEY_GAP;
  }
}
static void key_frame() {   // called once per frame
  if (key_wait > 0) { key_wait--; return; }
  while (!keyq.empty()) {
    Key k = keyq.front(); keyq.pop_front();
    ps2_toggle ^= 1;
    top->ps2_key = (ps2_toggle << 10) | (k.press << 9) | (k.ext << 8) | k.code;
    // ps2_key changes need a few clk12 cycles to be seen; the core samples a toggle
    for (int i = 0; i < 64; i++) tick();
    if (k.gap) { key_wait = k.gap; return; }
  }
}

// ---------------------------------------------------------------- HPS: ioctl downloads and SD blocks
struct Download { int index; std::vector<uint8_t> data; };
static std::deque<Download> dlq;
static size_t dl_pos = 0; static int dl_phase = 0; static bool dl_active = false;

static std::vector<uint8_t> disk[4];
static std::string disk_path[4];
static bool disk_dirty[4];
static int sd_state = 0, sd_drive = 0, sd_wait = 0; static uint32_t sd_count = 0, sd_total = 0, sd_lba = 0;
static int mount_pulse = 0; static uint8_t mount_mask = 0;
static bool sd_log = false;

static void hps_cycle() {   // once per clk_sys, before the rising edge
  top->ioctl_wr = 0;
  if (!dl_active && !dlq.empty()) {
    dl_active = true; dl_pos = 0; dl_phase = 0;
    top->ioctl_index = dlq.front().index; top->ioctl_download = 1;
  } else if (dl_active) {
    Download& d = dlq.front();
    if (dl_phase == 0 && !top->ioctl_wait) {
      if (dl_pos < d.data.size()) {
        top->ioctl_addr = dl_pos; top->ioctl_dout = d.data[dl_pos]; top->ioctl_wr = 1; dl_pos++; dl_phase = 7;
      } else {
        top->ioctl_download = 0; dl_active = false; dlq.pop_front();
        printf("[%6d] download done\n", frame);
      }
    } else if (dl_phase > 0) dl_phase--;
  }

  if (mount_pulse) { top->img_mounted = mount_mask; if (--mount_pulse == 0) { top->img_mounted = 0; mount_mask = 0; } }

  top->sd_buff_wr = 0;
  switch (sd_state) {
    case 0:
      for (int d = 0; d < 4; d++) {
        if ((top->sd_rd >> d) & 1 || (top->sd_wr >> d) & 1) {
          sd_drive = d; sd_lba = top->sd_lba; sd_total = (top->sd_blk_cnt + 1) * 512; sd_count = 0;
          sd_state = ((top->sd_rd >> d) & 1) ? 1 : 3; sd_wait = 200;
          if (sd_log) printf("[%6d] sd %s drive %d lba %u blocks %u\n", frame, sd_state == 1 ? "rd" : "wr", d, sd_lba, sd_total / 512);
          break;
        }
      }
      break;
    case 1:   // read: ack, then stream bytes
      if (sd_wait) { sd_wait--; break; }
      top->sd_ack = 1 << sd_drive; sd_state = 2; sd_wait = 2; break;
    case 2:
      if (sd_wait) { sd_wait--; break; }
      if (sd_count < sd_total) {
        uint64_t off = (uint64_t)sd_lba * 512 + sd_count;
        top->sd_buff_addr = sd_count; top->sd_buff_dout = off < disk[sd_drive].size() ? disk[sd_drive][off] : 0;
        top->sd_buff_wr = 1; sd_count++; sd_wait = 1;
      } else { top->sd_ack = 0; sd_state = 0; }
      break;
    case 3:   // write: ack, present address, read sd_buff_din one cycle later
      if (sd_wait) { sd_wait--; break; }
      top->sd_ack = 1 << sd_drive; top->sd_buff_addr = 0; sd_state = 4; sd_wait = 2; break;
    case 4:
      if (sd_wait) { sd_wait--; break; }
      {
        uint64_t off = (uint64_t)sd_lba * 512 + sd_count;
        if (off >= disk[sd_drive].size()) disk[sd_drive].resize(off + 1, 0);
        disk[sd_drive][off] = top->sd_buff_din; disk_dirty[sd_drive] = true;
        sd_count++;
        if (sd_count < sd_total) { top->sd_buff_addr = sd_count; sd_wait = 1; }
        else { top->sd_ack = 0; sd_state = 0; }
      }
      break;
  }
}

// ---------------------------------------------------------------- serial port (MiSTer UART)
// serial:BAUD sets a UART mode (as the MiSTer menu) at BAUD; sersend:TEXT sends TEXT to the core's
// UART_RXD 8N1 (\\n = CR); what the core sends on UART_TXD is decoded 8N1 and printed as [ser] lines.
static double ser_baud = 0; static std::string ser_q; static double ser_t0 = -1;
static int ser_rx_state = -1; static double ser_rx_t = 0; static int ser_rx_byte = 0; static std::string ser_line;
static void ser_tick() {
  if (ser_baud == 0) return;
  double t = cycles / CLK_HZ, bit = 1.0 / ser_baud;
  // send: 10 bits per byte (start, 8 data LSB first, stop)
  if (!ser_q.empty()) {
    if (ser_t0 < 0) ser_t0 = t;
    int b = (int)((t - ser_t0) / bit);
    if (b >= 10) { ser_q.erase(0, 1); ser_t0 = ser_q.empty() ? -1 : ser_t0 + 10 * bit; top->uart_rxd = 1; }
    else top->uart_rxd = b == 0 ? 0 : b == 9 ? 1 : (((uint8_t)ser_q[0] >> (b - 1)) & 1);
  }
  // receive
  int txd = top->uart_txd;
  if (ser_rx_state < 0) { if (!txd) { ser_rx_state = 0; ser_rx_t = t + 1.5 * bit; ser_rx_byte = 0; } }
  else if (t >= ser_rx_t) {
    if (ser_rx_state < 8) { ser_rx_byte |= txd << ser_rx_state; ser_rx_state++; ser_rx_t += bit; }
    else {
      char c = ser_rx_byte & 0x7F;
      if (c == '\r' || c == '\n') { if (!ser_line.empty()) printf("[%6d] [ser] %s\n", frame, ser_line.c_str()); ser_line.clear(); }
      else ser_line += (c >= 32 && c < 127) ? c : '.';
      if (!txd) printf("[%6d] [ser] framing error\n", frame);
      ser_rx_state = -1;
    }
  }
}

// ---------------------------------------------------------------- real-time tape on the cassette input
// play:FILE.wav drives UART_RXD (now the serial input: it reaches the UART only with a UART mode and RS-232 selected) with the
// comparator level of the WAV in real time: DC removed, 5% hysteresis (tools/sorc_tape.py).
static std::vector<uint8_t> play_lvl; static double play_rate = 0, play_pos = 0; static bool playing = false; static uint64_t play_start = 0;
static void play_load(const std::string& p) {
  auto d = read_file(p);
  if (d.size() < 44 || memcmp(d.data(), "RIFF", 4)) { fprintf(stderr, "%s: not a WAV\n", p.c_str()); exit(1); }
  size_t i = 12; int ch = 1, bits = 8; uint32_t rate = 44100; const uint8_t* data = nullptr; size_t len = 0;
  while (i + 8 <= d.size()) {
    uint32_t sz = d[i+4] | d[i+5] << 8 | d[i+6] << 16 | (uint32_t)d[i+7] << 24;
    if (!memcmp(&d[i], "fmt ", 4)) { ch = d[i+10] | d[i+11] << 8; rate = d[i+12] | d[i+13] << 8 | d[i+14] << 16 | (uint32_t)d[i+15] << 24; bits = d[i+22]; }
    if (!memcmp(&d[i], "data", 4)) { data = &d[i+8]; len = std::min<size_t>(sz, d.size() - i - 8); break; }
    i += 8 + sz + (sz & 1);
  }
  int bps = bits / 8 * ch; size_t n = len / bps; std::vector<int> v(n);
  for (size_t k = 0; k < n; k++) v[k] = bits == 8 ? (data[k * bps] - 128) * 256 : (int16_t)(data[k * bps] | data[k * bps + 1] << 8);
  double mean = 0; for (int x : v) mean += x; mean /= n ? n : 1;
  double peak = 1; for (int x : v) peak = std::max(peak, std::abs(x - mean));
  double h = peak * 0.05; int lv = 1; play_lvl.resize(n);
  for (size_t k = 0; k < n; k++) { double x = v[k] - mean; if (lv && x < -h) lv = 0; else if (!lv && x > h) lv = 1; play_lvl[k] = lv; }
  play_rate = rate; play_pos = 0; playing = true; play_start = cycles;
  printf("[%6d] play %s: %zu samples at %u Hz (%.1f s)\n", frame, p.c_str(), n, rate, n / (double)rate);
}

static long trace_m1 = 0; static int m1_prev = 1; static bool trace_m1_all = false;   // --trace-m1 N: the first N opcode fetches once turbo is on (--trace-m1-all: from reset)
static void m1_trace() {
  int m1 = top->cpu_m1_n || top->cpu_rd_n;
  if (!m1 && m1_prev && (top->turbo || trace_m1_all) && trace_m1 > 0) {
    printf("M1 %04X\n", top->cpu_addr); trace_m1--;
  }
  m1_prev = m1;
}
static bool trace_io = false; static int io_prev = 0;
static void io_trace() {   // one line per I/O cycle (IORQ low with RD or WR, not interrupt acknowledge)
  int cur = !top->cpu_iorq_n && top->cpu_m1_n && (!top->cpu_rd_n || !top->cpu_wr_n);
  if (cur && !io_prev) {}
  if (!cur && io_prev) {}
  static int done = 0;
  if (cur && !done && top->cpu_cen) {
    if (!top->cpu_wr_n) { printf("[%6d %.6f] OUT %02X,%02X pc=%04X\n", frame, (cycles - play_start) / CLK_HZ, top->cpu_addr & 0xFF, top->cpu_dout, top->cpu_pc); done = 1; }
    else if (!top->cpu_rd_n) { static int last_port = -1, last_val = -1, rep = 0;
      int port = top->cpu_addr & 0xFF, val = top->cpu_din;
      if (false) rep++; else { if (rep) printf("         (x%d)\n", rep); rep = 0;
        printf("[%6d %.6f] IN  %02X -> %02X pc=%04X\n", frame, (cycles - play_start) / CLK_HZ, port, val, top->cpu_pc); }
      last_port = port; last_val = val; done = 1; }
  }
  if (!cur) done = 0;
  io_prev = cur;
}

static FILE* cass_log = nullptr; static int cass_prev = -1;
// DDR3: 64-bit words, reads answered after a few cycles
static std::vector<uint64_t> ddr(1 << 22);   // 32 MB
static int ddr_rd_wait = 0; static uint32_t ddr_rd_addr = 0;
static bool ddr_rough = getenv("DDR_ROUGH") != nullptr;   // random BUSY and longer, varying read latency
static void ddr_cycle() {
  top->ddram_dout_ready = 0;
  if (ddr_rd_wait && --ddr_rd_wait == 0) { top->ddram_dout = ddr[ddr_rd_addr & (ddr.size() - 1)]; top->ddram_dout_ready = 1; }
  if (ddr_rough) { top->ddram_busy = (rand() % 100) < 40; if (top->ddram_busy) return; }
  if (top->ddram_we) {
    uint64_t& w = ddr[top->ddram_addr & (ddr.size() - 1)];
    for (int b = 0; b < 8; b++) if ((top->ddram_be >> b) & 1) w = (w & ~(0xFFull << (8 * b))) | (top->ddram_din & (0xFFull << (8 * b)));
  }
  if (top->ddram_rd) { ddr_rd_addr = top->ddram_addr; ddr_rd_wait = ddr_rough ? 20 + rand() % 60 : 12; }
}

static void tick() {
  ddr_cycle();
  static int full_prev = 0;
  static uint32_t fpos_prev = 0;
  if (cass_log && top->uart_full && !full_prev)
    fprintf(cass_log, "%.6f RX %02X fe=%d pos %u motor %d\n", cycles / CLK_HZ, top->uart_data, top->uart_fe, top->file_pos, top->motor);
  if (cass_log && !top->uart_full && full_prev)
    fprintf(cass_log, "%.6f READ\n", cycles / CLK_HZ);
  if (cass_log && top->file_pos != fpos_prev) {
    if (top->uart_full) fprintf(cass_log, "%.6f SENT pos %u while full (overrun?)\n", cycles / CLK_HZ, top->file_pos);
    fpos_prev = top->file_pos;
  }
  full_prev = top->uart_full;
  if (cass_log && playing) {
    int c = top->cass_bit;
    if (c != cass_prev) { fprintf(cass_log, "%.6f %d\n", (cycles - play_start) / CLK_HZ, c); cass_prev = c; }
  }
  ser_tick();
  if (playing) {
    size_t k = (size_t)play_pos;
    if (k < play_lvl.size()) top->uart_rxd = play_lvl[k]; else { playing = false; top->uart_rxd = 1; printf("[%6d] play end\n", frame); }
    play_pos += play_rate / CLK_HZ;
  }
  hps_cycle();
  bool c12 = top->clk12;
  top->clk_sys = 0; top->eval();
  top->clk_sys = 1; top->eval();
  cycles++;
  if (!c12 && top->clk12) {
    if (trace_io) io_trace();
    if (trace_m1) m1_trace();
    video_pixel();
    if (wavf) {
      audio_acc += 48000.0;
      if (audio_acc >= CLK_HZ / 4) { audio_acc -= CLK_HZ / 4; int16_t s = (int16_t)(top->audio_l - 0x8000); fwrite(&s, 2, 1, wavf); wav_n++; }
    }
  }
}

static int turbo_frames = 0;
static void run_frame() {
  int f = frame;
  if (top->turbo) turbo_frames++;
  key_frame();
  uint64_t guard = cycles + 4000000;
  while (frame == f && cycles < guard) tick();
}

// ---------------------------------------------------------------- main
static void usage() {
  printf("Vsim_top [options] [--do ACTION]...\n"
         "  --boot1 FILE       boot1.rom (the DreamDisk monitor), sent before boot.rom as Main does\n"
         "  --romdir DIR       exmo1-1.dat exmo1-2.dat exchr-1.dat bruce.dat (default roms)\n"
         "  --monitor FILE     4 KB monitor instead of exmo1-1 + exmo1-2\n"
         "  --fdc none|mp|dd   none (default), Micropolis, DreamDisk\n"
         "  --mem 56|48|32     memory map (default 56)\n"
         "  --ntsc             60 Hz timing\n"
         "  --kbd pc|sorcerer  OSD Keyboard (default pc); type: actions type as on that layout\n"
         "  --tap              type: keys are let go at once, as the MiSTer remote API sends them\n"
         "  --timeout N        frames per action before failing (default 600)\n"
         "  --audio FILE.wav   capture audio\n"
         "  --sd-log           log SD block requests\n"
         "  --trace-io         log I/O port writes\n"
         "  --trace-m1 N       log the first N opcode fetches while turbo is on (--trace-m1-all N: from reset)\n"
         "  --quiet\n"
         "  --do ACTION        see the top of sim_main.cpp\n");
}

int main(int argc, char** argv) {
  Verilated::commandArgs(argc, argv);
  setvbuf(stdout, nullptr, _IOLBF, 0);
  std::string romdir = "roms", monitor, audio, boot1;
  std::vector<std::string> actions;
  int fdc = 0, mem = 0, timeout = 600; bool ntsc = false, quiet = false;
  for (int i = 1; i < argc; i++) {
    std::string a = argv[i];
    auto next = [&]() -> std::string { if (i + 1 >= argc) { usage(); exit(1); } return argv[++i]; };
    if (a == "--help" || a == "-h") { usage(); return 0; }
    else if (a == "--romdir") romdir = next();
    else if (a == "--monitor") monitor = next();
    else if (a == "--boot1") boot1 = next();
    else if (a == "--fdc") { std::string s = next(); fdc = s == "mp" ? 1 : s == "dd" ? 2 : 0; }
    else if (a == "--mem") { std::string s = next(); mem = s == "48" ? 1 : s == "32" ? 2 : 0; }
    else if (a == "--ntsc") ntsc = true;
    else if (a == "--tap") key_tap = true;
    else if (a == "--kbd") kbd_sorcerer = next() == "sorcerer";
    else if (a == "--timeout") timeout = atoi(next().c_str());
    else if (a == "--audio") audio = next();
    else if (a == "--sd-log") sd_log = true;
    else if (a == "--trace-io") trace_io = true;
    else if ((a == "--trace-m1" || a == "--trace-m1-all") && i + 1 < argc) { trace_m1_all = a == "--trace-m1-all"; trace_m1 = atol(argv[++i]); }
    else if (a == "--quiet") quiet = true;
    else if (a == "--do") actions.push_back(next());
    else { fprintf(stderr, "unknown option %s\n", a.c_str()); usage(); return 1; }
  }

  top = new Vsim_top;
  top->status = (ntsc ? 1u << 2 : 0) | (fdc << 5) | (mem << 7) | (kbd_sorcerer ? 1u << 18 : 0);
  top->ps2_key = 0; top->uart_rxd = 1; top->uart_mode = 0;
  if (!audio.empty()) { wavf = fopen(audio.c_str(), "wb"); wav_hdr(wavf, 0); }

  // boot ROM as the MRA builds it: monitor (4 KB) + exchr-1 (1 KB) + bruce PROM (32 bytes), index 0
  std::vector<uint8_t> boot;
  if (!monitor.empty()) boot = read_file(monitor);
  else { boot = read_file(romdir + "/exmo1-1.dat"); auto b = read_file(romdir + "/exmo1-2.dat"); boot.insert(boot.end(), b.begin(), b.end()); }
  boot.resize(4096, 0xFF);
  auto chr = read_file(romdir + "/exchr-1.dat"); boot.insert(boot.end(), chr.begin(), chr.end());
  auto prom = read_file(romdir + "/bruce.dat"); boot.insert(boot.end(), prom.begin(), prom.end());
  // as Main: boot1.rom (index 1 << 6) before the legacy boot.rom
  if (!boot1.empty()) dlq.push_back({1 << 6, read_file(boot1)});
  dlq.push_back({0, boot});

  top->reset = 1;
  for (int i = 0; i < 64; i++) tick();
  top->reset = 0;

  int rc = 0;
  for (size_t ai = 0; ai < actions.size() && rc == 0; ai++) {
    std::string act = actions[ai], arg;
    size_t colon = act.find(':');
    if (colon != std::string::npos) { arg = act.substr(colon + 1); act = act.substr(0, colon); }
    if (!quiet) printf("[%6d] %s %s\n", frame, act.c_str(), arg.c_str());
    int start = frame;
    if (act == "wait" || act == "gone") {
      bool want = act == "wait";
      for (size_t k; (k = arg.find("\\n")) != std::string::npos; ) arg.replace(k, 2, "\n");
      for (;;) {
        bool on = screen_text().find(arg) != std::string::npos;
        if (on == want && keyq.empty()) break;
        if (frame - start > timeout) { printf("TIMEOUT %s:%s\n%s", act.c_str(), arg.c_str(), screen_text().c_str()); rc = 2; break; }
        run_frame();
      }
    } else if (act == "frames") {
      int n = atoi(arg.c_str()); while (frame - start < n) run_frame();
    } else if (act == "type") {
      queue_text(arg);
      while (!keyq.empty() || key_wait) run_frame();
    } else if (act == "serial") { ser_baud = atof(arg.c_str()); top->uart_mode = ser_baud > 0 ? 1 : 0; }
    else if (act == "sersend") {
      for (size_t k; (k = arg.find("\\n")) != std::string::npos; ) arg.replace(k, 2, "\r");
      ser_q += arg; while (!ser_q.empty()) run_frame();
      for (int i = 0; i < 6; i++) run_frame();
      if (!ser_line.empty()) { printf("[%6d] [ser] %s\n", frame, ser_line.c_str()); ser_line.clear(); }
    } else if (act == "shot") save_shot(arg);
    else if (act == "text") {
      FILE* f = fopen(arg.c_str(), "w"); std::string s = screen_text(); fwrite(s.data(), 1, s.size(), f); fclose(f);
    } else if (act == "screen") printf("%s", screen_text().c_str());
    else if (act == "bin" || act == "tape" || act == "pac" || act == "mon" || act == "diskboot") {
      int idx = act == "bin" ? 1 : act == "tape" ? 2 : act == "pac" ? 3 : act == "diskboot" ? 4 : 5;
      // as Main: ioctl_index[15:6] = which of the F row's extensions the file has
      // (F2 "TA*WAV": .tape 0, .wav 1; F3 "ROMBIN": .rom 0, .bin 1)
      std::string ext = arg.size() > 4 ? arg.substr(arg.size() - 4) : "";
      for (auto& ch : ext) ch = tolower(ch);
      if ((idx == 2 && ext == ".wav") || (idx == 3 && ext == ".bin") || (idx == 1 && ext == ".snp")) idx |= 1 << 6;
      dlq.push_back({idx, read_file(arg)});
      while (!dlq.empty()) run_frame();
    } else if (act == "play") {
      play_load(arg);
    } else if (act == "casslog") {
      cass_log = fopen(arg.c_str(), "w");
    } else if (act == "trace") {
      trace_io = arg != "off";
    } else if (act == "playend") {
      while (playing) run_frame();
    } else if (act == "tapeend") {      // the deck has stopped after playing (motor off, or end of tape)
      bool seen = false; int idle = 0;
      while (frame - start < timeout) {
        run_frame();
        if (top->tape_moving) { seen = true; idle = 0; } else if (seen && ++idle > 25) break;
      }
      if (frame - start >= timeout) { printf("TIMEOUT tapeend\n%s", screen_text().c_str()); rc = 2; break; }
      printf("[%6d] tape stopped\n", frame);
    } else if (act == "goif") {         // at the monitor prompt after a load: GO ADDR
      std::string t = screen_text();
      size_t p = t.rfind(">_");
      if (p != std::string::npos && t.find_first_not_of(" \n", p + 2) == std::string::npos) {
        queue_text("GO " + arg + "\n"); while (!keyq.empty() || key_wait) run_frame();
      }
    } else if (act == "tapestat") {
      printf("tape size %u wav %d valid %d deck %d motor %d moving %d turbo %d file_pos %u wav_pos %u\n", top->tape_size, top->is_wav, top->wav_valid,
             top->deck_play, top->motor, top->tape_moving, top->turbo, top->file_pos, top->wav_pos);
    } else if (act == "speed") {        // tape speed: 6x (default) or normal
      if (arg == "normal") top->status |= 1u << 9; else top->status &= ~(1u << 9);
    } else if (act == "rewind") {
      top->status |= 1u << 10; for (int i = 0; i < 100; i++) tick(); top->status &= ~(1u << 10);
    } else if (act == "disk" || act == "diskro") {
      while (mount_mask) tick();      // img_readonly goes with this mount only
      top->img_readonly = act == "diskro";
      int n = atoi(arg.c_str()); std::string p = arg.substr(arg.find(':') + 1);
      disk[n] = read_file(p); disk_path[n] = p;
      top->img_size = disk[n].size(); mount_mask |= 1 << n; mount_pulse = 4;
    } else if (act == "snapchk") {
      auto f = read_file(arg); const uint8_t* h = f.data(); const uint8_t* m = h + 28;
      dlq.push_back({1 | 1 << 6, f});
      while (top->snap_on) tick();                 // an earlier snapshot is let go first
      uint64_t lim = cycles + 60000000;
      while (!top->snap_on && cycles < lim) tick();
      for (int i = 0; i < 5; i++) tick();          // the registers go in on the next clk12
      int bad = top->snap_on ? 0 : 1;
      // A F A' F' I R SP PC BC DE HL IX BC' DE' HL' IY, low byte first
      static const uint8_t at[26] = {22, 21, 8, 7, 0, 20, 23, 24, 26, 27, 13, 14, 11, 12, 9, 10, 17, 18, 5, 6, 3, 4, 1, 2, 15, 16};
      for (int i = 0; i < 26; i++) {
        uint8_t v = top->cpu_regs[i / 4] >> (8 * (i % 4));
        if (v != h[at[i]]) { printf("snapchk: register byte %d is %02X, file %02X\n", i, v, h[at[i]]); bad++; }
      }
      int iff = (top->cpu_regs[6] >> 16) & 15, want = (h[25] & 3) | ((h[19] & 3) ? 4 : 0) | ((h[19] & 4) ? 8 : 0);
      if (iff != want) { printf("snapchk: IFF/IM %X, file %X\n", iff, want); bad++; }
      int n[4] = {0, 0, 0, 0};
      for (unsigned a = 0; a < 0x10000; a++) {
        top->ram_raddr = a; top->vram_raddr = a & 0x7FF; top->eval();
        if (a < 0xE000 && top->ram_rdata != m[a]) n[0]++;
        if (a >= 0xC000 && a < 0xF000 && top->srom_rdata != m[a]) n[1]++;
        if (a >= 0xF000 && a < 0xF800 && top->vram_rdata != m[a]) n[2]++;
        if (a >= 0xFC00 && top->pcg_rdata != m[a]) n[3]++;
      }
      printf("[%6d] snapchk: PC %04X, %d register errors, bytes wrong: RAM %d ROMs %d screen %d characters %d\n", frame,
             (top->cpu_regs[2] & 0xFFFF), bad, n[0], n[1], n[2], n[3]);
      if (bad || n[0] || n[1] || n[2] || n[3]) rc = 3;
    } else if (act == "reset") {
      top->status |= 1; for (int i = 0; i < 1000; i++) tick(); top->status &= ~1u;
    } else if (act == "pc") printf("PC=%04X\n", top->cpu_pc);
    else if (act == "peek") {
      // ADDR:LEN in hex; ADDR may be IY+d (the CPU's IY plus d)
      unsigned a = arg.rfind("IY+", 0) == 0 ? (top->cpu_iy + strtoul(arg.c_str() + 3, nullptr, 16)) & 0xFFFF
                                            : strtoul(arg.c_str(), nullptr, 16);
      unsigned n = strtoul(arg.substr(arg.find(':') + 1).c_str(), nullptr, 16);
      for (unsigned i = 0; i < n; i++) {
        if (i % 16 == 0) printf("%s%04X:", i ? "\n" : "", a + i);
        top->ram_raddr = a + i; top->eval(); printf(" %02X", top->ram_rdata);
      }
      printf("\n");
    } else { fprintf(stderr, "unknown action %s\n", act.c_str()); rc = 1; }
  }

  if (wavf) { fseek(wavf, 0, SEEK_SET); wav_hdr(wavf, wav_n); fclose(wavf); }
  printf("frames %d, %.2f s emulated\n", frame, cycles / CLK_HZ);
  printf("tape: turbo frames %d\n", turbo_frames);
  top->final(); delete top;
  // written disks go back to their image files, as Main writes them to the SD card
  for (int d = 0; d < 4; d++) if (disk_dirty[d] && !disk_path[d].empty()) {
    FILE* f = fopen(disk_path[d].c_str(), "r+b");
    if (f) { fwrite(disk[d].data(), 1, disk[d].size(), f); fclose(f); printf("disk %d written back to %s\n", d, disk_path[d].c_str()); }
  }
  return rc;
}

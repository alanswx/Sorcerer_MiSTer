# Hardware tests

## 2026-12-02, MiSTer 126 (DE10-Nano, 10.0.2.126)

Core: `releases/Sorcerer_20261202.rbf` (md5 a30ed8653715fcff29478df72fb4be91), branch
`integrate`, Quartus 17.0.2 seed 3: timing met (setup +0.586 ns, hold +0.229 ns), 25% of the
logic. Main_MiSTer on the box: build of 2026-10-20.

Driven over ssh with `tools/hw126.py`: an MGL loads the core and the media, typing goes through
a uinput keyboard on the MiSTer (`tools/mister_type.py`) and screenshots are Main's
`screenshot` command (the core's picture, no OSD). `games/Sorcerer/boot.rom` = exmo1-1 +
exmo1-2 + exchr-1 + bruce (the MAME `sorcerer` set), 5152 bytes.
Screenshots: `hwtest_20261202/`.

| # | test | result |
|---|---|---|
| 1 | Core boots to the monitor | OK: `EXIDY STANDARD MONITOR VERSION 1.0`, RAM top DFFF (`boot.png`) |
| 2 | Tape: Chomp `.tape` (JSorcerer byte stream), `LO`, Tape speed 3x | OK: FOUND, loads, `GO 100` runs the game. Overlay `TAPE ▶ 0:38/ 1:59 x3` with the progress bar (`chomp_mid/end/run.png`) |
| 3 | Tape: Galaxians 1200 baud WAV, `LO`, 3x, through the core's data separator | OK: FOUND GALAX, loads, game runs (`galx_mid/run.png`). First try failed: see Bugs 1 |
| 4 | Tape speed Normal: Chomp | OK: overlay `0:30/ 1:59` after 30 s with no `x3`; the load ends at about 2:00 (`chomp_1x_mid/end.png`) |
| 5 | Load PAC: Standard BASIC 1.0 `.ROM` | OK: `48360 BYTES FREE`, `PRINT 2+2` = 4, a `FOR` loop runs (`basic.png`) |
| 6 | BASIC tape: PAC + Hunt the Wumpus WAV, `CLOAD`, `RUN` | OK: FOUND WUMPU, loads, asks `Do you wish instructions ?` (`wump_run.png`) |
| 7 | Micropolis CP/M: FDC Micropolis, DiskBoot ROM remembered (FC4), Disk A = JSorcerer `disk1.dsk`, `GO BC00` | OK: `A>`, `DIR` lists the disk, `TYPE PATTERN.BAS` (`cpm1/2.png`). First try failed: see Bugs 2 |
| 8 | Release bitstream (seed 3) smoke test: Chomp at 3x, `GO 100` | OK (`rel_chomp.png`) |

Not checked on hardware yet: the OSD by eye (layout, Changes pending, greyed disk rows),
Tape audio (needs ears), Rewind tape, Unload PAC, Tape overlay Off, line-in (ADC) tape, HDMI
vs analog output, NTSC, DreamDisk (no images, see README).

### Bugs found and fixed

1. **WAV tapes never started** (`cb8a77f`). Main puts which of the F row's extensions the file
   has in `ioctl_index[15:6]`, so a `.wav` on `F2,TA*WAV` arrives as index 66 and the core
   ignored it (a `.tape` is extension 0 and worked). `Load PAC` had the same problem with
   `.BIN`. The core now compares `ioctl_index[5:0]`; the simulator sends the extension number
   as Main does and reproduces the failure on the old RTL.
2. **Remembered DiskBoot not loaded at start** (`91312e7`). The row was `P5D3FC4`; Main strips
   H/D masks before the page prefix, so it never saw an `FC4` row. Now `D3P5FC4`.
3. **91% of the FPGA, HDMI timing failed** (`e1a96dd`, `cdb489a`). PaulSpek's 2 KB disk sector
   buffer had two write ports and asynchronous reads, so Quartus built it from logic (~24k
   ALMs). It is now an `altsyncram` true dual-port RAM (`rtl/disk_buf_ram.sv`): 25% of the
   logic.

### Known gaps

- Micropolis disks are read-only: the controller code handles only the command register, so
  CP/M `SAVE` reports `RDAFTWR ERR` (also before this work).

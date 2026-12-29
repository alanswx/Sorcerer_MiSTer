# Hardware tests

## 2026-12-29 (8), .SNP snapshots, MiSTer 14

Core: `releases/Sorcerer_20261229.rbf` (md5 6dadf4594900c4d2d65ddcb708198fe7; it replaces the build
of (7), which had the same date), seed 2: timing met (setup +0.685 ns on the HDMI clock, hold
+0.200 ns), 30% of the logic, 34% of the block RAM. Changes since (7): `Load BIN/SNP`
(`rtl/sorc_snap.sv`). Screenshots `hwtest_20261229/snp_*`.

| # | test | result |
|---|---|---|
| 1 | Snapshots killopede, galx, astro, chomp | OK: the games run on from where they were saved |
| 2 | backgamm (another monitor version), maze, snake and starw (BASIC), then a key | OK: they answer the keyboard |
| 3 | astro loaded six more times | OK, 6 of 6 |
| 4 | killopede with the BASIC PAC in; the PAC loaded after a snapshot | OK: the game runs; BASIC starts, `PRINT 2+2` (`snp_over_pac/then_pac.png`) |
| 5 | A snapshot cut to 40000 bytes | OK: the machine resets to the monitor (`snp_short.png`) |
| 6 | Chomp as `.BIN` and as `.tape` (`LO`, `GO 0100`) | OK (`snp_bin/tape.png`) |
| 7 | Micropolis `GO BC00`, `DIR`; DreamDisk boot, `DIR` | OK (`snp_mp/dd.png`) |

From an MGL a snapshot is up 5 to 9 s after the core is asked for, up to 12 s with a PAC before it.

Simulator (`snapchk:FILE.snp`): 21 snapshots, every register and all the memory the same as in the
file when the CPU starts. All of them run on but JSorcerer's `first.snp`, a debug dump taken while
the CPU ran through empty memory. Also: a file too short or too long, 32K (refused, memory
untouched), 48K, a snapshot over a snapshot, a reset after one.

Not checked on hardware: the two new messages (the OSD is not in Main's screenshots; the simulator
shows the requests), and picking the file in the OSD by hand (the tests used MGL files).

## 2026-12-29 (7), Micropolis writes, MiSTer 14

Core: `releases/Sorcerer_20261229.rbf` (md5 301637e74c38d0cb36c8ee3cee8ca43a), seed 1: timing met
(setup +0.358 ns on the HDMI clock, hold +0.253 ns), 30% of the logic. Changes since (6): Micropolis
sector write (command 80h), write protect (BE01 bit 4), a head position per drive, read-only flag
per drive, drives C and D select as empty (they were A and B). Scratch copies of the JSorcerer and
fruit-bat disks; the images were copied back from the SD card and checked on the Mac (sync, track,
sector, checksum of all 1232 sectors, and which sectors changed). Screenshots `hwtest_20261229/mpw_*`.

| # | test | result |
|---|---|---|
| 1 | `FORMAT` drive B, a disk whose track 11 was never formatted | OK: 77 tracks of E5, 0 bad sectors (20 before), disk A unchanged (`mpw_format2.png`) |
| 2 | `PIP B:=MBASIC.COM[V]` (24 KB) | OK: 95 data sectors, the same as the source (`mpw_dirb.png`) |
| 3 | `SAVE 2 B:P.COM`, `SAVE 2 Q.COM`, `SAVE 1 B:R.COM`, then reload the core | OK: files on the right disks, only the expected sectors changed (`mpw_ab*.png`) |
| 4 | Drive B's image read-only on the SD card (`chmod a-w`), A writable | OK: `B DRV: ERR CODE=B` and B unchanged; the next `SAVE` to A works (`mpw_wp.png`) |
| 5 | DreamDisk: `SAVE 4 ZTEST.COM` on a copy | OK (`mpw_dd.png`) |
| 6 | Chomp `.tape`, `LO`, `GO 0100` | OK (`mpw_tape.png`) |

Simulator: the same, plus a write to C with a disk in A (A unchanged; CP/M waits for the missing
drive until a reset) and an OSD reset after a write (nothing written).

## 2026-12-29 (6), release 20261211, MiSTer 14

Core: `releases/Sorcerer_20261211.rbf` (md5 663d7889042a79de4873c03ba93c1d0a). Driven with
`MISTER=mister14 tools/hw126.py`. Changes since (5): `boot1.rom` as the DreamDisk monitor, RS-232
on the MiSTer UART, disk hints, `TYPE GO <load address>`. Screenshots `hwtest_20261229/`.

| # | test | result |
|---|---|---|
| 1 | Chomp `.tape`: `LO` as the hint says, then `GO 0100` | OK: loads at x6, hint `TYPE GO 0100 ↵`, game runs, hint gone (`chomp_hint/mid/go_hint/go_run.png`) |
| 2 | Chomp with `LOG` instead of the hinted `LO` | Game runs, but `TYPE GO 0100 ↵` was on screen over it (`chomp_run.png`) |
| 3 | BASIC PAC: `PRINT 2+2`, `PRINT "_~^&()=+:*"` | OK (`pac1/pac2.png`) |
| 4 | PAC + Wumpus WAV, `CLOAD`, `RUN` | OK when typed 16 s after the MGL starts (`w3_*.png`); see below |
| 5 | Galaxians WAV, `LOG` | OK: game runs (`galx_*.png`) |
| 6 | Micropolis: DiskBoot ROM, disk1.dsk, `GO BC00`, `DIR` | OK (`mp_dir.png`); `MOUNT DISK A` hint shown before the MGL had mounted the disk (`mp_hint.png`) |
| 7 | DreamDisk, monitor from `boot1.rom`, copy of the master disk | OK: boots by itself; `SAVE 4 ZTEST.COM` is there after a core reload (`dd_*.png`) |
| 8 | TV Mode NTSC + Keyboard Sorcerer, BASIC `PRINT "^=+"` typed by position | OK (`ntsc_sorckbd.png`); the NTSC signal itself was not looked at |

Test 4 failed twice when typing began 8 s after the MGL: once nothing typed arrived, even 20 s
later, and once only `PRINT ` of `PRINT 2+2` did (`w2_*.png`). Probably Main was still sending the
2.5 MB WAV and the test's virtual keyboard was removed before Main read its key releases. That
cause is not proven.

Not covered: RS-232, and everything that needs eyes, ears or a real keyboard (see `TODO.md`).

## 2026-12-03 (5), tape hint, remembered Monitor ROM, OSD rows, MiSTer 192

Core: `releases/Sorcerer_20261203.rbf` (md5 e0714d2c3482e152f3039f0670fbf952), seed 2: timing
met (setup +0.481 ns on the HDMI clock), 29% of the logic. Changes since (4): next-step hint in
the tape overlay, "Tape ready" / "Tape format not supported" message, Monitor ROM as a
remembered row on the Advanced page, disk rows hidden (space kept) when the FDC does not use
them. MiSTer 192 (10.0.2.192, Main of 2026-11-19; 126 was busy with another session), same
`boot.rom` and media as (1)-(4). Screenshots `hwtest_20261203/`.

| # | test | result |
|---|---|---|
| 1 | Chomp `.tape` mounted | OK: `TYPE LOG ↵` (`h_chomp_hint.png`); `LOG` loads and starts the game (`h_chomp_run.png`) |
| 2 | 3-D Noughts and Crosses `.tape` (BASIC), no PAC | OK: `LOAD THE BASIC PAC` / `THEN TYPE CLOAD ↵` (`h_xo_nopac.png`) |
| 3 | Same with the BASIC PAC | OK: `TYPE CLOAD ↵`, then `TYPE RUN ↵` once loaded, Return clears it, game runs (`h_xo_cload/run/game.png`) |
| 4 | PAC + Wumpus WAV | OK: no hint before it plays (a WAV is read as it plays), `TYPE RUN ↵` after `CLOAD`, game runs (`h_w_*.png`) |
| 5 | Monitor ROM remembered: `config/Sorcerer.f5` = the SCUAMON64 3.4 path, FDC DreamDisk, core loaded fresh with only the master disk | OK: boots into the DreamDisk master disk by itself (`dd_remembered.png`); with `.f5` deleted the standard monitor is back (`ovl_off.png`) |
| 6 | Tape overlay Off, Chomp mounted | OK: no hint (`ovl_off.png`) |
| 7 | Machine > Rewind tape after a full `LO` of Chomp | OK: `TYPE LOG ↵` again, `LOG` loads and runs it again (`rw2_*.png`) |
| 8 | Machine > Unload PAC from BASIC | OK: back to the standard monitor (`pac_in/out.png`) |

Rewind in the middle of a load (`rw_mid/after.png`): the monitor reports `TAPE CRC ERROR`, as a
real deck rewound under it would; the tape has moved on by then, so no hint until a rewind with
the deck stopped (the simulator shows `TYPE LOG ↵` after that).

Not checked on hardware: the "Tape ready" message and the hidden disk rows (the OSD is not in
Main's screenshots; the simulator shows the message request).

## 2026-12-02 (4), DreamDisk, MiSTer 126

Core: the release of (3). FDC DreamDisk (CFG byte 0 = 40h), Load ROM = SCUAMON64 3.4
(`scuamon64_v34_dreamdisk.rom`, CRC 7ff21d97 = MAME `scua34.1e`), disks from the Microbee
Technology archive (md5s match the archive's). Screenshots `hwtest_20261202/dd_*`.

| # | test | result |
|---|---|---|
| 1 | Boot `sorcerer_dreamdisk_master.dsk` | OK: boots by itself into ZCPR, START.SUB lists 70 files (`dd1.png`) |
| 2 | Write: `SAVE 4 ZTEST.COM` on a copy, then reload the core | OK: `ZTEST.COM` there after the reload, 71 files (`dd_w1/w2.png`); the image on the SD card changed in sector data only, track headers intact |
| 3 | `sorcerer_dreamdisk_games_01.dsk`: `CHOMP` | OK (`dd_chomp.png`) |
| 4 | `sorcerer_dreamdisk_adventure_games_01.dsk`: `MURDER` | OK (`dd_murder.png`) |
| 5 | `sorcerer_dreamdisk_music.dsk`: `JUKE`, load ODE from disk, play | OK: Piano Player animates (`dd_juke.png`); in the simulator the music goes out of port FF (the DAC) and the audio has signal. Not listened to |

Drive B-D: the distribution BIOS maps every drive letter to drive 0 until CONFIG.COM is run (the
same in MAME; see the README), so drives 1-3 were not tested on hardware. The simulator showed
`OUT 48,9E` (drive 0) for `B:`. `sorcerer_util3` boots in the simulator; the Digitrio disk does
not (a different controller, not emulated).

Simulator bug fixed: two `disk:` actions in a row lost the first mount (`mount_mask` was
overwritten), so drive A looked empty when B was mounted too.

## 2026-12-02 (3), keyboard: PC and Sorcerer layouts, MiSTer 126

Core: `releases/Sorcerer_20261202.rbf` (md5 4b8be748eb6ebada7eb377b9d4edf9f8), build sorc_20261202_2110: timing met
(setup +0.060 ns on the HDMI clock, hold +0.246 ns), 29% of the logic. Changes since (2): OSD
Input page (Keyboard PC/Sorcerer, Swap Alt/Win keys), Backspace = Shift + `_ RUB`, Caps Lock
LED, MAME F-key aliases, key strobe fix, 41 ms minimum key hold. Screenshots
`hwtest_20261202/kb_*`.

| # | test | result |
|---|---|---|
| 1 | Keyboard PC, BASIC: `A=5:B=2+3*A:PRINT "A=";A;"B=";B,(A-B)/2` | OK: `A= 5 B= 17 -6` |
| 2 | Every remapped symbol: `PRINT "_~^&()=+:*"` | OK, with Shift Lock on and off (`kb_pc_caps.png`, `kb_pc_taps.png`) |
| 3 | Backspace from the virtual keyboard and from the remote API (4 times) | OK: `PRINT 1X`, Backspace, `0` prints 10 |
| 4 | Remote API taps of `-` `=` `;` `1` `0` | OK (`kb_pc_taps.png`) |

`@` in BASIC cancels the line (Microsoft BASIC's line editor; the same in Sorcerer mode and MAME),
so it cannot be typed inside a BASIC line.

Not checked: the Caps Lock LED (the test keyboard is virtual: needs a real keyboard), Swap
Alt/Win, Keyboard Sorcerer on hardware (simulator only).

Bugs found and fixed:
- the key strobe toggled and the keyboard took it as a level, so every other key event waited
  for the next one; it is one pulse per event now;
- a forced Shift that came with its key could miss the monitor's scan: it now leads the key by
  10 ms and stays 10 ms after it;
- the remote API presses and lets go of a key almost together and the monitor missed it (even
  an unshifted `1`, one time in two): every key is held at least 41 ms.

## 2026-12-02 (2), 6x turbo and the video standard, MiSTer 126

Core: `releases/Sorcerer_20261202.rbf` (md5 539d8d9a85195225ba7b2ab61acdcbe0), seed 3: timing
met (setup +0.282 ns, hold +0.248 ns), 28% of the logic. Changes since (1): tape turbo 6x
(CPU 12.6 MHz while the tape plays), `video_mixer` + `video_freak` (Scale, Scandoubler Fx,
gamma, Original aspect from the pixel clock). Screenshots `hwtest_20261202/6x_*`.

| # | test | result |
|---|---|---|
| 1 | Galaxians WAV, `LO` at 6x | OK: 0:41 of tape after 6 s, game runs (`6x_galx_run.png`). The build before the snow fix showed snow over the whole screen while loading (`6x_galx_mid_snow.png`) |
| 2 | Chomp `.tape` at 6x | OK: `0:53/ 1:59 x6` after 8 s, clean screen, game runs (`6x_chomp_mid/run.png`) |
| 3 | BASIC PAC + Wumpus WAV, `CLOAD` at 6x, `RUN` | OK, 3 times (`6x_wump*.png`). Once the `FOUND` line showed go address `0800` while the summary line had the right `0000`: one header byte misread from the WAV and shown before the monitor checks it; the load completed, and two repeats were clean |
| 4 | Micropolis CP/M (normal speed) | OK: `DIR` (`6x_cpm.png`) |

Not checked yet (needs someone at the screen): Scale and Scandoubler Fx on HDMI, the Original
aspect at 1080p, a VGA monitor with `forced_scandoubler=1`, a 15 kHz CRT. Main's screenshot
shows the core's own 512 x 240 picture, so it cannot check these.

Bugs found and fixed for 6x (in the simulator; see the commit message of 555ddf9):
- the CPU's video RAM write strobe came one clock late from the registered decode PROM;
- CPU reads of video RAM, character ROM and RAM went through the video address mux and read the
  video fetch's byte (the monitor's pointer at F000);
- read snow over the whole screen while loading (hardware): in turbo only CPU writes take the
  video address now.

## 2026-12-02 (1), MiSTer 126 (DE10-Nano, 10.0.2.126)

Core: build sorc_20261202_1608 seed 3 (md5 a30ed8653715fcff29478df72fb4be91; the release file
was replaced by (2) the same day), branch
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

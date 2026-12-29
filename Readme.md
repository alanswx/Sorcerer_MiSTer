# Exidy Sorcerer core for MiSTer

The Exidy Sorcerer (1978): Z80 at 2.1 MHz, 64x30 text screen with a programmable character set,
ROM PACs, cassette and RS-232 at 300 or 1200 baud, and optional Micropolis or DreamDisk disk
controllers.

## Credits

- **gyurco**: the original Exidy Sorcerer core for MiST, which this is ported from.
- **JasonA (JasonA-dev)**: the MiSTer port.
- **PaulSpek**: the DreamDisk and Micropolis disk controllers, DiskBoot, memory sizes, PAC and
  MAME BIN loading, audio and video fixes, and the line-in tape input.
- **MAME** (Robbbert and the MAME team): the reference for the hardware, the keyboard matrix and
  the tape format.
- The `.TAPE` image format comes from the JSorcerer emulator.

## Getting started

Put the monitor and character ROMs in `games/Sorcerer/boot.rom`: from the MAME `sorcerer` set,
`exmo1-1` + `exmo1-2` (monitor, 4 KB), `exchr-1` (characters, 1 KB) and `bruce` (32 bytes),
joined in that order (5152 bytes), e.g.
`cat exmo1-1.dat exmo1-2.dat exchr-1.dat bruce.dat > boot.rom`. The core starts in the monitor
(`>` prompt).

Optional, for DreamDisk: `games/Sorcerer/boot1.rom`, the SCUAMON64 3.4 monitor (see DreamDisk).

## OSD

```
Tape                   .TAPE or .WAV
Load PAC               ROM PAC image (.ROM, .BIN), resets
Load BIN/SNP           MAME quickload (.BIN) or a snapshot (.SNP)
Disk A ... Disk D      disk images (hidden when the FDC doesn't have that drive)
Memory                 56K, 48K, 32K
Machine >              FDC (None, Micropolis, DreamDisk), Tape speed (6x, Normal),
                       Unload PAC, Rewind tape
Video >                TV Mode (PAL, NTSC), Aspect ratio, Scale, Scandoubler Fx,
                       Tape overlay (On, Off)
Input >                Keyboard (PC, Sorcerer), Swap Alt/Win keys (No, Yes)
Audio >                Tape audio (Off, On)
Advanced >             Monitor ROM (another monitor, remembered), DiskBoot ROM (Micropolis
                       boot ROM, remembered)
Changes pending        shown while FDC or Memory differ from the running machine
Apply and reset
```

FDC and Memory take effect at **Apply and reset**; everything else acts at once.

## Tape

Pick the tape in `Tape`, then load as on the real machine: `LO` in the monitor (machine code),
`CLOAD` in BASIC. The cassette motor relays start and stop the tape, which carries on from where
it stopped; `Rewind tape` or a new tape starts it over.

- **WAV** recordings play into the cassette input and go through the Sorcerer's own data
  separator and UART, so they load as they would from a cassette deck, at 300 or 1200 baud
  (`SET T=1` in the monitor selects 300 baud).
- **.TAPE** files (the byte stream, as in the Year-Based Collection and JSorcerer) are sent to the
  UART at the baud rate the monitor has set, after 4 s of idle tone like a real recording has.
- **Tape speed 6x** (the default) runs the CPU (12.6 MHz), its UART clock and the tape six times
  as fast while the tape plays, and drops back to normal speed when the motor stops. A typical
  game (1-2 minutes of tape) loads in 10-20 s; the longest tapes (7 minutes) in about 75 s.
- **Tape overlay** shows the tape position, its length (in real tape time) and `x6` in the
  bottom-left corner while the tape plays. While the tape is stopped it shows what to type
  next, read from the tape's own header (the first file on it):

  | the tape | at its start | after it has loaded |
  |---|---|---|
  | BASIC (loads at 01D5, file type C2, or starts at C858 in the BASIC PAC) | `TYPE CLOAD ↵` | `TYPE RUN ↵`, until Return |
  | a start address in the header | `TYPE LOG ↵` (loads it and starts it) | nothing |
  | no start address | `TYPE LO ↵` | `TYPE GO <load address> ↵`, until Return |

  A BASIC tape with no PAC plugged in adds `LOAD THE BASIC PAC` above it. A `.TAPE` file is
  read as it loads into the core, so its hint is there at once; a WAV is read as it plays, so
  it only gets the after-loading hints. The `GO` hint is left out for loads that are not a
  program to start: 0001 (boot sectors), 01B7 (BASIC images) and BC00 and up (boot and PAC
  images). In the simulator these commands load every good tape in the test corpus
  (`tools/sweep.py --hint`), and `GO <load address>` starts Chomp (`chomp.tape`), DStar, Armored
  Patrol, Air Traffic Control and Level II BASIC. `Tape overlay` Off hides the hint too.
- Mounting a tape says **Tape ready (rewound)** in the OSD, or **Tape format not supported**
  for a `.TAPE` file with no tape header in it or a WAV the player can't read.
- A real cassette player can be connected to the line-in (ADC) of the I/O board; the core uses it
  whenever it hears a signal and no WAV is playing.

`tools/sorc_tape.py` converts between WAV, `.TAPE` and MAME `.BIN`, and reports what is on a tape.

## Snapshots

`Load BIN/SNP` also takes `.SNP` files, the snapshots JSorcerer saves and MAME reads (65564 bytes:
the CPU registers and the 64 KB of memory). The program carries on where it was saved, as soon as
the file is in; the keyboard, tape and disks are the machine's own.

A snapshot holds the ROMs too, and runs on them: its ROM PAC (BASIC, for a BASIC program) and its
monitor, which can be another version than yours. **Apply and reset** goes back to your machine,
with your PAC and monitor. Snapshots need Memory 56K or 48K. A file that is not a snapshot gives
`Not a Sorcerer snapshot` and resets the machine. Snapshots can't be saved yet.

## Video

The Sorcerer draws 64 x 30 characters of 8 x 8 pixels: 512 x 240 at 12.64 MHz.

- **Aspect ratio Original** is the picture's real shape on a TV, worked out from the pixel clock:
  the 512 pixels take 40.5 us of the line, so the text area is almost square on a 60 Hz (NTSC)
  set (1.04:1) and wider on a 50 Hz (PAL) set, where its 240 lines fill less of the screen
  (1.24:1). It follows TV Mode.
- **Scale**: Normal (the default) fills the screen height; V-Integer gives even lines (4x at
  1080p).
- **Scandoubler Fx**: HQ2x and CRT scanlines. On HDMI leave it at None for the largest integer
  picture: the scaler then sees 480 lines instead of 240. A VGA monitor that needs 31 kHz gets the
  scandoubler from MiSTer.ini `forced_scandoubler=1`.
- **TV Mode** switches at the next frame; software timed for one runs at the other's speed.

## Disks

### Micropolis CP/M

1. Machine > FDC: `Micropolis`, Apply and reset.
2. Advanced > `DiskBoot ROM`: `DiskBoot.dat` (remembered, so this is needed once).
3. `Disk A`: a Micropolis image (77 tracks x 16 sectors x 270 bytes, 332640 bytes).
4. In the monitor: `GO BC00`.

The controller is at `BE00-BE03`; DiskBoot maps over `BC00-BFFF`. Disks are read and **write**:
each sector goes back to the image on the SD card as soon as it is written. An image file that is
read-only on the SD card is a write-protected disk (CP/M shows `ERR CODE=B`). `FORMAT` writes a
whole disk, so keep a copy of images you care about. The controller has drives A and B only.

Backspace deletes in this CP/M (1.42), but CP/M 1.4 shows a deleted character again instead of
erasing it, as on the real machine: `DIX`, Backspace, `R` shows `DIXXR` and runs `DIR`. Ctrl+R
retypes the line as CP/M has it; Ctrl+U starts the line again.

### DreamDisk

1. Machine > FDC: `DreamDisk` (WD2793-compatible ports `44h-47h`, the DreamDisk latch at
   `48h-4Bh`; 1024-byte sectors, read and write).
2. The SCUAMON64 3.4 monitor, `scua34.1e` from the MAME `sorcerera` set (4 KB, CRC 7ff21d97),
   as `games/Sorcerer/boot1.rom`. Main loads it when the core starts, and the core runs it instead
   of the standard monitor whenever the FDC is DreamDisk; with the FDC None or Micropolis the
   standard monitor runs. (Advanced > `Monitor ROM` also works: it replaces the monitor in every
   FDC mode and is remembered; clear the row with Backspace in the file browser and reload the
   core to go back.)
3. Disk A: a DreamDisk `.dsk` (CPCEMU format, 80 tracks, 2 sides, 5 x 1024-byte sectors, 800 KB),
   such as the Microbee Technology archive's `sorcerer_dreamdisk_master.dsk`. The monitor boots it
   by itself into Dreamdisk 48k ZCPR 1.6.

Writes go back to the image on the SD card. The BIOS on the distribution disks maps every drive
letter to drive 0 until `CONFIG.COM` assigns logical drives B-D to physical drives 1-3 (and is
saved to the disk), as on the real machine and in MAME. The Digitrio controller (MAME
`sorcererb`, `sorcerer_digitrio_master_80t.dsk`) is not emulated.

### Disk hints

Until a disk system has read its first sector after a reset (or Return is pressed, or a tape
is mounted: the user is doing something else), the box at the bottom of the screen
says what it still needs (`Tape overlay` Off hides it; a tape's hint comes first):

| FDC | missing | hint |
|---|---|---|
| Micropolis | DiskBoot ROM | `LOAD DISKBOOT ROM` / `THEN TYPE GO BC00` |
| Micropolis | a disk in A | `MOUNT DISK A` / `THEN TYPE GO BC00` |
| Micropolis | nothing | `TYPE GO BC00` |
| DreamDisk | SCUAMON (`boot1.rom` or Monitor ROM) | `LOAD MONITOR ROM` |
| DreamDisk | a disk in A | `MOUNT DISK A` (SCUAMON boots it as soon as it is mounted) |

## Serial port

The Sorcerer's RS-232 port is connected to the MiSTer UART. The Sorcerer has one UART for the
cassette and RS-232: software switches it to RS-232 with port FE bit 7, at 1200 or 300 baud
(bit 6), as the real machine. Set the MiSTer menu's **UART mode** (Modem for the internet through
MiSTer's soft modem, Console for a Linux login) at the speed the Sorcerer software uses: 1200 or
300. With no UART mode the port is idle.

Tested on hardware with **MEX** (MEX 1.12 for the Exidy Sorcerer, on the DreamDisk master disk)
at 300 baud: UART mode Modem at 300, `MEX`, `T` for terminal mode, then `AT` gives the soft
modem's `OK` and `ATDT host:port` dials a telnet BBS. Ctrl-[ then `?` lists MEX's terminal
commands. Also on that disk: `YAM` (file transfer) and `CONFIG.COM` option 6, the serial
driver's default speed (300 or 1200).

**Do not run `STERM80`** from the master disk: under this 64-column system it calls the monitor
through a vector the DreamDisk BIOS does not set, runs off into the BIOS's system-image writer and
overwrites tracks 0-5 (ZCPR and the BIOS) with whatever is in memory, so the disk no longer boots.
It does this every time, in the simulator too; it looks like the version for an 80-column video
board. Keep a copy of the master disk.

## Keyboard

Input > **Keyboard** picks how the PC keyboard maps to the Sorcerer's. It acts at once.

- **PC** (the default): every key types what is printed on it (US layout). The Sorcerer pairs
  its symbols differently (Shift 2 is `"`, `:` and `@` have keys of their own, `=` is Shift `-`),
  so for those keys the core presses the Sorcerer key that has the symbol and holds the
  Sorcerer's Shift on or off while the key is down.
- **Sorcerer**: each PC key is the Sorcerer key in the same place, as in MAME, with the
  Sorcerer's own pairs: for programs that read the keyboard by position or need Shift combinations
  exactly as on the real machine.

| PC key | Sorcerer mode |
|---|---|
| `` ` `` | `:` `*` |
| `'` | `@` `` ` `` |
| `=` | `^` `~` |
| `-` / Shift `-` | `-` / `=` |
| `;` / Shift `;` | `;` / `+` |
| Shift 1-9 | `!` `"` `#` `$` `%` `&` `'` `(` `)` |
| Shift Backspace | `_` |

In both modes:

| PC key | Sorcerer |
|---|---|
| Backspace | delete the last character: Shift + `_ RUB` with the standard monitor, Ctrl+H with the DreamDisk monitor or a Monitor ROM (SCUAMON's CP/M deletes with ^H) |
| Caps Lock | Shift Lock (letters only; the Caps Lock LED shows it) |
| Left Alt / Right Alt | Graphic / Repeat (Swap Alt/Win keys puts them on the Win keys) |
| Home, Tab, Esc, Delete, Page Up | Clear, Skip, Sel, Stop, Line Feed |
| F1, F2, F4, F5, F6 | Graphic, Sel, Repeat, Clear, Line Feed (as in MAME) |
| Arrow keys | keypad 8, 4, 6, 2 (as in MAME) |
| Num Lock | keypad `=` |

## Development

- `verilator/`: a simulator of the whole core (`make roms && make`), scripted with `--do`
  actions: type, wait for text, load tapes/PACs/disks, screenshots. See `sim_main.cpp`.
- `tools/sweep.py`: loads a corpus of tapes in the simulator and makes a contact sheet.
- `tools/hw126.py`: drives the core on a MiSTer over ssh for hardware tests; `HWTEST.md` has
  the results.

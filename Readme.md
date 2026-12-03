# Exidy Sorcerer core for MiSTer

The Exidy Sorcerer (1978): Z80 at 2.1 MHz, 64x30 text screen with a programmable character set,
ROM PACs, cassette at 300 or 1200 baud, and optional Micropolis or DreamDisk disk controllers.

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

## OSD

```
Tape                   .TAPE or .WAV
Load PAC               ROM PAC image (.ROM, .BIN), resets
Load BIN               MAME quickload (.BIN)
Disk A ... Disk D      disk images (greyed when the FDC doesn't have that drive)
Load ROM               another monitor for this session (4 KB), resets
Memory                 56K, 48K, 32K
Machine >              FDC (None, Micropolis, DreamDisk), Tape speed (3x, Normal),
                       Unload PAC, Rewind tape
Video >                TV Mode (PAL, NTSC), Aspect ratio, Tape overlay (On, Off)
Audio >                Tape audio (Off, On)
Advanced >             DiskBoot ROM (Micropolis boot ROM, remembered)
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
- **Tape speed 3x** (the default) runs the CPU, its UART clock and the tape three times as fast
  while the tape plays, and drops back to normal speed when the motor stops.
- **Tape overlay** shows the tape position, its length (in real tape time) and `x3` in the
  bottom-left corner while the tape plays.
- A real cassette player can be connected to the line-in (ADC) of the I/O board; the core uses it
  whenever it hears a signal and no WAV is playing.

`tools/sorc_tape.py` converts between WAV, `.TAPE` and MAME `.BIN`, and reports what is on a tape.

## Disks

### Micropolis CP/M

1. Machine > FDC: `Micropolis`, Apply and reset.
2. Advanced > `DiskBoot ROM`: `DiskBoot.dat` (remembered, so this is needed once).
3. `Disk A`: a Micropolis image (77 tracks x 16 sectors x 270 bytes, 332640 bytes).
4. In the monitor: `GO BC00`.

The controller is at `BE00-BE03`; DiskBoot maps over `BC00-BFFF`. Micropolis disks are
**read-only** for now: CP/M reports `RDAFTWR ERR` on a write.

### DreamDisk

Machine > FDC: `DreamDisk`. WD2793-compatible ports at `44h-47h`, the DreamDisk latch at
`48h-4Bh`; 1024-byte sectors, read and write. DreamDisk needs its own monitor ROM (MAME
`sorcerera`) and disk images from the Microbee Technology archive; it has not been tested with
them in this version.

## Keyboard

The PC keyboard maps to the Sorcerer keys by position. Differences from the PC legends:

| PC key | Sorcerer |
|---|---|
| `` ` `` | `:` `*` |
| `'` | `@` `` ` `` |
| `=` | `^` `~` |
| `-` / Shift `-` | `-` / `=` |
| `;` / Shift `;` | `;` / `+` |
| Shift 1-9 | `!` `"` `#` `$` `%` `&` `'` `(` `)` |
| Backspace | `_` (rub out) |
| Caps Lock | Shift Lock |
| Left Alt / Right Alt | Graphic / Repeat |
| Home, Tab, Esc, Delete | Clear, Skip, Sel, Stop |
| Arrow keys | keypad 8, 4, 6, 2 (as in MAME) |
| Num Lock | keypad `=` |

## Development

- `verilator/`: a simulator of the whole core (`make roms && make`), scripted with `--do`
  actions: type, wait for text, load tapes/PACs/disks, screenshots. See `sim_main.cpp`.
- `tools/sweep.py`: loads a corpus of tapes in the simulator and makes a contact sheet.
- `tools/hw126.py`: drives the core on a MiSTer over ssh for hardware tests; `HWTEST.md` has
  the results.

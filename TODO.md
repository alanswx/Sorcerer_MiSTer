# TODO

State: `releases/Sorcerer_20261229.rbf`, branch `integrate`, on https://github.com/alanswx/Sorcerer_MiSTer
(public fork of JasonA-dev/Sorcerer_MiSTer). Hardware results are in `HWTEST.md`.

## Release
- [x] Push to alanswx (2026-12-29)
- [ ] Agree the route with JasonA: PR to his repo, or a MiSTer-devel repo
- [ ] Tell PaulSpek what became of his draft PRs (#2, #4, #7-#11 are in or ported; #6 replaced by
      the WAV deck; #1 is README text, out of date)
- [ ] New tester pack: the last one (2026-12-04) is four releases behind

## Features
- [x] Micropolis writes: command 80h, write protect, a head position per drive (HWTEST (7))
- [ ] Micropolis drives C and D (the BIOS and FORMAT know four; the core has A and B), optional
- [x] `.SNP` snapshots: load (HWTEST (8))
- [ ] Save snapshots: MiSTer save states (`.ss` slots in DDR, hotkeys) with a converter to `.SNP`,
      or overwrite a mounted `.SNP` file. The CPU has to stop between two instructions first
- [ ] Digitrio disk controller (MAME `sorcererb`), optional

## Hardware checks: need someone at the machine
- [ ] HDMI at 1080p: Scale, Scandoubler Fx, Original aspect
- [ ] VGA monitor with `forced_scandoubler=1`; 15 kHz CRT
- [ ] PaulSpek's two forum reports (PR #1): unstable HDMI characters after reset; dim or vertically
      shifted picture on a 15 kHz CRT
- [ ] NTSC on a real display (the core runs in NTSC, see HWTEST (6), but the output was not seen)
- [ ] OSD by eye: Tape ready message, hidden disk rows, Changes pending
- [ ] Tape audio and the DAC (port FF) by ear
- [ ] Line-in (ADC) tape
- [ ] Real keyboard: Caps Lock LED, Swap Alt/Win keys

## Hardware checks: can be scripted
- [ ] DreamDisk drives B-D (run `CONFIG.COM` on a copy first: the BIOS maps every letter to drive 0)
- [ ] Keys pressed while Main sends a large file (WAV) to the core are lost, and typing can stay dead
      afterwards (HWTEST (6)). Seen with the virtual test keyboard only; find out whether a real
      keyboard can do it, and whether a lost key release leaves a key held down in the core

## Checked on 2026-12-29 (MiSTer 14, build 20261211)
- [x] Boot, `.TAPE` and WAV at 6x, BASIC PAC, `TYPE GO <address>` hint
- [x] Micropolis CP/M boot and `DIR`
- [x] DreamDisk boot with `boot1.rom`; a saved file survives a core reload
- [x] Keyboard PC and Keyboard Sorcerer

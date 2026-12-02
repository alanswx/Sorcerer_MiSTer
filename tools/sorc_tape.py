#!/usr/bin/env python3
"""Exidy Sorcerer cassette tool: decode WAVs the way the core's hardware does, parse the
monitor's tape format, and convert between .wav, .tape (the UART byte stream, JSorcerer)
and MAME .bin quickload files.

  sorc_tape.py info   FILE...           decode and report (header, blocks, CRCs)
  sorc_tape.py tape   IN.wav OUT.tape   WAV -> UART byte stream
  sorc_tape.py wav    IN.tape OUT.wav [--baud 300|1200]   byte stream -> WAV (44.1 kHz)
  sorc_tape.py bin    IN OUT.bin        first file on a tape -> MAME z80bin quickload

The WAV decoder models rtl/sorcerer.v, not an idealised demodulator:
  comparator  sign of the DC-free sample with a small hysteresis
  separator   the retriggered one-shot `decoder`: an edge opens a 10-tick window
              (38400 Hz at 300 baud, 19200 Hz at 1200 baud, both CPU clock / 55 [/2]);
              a second edge inside it makes the bit a 1; the bit is latched when it closes
  UART        AY-3-1015 receiver at 16x the bit rate: start bit confirmed at 8 ticks,
              data sampled every 16, 8 bits LSB first, stop bit checked
The tape format (Software Internals Manual): leader of 00, 01, 16-byte header + CRC,
leader, 01?, then 256-byte blocks each followed by a CRC; crc = ~(byte - crc).
"""
import struct, sys, wave, bisect

CPU_HZ = 12638000 / 6
TICK = {300: CPU_HZ / 55, 1200: CPU_HZ / 110}      # separator clock
UART_HZ = {300: CPU_HZ / 55 / 8, 1200: CPU_HZ / 55 / 2}  # 16x bit rate: 4800 / 19200


def read_wav(path):
    w = wave.open(path, 'rb')
    ch, sw, rate, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
    raw = w.readframes(n)
    if sw == 1:
        s = [b - 128 for b in raw[::ch]]
    elif sw == 2:
        s = list(struct.unpack('<%dh' % (len(raw) // 2), raw))[::ch]
    else:
        raise SystemExit('unsupported sample width %d' % sw)
    return rate, s


def edges(rate, s):
    """comparator: edge times in seconds"""
    if not s:
        return []
    mean = sum(s) / len(s)
    peak = max(abs(x - mean) for x in s) or 1
    hyst = peak * 0.05
    out, level = [], 1 if s[0] - mean >= 0 else 0
    for i, x in enumerate(s):
        x -= mean
        if level and x < -hyst:
            level = 0; out.append(i / rate)
        elif not level and x > hyst:
            level = 1; out.append(i / rate)
    return out


def guess_baud(e):
    d = sorted(b - a for a, b in zip(e, e[1:]))
    if not d:
        return 300
    med = d[len(d) // 2]
    # 300 baud: half periods 208/417 us; 1200 baud: 417/833 us
    short = sum(1 for x in d if x < 300e-6)
    return 300 if short > len(d) * 0.25 else 1200


def separator(e, baud):
    """the core's decoder: returns (times, levels) of decoder[2]"""
    tick = 1.0 / TICK[baud]
    times, levels = [0.0], [1]
    open_until = -1.0
    second = 0
    i = 0
    for t in e:
        tq = (int(t / tick) + 1) * tick            # edges are seen on the next tick
        if tq < open_until:
            second = 1
        else:
            if open_until > 0:
                times.append(open_until); levels.append(second)
            open_until = tq + 10 * tick
            second = 0
    if open_until > 0:
        times.append(open_until); levels.append(second)
    times.append(times[-1] + 1.0); levels.append(1)    # idle mark
    return times, levels


def uart(times, levels, baud):
    """AY-3-1015 receiver at 16x: returns list of (time, byte, framing_ok)"""
    clk = 1.0 / UART_HZ[baud]
    def level(t):
        return levels[bisect.bisect_right(times, t) - 1]
    out = []
    # walk through falling edges of the line
    t = times[0]
    end = times[-1]
    k = 1
    while True:
        # find next transition to 0 at or after t
        while k < len(times) and (times[k] < t or levels[k] != 0):
            k += 1
        if k >= len(times):
            break
        t0 = (int(times[k] / clk) + 1) * clk
        if level(t0 + 7 * clk) != 0:               # start bit must still be low at mid-bit
            t = t0 + clk; continue
        mid = t0 + 7 * clk
        b = 0
        for bit in range(8):
            mid += 16 * clk
            b |= level(mid) << bit
        mid += 16 * clk
        ok = level(mid) == 1
        out.append((t0, b, ok))
        t = mid                                     # next start bit can begin after the stop sample
    return out


def decode_wav(path, baud=None):
    rate, s = read_wav(path)
    e = edges(rate, s)
    if baud is None:
        baud = guess_baud(e)
    times, levels = separator(e, baud)
    by = uart(times, levels, baud)
    return baud, by, len(s) / rate


def crc_of(data):
    c = 0
    for b in data:
        c = (~((b - c) & 0xFF)) & 0xFF
    return c


def parse(stream):
    """find files on a byte stream; returns list of dicts"""
    files = []
    i = 0
    n = len(stream)
    while i < n:
        # leader: at least 20 zeros then 01
        z = 0
        while i < n and stream[i] == 0:
            z += 1; i += 1
        if i >= n:
            break
        if z < 20 or stream[i] != 0x01:
            i += 1; continue
        i += 1
        hdr = stream[i:i + 16]
        if len(hdr) < 16 or i + 16 >= n:
            break
        hcrc = stream[i + 16]
        f = {'name': bytes(hdr[0:5]).decode('latin-1').rstrip(),
             'id': hdr[5], 'type': hdr[6],
             'len': hdr[7] | hdr[8] << 8, 'load': hdr[9] | hdr[10] << 8, 'go': hdr[11] | hdr[12] << 8,
             'hdr_ok': crc_of(hdr) == hcrc, 'blocks': 0, 'bad': 0, 'data': bytearray(), 'complete': False}
        i += 17
        # data blocks follow after a second leader
        while i < n and stream[i] == 0:
            i += 1
        if i < n and stream[i] == 0x01:
            i += 1
        left = f['len']
        while left > 0 and i < n:
            blk = stream[i:i + min(256, left)]
            if len(blk) < min(256, left) or i + len(blk) >= n:
                break
            c = stream[i + len(blk)]
            f['blocks'] += 1
            if crc_of(blk) != c:
                f['bad'] += 1
            f['data'] += blk
            i += len(blk) + 1
            left -= len(blk)
        f['complete'] = left == 0
        files.append(f)
    return files


def score(st):
    fs = parse(st)
    return sum(f['blocks'] - f['bad'] + (2 if f['hdr_ok'] else 0) for f in fs)


def load_stream(path, baud=None):
    if path.lower().endswith('.wav'):
        best = None
        for b in ([baud] if baud else [1200, 300]):    # the user picks the rate on a real machine
            _, by, dur = decode_wav(path, b)
            st = bytes(x for _, x, _ in by)
            r = (score(st), b, st, sum(1 for *_, ok in by if not ok), dur)
            if best is None or r[0] > best[0]:
                best = r
        return best[1:]
    return None, open(path, 'rb').read(), 0, 0


def describe(f):
    kind = 'BASIC' if f['type'] == 0xC2 or (f['type'] & 0x80) else 'ML'
    return ('%-5s %-5s len %04X load %04X go %04X hdr %s blocks %d bad %d %s' %
            (f['name'], kind, f['len'], f['load'], f['go'], 'ok' if f['hdr_ok'] else 'BAD',
             f['blocks'], f['bad'], 'complete' if f['complete'] else 'TRUNCATED'))


def cmd_info(paths):
    for p in paths:
        baud, st, ferr, dur = load_stream(p)
        files = parse(st)
        good = files and all(f['hdr_ok'] and f['bad'] == 0 and f['complete'] for f in files)
        print('%s\t%s\t%s\t%d bytes\t%d framing\t%s' % (
            'OK' if good else 'FAIL', baud or '-', p.rsplit('/', 1)[-1], len(st), ferr,
            ' | '.join(describe(f) for f in files) or 'no file found'))


def synth(stream, baud, rate=44100):
    """bytes -> 8-bit WAV samples, as the Sorcerer writes them"""
    out = bytearray()
    phase = [0.0]
    level = [1]
    def tone(freq, cycles):
        n = cycles * rate / freq
        half = rate / freq / 2
        t = 0.0
        while t < n:
            out.append(0xC0 if level[0] else 0x40)
            t += 1
            phase[0] += 1
            if phase[0] >= half:
                phase[0] -= half; level[0] ^= 1
    def bit(b):
        if baud == 300:
            if b: tone(2400, 8)
            else: tone(1200, 4)
        else:
            if b: tone(1200, 1)
            else: tone(600, 0.5)
    for _ in range(300):
        bit(1)
    for byte in stream:
        bit(0)
        for k in range(8):
            bit((byte >> k) & 1)
        bit(1); bit(1)
    for _ in range(300):
        bit(1)
    return bytes(out)


def write_wav(path, data, rate=44100):
    w = wave.open(path, 'wb')
    w.setnchannels(1); w.setsampwidth(1); w.setframerate(rate)
    w.writeframes(data); w.close()


def to_bin(f):
    """MAME z80bin: 7-byte signature, name, 1A, exec, start, end (all LE), data"""
    name = f['name'].encode('latin-1') + b'\0'
    end = f['load'] + len(f['data']) - 1
    return (b'\x1a\x00\x00\x00\x00\x00\x00' + name + b'\x1a' +
            struct.pack('<HHH', f['go'], f['load'], end) + bytes(f['data']))


def main():
    a = sys.argv[1:]
    if not a:
        print(__doc__); return
    if a[0] == 'info':
        cmd_info(a[1:])
    elif a[0] == 'tape':
        _, st, _, _ = load_stream(a[1]); open(a[2], 'wb').write(st)
    elif a[0] == 'wav':
        baud = int(a[a.index('--baud') + 1]) if '--baud' in a else 1200
        write_wav(a[2], synth(open(a[1], 'rb').read(), baud))
    elif a[0] == 'bin':
        _, st, _, _ = load_stream(a[1])
        files = parse(st)
        if not files:
            raise SystemExit('no file on tape')
        open(a[2], 'wb').write(to_bin(files[0])); print(describe(files[0]))
    else:
        print(__doc__)


if __name__ == '__main__':
    main()

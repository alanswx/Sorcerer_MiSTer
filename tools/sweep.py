#!/usr/bin/env python3
"""Load every tape of a corpus in the Verilator simulator and make a contact sheet.

  sweep.py OUTDIR FILE...   [-j N] [--speed 6x|normal] [--sim PATH] [--hint]

Each tape (.tape or .wav) is decoded first with sorc_tape.py to find its first file:
  machine code   monitor: LO, then GO <go address> if it did not start by itself
  BASIC          Standard BASIC PAC: CLOAD, then RUN
  --hint         type what the core's next-step hint shows instead: BASIC (also a start at C858)
                 CLOAD then RUN, a tape with a start address LOG, any other LO
The simulator plays the tape through the core's deck (OSD Tape, motor-controlled, turbo).
Results: OUTDIR/results.tsv (restartable: tapes already in it are skipped) and OUTDIR/index.html.
"""
import concurrent.futures as cf, html, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sorc_tape

HERE = os.path.dirname(os.path.abspath(__file__))
SIM = os.path.join(HERE, '..', 'verilator', 'obj_dir', 'Vsim_top')
ROMS = os.path.join(HERE, '..', 'verilator', 'roms')
BASIC = os.path.expanduser('~/dev2/future_computer_cores/Exidy_Sorcerer/software/liaquay_jsorcerer/'
                           'extracted/rom-packs/Exidy Standard Basic Ver 1.0 (1978).ROM')


HINT = False


def plan(path):
    baud, st, _, dur = sorc_tape.load_stream(path)
    files = sorc_tape.parse(st)
    if not dur:
        dur = len(st) * 11 / 1200.0
    if not files:
        return None, dur, 'no file decoded'
    f = files[0]
    basic = f['load'] == 0x01D5 or f['type'] == 0xC2
    if HINT:
        basic = basic or f['go'] == 0xC858          # the core's next-step hint (Sorcerer.sv)
    return dict(name=f['name'], basic=basic, go=f['go'], len=f['len'], ok=f['hdr_ok'] and f['bad'] == 0), dur, ''


def run(path, outdir, speed):
    key = os.path.basename(path)
    stem = ''.join(c if c.isalnum() else '_' for c in key)[:80]
    try:
        f, dur, err = plan(path)
    except Exception as e:
        return dict(file=key, result='SKIP', note='cannot decode: %s' % e, png='', secs=0)
    if f is None:
        return dict(file=key, result='SKIP', note=err, png='', secs=0)
    factor = 6 if speed == '6x' else 1
    timeout = int((dur / factor + 40) * 50)
    png = stem + '.png'
    txt = os.path.join(outdir, stem + '.txt')
    args = [SIM, '--romdir', ROMS, '--quiet', '--timeout', str(timeout)]
    if speed != '6x':
        args += ['--do', 'speed:normal']
    if f['basic']:
        args += ['--do', 'pac:' + BASIC, '--do', 'wait:READY', '--do', 'tape:' + path, '--do', 'type:CLOAD\\n',
                 '--do', 'tapeend', '--do', 'frames:50', '--do', 'text:' + txt + '.load',
                 '--do', 'type:RUN\\n', '--do', 'frames:300']
    elif HINT:                                      # exactly what the hint says: LOG, or LO
        args += ['--do', 'wait:>_', '--do', 'tape:' + path, '--do', 'type:%s\\n' % ('LOG' if f['go'] else 'LO'),
                 '--do', 'tapeend', '--do', 'frames:100', '--do', 'text:' + txt + '.load', '--do', 'frames:300']
    else:
        args += ['--do', 'wait:>_', '--do', 'tape:' + path, '--do', 'type:LO\\n', '--do', 'tapeend',
                 '--do', 'frames:100', '--do', 'text:' + txt + '.load', '--do', 'goif:%X' % f['go'],
                 '--do', 'frames:300']
    args += ['--do', 'shot:' + os.path.join(outdir, png), '--do', 'text:' + txt]
    t0 = time.time()
    p = subprocess.run(args, capture_output=True, text=True)
    secs = time.time() - t0
    load = open(txt + '.load').read() if os.path.exists(txt + '.load') else ''
    if p.returncode != 0:
        res = 'TIMEOUT'
    elif 'ERROR' in load:
        res = 'LOADERR'
    elif HINT and f['go'] and not f['basic']:      # LOG starts the program, which clears FOUND
        res = 'NOTFOUND' if ('LOADING' in load or load.rstrip().endswith('>_')) else 'OK'
    elif 'FOUND' not in load and not f['basic']:
        res = 'NOTFOUND'
    else:
        res = 'OK'
    note = ('BASIC ' if f['basic'] else 'LOG ' if HINT and f['go'] else 'ML ') + f['name'] + ('' if f['ok'] else ' (image has CRC errors)')
    return dict(file=key, result=res, note=note, png=png, secs=round(secs))


def write_html(outdir, rows):
    h = ['<html><head><meta charset="utf-8"><title>Sorcerer tape sweep</title><style>'
         'body{font-family:sans-serif;background:#222;color:#ddd} .t{display:inline-block;margin:6px;width:260px;'
         'vertical-align:top;font-size:11px} img{width:256px;image-rendering:pixelated;border:2px solid #555}'
         '.OK img{border-color:#3a3} .LOADERR img,.TIMEOUT img,.NOTFOUND img{border-color:#c33}</style></head><body>']
    counts = {}
    for r in rows:
        counts[r['result']] = counts.get(r['result'], 0) + 1
    h.append('<h2>%d tapes: %s</h2>' % (len(rows), ', '.join('%s %d' % kv for kv in sorted(counts.items()))))
    for r in sorted(rows, key=lambda r: (r['result'] != 'OK', r['file'].lower())):
        h.append('<div class="t %s"><img src="%s"><br><b>%s</b> %s<br>%s</div>' % (
            r['result'], html.escape(r['png']), r['result'], html.escape(r['file']), html.escape(r['note'])))
    open(os.path.join(outdir, 'index.html'), 'w').write('\n'.join(h))


def main():
    a = sys.argv[1:]
    if len(a) < 2:
        print(__doc__); return
    jobs, speed = 8, '6x'
    if '-j' in a:
        i = a.index('-j'); jobs = int(a[i + 1]); del a[i:i + 2]
    if '--speed' in a:
        i = a.index('--speed'); speed = a[i + 1]; del a[i:i + 2]
    global SIM, HINT
    if '--hint' in a:
        HINT = True; a.remove('--hint')
    if '--sim' in a:
        i = a.index('--sim'); SIM = a[i + 1]; del a[i:i + 2]
    outdir, files = a[0], [os.path.abspath(f) for f in a[1:]]
    os.makedirs(outdir, exist_ok=True)
    tsv = os.path.join(outdir, 'results.tsv')
    rows, done = [], set()
    if os.path.exists(tsv):
        for line in open(tsv):
            p = line.rstrip('\n').split('\t')
            if len(p) == 5:
                rows.append(dict(file=p[0], result=p[1], note=p[2], png=p[3], secs=p[4])); done.add(p[0])
    todo = [f for f in files if os.path.basename(f) not in done]
    print('%d done, %d to run, %d jobs' % (len(done), len(todo), jobs))
    with cf.ThreadPoolExecutor(jobs) as ex, open(tsv, 'a') as out:
        for r in ex.map(lambda f: run(f, outdir, speed), todo):
            rows.append(r)
            out.write('%s\t%s\t%s\t%s\t%s\n' % (r['file'], r['result'], r['note'], r['png'], r['secs'])); out.flush()
            print('%-8s %s (%ss) %s' % (r['result'], r['file'], r['secs'], r['note']), flush=True)
            write_html(outdir, rows)
    write_html(outdir, rows)


if __name__ == '__main__':
    main()

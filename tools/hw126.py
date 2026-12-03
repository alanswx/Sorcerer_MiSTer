#!/usr/bin/env python3
"""Drive the Sorcerer core on a MiSTer over ssh + the mrext remote API, for hardware tests.

  hw126.py mgl NAME N:PATH sN:PATH ...   write /media/fat/hwtest_sorcerer/NAME.mgl (F row N, disk slot N) and load it
  hw126.py cfg HEXBYTES                 write config/Sorcerer_v15.CFG (status bits, low byte first; v = CONF_STR version)
  hw126.py core                          load the core alone
  hw126.py type TEXT                     type TEXT (\\n = Return); capitals and !"#$%&()*:<>? with Shift
  hw126.py key NAME|CODE                 press one key (Linux keycode or a name: f12, esc, up...)
  hw126.py shot OUT.png                  screenshot of the core's video, copied back to OUT.png
  hw126.py wait SECONDS

Host: MISTER env (default mister126, an ssh alias with the MiSTer key); API on :8182.
Several commands may be chained: hw126.py core wait 3 type 'LO\\n' wait 30 shot a.png
"""
import json, os, subprocess, sys, time, urllib.request

HOST = os.environ.get('MISTER', 'mister126')
IP = os.environ.get('MISTER_IP', '10.0.2.126')
RBF = os.environ.get('SORC_RBF', '_Computer/Sorcerer')
DIR = '/media/fat/hwtest_sorcerer'

KEYS = {c: k for c, k in zip('1234567890', [2, 3, 4, 5, 6, 7, 8, 9, 10, 11])}
KEYS.update({c: k for c, k in zip('qwertyuiop', range(16, 26))})
KEYS.update({c: k for c, k in zip('asdfghjkl', range(30, 39))})
KEYS.update({c: k for c, k in zip('zxcvbnm', range(44, 51))})
KEYS.update({' ': 57, '\n': 28, '-': 12, '=': 13, ';': 39, "'": 40, ',': 51, '.': 52, '/': 53})
NAMED = {'capslock': 58, 'f12': 88, 'esc': 1, 'up': 103, 'down': 108, 'left': 105, 'right': 106, 'enter': 28,
         'f1': 59, 'backspace': 14, 'tab': 15, 'home': 102, 'del': 111}


def ssh(cmd):
    return subprocess.run(['ssh', '-o', 'BatchMode=yes', HOST, cmd], capture_output=True, text=True, check=True).stdout


def api(path):
    req = urllib.request.Request('http://%s:8182/api/%s' % (IP, path), method='POST')
    urllib.request.urlopen(req, timeout=5).read()


def key(code):
    api('controls/keyboard-raw/%d' % code)
    time.sleep(0.3 if code < 0 else 0.15)   # a shifted key needs Shift released before the next


def type_text(t):
    """through a virtual keyboard on the MiSTer (tools/mister_type.py), which holds Shift for
    capitals: the remote API's shifted keys are too quick for the monitor's keyboard scan"""
    here = os.path.dirname(os.path.abspath(__file__))
    subprocess.run(['scp', '-q', os.path.join(here, 'mister_type.py'), HOST + ':/tmp/mister_type.py'], check=True)
    ssh("python3 /tmp/mister_type.py '%s'" % t.replace("'", "'\\''"))


def load(path):
    ssh('echo "load_core %s" > /dev/MiSTer_cmd' % path)


def main():
    a = sys.argv[1:]
    if not a:
        print(__doc__); return
    while a:
        c = a.pop(0)
        if c == 'mgl':
            name = a.pop(0); files = []
            while a and ':' in a[0] and a[0].split(':', 1)[0].lstrip('s').isdigit():
                idx, p = a.pop(0).split(':', 1)
                files.append(('s', int(idx[1:]), p) if idx.startswith('s') else ('f', int(idx), p))
            body = ['<mistergamedescription>', '  <rbf>%s</rbf>' % RBF]
            for typ, idx, p in files:
                body.append('  <file delay="2" type="%s" index="%d" path="%s"/>' % (typ, idx, p))
            body.append('</mistergamedescription>')
            ssh("mkdir -p %s && cat > %s/%s.mgl <<'EOF'\n%s\nEOF" % (DIR, DIR, name, '\n'.join(body)))
            load('%s/%s.mgl' % (DIR, name))
        elif c == 'cfg':
            b = bytes.fromhex(a.pop(0)).ljust(16, b'\0')
            ssh("printf '%s' > /media/fat/config/Sorcerer_v15.CFG" % ''.join('\\x%02x' % x for x in b))
        elif c == 'core':
            name = ssh('ls /media/fat/%s_*.rbf | tail -1' % RBF).strip()
            load(name)
        elif c == 'type':
            type_text(a.pop(0))
        elif c == 'key':
            k = a.pop(0); key(NAMED[k] if k in NAMED else int(k))
        elif c == 'wait':
            time.sleep(float(a.pop(0)))
        elif c == 'shot':
            out = a.pop(0)
            before = ssh('ls -t /media/fat/screenshots/Sorcerer/ 2>/dev/null | head -1').strip()
            ssh('echo screenshot > /dev/MiSTer_cmd')
            for _ in range(30):
                time.sleep(0.5)
                after = ssh('ls -t /media/fat/screenshots/Sorcerer/ 2>/dev/null | head -1').strip()
                if after and after != before:
                    break
            time.sleep(1)
            subprocess.run(['scp', '-q', '%s:/media/fat/screenshots/Sorcerer/%s' % (HOST, after), out], check=True)
            print('shot', out)
        else:
            raise SystemExit('unknown command ' + c)


if __name__ == '__main__':
    main()

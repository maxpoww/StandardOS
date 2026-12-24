#!/usr/bin/env python3
"""THE INSTALLER'S INTERNET STEP AND ITS THIRD BAR (U1, 2026-12-23), driven
in a pseudo-terminal: install-cli from its first question to its last line,
with nmcli and curl stood in for (a Wi-Fi card, its networks, a password that
works and one that does not, the internet there or not) and the install
faked (--fake-disks; the third bar as the engine draws it, GOLEM_FAKE_OWN).
The step's own code is the screen's, sourced for real (system/machine/setup/
net.sh, wifi.sh, clock.sh), and its words come through golem-say from the
catalogues.

  nocard    no Wi-Fi card, no internet: no step (the first start finishes it)
  online    a card and internet already: no step
  later     golem.later on the medium's command line: no step (the first
            start's road on purpose, its own Wi-Fi step with it)
  wifi      a card, no internet: the list, its rows, a wrong password asked
            again (masked, never on a command line), the right one: the
            network is the summary's and its file the new system's; the third
            bar runs and the install ends healthy, with no "later" line
  without   "Continue without internet": no network kept, and the third bar
            ends "later": the line that the first start finishes it
  esclist   ESC on the list goes back to the questions about you
  escbuild  ESC while the third bar downloads: the build is left to the
            first start (the skip file), said on the bar and at the end
  es        in Spanish (the installer's es is Spain's): the screen's words

usage: network-step-test.py <install-cli> <case>
       (jq on PATH; run from anywhere: the repository is found from the path)
"""
import atexit, os, pty, re, select, shutil, stat, sys, tempfile, time, fcntl, struct, termios

ANSI = re.compile(r'\x1b\[[0-9;?]*[A-Za-z]|\x1b[()][A-Z0-9]|\r')
script, case = os.path.abspath(sys.argv[1]), sys.argv[2]
work = tempfile.mkdtemp(prefix='golem-net-step-')
if not os.environ.get('KEEP'):
    atexit.register(shutil.rmtree, work, True)
B, NM, NET, OWN = (os.path.join(work, d) for d in ('bin', 'nm', 'netrun', 'own'))
for d in (B, NM, NET, OWN):
    os.makedirs(d)
bash = os.environ.get('BASH_FOR_TEST') or '/usr/bin/env bash'

def standin(name, body):
    p = os.path.join(B, name)
    with open(p, 'w') as f:
        f.write(f'#!{bash}\n' + body)
    os.chmod(p, 0o755)

# nmcli: the devices, the radio, the list; a connection comes up when its
# file holds the right password ($T/psk), and the internet with it.
standin('nmcli', r'''
printf '%s\n' "$*" >> "$T/calls"
case "$*" in
  "-t -f TYPE,STATE,CONNECTION device") cat "$T/devices" ;;
  "-t -f WIFI-HW,WIFI radio") echo enabled:enabled ;;
  *"device wifi list"*) cat "$T/wifi" 2>/dev/null ;;
  *"connection up uuid "*)
    f=$(grep -l "uuid=${@: -1}" "$NMDIR"/*.nmconnection | head -1)
    if grep -qx "psk=$(cat "$T/psk")" "$f" || ! grep -q '^psk=' "$f"; then
      echo up > "$T/net"; exit 0
    fi
    echo "Error: Connection activation failed: Secrets were required, but not provided." >&2; exit 4 ;;
esac
exit 0
''')
standin('curl', r'''
out=/dev/stdout; w=""; url=""
while [ $# -gt 0 ]; do
  case $1 in -o) out=$2; shift ;; -w) w=$2; shift ;; --max-time) shift ;; http*) url=$1 ;; esac
  shift
done
printf 'curl %s\n' "$url" >> "$T/calls"
[ "$(cat "$T/net")" = up ] || exit 6
case $url in
  *github*) [ -z "$w" ] || printf 200 ;;
  *nix-cache-info) printf 'StoreDir: /nix/store\n' > "$out"; [ -z "$w" ] || printf 200 ;;
esac
exit 0
''')

def put(name, text):
    with open(os.path.join(work, name), 'w') as f:
        f.write(text)

put('psk', 'secreto\n')
put('calls', '')
put('net', 'up\n' if case == 'online' else 'down\n')
if case == 'nocard':
    put('devices', 'ethernet:unavailable:\n')
else:
    put('devices', 'ethernet:unavailable:\nwifi:disconnected:\n')
put('wifi', ' :Casa:80:WPA2\n :Cafe:40:\n')
put('cmdline', 'BOOT_IMAGE=/boot/bzImage quiet golem.later\n' if case == 'later' else 'BOOT_IMAGE=/boot/bzImage quiet\n')

env = dict(os.environ, TERM='xterm-256color', LANG='C.UTF-8', LC_ALL='C.UTF-8',
           T=work, NMDIR=NM, GOLEM_INSTALL_NM_DIR=NM, GOLEM_INSTALL_RUN=NET, GOLEM_OWN_RUN=OWN,
           GOLEM_NET_TEST='1', GOLEM_FAKE_DISKS='one', GOLEM_INSTALL_CMDLINE=os.path.join(work, 'cmdline'),
           PATH=B + ':' + os.environ.get('PATH', ''))
env.pop('GOLEM_SETUP_LIB', None)
if case == 'without':
    env['GOLEM_FAKE_OWN'] = 'later'
elif case == 'escbuild':
    env['GOLEM_FAKE_OWN'] = 'slow'
lang = 'es' if case == 'es' else 'en'
args = ['bash', script, '--lang', lang, '--fake-disks', '--no-loadkeys', '--tz', 'Europe/Madrid']
pid, fd = pty.fork()
if pid == 0:
    os.execvpe('bash', args, env)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack('HHHH', 30, 100, 0, 0))

raw = ''
def pump(wait):
    global raw
    end = time.time() + wait
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try:
                b = os.read(fd, 65536)
            except OSError:
                return
            if not b:
                return
            raw += b.decode('utf-8', 'replace')

def screen():
    return ANSI.sub('', raw)

def expect(pat, timeout=25):
    end = time.time() + timeout
    while time.time() < end:
        pump(0.2)
        if re.search(pat, screen()):
            return True
    print(f'FAIL: never saw {pat!r}; last screen:\n' + screen()[-2500:])
    os.kill(pid, 9)
    sys.exit(1)

def key(k, settle=0.8):
    global raw
    raw = ''
    os.write(fd, k.encode())
    pump(settle)
    return screen()

def typed(text, settle=0.8):
    for c in text:
        os.write(fd, c.encode())
        time.sleep(0.03)
    return key('\r', settle)

ENTER, DOWN, ESC = '\r', '\x1b[B', '\x1b'
fails = 0
def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1

T = {'en': dict(tz='Select your Timezone', disk='Select your Drive', host='Name this Device', name='User Name',
                pw="ana's Password", cpw='Confirm Password', go=r'Install\?', sana='The installation is healthy'),
     'es': dict(tz='Selecciona tu zona horaria', disk='Selecciona tu disco', host='Nombra este dispositivo',
                name='Nombre de usuario', pw='Contraseña de ana', cpw='Confirma la contraseña', go='¿Instalar\\?',
                sana='La instalación está sana')}[lang]

# Up to the internet: the timezone, the keyboard, the disk, you.
expect(T['tz'])
key(ENTER, 1.5)
for _ in range(4):
    if re.search(T['disk'], screen()):
        break
    key(ENTER, 1.5)
expect(T['disk'])
key(ENTER, 1.5)
expect(T['host'])
key(ENTER, 1.2)
expect(T['name'])
typed('ana', 1.2)
expect(T['pw'])
typed('pw', 1.2)
expect(T['cpw'])
raw = ''
typed('pw', 2.5)

TITLE = 'No internet. Connect a network cable or choose a Wi-Fi network:'
CONTINUE = 'Continue without internet — it finishes at the first start'
if case in ('nocard', 'online', 'later'):
    expect(T['go'])
    check(TITLE not in screen() and 'Wi-Fi' not in screen().split(T['go'].replace('\\', ''))[0].split('\n')[-1],
          f'{case}: no Wi-Fi step, straight to the summary')
    check('Continue without internet' not in screen(), f'{case}: nothing asked about the internet')
elif case == 'es':
    expect('Sin internet. Conecta un cable de red o elige una red Wi-Fi:')
    s = screen()
    check('Continuar sin internet — se termina en el primer arranque' in s, "es: Spain's words for the last row")
    check('escribe para filtrar  ·  ↑↓ mover  ·  ENTER conecta' in s or 'ENTER conecta' in s,
          f"es: the list's keys in Spanish ({[l for l in s.split(chr(10)) if 'ENTER' in l][-1:]})")
else:
    expect(re.escape(TITLE))
    s = screen()
    check(re.search(r'Casa\s+████', s) is not None, 'the strong network first, its signal in four cells')
    check(re.search(r'Cafe\s+██░░', s) is not None, 'the weaker one, two cells')
    check('Other network…' in s, 'a row for a network not in the list')
    check(CONTINUE in s, 'the last row: without internet')
    check(re.search(r'›\s+Casa', s) is not None, 'it opens on the first network')
    check('ENTER connects' in s, "the list's keys are the screen's")
    if case == 'esclist':
        after = key(ESC, 1.5)
        expect(T['host'])
        check(True, 'ESC goes back to the questions about you')
    elif case in ('without', 'escbuild'):
        key(DOWN, 0.3); key(DOWN, 0.3); key(DOWN, 0.3)
        after = key(ENTER, 2.5)
        expect(T['go'])
        check(not os.path.exists(os.path.join(NET, 'wifi-profile')), 'without: no network kept for the new system')
        check(not os.listdir(NM), 'without: no NetworkManager file made')
    else:
        key(ENTER, 1.2)
        expect(re.escape('Password for «Casa»'))
        os.write(fd, b'wrong1'); pump(0.8)
        s = screen()
        check('******' in s and 'wrong1' not in s, 'the password is masked')
        raw = ''
        key(ENTER, 0.5)
        expect(re.escape('That password did not work. Try again.'))
        check(not os.listdir(NM), 'a network that did not come up leaves no file')
        typed('secreto', 3.0)
        expect(T['go'])
        s = screen()
        check(re.search(r'Wi-Fi\s+Casa', s) is not None, 'the summary says the network')
        files = os.listdir(NM)
        check(len(files) == 1, f'one NetworkManager file ({files})')
        if files:
            f = os.path.join(NM, files[0])
            check(stat.S_IMODE(os.stat(f).st_mode) == 0o600, 'it is its owner\'s alone (600)')
            check('psk=secreto' in open(f).read(), 'it holds the password, in the file')
            prof = open(os.path.join(NET, 'wifi-profile')).read().strip() if os.path.exists(os.path.join(NET, 'wifi-profile')) else ''
            check(prof == f, f'the install is told which file goes with the machine ({prof})')
        calls = open(os.path.join(work, 'calls')).read()
        check('secreto' not in calls and 'wrong1' not in calls, 'no password on any command line')

    if case in ('wifi', 'without', 'escbuild'):
        raw = ''
        key(ENTER, 1.0)
        if case == 'escbuild':
            expect('Downloading [0-9]+ of 400 MB')
            check('ESC — finish it at the first start' in screen(), 'the third bar says what ESC does')
            key(ESC, 1.5)
            expect('It finishes at the first start')
            check(os.path.exists(os.path.join(OWN, 'skip')), 'ESC asked the engine to leave the build to the first start')
        else:
            expect('Building your system' if case == 'wifi' else 'Checking the connection')
            if case == 'wifi':
                check('ESC — finish it at the first start' in screen(), 'the third bar says what ESC does')
        expect(T['sana'], 40)
        pump(1.0)
        s = screen()
        later = 'When it restarts it finishes installing by itself; it usually takes 5 to 30 minutes.'
        if case == 'wifi':
            check(later not in s, 'built here: no "later" line')
            check('ESC — finish it at the first start' not in s.split(T['sana'])[-1], 'the ESC line is gone at the end')
        else:
            check(later in s, 'not built here: the person is told the first start finishes it')
        check('Installed on this computer' in s, 'the title says it is installed')

# (TERM: install-cli's own way out, its temporary files with it.)
os.kill(pid, 15); time.sleep(0.5)
try:
    os.kill(pid, 9)
except OSError:
    pass
sys.exit(1 if fails else 0)

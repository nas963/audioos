#!/usr/bin/env python3
# Audio$OS - Mac mini 2011-2014: Apple Remote (ugrađen IR prijemnik) upravlja lokalnim plejerom.
# Pokreće ga macmini-ir.sh:  macmini-ir.py <1|2|auto> <MAC plejera 1> <MAC plejera 2> <en|sr>
# Tastere daje kernel drajver hid-appleir (ulazni uređaj USB 05ac:8240-8243/1440); uređaj se
# zauzima (EVIOCGRAB), da tasteri ne idu i u konzolu. Komande idu LMS-u preko JSON-RPC-a.
# Radi i telefon sa IR odašiljačem, sa profilom "Apple TV" / "Apple Remote" u aplikaciji.
import fcntl
import json
import os
import select
import struct
import sys
import time
import urllib.request

LMS = 'http://127.0.0.1:9000/jsonrpc.js'
IR_PRODUCTS = {'8240', '8241', '8242', '8243', '1440'}
EVIOCGRAB = 0x40044590
EV_FMT = 'llHHi'                      # struct input_event (64-bit)
EV_SIZE = struct.calcsize(EV_FMT)
EV_KEY = 1

# Kodovi tastera (linux/input-event-codes.h) -> radnja.
# Beli Apple Remote: centar = PLAYPAUSE. Aluminijumski: centar = ENTER, Play/Pause = PLAYPAUSE.
KEYS = {
    164: 'playpause',  # KEY_PLAYPAUSE
    28: 'playpause',   # KEY_ENTER
    207: 'playpause',  # KEY_PLAY
    119: 'playpause',  # KEY_PAUSE
    159: 'next',       # KEY_FORWARD
    163: 'next',       # KEY_NEXTSONG
    158: 'prev',       # KEY_BACK
    165: 'prev',       # KEY_PREVIOUSSONG
    115: 'volup',      # KEY_VOLUMEUP
    114: 'voldown',    # KEY_VOLUMEDOWN
    139: 'stop',       # KEY_MENU
    166: 'stop',       # KEY_STOPCD
}
# Držanje tastera: drajver ponavlja pritisak (~110 ms). Jačina se menja dok se drži, ostali
# tasteri reaguju samo jednom po pritisku.
REPEAT_OK = {'volup', 'voldown'}
REPEAT_GAP = 0.35
VOL_STEP = 3

mode, macs, lang = sys.argv[1], [m.lower() for m in sys.argv[2:4]], sys.argv[4]


def M(en, sr):
    return sr if lang == 'sr' else en


def log(msg):
    print('audioos-ir: ' + msg, flush=True)


def rpc(player, cmd):
    req = urllib.request.Request(
        LMS, data=json.dumps({'id': 1, 'method': 'slim.request', 'params': [player, cmd]}).encode(),
        headers={'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            return json.load(r).get('result') or {}
    except Exception as e:  # LMS još ne radi, restartuje se...
        log(M('LMS not responding', 'LMS ne odgovara') + ': %s' % e)
        return None


def target():
    r = rpc('', ['players', 0, 99])
    if r is None:
        return None
    ps = {p.get('playerid', '').lower(): p for p in r.get('players_loop', [])}
    if mode in ('1', '2'):
        m = macs[int(mode) - 1]
        return m if m in ps else None
    local = [m for m in macs if m in ps]
    for m in local:
        if ps[m].get('isplaying'):
            return m
    return local[0] if local else None


def act(action):
    m = target()
    if not m:
        log(M('no local player in LMS', 'nema lokalnog plejera u LMS-u') + ' (%s)' % action)
        return
    if action == 'playpause':
        st = (rpc(m, ['mode', '?']) or {}).get('_mode')
        cmd = ['pause', '1'] if st == 'play' else ['pause', '0'] if st == 'pause' else ['play']
    elif action == 'next':
        cmd = ['playlist', 'index', '+1']
    elif action == 'prev':
        cmd = ['playlist', 'index', '-1']
    elif action == 'stop':
        cmd = ['stop']
    else:
        # Fiksna jačina 100% (bit-perfect, digitalVolumeControl 0): jačina se ne menja.
        if (rpc(m, ['playerpref', 'digitalVolumeControl', '?']) or {}).get('_p2') == '0':
            log(M('volume is fixed at 100%% (bit-perfect) on %s, ignored',
                  'jačina je fiksna 100%% (bit-perfect) na %s, preskočeno') % m)
            return
        cmd = ['mixer', 'volume', ('+' if action == 'volup' else '-') + str(VOL_STEP)]
    rpc(m, cmd)
    log('%s -> %s: %s' % (action, m, ' '.join(cmd)))


def find_devices():
    devs, vendor, product = [], '', ''
    try:
        text = open('/proc/bus/input/devices').read()
    except OSError:
        return devs
    for line in text.splitlines():
        if line.startswith('I:'):
            f = dict(x.split('=', 1) for x in line[2:].split() if '=' in x)
            vendor, product = f.get('Vendor', '').lower(), f.get('Product', '').lower()
        elif line.startswith('H:') and vendor == '05ac' and product in IR_PRODUCTS:
            devs += ['/dev/input/' + h for h in line.split('=', 1)[1].split() if h.startswith('event')]
    return devs


def open_devices():
    fds = {}
    for path in find_devices():
        try:
            fd = os.open(path, os.O_RDONLY)
            try:
                fcntl.ioctl(fd, EVIOCGRAB, 1)
            except OSError:
                pass
            fds[fd] = path
        except OSError as e:
            log('%s: %s' % (path, e))
    return fds


def main():
    log(M('player', 'plejer') + ': ' + {'auto': M('auto (the one playing, otherwise player 1)',
        'auto (onaj koji svira, inače plejer 1)')}.get(mode, mode))
    fds, warned, last = {}, False, {}
    while True:
        if not fds:
            fds = open_devices()
            if not fds:
                if not warned:
                    log(M('IR receiver not found (driver hid-appleir), waiting',
                          'IR prijemnik nije pronađen (drajver hid-appleir), čekam'))
                    warned = True
                time.sleep(5)
                continue
            log(M('IR receiver', 'IR prijemnik') + ': ' + ' '.join(fds.values()))
            warned = False
        ready, _, _ = select.select(list(fds), [], [])
        for fd in ready:
            try:
                data = os.read(fd, EV_SIZE * 64)
            except OSError:
                data = b''
            if not data:
                log(M('IR receiver removed', 'IR prijemnik uklonjen') + ': ' + fds[fd])
                os.close(fd)
                del fds[fd]
                continue
            for i in range(0, len(data) - EV_SIZE + 1, EV_SIZE):
                _, _, etype, code, value = struct.unpack_from(EV_FMT, data, i)
                if etype != EV_KEY or value == 0:
                    continue
                action = KEYS.get(code)
                if not action:
                    log(M('key code %d not used', 'taster sa kodom %d se ne koristi') % code)
                    continue
                now = time.monotonic()
                held = now - last.get(code, 0) < REPEAT_GAP
                last[code] = now
                if (held or value == 2) and action not in REPEAT_OK:
                    continue
                act(action)


if __name__ == '__main__':
    main()

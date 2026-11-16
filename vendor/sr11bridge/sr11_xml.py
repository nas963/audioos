#!/usr/bin/env python3
"""Dodaje SR11 opcije u <device> blok FiiO SR11 u upnpbridge.xml.

Upotreba: python3 sr11_xml.py <upnpbridge.xml>
Menja samo blok uredjaja ciji naziv sadrzi "SR11". Postojece vrednosti ne dira, dodaje samo one koje nedostaju.
Izlaz: 0 kad je sve u redu, 3 kad SR11 nije nadjen.
"""
import re
import sys

OPTIONS = [
    ('accept_nexturi', '1'),
    ('sr11_concurrent_http', '1'),
    ('sr11_track_start_guard', '1'),
    ('sr11_gapless_short_tracks', '1'),
    ('sr11_track_overflow', '1'),
    ('sr11_smooth_time', '1'),
]


def add_options(text):
    """Vraca (novi_tekst, lista_dodatih, nadjen)."""
    added = []
    found = False

    def fix(match):
        nonlocal found
        block = match.group(0)
        if not re.search(r'<(friendly_name|name)>[^<]*SR11[^<]*</\1>', block):
            return block
        found = True
        missing = [(name, value) for name, value in OPTIONS if f'<{name}>' not in block]
        added.extend(name for name, _ in missing)
        if not missing:
            return block
        newline = '\r\n' if '\r\n' in block else '\n'
        lines = ''.join(f'<{name}>{value}</{name}>{newline}' for name, value in missing)
        return block[:-len('</device>')] + lines + '</device>'

    result = re.sub(r'<device>.*?</device>', fix, text, flags=re.S)
    return result, added, found


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    path = sys.argv[1]
    with open(path, encoding='utf-8', newline='') as handle:
        text = handle.read()
    result, added, found = add_options(text)
    if not found:
        print('SR11 nije nadjen u ' + path + ', opcije nisu dodate.')
        sys.exit(3)
    if added:
        with open(path, 'w', encoding='utf-8', newline='') as handle:
            handle.write(result)
        print('Dodate opcije: ' + ', '.join(added))
    else:
        print('Sve SR11 opcije su vec podesene.')


if __name__ == '__main__':
    main()

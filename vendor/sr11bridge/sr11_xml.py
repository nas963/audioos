#!/usr/bin/env python3
"""Postavlja SR11 opcije u <device> blok FiiO SR11 u upnpbridge.xml.

Upotreba: python3 sr11_xml.py <upnpbridge.xml>
Changes only the block of a device whose name contains "SR11". Adds the options that are missing; existing values are left alone,
except that "raw" is removed from raw_audio_format and "pcn" in codecs is corrected to "pcm". The SR11 offers audio/L16, so the bridge with
"raw" in pcm mode picks the mimetype "*" and crashes (segfault in mimetype_to_format) as soon as a track starts.
Exit: 0 when all is well, 3 when no SR11 is found.
"""
import re
import sys

OPTIONS = [
    ('mode', 'pcm'),
    ('codecs', 'flc,wav,aif,pcm'),
    ('raw_audio_format', 'wav,aif'),
    ('L24_format', '0'),
    ('sample_rate', '192000'),
    ('stream_length', '-2'),
    ('cache', '2'),
    ('flac_header', '1'),
    ('send_metadata', '0'),
    ('volume_on_play', '-1'),
    ('volume_feedback', '0'),
    ('accept_nexturi', '1'),
    ('sr11_concurrent_http', '1'),
    ('sr11_track_start_guard', '1'),
    ('sr11_gapless_short_tracks', '1'),
    ('sr11_track_overflow', '1'),
    ('sr11_smooth_time', '1'),
]


def add_options(text):
    """Vraca (novi_tekst, lista_dodatih, lista_ispravljenih, nadjen)."""
    added = []
    changed = []
    found = False

    def fix(match):
        nonlocal found
        block = match.group(0)
        if not re.search(r'<(friendly_name|name)>[^<]*SR11[^<]*</\1>', block):
            return block
        found = True

        def repair(name, func):
            nonlocal block
            pattern = rf"<{name}>([^<]*)</{name}>"
            m = re.search(pattern, block)
            if m and func(m.group(1)) != m.group(1):
                block = block[:m.start(1)] + func(m.group(1)) + block[m.end(1):]
                changed.append(name)

        repair("raw_audio_format", lambda v: ",".join(
            x for x in v.split(",") if x.strip() != "raw") or "wav,aif")
        repair("codecs", lambda v: ",".join("pcm" if x.strip() == "pcn" else x for x in v.split(",")))
        missing = [(name, value) for name, value in OPTIONS if f'<{name}>' not in block]
        added.extend(name for name, _ in missing)
        if not missing:
            return block
        newline = '\r\n' if '\r\n' in block else '\n'
        lines = ''.join(f'<{name}>{value}</{name}>{newline}' for name, value in missing)
        return block[:-len('</device>')] + lines + '</device>'

    result = re.sub(r'<device>.*?</device>', fix, text, flags=re.S)
    return result, added, changed, found


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    path = sys.argv[1]
    with open(path, encoding='utf-8', newline='') as handle:
        text = handle.read()
    result, added, changed, found = add_options(text)
    if not found:
        print('SR11 not found in ' + path + ', options not added.')
        sys.exit(3)
    if added or changed:
        with open(path, 'w', encoding='utf-8', newline='') as handle:
            handle.write(result)
        if added:
            print('Dodate opcije: ' + ', '.join(added))
        if changed:
            print('Ispravljene opcije: ' + ', '.join(changed))
    else:
        print('Sve SR11 opcije su vec podesene.')


if __name__ == '__main__':
    main()

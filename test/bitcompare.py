#!/usr/bin/env python3
"""Proverava da li je izlaz DAC-a (snimljen WAV) bit-perfect u odnosu na izvor.

Upotreba: bitcompare.py izvor.wav snimak.wav [--packet N]

Snimak se deli na blokove od 16 frejmova; svaki blok mora postojati u izvoru,
tačno (bit-po-bit) i redom. To dokazuje da lanac (LMS -> squeezelite -> ALSA)
ne menja vrednosti uzoraka: nema promene jačine, dither-a ni resamplovanja.

Izgubljeni celi USB paketi (--packet frejmova, 48 = 1 ms na 48 kHz) su dozvoljeni
i samo se prijavljuju: QEMU emulacija USB audio uređaja ih gubi jer ne prati
izohroni prenos u realnom vremenu. Na pravom hardveru ovaj test se radi drugačije.
"""
import sys
import wave

BLOCK = 16
MIN_SECONDS = 10


def frames(path):
    with wave.open(path, "rb") as w:
        return w.getparams(), w.readframes(w.getnframes())


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    packet = 48
    if "--packet" in sys.argv:
        packet = int(sys.argv[sys.argv.index("--packet") + 1])
        args = [a for a in args if a != str(packet)]
    sp, src = frames(args[0])
    op, out = frames(args[1])
    print(f"  izvor:  {sp.framerate} Hz, {sp.sampwidth * 8} bit, {sp.nchannels} ch, "
          f"{sp.nframes / sp.framerate:.1f} s")
    if (sp.sampwidth, sp.nchannels) != (op.sampwidth, op.nchannels):
        print("  format se razlikuje")
        return 1
    fb = sp.sampwidth * sp.nchannels
    bb = BLOCK * fb

    pos = out.find(src[:bb * 64])
    while pos != -1 and pos % fb:
        pos = out.find(src[:bb * 64], pos + 1)
    if pos == -1:
        print("  početak izvora nije pronađen u snimku")
        return 1

    s = 0           # pozicija u izvoru (bajtovi)
    o = pos         # pozicija u snimku (bajtovi)
    matched = 0
    dropped_packets = 0
    bad = 0
    while s + bb <= len(src) and o + bb <= len(out):
        blk = out[o:o + bb]
        if src[s:s + bb] == blk:
            s += bb; o += bb; matched += BLOCK
            continue
        # Da li je preskočen ceo broj paketa?
        j = src.find(blk, s)
        while j != -1 and j % fb:
            j = src.find(blk, j + 1)
        if j != -1 and ((j - s) // fb) % packet == 0:
            dropped_packets += (j - s) // fb // packet
            s = j
            continue
        # Kraj reprodukcije (tišina/stop) - snimak posle ovoga nije deo izvora.
        if not any(blk):
            break
        bad += 1
        if bad <= 5:
            print(f"  RAZLIKA: blok snimka na frejmu {(o - pos) // fb} ne postoji u izvoru")
        s += bb; o += bb
        if bad > 50:
            break

    secs = matched / sp.framerate
    print(f"  identično: {secs:.1f} s ({matched} frejmova), izmenjenih blokova: {bad}, "
          f"izgubljenih USB paketa (emulator): {dropped_packets}")
    return 0 if bad == 0 and secs >= MIN_SECONDS else 1


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Checks whether the DAC output (a recorded WAV) is bit-perfect against the source.

Usage: bitcompare.py source.wav recording.wav [--packet N]

The recording is split into blocks of 16 frames; every block must exist in the source,
exactly (bit for bit) and in order. That proves the chain (LMS -> squeezelite -> ALSA)
does not change the sample values: no volume change, no dither, no resampling.

Whole lost USB packets (--packet frames, 48 = 1 ms at 48 kHz) are allowed
and only reported: QEMU's emulation of a USB audio device loses them because it does not
follow the isochronous transfer in real time. On real hardware this test is done differently.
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
    print(f"  source: {sp.framerate} Hz, {sp.sampwidth * 8} bit, {sp.nchannels} ch, "
          f"{sp.nframes / sp.framerate:.1f} s")
    if (sp.sampwidth, sp.nchannels) != (op.sampwidth, op.nchannels):
        print("  format differs")
        return 1
    fb = sp.sampwidth * sp.nchannels
    bb = BLOCK * fb

    pos = out.find(src[:bb * 64])
    while pos != -1 and pos % fb:
        pos = out.find(src[:bb * 64], pos + 1)
    if pos == -1:
        print("  start of the source not found in the recording")
        return 1

    s = 0           # position in the source (bytes)
    o = pos         # position in the recording (bytes)
    matched = 0
    dropped_packets = 0
    bad = 0
    while s + bb <= len(src) and o + bb <= len(out):
        blk = out[o:o + bb]
        if src[s:s + bb] == blk:
            s += bb; o += bb; matched += BLOCK
            continue
        # Was a whole number of packets skipped?
        j = src.find(blk, s)
        while j != -1 and j % fb:
            j = src.find(blk, j + 1)
        if j != -1 and ((j - s) // fb) % packet == 0:
            dropped_packets += (j - s) // fb // packet
            s = j
            continue
        # End of playback (silence/stop) - the recording after this is not part of the source.
        if not any(blk):
            break
        bad += 1
        if bad <= 5:
            print(f"  DIFFERENCE: recording block at frame {(o - pos) // fb} does not exist in the source")
        s += bb; o += bb
        if bad > 50:
            break

    secs = matched / sp.framerate
    print(f"  identical: {secs:.1f} s ({matched} frames), changed blocks: {bad},"
          f"lost USB packets (emulator): {dropped_packets}")
    return 0 if bad == 0 and secs >= MIN_SECONDS else 1


if __name__ == "__main__":
    sys.exit(main())

# Bridge for the FiiO SR11 (Lyrion UPnP/DLNA bridge by philippe_44)

Source code: `philippe44/LMS-uPnP`, the commit in `UPSTREAM_COMMIT` (v3.4.12) + **`sr11_bridge.patch`** (all changes;
it replaces the older `sr11_concurrent_http.patch`, which is kept only as history).
`legacy/`: the same patch on v3.4.10 (the build tested with the SR11), used with `SR11_BRIDGE=legacy`.
Built with `tools/build-sr11bridge.sh` (3.4.12: 2026-12-16, WSL Debian, gcc 14.2); upstream 3.4.12 changes
only `install.xml` after 3.4.11, so the program reports itself as `v3.4.11`.
Binary: `squeeze2upnp-linux-x86_64-static` (Linux x86_64, static), checksum: `SHA256SUMS`.

In Audio$OS the bridge is put in place by `audioos-sr11-bridge` (see the main README, "SR11 UPnP bridge").

## Changes

### 1. `sr11_concurrent_http` (per device option)
The FiiO SR11 in DLNA mode (ffmpeg player, `User-Agent: Lavf/56.36.100`), while the main HTTP connection is
streaming, opens a **second, concurrent** connection (`Range: bytes=44-`) and waits for an answer. The bridge
serves one connection at a time -> the SR11 hangs after ~2 s. With the option on, the bridge answers the extra
request with only a header (`HTTP/1.0 200 OK`, `Content-Type`, `Content-Length`) and closes it; the main
connection keeps streaming. Log: `sr11_concurrent_http: extra request while main is active`.

### 2. `sr11_track_start_guard` (per device option) - time display only
After a track change (above all after seeking), the SR11's first answer to `GetPositionInfo` returns **the new
TrackURI with the old position** (e.g. 27 s, the end of the previous stream) -> Lyrion shows the new track at
27 s and then jumps back. With the option on: for 10 s after a new track is detected, the position sent to
Lyrion cannot be larger than the time actually elapsed + 2 s. The sound is not touched.
Log: `sr11_track_start_guard: position N ignored M ms after track start`.

### 3. `sr11_gapless_short_tracks` (per device option)
For a stream shorter than 10 s (`SHORT_TRACK`; e.g. the rest of a track after seeking near its end) the bridge
does not send the next track ahead (`SetNextAVTransportURI`) but waits for STOPPED - the SR11 never reports
STOPPED -> it hangs at the end. With the option on, short streams use NextURI too. If the SR11 still stops
before Lyrion sends the next track (an extremely short rest), the existing "next failed" mechanism asks Lyrion
for the next track.

### 4. `sr11_track_overflow` (per device option)
After a very short stream (e.g. 4 s left after seeking) the SR11 moves on to the next track (sent with
`SetNextAVTransportURI`) but never reports its TrackURI and does not reset its counter -> Lyrion stays on the old
track. With the option: when the position passes the current stream's duration + 2 s and the next track has
been sent, the bridge declares the transition (as if a new TrackURI had arrived) and keeps subtracting the
previous duration. Log: `sr11_track_overflow: position ... past duration ..., player TrackURI ..., assuming ... started`.

### 5. `sr11_smooth_time` (per device option) - display only
The SR11 reports its position in whole seconds once a second; between answers the bridge sends Lyrion an
interpolated value (every 250 ms), and goes back to the SR11's value if the difference exceeds 1.5 s or the
estimate is smaller than the SR11's.

### 6. Bug fix (general, not tied to the SR11)
`squeezelite/slimproto.c`, `process_start`: when Lyrion does not send a resolution (YouTube, radio) in `mode pcm`,
`raw_audio_format` = `wav` was turned into `"wa"` (2 characters cut instead of 1) -> `no matching codec` -> stop.
With this version both `wav` and `wav,aif` work.

## Recommended `<device>` block for the SR11
```xml
<device>
<friendly_name>FiiO SR11</friendly_name>
<name>FiiO SR11</name>
<udn>uuid:...</udn>
<mac>...</mac>
<enabled>1</enabled>
<mode>pcm</mode>
<codecs>flc,wav,aif,pcm</codecs>
<raw_audio_format>wav,aif</raw_audio_format>
<L24_format>0</L24_format>
<sample_rate>192000</sample_rate>
<stream_length>-2</stream_length>
<cache>2</cache>
<accept_nexturi>1</accept_nexturi>
<flac_header>1</flac_header>
<send_metadata>0</send_metadata>
<volume_on_play>-1</volume_on_play>
<volume_feedback>0</volume_feedback>
<sr11_concurrent_http>1</sr11_concurrent_http>
<sr11_track_start_guard>1</sr11_track_start_guard>
<sr11_gapless_short_tracks>1</sr11_gapless_short_tracks>
<sr11_track_overflow>1</sr11_track_overflow>
<sr11_smooth_time>1</sr11_smooth_time>
</device>
```
(`udn` and `mac` stay as the bridge found them.)
- `accept_nexturi 1`: required; with `0` the SR11 keeps the end of the track in its buffer and does not move on to the next one.
- `mode pcm` + `wav` + `stream_length -2`: FLAC -> WAV at the same resolution, exact length (the SR11 does not handle chunked).
- `raw_audio_format` without `raw`: the SR11 offers audio/L16, so the bridge in `mode pcm` picks the format `*` and crashes (segfault) as soon as a track starts.
- DSD: DSDPlayer plugin -> "Enable DSD-over-PCM" + Audio -> "Output level is fixed at 100%" -> DoP reaches the DAC. Without the plugin Lyrion reports `Couldn't create command line for dsf playback`. The SR11 then shows PCM 176.4 (DoP wrapper), and the DAC DSD64.

## State (2026-11-09)
- Works: 16/44.1, hi-res, transitions, DSD64 over DoP (the DAC shows 2.8224 MHz), YouTube.
- `sr11_track_start_guard` and `sr11_gapless_short_tracks` confirmed working.
- `sr11_track_overflow`, `sr11_smooth_time`: built (SHA256 in `SHA256SUMS`), waiting for a longer test.
- Building: after changing a `.h` file, `rm -f bin/linux/x86_64/*.o` is required (the Makefile does not track headers).

## State (2026-12-16)
- The 3.4.12 build (`SR11_BRIDGE=on`) has the same changes; it has not been tested with the SR11 yet.
  If something does not work, `setup` -> Network -> SR11 bridge: legacy brings back the tested 3.4.10 build.

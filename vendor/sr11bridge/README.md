# Bridge za FiiO SR11 (Lyrion UPnP/DLNA bridge, philippe_44)

Izvorni kod: `philippe44/LMS-uPnP`, commit iz `UPSTREAM_COMMIT` (v3.4.10) + **`sr11_bridge.patch`** (sve izmene;
zamenjuje stariji `sr11_concurrent_http.patch`, koji je ostavljen samo kao istorija).
Binarni: `squeeze2upnp-linux-x86_64-static` (Linux x86_64, statički), provera: `SHA256SUMS`.
Prethodna verzija (samo `sr11_concurrent_http`): `squeeze2upnp-linux-x86_64-static.v1`.

## Izmene

### 1. `sr11_concurrent_http` (opcija po uređaju)
FiiO SR11 u DLNA režimu (ffmpeg plejer, `User-Agent: Lavf/56.36.100`) dok glavna HTTP veza teče otvara i
**drugu, istovremenu** vezu (`Range: bytes=44-`) i čeka odgovor. Bridge opslužuje jednu vezu u isto vreme →
SR11 se zaglavi posle ~2 s. Sa opcijom uključenom bridge na dodatni zahtev odgovori samo zaglavljem
(`HTTP/1.0 200 OK`, `Content-Type`, `Content-Length`) i zatvori ga; glavna veza teče dalje.
Log: `sr11_concurrent_http: extra request while main is active`.

### 2. `sr11_track_start_guard` (opcija po uređaju) — samo prikaz vremena
SR11 posle promene pesme (naročito posle premotavanja) u prvom odgovoru na `GetPositionInfo` vrati **novi TrackURI
a staru poziciju** (npr. 27 s, kraj prethodnog streama) → Lyrion pokaže novu pesmu na 27 s pa se vrati.
Sa opcijom uključenom: 10 s posle detekcije nove pesme pozicija koja ide Lyrion-u ne može biti veća od stvarno
proteklog vremena + 2 s. Zvuk netaknut. Log: `sr11_track_start_guard: position N ignored M ms after track start`.

### 3. `sr11_gapless_short_tracks` (opcija po uređaju)
Bridge za stream kraći od 10 s (`SHORT_TRACK`; npr. ostatak pesme posle premotavanja pred kraj) ne šalje sledeću pesmu
unapred (`SetNextAVTransportURI`) nego čeka STOPPED — SR11 nikad ne javi STOPPED → zaglavi se na kraju.
Sa opcijom uključenom i kratki streamovi koriste NextURI. Ako SR11 ipak stane pre nego što Lyrion pošalje sledeću
(ekstremno kratak ostatak), postojeći mehanizam "next failed" traži od Lyrion-a sledeću pesmu.

### 4. `sr11_track_overflow` (opcija po uređaju)
Posle vrlo kratkog streama (npr. 4 s ostatka posle premotavanja) SR11 pređe na sledeću pesmu (poslatu sa
`SetNextAVTransportURI`) ali nikad ne javi njen TrackURI i ne resetuje brojač → Lyrion ostaje na staroj pesmi.
Sa opcijom: kad pozicija pređe trajanje trenutnog streama + 2 s a sledeća pesma je poslata, bridge proglasi
prelaz (kao da je stigao novi TrackURI) i dalje oduzima trajanje prethodne. Log: `sr11_track_overflow: position …
past duration …, player TrackURI …, assuming … started`.

### 5. `sr11_smooth_time` (opcija po uređaju) — samo prikaz
SR11 javlja poziciju u celim sekundama jednom u sekundi; bridge između odgovora šalje Lyrion-u interpoliranu
vrednost (svakih 250 ms), a na vrednost SR11 se vraća ako odstupanje pređe 1,5 s ili je procena manja od SR11.

### 6. Ispravka greške (opšta, nije vezana za SR11)
`squeezelite/slimproto.c`, `process_start`: kad Lyrion ne pošalje rezoluciju (YouTube, radio) u `mode pcm`,
`raw_audio_format` = `wav` se pretvarao u `"wa"` (odsecana 2 znaka umesto 1) → `no matching codec` → stop.
Sa ovom verzijom radi i `wav` i `wav,aif`.

## Instalacija na Lyrion (192.168.1.201)
Sa PC-a, u PowerShell-u iz foldera `C:\AI\Roon\sr11-bridge`:
```powershell
ssh lyrion "mkdir -p ~/sr11-install"
scp install.sh rollback.sh sr11_xml.py SHA256SUMS squeeze2upnp-linux-x86_64-static lyrion:sr11-install/
ssh -t lyrion "sudo bash ~/sr11-install/install.sh"
```
Skripta proverava SHA256, čuva original (`.orig`, samo prvi put) i prethodnu verziju (`.prev`), postavlja bridge,
pravi rezervnu kopiju `upnpbridge.xml` i u blok SR11 dodaje opcije koje nedostaju (ceo preporučeni blok ispod) i izbacuje `raw` iz `raw_audio_format`. Restartuje Lyrion.
Ako je ista verzija već instalirana, samo proveri opcije. Posle ažuriranja plugina u Lyrion-u, koje vraća originalni
binarni, ponovi treću komandu (fajlovi ostaju u `~/sr11-install`).
U UI plugina proveri da piše `v3.4.10 (Nov  9 2026 @ 14:27:50)` u prvim redovima loga.

## Vraćanje
```bash
ssh -t lyrion "sudo bash ~/sr11-install/rollback.sh prev"   # prethodna verzija
ssh -t lyrion "sudo bash ~/sr11-install/rollback.sh orig"   # original plugina
```
Opcije u XML-u original ignoriše.

## Preporučeni `<device>` blok za SR11
```xml
<device>
<friendly_name>FiiO SR11</friendly_name>
<name>FiiO SR11</name>
<udn>uuid:FiiORender-1_0-1-102</udn>
<mac>bb:bb:98:13:19:98</mac>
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
- `accept_nexturi 1`: obavezno; sa `0` SR11 zadrži kraj pesme u baferu i ne prelazi na sledeću.
- `mode pcm` + `wav` + `stream_length -2`: FLAC → WAV iste rezolucije, tačna dužina (SR11 ne podnosi chunked).
- `raw_audio_format` bez `raw`: SR11 nudi audio/L16, pa bridge u `mode pcm` izabere format `*` i padne (segfault) čim krene pesma.
- DSD: DSDPlayer plugin → "Enable DSD-over-PCM" + Audio → "Output level is fixed at 100%" → DoP stiže do DAC-a. Bez plugina Lyrion javlja `Couldn't create command line for dsf playback`. SR11 tada prikazuje PCM 176.4 (DoP omot), a DAC DSD64.

## Stanje (2026-11-09)
- Radi: 16/44.1, hi-res, prelazi, DSD64 preko DoP (DAC pokazuje 2.8224 MHz), YouTube.
- Test 14:09:50: `sr11_track_start_guard` i `sr11_gapless_short_tracks` potvrđeno rade.
- `sr11_track_overflow`, `sr11_smooth_time`: izgrađeno (14:27:50, SHA256 u `SHA256SUMS`), **čeka test kod korisnika**.
- Izgradnja: posle izmene `.h` fajla obavezno `rm -f bin/linux/x86_64/*.o` (Makefile ne prati zaglavlja).

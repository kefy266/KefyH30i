# Soundcore H30i Control

A native macOS app for controlling and inspecting the Soundcore H30i headphones, with a UI inspired by the official Soundcore app.

## Features

- **Dark Soundcore-style UI** with Turkish localization
- **9-band EQ** with curve graph and vertical sliders (-60→+60 dB, 0x78 = 0 dB on wire)
- **18 curated EQ presets** including Soundcore Signature, BassUp, Rock, Caz, Hip-Hop, and more
- **BassUp** effect toggle
- **Dual connection** and **low battery prompt** controls
- **Media keys**: Previous/Play/Pause/Next (AVRCP codes 18/16/17)
- **SDP inspector** — view Bluetooth device details and services
- **CoreAudio device enumeration** with CFString name decoding (shows real names like "MacBook Air Mikrofonu")
- **RFCOMM channel 10** connection attempts for H30i vendor control (note: macOS currently blocks vendor RFCOMM channels, so EQ/effects operate in preview-only mode)

## Building

```bash
cd SoundcoreH30iControl
swift build
```

To launch the app:

```bash
open "Soundcore H30i Control.app"
```

Or with inspect mode:

```bash
open "Soundcore H30i Control.app" --args --inspect
```

## How It Works

The app uses **IOBluetooth** to connect to the H30i headphones and attempt to open the vendor **RFCOMM channel 10** (JL_SPP UUID: `0cf12d31-fac3-4553-bd80-d6832e7b3012`). 

**Important**: On macOS, the IOBluetooth shim refuses to open the H30i's vendor RFCOMM channel 10 (error 911/timeout). The app correctly reports this status and shows all EQ/effect operations as **preview-only** — no radio transmission occurs when the channel is unavailable.

The code for EQ/effect transmission is fully implemented based on H30i capture evidence (A3012 / firmware 01.24):
- `02 83` EQ payload: `[presetLE(2)][9 displayed gains][0x00][9 applied gains][0x00]`
- BassUp preset: `7E 7E`
- Custom preset: `FE FE`
- Dual connection: `0B 84 00/01`
- Low battery prompt: `10 82 00/01`
- State request: `01 01`

## UI Sections

- **Ana Sayfa** — Hero section with headphone illustration, battery/firmware/RSSI, quick access to EQ/BassUp/media controls
- **Ses** — Equalizer with 9-band graph + sliders, preset grid (18 presets + custom), BassUp effect card
- **Cihaz** — Device info (address, firmware, RSSI), audio output/input selectors, BassUp/dual connection/prompt toggles, SDP inspector

## License

MIT
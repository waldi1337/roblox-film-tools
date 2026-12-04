# roblox-film-tools

Tools for making short **vertical (9:16) animated films in Roblox Studio** — not games, films.
Built while producing narrated Roblox shorts for YouTube / TikTok.

## What's inside

### `studio/` — Luau modules (run inside Roblox Studio)
| File | What it does |
|---|---|
| `FitCam.lua` | Automatic 9:16 framing: moves the camera so the characters fill the crop, avoids walls, hides foreground clutter |
| `CropFit.lua` | Example of wiring FitCam into a shot's camera function |
| `Gates.lua` | One call that checks a whole film for mistakes: floating feet, running in place, faces hidden behind glass, bad sun angle, props blocking the frame, and more. Returns only failures |
| `Faces3.lua` | Character facial expressions (eyes / mouth decals) switched per shot |
| `Storyboard.lua` | Renders a shot-by-shot storyboard from the shot plan |
| `SeatFit.lua` | Seats characters correctly on chairs, benches, vehicles |
| `ToolSync.lua` | Keeps held props attached to hands during animation |
| `FilmStart.lua`, `XferKit.lua`, `ZGrow.lua`, `BedGlow.lua` | Film setup, moving models between places, growth / glow effects |

### `pipeline/` — Python / PowerShell (run on the PC)
Recording Studio playback in real time, cutting shots, fitting the narrator voice-over to the picture,
burning in synced captions, adding sound effects and music, and final checks (colour, faces, gaps, voice).

## Requirements
- Roblox Studio
- Python 3.10+ with `numpy`, `opencv-python`, `soundfile`
- `ffmpeg` on PATH
- Optional: a TTS / SFX API key, read from an environment variable or `~/.ai33_key` (never stored in the repo)

## Status
Early and personal: the code is used for real films but still assumes my own project layout.
Issues and pull requests welcome.

## License
MIT

## Author
Made by [waldi1337](https://github.com/waldi1337).

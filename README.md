# Download-YTMusicPlaylist

A PowerShell 7 script for downloading audio from YouTube Music and YouTube playlists with full metadata, album art embedding, volume normalization, and resume support.

## Features

- **Format support** — MP3, M4A, OPUS, FLAC, WAV
- **Album art embedding** — Thumbnails are downloaded, converted to JPG, and embedded into audio files (with proper ID3v2.3 tagging for MP3 compatibility)
- **Volume normalization** — Optional loudnorm filter (EBU R128, -14 LUFS)
- **Silence trimming** — Conservative leading/trailing silence removal
- **Resume downloads** — Detects already-downloaded tracks by video ID in filenames; resume-failed mode re-downloads only missing items
- **OPUS two-pass** — Attempts lossless copy/remux first, then falls back to transcoding for tracks that fail
- **Rate limiting presets** — Four presets (Fast → Paranoid) to reduce throttling risk
- **Persistent config** — Saves all settings to a JSON file for one-click repeat runs
- **M3U playlist export** — Generates an M3U with `#EXTINF` metadata (duration, artist, title)
- **Detailed logging** — Per-run download logs and failed-items reports with direct YouTube links
- **Auto-install dependencies** — Best-effort installation of yt-dlp and ffmpeg via winget, brew, apt, dnf, or pacman
- **Progress tracking** — Live counter showing completed/total tracks during download
- **Thumbnail cleanup** — Automatically removes leftover `.jpg`/`.webp` files after embedding

## Requirements

- **PowerShell 7.0+** — [Install PowerShell](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell)
- **yt-dlp** ≥ 2023.07.06 — [Install yt-dlp](https://github.com/yt-dlp/yt-dlp#installation)
- **ffmpeg** — [Install ffmpeg](https://ffmpeg.org/download.html)

The script will attempt to auto-install yt-dlp and ffmpeg if they are not found on your system.

## Quick Start

```powershell
# Clone the repository
git clone https://github.com/YOUR_USERNAME/Download-YTMusicPlaylist.git
cd Download-YTMusicPlaylist

# Run the script (interactive prompts will guide you)
pwsh ./Download-YTMusicPlaylist.ps1
```

The script will prompt you for a playlist URL, output folder, format, quality, and other options. See [USAGE.md](USAGE.md) for the full walkthrough.

## How It Works

1. **Metadata fetch** — Uses `yt-dlp --flat-playlist --dump-single-json` to get playlist info without downloading
2. **Download** — Downloads audio with embedded metadata and thumbnails via yt-dlp + ffmpeg
3. **Post-processing** — Cleans up thumbnail files, generates a failed-items report, and exports an M3U playlist

Output structure:

```
~/Music/YouTube Music/
└── My Playlist Name/
    ├── 01 - Artist - Song Title [dQw4w9WgXcQ].mp3
    ├── 02 - Artist - Another Song [xvFZjo5PgG0].mp3
    ├── ...
    ├── My Playlist Name.m3u
    ├── download-20250303-141500.log.txt
    └── failed-20250303-141500.txt
```

## Configuration

Settings are saved to `ytmd-config.json` in your output root folder. On subsequent runs, you can reuse the saved config or re-enter settings.

See [USAGE.md](USAGE.md) for details on all configuration options and command-line parameters.

## Troubleshooting

| Problem | Solution |
|---------|----------|
| Album art not showing | Ensure yt-dlp ≥ 2023.07.06 and ffmpeg are installed |
| "Frozen" during metadata fetch | Normal for large playlists; uses temp file to avoid buffering |
| Throttled by YouTube | Try "Cautious" or "Paranoid" rate preset; use a cookies.txt file |
| Tracks missing after download | Run again with "Resume failed items only" mode |
| yt-dlp flags not recognized | Update yt-dlp: `yt-dlp -U` |

## License

[MIT](LICENSE)

## Disclaimer

This tool is intended for downloading content you are authorized to access. Downloading may be restricted by YouTube's Terms of Service and/or local law. Use responsibly.

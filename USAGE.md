# Usage Guide

## Table of Contents

- [Running the Script](#running-the-script)
- [Command-Line Parameters](#command-line-parameters)
- [Interactive Setup](#interactive-setup)
- [Configuration File](#configuration-file)
- [Download Modes](#download-modes)
- [Audio Formats](#audio-formats)
- [Rate Limiting](#rate-limiting)
- [Using Cookies](#using-cookies)
- [Output Files](#output-files)
- [Examples](#examples)

---

## Running the Script

### Prerequisites

Make sure PowerShell 7+ is installed. You can check your version with:

```powershell
$PSVersionTable.PSVersion
```

### Basic Usage

```powershell
pwsh ./Download-YTMusicPlaylist.ps1
```

The script launches an interactive menu that walks you through every option. On first run it will prompt for all settings; on subsequent runs it can load your saved config.

### With Custom Paths

```powershell
pwsh ./Download-YTMusicPlaylist.ps1 -YtDlpPath "C:\tools\yt-dlp.exe" -FfmpegPath "C:\tools\ffmpeg.exe"
```

---

## Command-Line Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `-YtDlpPath` | `yt-dlp` | Path or name of the yt-dlp executable |
| `-FfmpegPath` | `ffmpeg` | Path or name of the ffmpeg executable |
| `-ConfigPath` | `<OutputRoot>/ytmd-config.json` | Path to the JSON config file |

All other settings are configured interactively or loaded from the config file.

---

## Interactive Setup

When no saved config is found (or you choose not to use it), the script prompts for:

### 1. Playlist URL

Paste a full YouTube or YouTube Music playlist URL:

```
https://music.youtube.com/playlist?list=PLxxxxxx
https://www.youtube.com/playlist?list=PLxxxxxx
```

### 2. Output Root Folder

Where to save downloaded audio. Defaults to:

- **Windows:** `%USERPROFILE%\Music\YouTube Music`
- **macOS/Linux:** `~/Music/YouTube-Music`

A subfolder is created automatically using the playlist title.

### 3. Audio Format

| Choice | Format | Notes |
|--------|--------|-------|
| 1 | MP3 | Most compatible across devices and players |
| 2 | M4A | Often smaller file size; Apple-friendly |
| 3 | OPUS | Excellent quality-to-size ratio |
| 4 | FLAC | Lossless; large files |
| 5 | WAV | Lossless; very large files; no metadata support |

### 4. Audio Quality

Scale of 0–9 where 0 is the highest quality. This maps to ffmpeg's quality parameter for lossy formats (e.g., for MP3, 0 ≈ 320kbps VBR).

### 5. Overwrite Behavior

- **Skip existing** — Fastest for repeat runs; only downloads new tracks
- **Overwrite** — Re-downloads everything from scratch

### 6. Cookies File

Optional. Required for private/restricted playlists or to reduce throttling. See [Using Cookies](#using-cookies) below.

### 7. Volume Normalization

Applies EBU R128 loudness normalization (`loudnorm` filter) targeting -14 LUFS with -1.5 dBTP true peak. Recommended for playlists where tracks come from different sources with varying loudness.

### 8. Silence Trimming

Conservatively removes leading and trailing silence (threshold: -45 dB). Useful for tracks with long silent intros/outros. Disabled by default to avoid cutting intentional silence.

### 9. OPUS Options (only if OPUS format selected)

- **Copy/remux first** — Tries to extract the OPUS stream without re-encoding (fastest, lossless)
- **Fallback to transcode** — If copy/remux fails for some tracks, retries those with full OPUS transcoding

### 10. Rate Limiting Preset

| Preset | Sleep | Fragments | Rate Limit | Use Case |
|--------|-------|-----------|------------|----------|
| Fast | 0–1s | 6 | None | Small playlists, low risk |
| Balanced | 1–3s | 4 | 2 MB/s | Default; good for most use |
| Cautious | 3–7s | 2 | 1 MB/s | Large playlists or repeated use |
| Paranoid | 6–12s | 1 | 500 KB/s | Maximum safety from throttling |

---

## Configuration File

After the interactive setup, you can save your settings to `ytmd-config.json`. The file is stored in your output root folder by default.

Example config:

```json
{
  "url": "https://music.youtube.com/playlist?list=PLxxxxxx",
  "outputRoot": "/home/user/Music/YouTube-Music",
  "format": "mp3",
  "audioQuality": 0,
  "overwriteMode": "skip",
  "cookiesPath": null,
  "normalize": true,
  "removeSilence": false,
  "opusNoReencode": true,
  "opusFallbackToTranscode": true,
  "rate": {
    "sleepMin": 1,
    "sleepMax": 3,
    "concurrentFragments": 4,
    "limitRate": "2M"
  }
}
```

On subsequent runs, the script detects this file and asks if you want to reuse it. You can override the config path with `-ConfigPath`.

---

## Download Modes

### Normal Download

Downloads all tracks in the playlist. Tracks that already exist on disk (matched by video ID in the filename) are skipped when overwrite mode is set to "skip."

### Resume Failed Items Only

Compares the playlist metadata against files already on disk and downloads only the missing tracks. This is useful after a partial download due to network issues or throttling.

---

## Audio Formats

### MP3

The most universally compatible format. Album art is embedded using ID3v2.3 tags for broad player support (Windows Explorer, iTunes, Android, car stereos, etc.).

### M4A (AAC)

Good quality at lower bitrates than MP3. Native support on Apple devices and most modern players.

### OPUS

Superior compression efficiency. The two-pass mode tries to extract the original OPUS stream from YouTube without re-encoding (since YouTube often serves OPUS natively), preserving quality.

### FLAC

Lossless compression. Files are significantly larger but preserve the full audio quality of the source. Note that YouTube's source audio is lossy, so FLAC is mainly useful if you want to avoid any additional generation loss.

### WAV

Uncompressed lossless. Very large files with limited metadata support. Generally not recommended unless you have a specific need.

---

## Rate Limiting

YouTube may throttle or temporarily block downloads if too many requests are made too quickly. The rate limiting presets control three parameters:

- **Sleep interval** — Random delay between track downloads
- **Concurrent fragments** — How many chunks of a single track are downloaded in parallel
- **Rate limit** — Maximum download speed per fragment

Start with "Balanced" and move to "Cautious" or "Paranoid" if you experience HTTP 429 errors or throttling.

---

## Using Cookies

A `cookies.txt` file lets yt-dlp authenticate as your browser session, which is useful for:

- **Private or unlisted playlists** you have access to
- **Age-restricted content**
- **Reducing throttling** (authenticated sessions sometimes get higher limits)

### How to Export Cookies

1. Install a browser extension like [Get cookies.txt LOCALLY](https://chromewebstore.google.com/detail/get-cookiestxt-locally/cclelndahbckbenkjhflpdbgdldlbecc) (Chrome) or [cookies.txt](https://addons.mozilla.org/en-US/firefox/addon/cookies-txt/) (Firefox)
2. Navigate to `youtube.com` or `music.youtube.com` while logged in
3. Export cookies to a `cookies.txt` file
4. Provide the path to this file when prompted by the script

**Security note:** Your cookies file contains your session credentials. Do not share it or commit it to version control.

---

## Output Files

After a successful download, your playlist folder will contain:

| File | Description |
|------|-------------|
| `*.mp3` / `*.m4a` / etc. | Audio files with embedded metadata and album art |
| `Playlist Name.m3u` | M3U playlist file with `#EXTINF` duration and title info |
| `download-YYYYMMDD-HHMMSS.log.txt` | Full yt-dlp output log for the run |
| `failed-YYYYMMDD-HHMMSS.txt` | Report listing any tracks that failed to download |

### Filename Format

```
{index} - {artist} - {title} [{video_id}].{ext}
```

The video ID in brackets is used for resume detection — the script matches it to determine which tracks are already downloaded.

---

## Examples

### Download a playlist as MP3 with normalization

```powershell
pwsh ./Download-YTMusicPlaylist.ps1
# When prompted:
#   URL: https://music.youtube.com/playlist?list=PLxxxxxx
#   Format: 1 (mp3)
#   Quality: 0
#   Normalize: Y
#   Rate preset: 2 (Balanced)
```

### Resume a partially-completed download

```powershell
pwsh ./Download-YTMusicPlaylist.ps1
# Load saved config: Y
# Run mode: 2 (Resume failed items only)
```

### Use a custom yt-dlp binary and config path

```powershell
pwsh ./Download-YTMusicPlaylist.ps1 `
  -YtDlpPath "/usr/local/bin/yt-dlp" `
  -ConfigPath "./my-config.json"
```

### Download as OPUS with copy/remux

```powershell
pwsh ./Download-YTMusicPlaylist.ps1
# Format: 3 (opus)
# OPUS copy/remux first: Y
# Fallback to transcode: Y
```

This downloads the raw OPUS stream from YouTube without re-encoding where possible, then retries any failures with full transcoding.

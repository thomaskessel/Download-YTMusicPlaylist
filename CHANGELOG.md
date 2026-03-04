# Changelog

All notable changes to this project are documented in this file.

## [2.1.0] - 2026-03-03

### Fixed

- **Album art embedding** — ID3v2.3 tag version is now scoped to both `ffmpeg:` (audio extraction) and `EmbedThumbnail+ffmpeg:` (thumbnail embedding) postprocessors. The original version omitted ID3v2.3 from the thumbnail step; an intermediate fix applied it globally without a scope prefix, which caused non-ffmpeg postprocessors to fail with "Error opening output files: Invalid argument."

### Added

- **yt-dlp version check** — Script now checks for minimum yt-dlp version (2023.07.06) at startup and warns if the installed version is too old for the flags used.
- **Thumbnail cleanup** — Leftover `.jpg`/`.webp` files from `--write-thumbnail` are automatically removed after embedding, keeping the playlist folder clean.
- **Progress counter** — Live "X/Y tracks started" counter displayed during downloads so you can see overall progress at a glance.
- **Enhanced M3U export** — M3U files now include `#EXTINF` lines with track duration, artist, and title metadata for better player compatibility.
- **Cookies path validation** — When loading a saved config, the script now warns and clears the cookies path if the file no longer exists on disk.
- **YouTube links in failed report** — Missing track IDs in the failed-items report now include direct YouTube watch URLs for easy manual checking.

### Changed

- **Renamed `$args` to `$ytArgs`** — Avoided shadowing PowerShell's automatic `$args` variable in `Get-PlaylistInfo` and `Invoke-YtDlpDownload`, preventing potential issues with future refactoring or `[CmdletBinding()]` use.
- **Ordered menu display** — All `Read-Choice` calls now use `[ordered]@{}` dictionaries so menu items always appear in the intended order (1, 2, 3...) instead of random hashtable order.
- **Idiomatic null checks** — Rate-limiting parameter null checks now use `$null -ne $value` (constant on the left) for safer comparison under strict mode.
- **Simplified `Get-IndexDigits`** — Removed redundant first condition (`$count -lt 10`) that was already covered by the `$count -lt 100` check.
- **Pipeline error handling** — The yt-dlp download pipeline is now wrapped in try/catch so that log-write failures don't silently replace the real yt-dlp exit code.

## [2.0.3] - Previous Release

### Fixed

- Metadata fetch no longer "freezes" on huge JSON output (uses `--flat-playlist` + temp file)
- Missing/Count handling is null-safe (never calls `.Count` on non-collections)

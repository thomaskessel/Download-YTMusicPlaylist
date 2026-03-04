#requires -Version 7.0
<#
Download-YTMusicPlaylist.ps1

YouTube Music / YouTube Playlist Audio Downloader (PowerShell 7)

Features:
- Interactive menu + persistent JSON config (ytmd-config.json)
- Skip existing vs overwrite
- Download logs + failed items report
- Auto-install yt-dlp/ffmpeg (best-effort: winget/brew/apt/dnf/pacman)
- Normalize volume + conservative silence trimming (ffmpeg filters)
- Export playlist as .m3u8 with #EXTINF metadata
- Rate limiting presets to reduce throttling
- Resume failed items only (download missing IDs only)
- OPUS copy/remux first, then retry missing tracks with OPUS transcoding
- Track numbers padded based on playlist size (leading zeros)
- Thumbnail cleanup after embedding (removes leftover .jpg/.webp files)
- Progress counter showing completed/total tracks during download
- yt-dlp minimum version check

Notes:
- Downloading may be restricted by YouTube's Terms and/or local law.
  Use only for content you're authorized to download.
#>

[CmdletBinding()]
param(
  [string]$YtDlpPath = "yt-dlp",
  [string]$FfmpegPath = "ffmpeg",
  [string]$ConfigPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ── Minimum yt-dlp version required for all flags used ──
$script:MinYtDlpVersion = "2023.07.06"

# ── Helpers ──────────────────────────────────────────────

function Write-Section([string]$t) { Write-Host "`n=== $t ===" -ForegroundColor Cyan }
function Write-Info([string]$t)    { Write-Host $t -ForegroundColor Gray }
function Write-Ok([string]$t)      { Write-Host $t -ForegroundColor Green }
function Write-Warn([string]$t)    { Write-Host $t -ForegroundColor Yellow }
function Write-Bad([string]$t)     { Write-Host $t -ForegroundColor Red }

function Resolve-Exe([string]$exe) {
  if (Test-Path -LiteralPath $exe) { return (Resolve-Path -LiteralPath $exe).Path }
  return $exe
}

function Test-Command([string]$nameOrPath) {
  try { $null = Get-Command $nameOrPath -ErrorAction Stop; return $true } catch { return $false }
}

function Read-YesNo([string]$Prompt, [bool]$DefaultYes = $true) {
  $d = if ($DefaultYes) { "Y" } else { "N" }
  while ($true) {
    $inp = Read-Host "$Prompt (Y/N) [$d]"
    if ([string]::IsNullOrWhiteSpace($inp)) { return $DefaultYes }
    switch -Regex ($inp.Trim()) {
      '^(y|yes)$' { return $true }
      '^(n|no)$'  { return $false }
      default     { Write-Warn "Please enter Y or N." }
    }
  }
}

function Read-Choice {
  param(
    [string]$Prompt,
    [System.Collections.Specialized.OrderedDictionary]$Options,
    [string]$DefaultKey
  )
  while ($true) {
    Write-Host ""
    Write-Host $Prompt -ForegroundColor White
    foreach ($k in $Options.Keys) {
      $mark = if ($k -eq $DefaultKey) { "*" } else { " " }
      Write-Host ("  [{0}] {1} {2}" -f $k, $Options[$k], $mark)
    }
    $inp = Read-Host ("Choose [{0}]" -f $DefaultKey)
    if ([string]::IsNullOrWhiteSpace($inp)) { return $DefaultKey }
    if ($Options.Contains($inp)) { return $inp }
    Write-Warn "Invalid choice: $inp"
  }
}

function Read-IntInRange([string]$Prompt, [int]$Min, [int]$Max, [int]$Default) {
  while ($true) {
    $inp = Read-Host "$Prompt [$Default]"
    if ([string]::IsNullOrWhiteSpace($inp)) { return $Default }
    if ($inp -notmatch '^\d+$') { Write-Warn "Enter a number."; continue }
    $v = [int]$inp
    if ($v -lt $Min -or $v -gt $Max) { Write-Warn "Enter $Min-$Max."; continue }
    return $v
  }
}

function Safe-FileName([string]$s) {
  if (-not $s) { return "Playlist" }
  return ($s -replace '[\\/:*?"<>|]','_')
}

# ── Version check ────────────────────────────────────────

function Test-YtDlpVersion {
  param([string]$YtDlp, [string]$MinVersion)

  try {
    $raw = & $YtDlp --version 2>&1
    $ver = "$raw".Trim()
    if ($ver -match '^\d{4}\.\d{2}\.\d{2}') {
      if ($ver -lt $MinVersion) {
        Write-Warn "yt-dlp version $ver detected. Minimum recommended: $MinVersion"
        Write-Warn "Some flags (--match-filter 'id in ...', --progress-template, --retry-sleep) may not work."
        Write-Warn "Update with: yt-dlp -U  (or reinstall via your package manager)"
      } else {
        Write-Ok "yt-dlp version $ver (meets minimum $MinVersion)"
      }
    } else {
      Write-Warn "Could not parse yt-dlp version from: $ver"
    }
  } catch {
    Write-Warn "Could not determine yt-dlp version."
  }
}

# ── Dependency installer ─────────────────────────────────

function Try-Install-Dependencies {
  param([string]$YtDlp, [string]$Ffmpeg)

  $needYt = -not (Test-Command $YtDlp)
  $needFf = -not (Test-Command $Ffmpeg)
  if (-not $needYt -and -not $needFf) { return }

  Write-Section "Dependencies"
  if ($needYt) { Write-Warn "yt-dlp not found." } else { Write-Ok "yt-dlp found." }
  if ($needFf) { Write-Warn "ffmpeg not found." } else { Write-Ok "ffmpeg found." }

  if (-not (Read-YesNo "Attempt to auto-install missing dependencies now?" $true)) {
    throw "Missing dependencies. Install yt-dlp and ffmpeg, then re-run."
  }

  if ($IsWindows) {
    if (-not (Test-Command "winget")) {
      throw "winget not found. Install App Installer from Microsoft Store, or install yt-dlp/ffmpeg manually."
    }

    if ($needYt) {
      Write-Info "Installing yt-dlp via winget..."
      $ok = $false
      foreach ($id in @("yt-dlp.yt-dlp","yt-dlp")) {
        try { & winget install --id $id -e --accept-source-agreements --accept-package-agreements | Out-Host; $ok = $true; break } catch {}
      }
      if (-not $ok) { Write-Warn "Could not install yt-dlp via winget automatically." }
    }

    if ($needFf) {
      Write-Info "Installing ffmpeg via winget..."
      $ok = $false
      foreach ($id in @("Gyan.FFmpeg","FFmpeg")) {
        try { & winget install --id $id -e --accept-source-agreements --accept-package-agreements | Out-Host; $ok = $true; break } catch {}
      }
      if (-not $ok) { Write-Warn "Could not install ffmpeg via winget automatically." }
    }
  }
  elseif ($IsMacOS) {
    if (-not (Test-Command "brew")) { throw "Homebrew not found. Install brew, then: brew install yt-dlp ffmpeg" }
    if ($needYt) { & brew install yt-dlp | Out-Host }
    if ($needFf) { & brew install ffmpeg | Out-Host }
  }
  elseif ($IsLinux) {
    Write-Warn "Linux auto-install is best-effort (requires sudo)."
    $pm = $null
    foreach ($c in @("apt-get","dnf","pacman")) { if (Test-Command $c) { $pm = $c; break } }
    if (-not $pm) { throw "No supported package manager detected. Install yt-dlp and ffmpeg manually." }

    if ($pm -eq "apt-get") {
      & sudo apt-get update | Out-Host
      if ($needFf) { & sudo apt-get install -y ffmpeg | Out-Host }
      if ($needYt) { & sudo apt-get install -y yt-dlp | Out-Host }
    } elseif ($pm -eq "dnf") {
      if ($needFf) { & sudo dnf install -y ffmpeg | Out-Host }
      if ($needYt) { & sudo dnf install -y yt-dlp | Out-Host }
    } elseif ($pm -eq "pacman") {
      if ($needFf) { & sudo pacman -S --noconfirm ffmpeg | Out-Host }
      if ($needYt) { & sudo pacman -S --noconfirm yt-dlp | Out-Host }
    }
  }

  if (-not (Test-Command $YtDlp)) { throw "yt-dlp still not found after install attempt. Fix PATH or set -YtDlpPath." }
  if (-not (Test-Command $Ffmpeg)) { throw "ffmpeg still not found after install attempt. Fix PATH or set -FfmpegPath." }
}

# ── Playlist metadata ────────────────────────────────────

function Get-PlaylistInfo {
  param([string]$YtDlp, [string]$Url, [string]$CookiesPath)

  Write-Info "Fetching playlist metadata (flat playlist)..."

  $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("ytmd-playlist-{0}.json" -f ([guid]::NewGuid().ToString("N")))

  $ytArgs = @(
    "--flat-playlist",
    "--dump-single-json",
    "--yes-playlist",
    "--skip-download",
    "--no-warnings",
    "--no-progress",
    "--ignore-errors",
    "--no-abort-on-error",
    "--socket-timeout","20"
  )
  if ($CookiesPath) { $ytArgs += @("--cookies",$CookiesPath) }

  & $YtDlp @ytArgs $Url 1> $tmp 2> $null

  if (-not (Test-Path -LiteralPath $tmp) -or (Get-Item $tmp).Length -lt 10) {
    throw "Failed to fetch playlist JSON (empty output). Check URL/cookies/network."
  }

  try {
    return (Get-Content -LiteralPath $tmp -Raw | ConvertFrom-Json)
  }
  finally {
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
  }
}

# ── Audio filters ─────────────────────────────────────────

function Build-AudioFilter {
  param([bool]$Normalize, [bool]$RemoveSilence)
  $filters = New-Object System.Collections.Generic.List[string]
  if ($Normalize) { $filters.Add("loudnorm=I=-14:TP=-1.5:LRA=11") }
  if ($RemoveSilence) {
    $filters.Add("silenceremove=start_periods=1:start_duration=0.25:start_threshold=-45dB:stop_periods=1:stop_duration=0.40:stop_threshold=-45dB")
  }
  if ($filters.Count -eq 0) { return $null }
  return ($filters -join ",")
}

# ── Index / ID helpers ────────────────────────────────────

function Get-IndexDigits([int]$count) {
  if ($count -lt 100) { return 2 }
  if ($count -lt 1000) { return 3 }
  if ($count -lt 10000) { return 4 }
  return 5
}

function Get-DownloadedIdsFromFolder {
  param([string]$PlaylistFolder)

  $found = New-Object System.Collections.Generic.HashSet[string]
  $audio = Get-ChildItem -LiteralPath $PlaylistFolder -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Extension -in ".mp3",".m4a",".opus",".flac",".wav" }

  foreach ($f in $audio) {
    $m = [regex]::Match($f.Name, '\[([A-Za-z0-9_-]{6,})\]\.[^.]+$')
    if ($m.Success) { $null = $found.Add($m.Groups[1].Value) }
  }
  return $found
}

function Get-ExpectedIdsFromPlaylist {
  param([object]$PlaylistInfo)

  $expected = New-Object System.Collections.Generic.HashSet[string]
  foreach ($e in ($PlaylistInfo.entries | Where-Object { $_ -ne $null })) {
    if ($e.id) { $null = $expected.Add([string]$e.id) }
  }
  return $expected
}

function Get-MissingIds {
  param([object]$PlaylistInfo, [string]$PlaylistFolder)

  $expected = Get-ExpectedIdsFromPlaylist -PlaylistInfo $PlaylistInfo
  $found    = Get-DownloadedIdsFromFolder -PlaylistFolder $PlaylistFolder

  $missing = @()
  foreach ($id in $expected) {
    if (-not $found.Contains($id)) { $missing += $id }
  }

  return @($missing)
}

# ── Reports ───────────────────────────────────────────────

function Write-FailedItemsReport {
  param([object]$PlaylistInfo, [string]$PlaylistFolder, [string]$ReportPath)

  $missing  = @(Get-MissingIds -PlaylistInfo $PlaylistInfo -PlaylistFolder $PlaylistFolder)
  $expected = Get-ExpectedIdsFromPlaylist -PlaylistInfo $PlaylistInfo
  $found    = Get-DownloadedIdsFromFolder -PlaylistFolder $PlaylistFolder

  $expected = $expected ?? (New-Object 'System.Collections.Generic.HashSet[string]')
  $found    = $found    ?? (New-Object 'System.Collections.Generic.HashSet[string]')

  $title = $PlaylistInfo.title ?? $PlaylistInfo.playlist_title ?? "Playlist"
  $lines = New-Object System.Collections.Generic.List[string]
  $lines.Add("Playlist: $title")
  $lines.Add("Expected items: $($expected.Count)")
  $lines.Add("Downloaded items: $($found.Count)")
  $lines.Add("Missing items: $($missing.Count)")
  $lines.Add("")
  if ($missing.Count -gt 0) {
    $lines.Add("Missing IDs:")
    foreach ($id in $missing) { $lines.Add("  - $id  (https://www.youtube.com/watch?v=$id)") }
  } else {
    $lines.Add("No missing items detected.")
  }

  $lines | Set-Content -LiteralPath $ReportPath -Encoding UTF8
  return @{ Path = $ReportPath; MissingIds = $missing }
}

# ── M3U export with EXTINF ────────────────────────────────

function Export-M3U {
  param([string]$PlaylistFolder, [string]$PlaylistTitle, [object]$PlaylistInfo)

  $m3uPath = Join-Path $PlaylistFolder ("{0}.m3u" -f (Safe-FileName $PlaylistTitle))

  $files = Get-ChildItem -LiteralPath $PlaylistFolder -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Extension -in ".mp3",".m4a",".opus",".flac",".wav" } |
    Sort-Object Name

  if (-not $files) { Write-Warn "No audio files found to export to m3u."; return $null }

  # Build a lookup from video ID → entry metadata for EXTINF lines
  $entryLookup = @{}
  if ($PlaylistInfo -and $PlaylistInfo.entries) {
    foreach ($e in ($PlaylistInfo.entries | Where-Object { $_ -ne $null })) {
      if ($e.id) { $entryLookup[$e.id] = $e }
    }
  }

  $lines = New-Object System.Collections.Generic.List[string]
  $lines.Add("#EXTM3U")

  foreach ($f in $files) {
    $idMatch = [regex]::Match($f.Name, '\[([A-Za-z0-9_-]{6,})\]\.[^.]+$')
    $duration = -1
    $displayTitle = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)

    if ($idMatch.Success -and $entryLookup.ContainsKey($idMatch.Groups[1].Value)) {
      $entry = $entryLookup[$idMatch.Groups[1].Value]

      # Flat-playlist entries may not have all fields — check before accessing
      $hasDuration = $entry.PSObject.Properties.Match('duration').Count -gt 0
      $hasArtist   = $entry.PSObject.Properties.Match('artist').Count -gt 0
      $hasUploader = $entry.PSObject.Properties.Match('uploader').Count -gt 0
      $hasTitle    = $entry.PSObject.Properties.Match('title').Count -gt 0

      if ($hasDuration -and $entry.duration) { $duration = [math]::Round($entry.duration) }

      $artist = if ($hasArtist -and $entry.artist) { $entry.artist }
                elseif ($hasUploader -and $entry.uploader) { $entry.uploader }
                else { $null }

      $title = if ($hasTitle -and $entry.title) { $entry.title } else { $null }

      # Build display title from whatever metadata is available
      if ($artist -and $title) {
        $displayTitle = "$artist - $title"
      } elseif ($title) {
        $displayTitle = $title
      }
      # else: keep the filename-based displayTitle
    }

    $lines.Add("#EXTINF:$duration,$displayTitle")
    $lines.Add($f.Name)
  }

  $lines | Set-Content -LiteralPath $m3uPath -Encoding UTF8
  return $m3uPath
}

# ── Thumbnail cleanup ─────────────────────────────────────

function Remove-OrphanedThumbnails {
  param([string]$PlaylistFolder)

  $thumbs = Get-ChildItem -LiteralPath $PlaylistFolder -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Extension -in ".jpg",".jpeg",".webp",".png" -and $_.Name -match '\[([A-Za-z0-9_-]{6,})\]\.' }

  if (-not $thumbs) { return 0 }

  $removed = 0
  foreach ($t in $thumbs) {
    Remove-Item -LiteralPath $t.FullName -Force -ErrorAction SilentlyContinue
    $removed++
  }
  return $removed
}

# ── Config persistence ────────────────────────────────────

function Save-Config {
  param([string]$Path, [hashtable]$Cfg)
  $json = ($Cfg | ConvertTo-Json -Depth 8)
  $dir = Split-Path -Parent $Path
  if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
  $json | Set-Content -LiteralPath $Path -Encoding UTF8
}

function Load-Config {
  param([string]$Path)
  if (-not $Path) { return $null }
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try { return (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json) } catch { return $null }
}

# ── Core download ─────────────────────────────────────────

function Invoke-YtDlpDownload {
  param(
    [string]$YtDlp,
    [string]$Url,
    [string]$OutputRoot,
    [int]$IndexDigits,
    [string]$Format,
    [int]$AudioQuality,
    [string]$OverwriteMode,
    [string]$CookiesPath,
    [hashtable]$Rate,
    [string]$AudioFilter,
    [string]$LogPath,
    [string[]]$DownloadIdsOnly,
    [ValidateSet("normal","opus-copy")]
    [string]$OpusMode = "normal"
  )

  if (-not (Test-Path -LiteralPath $OutputRoot)) { New-Item -ItemType Directory -Path $OutputRoot | Out-Null }

  $idxFmt = "0{0}d" -f $IndexDigits

  # Build the template as a plain string — do NOT use Join-Path, which resolves
  # path separators and can mangle yt-dlp's %(...)s placeholders on Windows.
  # yt-dlp handles forward slashes correctly on all platforms.
  $root = $OutputRoot.TrimEnd('/\')
  $outputTemplate = "$root/%(playlist_title)s/%(playlist_index)${idxFmt} - %(artist,uploader)s - %(title).200B [%(id)s].%(ext)s"

  $ytArgs = @(
    "--yes-playlist"
    "--ignore-errors"
    "--no-abort-on-error"
    "--no-warnings"
    "--progress"
    "--verbose"

    # One clean line per track as it starts downloading
    "--print","before_dl:>>> [%(playlist_index,NA)s/%(n_entries,NA)s] %(title)s - %(artist,uploader)s"

    "--output", $outputTemplate

    "--windows-filenames"
    "--trim-filenames", "200"

    "--add-metadata"
    "--embed-thumbnail"
    "--write-thumbnail"
    "--convert-thumbnails","jpg"

    "--retries","10"
    "--fragment-retries","10"
    "--retry-sleep","fragment:exp=1:10"
  )

  if ($OverwriteMode -eq "skip") { $ytArgs += @("--no-overwrites","--continue") }
  else { $ytArgs += @("--force-overwrites") }

  if ($CookiesPath) { $ytArgs += @("--cookies",$CookiesPath) }

  if ($null -ne $Rate.sleepMin) { $ytArgs += @("--sleep-interval",$Rate.sleepMin.ToString()) }
  if ($null -ne $Rate.sleepMax) { $ytArgs += @("--max-sleep-interval",$Rate.sleepMax.ToString()) }
  if ($null -ne $Rate.concurrentFragments) { $ytArgs += @("--concurrent-fragments",$Rate.concurrentFragments.ToString()) }
  if ($Rate.limitRate) { $ytArgs += @("--limit-rate",$Rate.limitRate) }

  # Add per-request sleep to reduce rate-limiting risk (yt-dlp -t sleep equivalent)
  # Uses half the minimum sleep interval, with a floor of 1 second
  $requestSleep = [math]::Max(1, [math]::Floor(($Rate.sleepMin ?? 1) / 2 + 0.5))
  $ytArgs += @("--sleep-requests", $requestSleep.ToString())

  # Resume mode: instead of --match-filter with a potentially huge ID set
  # (which breaks yt-dlp's parser), use --download-archive. We write a temp
  # archive file listing already-downloaded IDs so yt-dlp skips them natively.
  $archiveTmp = $null
  if ($DownloadIdsOnly -and $DownloadIdsOnly.Count -gt 0) {
    # Build an archive of already-downloaded IDs (i.e., everything NOT in the missing list)
    $archiveTmp = Join-Path ([System.IO.Path]::GetTempPath()) ("ytmd-archive-{0}.txt" -f ([guid]::NewGuid().ToString("N")))
    $archiveLines = New-Object System.Collections.Generic.List[string]

    # Get all downloaded IDs from the playlist folder
    $playlistDir = Split-Path $outputTemplate -ErrorAction SilentlyContinue
    # We can't easily get the resolved folder here, so we derive it from OutputRoot
    # The DownloadIdsOnly set contains IDs we WANT to download (missing ones).
    # The archive should contain IDs we want to SKIP (already downloaded ones).
    # We get all expected IDs and subtract the missing ones.
    $missingSet = New-Object System.Collections.Generic.HashSet[string]
    foreach ($id in $DownloadIdsOnly) { $null = $missingSet.Add($id) }

    # Scan the output root for all playlist subfolders to find downloaded IDs
    $allDownloaded = New-Object System.Collections.Generic.HashSet[string]
    $audioFiles = Get-ChildItem -Path $OutputRoot -File -Recurse -ErrorAction SilentlyContinue |
      Where-Object { $_.Extension -in ".mp3",".m4a",".opus",".flac",".wav" }
    foreach ($f in $audioFiles) {
      $m = [regex]::Match($f.Name, '\[([A-Za-z0-9_-]{6,})\]\.[^.]+$')
      if ($m.Success) { $null = $allDownloaded.Add($m.Groups[1].Value) }
    }

    # Write already-downloaded IDs to the archive (yt-dlp format: "youtube <id>")
    foreach ($id in $allDownloaded) {
      if (-not $missingSet.Contains($id)) {
        $archiveLines.Add("youtube $id")
      }
    }

    if ($archiveLines.Count -gt 0) {
      $archiveLines | Set-Content -LiteralPath $archiveTmp -Encoding UTF8
    } else {
      # No downloaded items to skip — create empty archive so yt-dlp downloads everything
      "" | Set-Content -LiteralPath $archiveTmp -Encoding UTF8
    }

    $ytArgs += @("--download-archive", $archiveTmp)
  }

  $targetUrls = @($Url)

  # ── Audio behavior ──
  if ($Format -eq "opus" -and $OpusMode -eq "opus-copy") {
    $ytArgs += @("-f","bestaudio[acodec=opus]/bestaudio")
    $ytArgs += @("--remux-video","opus")
  } else {
    $ytArgs += @("--extract-audio","--audio-format",$Format,"--audio-quality",$AudioQuality.ToString())

    # ── Postprocessor args scoping ──
    # yt-dlp's "ffmpeg:" scope sends args to ALL postprocessors that invoke
    # ffmpeg, including Metadata (-c copy) and ThumbnailsConvertor (images).
    # This causes failures when audio-only flags hit those steps.
    #
    # Scoping rules:
    #   "ExtractAudio+ffmpeg:"       → only the audio extraction/conversion call
    #   "EmbedThumbnail+ffmpeg:"     → only the thumbnail embedding call
    #   "FFmpegMetadata+ffmpeg:"     → only the metadata writing call
    #
    # ID3v2.3 is needed by ExtractAudio (to write correct tags) and
    # EmbedThumbnail (so the cover art embeds in a compatible tag frame).
    # Audio filters (-af) must ONLY go to ExtractAudio — applying them to
    # Metadata (which uses -c copy) causes "Filtering and streamcopy cannot
    # be used together", and applying them to ThumbnailsConvertor is nonsense.

    $ytArgs += @("--postprocessor-args", "ExtractAudio+ffmpeg:-id3v2_version 3")
    $ytArgs += @("--postprocessor-args", "EmbedThumbnail+ffmpeg:-id3v2_version 3")

    if ($AudioFilter) {
      $ytArgs += @("--postprocessor-args", "ExtractAudio+ffmpeg:-af $AudioFilter")
    }
  }

  Write-Section "Download"
  Write-Info "Log: $LogPath"
  if ($OpusMode -eq "opus-copy") { Write-Warn "OPUS copy-first mode enabled (will retry missing via transcode if configured)." }
  if ($DownloadIdsOnly -and $DownloadIdsOnly.Count -gt 0) { Write-Warn "Targeting missing-only items: $($DownloadIdsOnly.Count)" }

  $logDir = Split-Path -Parent $LogPath
  if ($logDir -and -not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir | Out-Null }
  if (-not (Test-Path -LiteralPath $LogPath)) { New-Item -ItemType File -Path $LogPath -Force | Out-Null }

  # ── Run yt-dlp ──
  # Let yt-dlp write directly to the console so its carriage-return progress
  # bar works properly (single line that overwrites itself). We capture the
  # full output to the log file separately via --print-to-file if available,
  # otherwise by redirecting a copy of stderr/stdout to the log.

  $exitCode = 0
  try {
    # Build a combined argument string for logging purposes
    $argSummary = ($ytArgs + $targetUrls) -join " "
    Add-Content -LiteralPath $LogPath -Value "=== yt-dlp invocation ===" -Encoding UTF8
    Add-Content -LiteralPath $LogPath -Value $argSummary -Encoding UTF8
    Add-Content -LiteralPath $LogPath -Value "" -Encoding UTF8

    # Use a System.Diagnostics.Process so we can read stdout/stderr on
    # separate threads — one writes to console (preserving \r), the other
    # writes to the log file.
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $YtDlp
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $psi.CreateNoWindow = $true

    # Build the argument string, quoting values that contain spaces
    $escapedArgs = foreach ($a in (@($ytArgs) + @($targetUrls))) {
      if ($a -match '\s') { "`"$a`"" } else { $a }
    }
    $psi.Arguments = $escapedArgs -join " "

    $proc = [System.Diagnostics.Process]::new()
    $proc.StartInfo = $psi

    # Collect stderr lines for the log (verbose/debug/error output)
    $stderrLines = [System.Collections.Generic.List[string]]::new()
    $stderrDone = [System.Threading.ManualResetEventSlim]::new($false)

    $stderrJob = Register-ObjectEvent -InputObject $proc -EventName ErrorDataReceived -Action {
      $line = $Event.SourceEventArgs.Data
      if ($null -ne $line) { $Event.MessageData.Add($line) }
    } -MessageData $stderrLines

    $null = $proc.Start()
    $proc.BeginErrorReadLine()

    # Read stdout character-by-character so we preserve \r for progress overwrites
    $reader = $proc.StandardOutput
    $logBuffer = [System.Text.StringBuilder]::new()

    while (-not $reader.EndOfStream) {
      $ch = [char]$reader.Read()

      if ($ch -eq "`r") {
        # Carriage return: flush the current line to log, write \r to console
        if ($logBuffer.Length -gt 0) {
          Add-Content -LiteralPath $LogPath -Value $logBuffer.ToString() -Encoding UTF8 -ErrorAction SilentlyContinue
          $logBuffer.Clear() | Out-Null
        }
        [Console]::Write("`r")
      }
      elseif ($ch -eq "`n") {
        # Newline: flush and write
        $lineText = $logBuffer.ToString()
        $logBuffer.Clear() | Out-Null
        Add-Content -LiteralPath $LogPath -Value $lineText -Encoding UTF8 -ErrorAction SilentlyContinue
        [Console]::WriteLine()
      }
      else {
        $logBuffer.Append($ch) | Out-Null
        [Console]::Write($ch)
      }
    }

    # Flush any remaining buffer
    if ($logBuffer.Length -gt 0) {
      $finalLine = $logBuffer.ToString()
      Add-Content -LiteralPath $LogPath -Value $finalLine -Encoding UTF8 -ErrorAction SilentlyContinue
      [Console]::WriteLine()
    }

    $proc.WaitForExit()
    $exitCode = $proc.ExitCode

    # Write stderr (verbose/error output) to log
    Unregister-Event -SourceIdentifier $stderrJob.Name -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 200  # Let the event handler finish
    if ($stderrLines.Count -gt 0) {
      Add-Content -LiteralPath $LogPath -Value "" -Encoding UTF8
      Add-Content -LiteralPath $LogPath -Value "=== stderr ===" -Encoding UTF8
      foreach ($errLine in $stderrLines) {
        Add-Content -LiteralPath $LogPath -Value $errLine -Encoding UTF8 -ErrorAction SilentlyContinue
        # Also print errors/warnings to console
        if ($errLine -match 'ERROR:|WARNING:') {
          Write-Host $errLine -ForegroundColor Red
        }
      }
    }

    $proc.Dispose()
  } catch {
    Write-Warn "Error during download: $($_.Exception.Message)"
    $exitCode = 1
  } finally {
    # Clean up temp archive file if used
    if ($archiveTmp -and (Test-Path -LiteralPath $archiveTmp)) {
      Remove-Item -LiteralPath $archiveTmp -Force -ErrorAction SilentlyContinue
    }
  }

  return $exitCode
}

# ── Main ──────────────────────────────────────────────────

try {
  $YtDlp = Resolve-Exe $YtDlpPath
  $Ffmpeg = Resolve-Exe $FfmpegPath
  Try-Install-Dependencies -YtDlp $YtDlp -Ffmpeg $Ffmpeg
  Test-YtDlpVersion -YtDlp $YtDlp -MinVersion $script:MinYtDlpVersion

  Write-Section "YouTube Music Playlist Downloader"

  $defaultRoot = if ($IsWindows) { Join-Path $HOME "Music\YouTube Music" } else { Join-Path $HOME "Music/YouTube-Music" }

  if (-not $ConfigPath) { $ConfigPath = Join-Path $defaultRoot "ytmd-config.json" }

  $loaded = Load-Config -Path $ConfigPath
  if ($loaded) { Write-Ok "Loaded config: $ConfigPath" } else { Write-Warn "No config found (or invalid). Will prompt for settings." }

  $useConfig = $false
  if ($loaded) { $useConfig = Read-YesNo "Use saved config values?" $true }

  # ── Defaults ──
  $url = $null
  $outRoot = $defaultRoot
  $format = "mp3"
  $audioQuality = 0
  $overwriteMode = "skip"
  $cookiesPath = $null
  $normalize = $true
  $removeSilence = $false
  $rate = @{ sleepMin = 1; sleepMax = 3; concurrentFragments = 4; limitRate = "2M" }
  $opusNoReencode = $true
  $opusFallbackToTranscode = $true

  if ($useConfig) {
    $url = $loaded.url
    $outRoot = $loaded.outputRoot ?? $outRoot
    $format = $loaded.format ?? $format
    $audioQuality = [int]($loaded.audioQuality ?? $audioQuality)
    $overwriteMode = $loaded.overwriteMode ?? $overwriteMode
    $cookiesPath = $loaded.cookiesPath
    $normalize = [bool]($loaded.normalize ?? $normalize)
    $removeSilence = [bool]($loaded.removeSilence ?? $removeSilence)
    $opusNoReencode = [bool]($loaded.opusNoReencode ?? $opusNoReencode)
    $opusFallbackToTranscode = [bool]($loaded.opusFallbackToTranscode ?? $opusFallbackToTranscode)
    if ($loaded.rate) {
      $rate.sleepMin = $loaded.rate.sleepMin
      $rate.sleepMax = $loaded.rate.sleepMax
      $rate.concurrentFragments = $loaded.rate.concurrentFragments
      $rate.limitRate = $loaded.rate.limitRate
    }

    # Validate cookies path from config
    if ($cookiesPath -and -not (Test-Path -LiteralPath $cookiesPath)) {
      Write-Warn "Cookies file from config not found: $cookiesPath"
      $cookiesPath = $null
    }
  } else {
    $url = Read-Host "Paste playlist URL (music.youtube.com or youtube.com)"
    if ([string]::IsNullOrWhiteSpace($url)) { throw "No URL provided." }

    $inRoot = Read-Host "Output root folder [$outRoot]"
    if (-not [string]::IsNullOrWhiteSpace($inRoot)) { $outRoot = $inRoot }

    $formatChoice = Read-Choice -Prompt "Select audio format (default mp3)" -DefaultKey "1" -Options ([ordered]@{
      "1" = "mp3 (most compatible)"
      "2" = "m4a (often smaller / Apple-friendly)"
      "3" = "opus (great quality/size)"
      "4" = "flac (lossless, large)"
      "5" = "wav (lossless, huge)"
    })
    $format = switch ($formatChoice) {
      "1" { "mp3" }
      "2" { "m4a" }
      "3" { "opus" }
      "4" { "flac" }
      "5" { "wav" }
    }

    $audioQuality = Read-IntInRange -Prompt "Audio quality (0-9; 0 best)" -Min 0 -Max 9 -Default 0

    $overwriteChoice = Read-Choice -Prompt "If files already exist..." -DefaultKey "1" -Options ([ordered]@{
      "1" = "Skip existing (faster, safe)"
      "2" = "Overwrite (re-download everything)"
    })
    $overwriteMode = if ($overwriteChoice -eq "1") { "skip" } else { "overwrite" }

    $useCookies = Read-YesNo "Use a cookies.txt file? (restricted/private content you have access to)" $false
    if ($useCookies) {
      $cookiesPath = Read-Host "Path to cookies.txt"
      if (-not (Test-Path -LiteralPath $cookiesPath)) { throw "Cookies file not found: $cookiesPath" }
    }

    $normalize = Read-YesNo "Normalize volume (loudness normalize)?" $true
    $removeSilence = Read-YesNo "Remove leading/trailing silence (conservative)?" $false

    if ($format -eq "opus") {
      $opusNoReencode = Read-YesNo "OPUS: try copy/remux first (avoid re-encode when possible)?" $true
      if ($opusNoReencode) {
        $opusFallbackToTranscode = Read-YesNo "If some tracks fail to copy/remux, retry those tracks using Opus transcoding?" $true
      } else {
        $opusFallbackToTranscode = $true
      }
    }

    $ratePreset = Read-Choice -Prompt "Rate limiting preset" -DefaultKey "2" -Options ([ordered]@{
      "1" = "Fast: sleep 0-1s, fragments 6, no limit-rate"
      "2" = "Balanced: sleep 1-3s, fragments 4, 2M limit-rate"
      "3" = "Cautious: sleep 3-7s, fragments 2, 1M limit-rate"
      "4" = "Paranoid: sleep 6-12s, fragments 1, 500K limit-rate"
    })
    switch ($ratePreset) {
      "1" { $rate = @{ sleepMin = 0; sleepMax = 1; concurrentFragments = 6; limitRate = $null } }
      "2" { $rate = @{ sleepMin = 1; sleepMax = 3; concurrentFragments = 4; limitRate = "2M" } }
      "3" { $rate = @{ sleepMin = 3; sleepMax = 7; concurrentFragments = 2; limitRate = "1M" } }
      "4" { $rate = @{ sleepMin = 6; sleepMax = 12; concurrentFragments = 1; limitRate = "500K" } }
    }

    if (Read-YesNo "Save these settings to config file for next time?" $true) {
      $cfg = @{
        url = $url
        outputRoot = $outRoot
        format = $format
        audioQuality = $audioQuality
        overwriteMode = $overwriteMode
        cookiesPath = $cookiesPath
        normalize = $normalize
        removeSilence = $removeSilence
        opusNoReencode = $opusNoReencode
        opusFallbackToTranscode = $opusFallbackToTranscode
        rate = $rate
      }
      Save-Config -Path $ConfigPath -Cfg $cfg
      Write-Ok "Saved config: $ConfigPath"
    }
  }

  if ([string]::IsNullOrWhiteSpace($url)) { throw "No URL set (config missing url?)." }

  # ── Metadata ──
  $pi = Get-PlaylistInfo -YtDlp $YtDlp -Url $url -CookiesPath $cookiesPath
  $playlistTitle = $pi.title ?? $pi.playlist_title ?? "Playlist"
  $safeTitle = Safe-FileName $playlistTitle

  $entryCount = 0
  if ($pi.entries) { $entryCount = @($pi.entries | Where-Object { $_ -ne $null }).Count }
  if ($entryCount -le 0) { $entryCount = 99 }
  $digits = Get-IndexDigits -count $entryCount

  $playlistFolder = Join-Path $outRoot $safeTitle
  if (-not (Test-Path -LiteralPath $playlistFolder)) { New-Item -ItemType Directory -Path $playlistFolder | Out-Null }

  $modeChoice = Read-Choice -Prompt "Run mode" -DefaultKey "1" -Options ([ordered]@{
    "1" = "Normal download"
    "2" = "Resume failed items only (download missing IDs only)"
  })
  $resumeFailedOnly = ($modeChoice -eq "2")

  $audioFilter = Build-AudioFilter -Normalize:$normalize -RemoveSilence:$removeSilence

  $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
  $logPath1  = Join-Path $playlistFolder ("download-$stamp.log.txt")
  $failedPath = Join-Path $playlistFolder ("failed-$stamp.txt")

  # ── Missing-only mode ──
  $downloadIdsOnly = $null
  if ($resumeFailedOnly) {
    $missing = @(Get-MissingIds -PlaylistInfo $pi -PlaylistFolder $playlistFolder)
    Write-Ok "Current missing items: $($missing.Count)"
    if ($missing.Count -eq 0) {
      Write-Ok "Nothing to resume. Exiting."
      exit 0
    }
    $downloadIdsOnly = $missing
  }

  Write-Section "Summary"
  Write-Host "Playlist:     $playlistTitle"
  Write-Host "Tracks:       $entryCount"
  Write-Host "Output:       $playlistFolder"
  Write-Host "Format:       $format"
  Write-Host "Quality:      $audioQuality"
  Write-Host "Mode:         " -NoNewline; Write-Host ($(if ($resumeFailedOnly) { "resume failed-only" } else { "normal" })) -ForegroundColor White
  Write-Host "Overwrite:    $overwriteMode"
  Write-Host "Track digits: $digits (from $entryCount items)"
  Write-Host "Normalize:    $normalize"
  Write-Host "Silence trim: $removeSilence"
  if ($format -eq "opus") {
    Write-Host "OPUS copy:    $opusNoReencode"
    Write-Host "OPUS retry:   $opusFallbackToTranscode"
  }
  Write-Host "Rate-limit:   sleep $($rate.sleepMin)-$($rate.sleepMax)s, fragments $($rate.concurrentFragments), limit-rate $($rate.limitRate ?? 'none')"
  if ($cookiesPath) { Write-Host "Cookies:      $cookiesPath" }

  if (-not (Read-YesNo "Start download now?" $true)) { Write-Warn "Cancelled."; exit 0 }

  # ── PASS 1 ──
  $opusMode = "normal"
  if ($format -eq "opus" -and $opusNoReencode) { $opusMode = "opus-copy" }

  $exitCode1 = Invoke-YtDlpDownload `
    -YtDlp $YtDlp `
    -Url $url `
    -OutputRoot $outRoot `
    -IndexDigits $digits `
    -Format $format `
    -AudioQuality $audioQuality `
    -OverwriteMode $overwriteMode `
    -CookiesPath $cookiesPath `
    -Rate $rate `
    -AudioFilter $audioFilter `
    -LogPath $logPath1 `
    -DownloadIdsOnly $downloadIdsOnly `
    -OpusMode $opusMode

  # ── PASS 2 (OPUS fallback retry) ──
  $exitCode2 = 0
  if ($format -eq "opus" -and $opusNoReencode -and $opusFallbackToTranscode) {
    $missingAfter1 = @(Get-MissingIds -PlaylistInfo $pi -PlaylistFolder $playlistFolder)
    if ($missingAfter1.Count -gt 0) {
      Write-Section "OPUS fallback retry"
      Write-Warn "Copy/remux did not produce files for $($missingAfter1.Count) tracks. Retrying those with Opus transcoding..."

      $stamp2 = Get-Date -Format "yyyyMMdd-HHmmss"
      $logPath2 = Join-Path $playlistFolder ("download-opus-fallback-$stamp2.log.txt")

      $exitCode2 = Invoke-YtDlpDownload `
        -YtDlp $YtDlp `
        -Url $url `
        -OutputRoot $outRoot `
        -IndexDigits $digits `
        -Format "opus" `
        -AudioQuality $audioQuality `
        -OverwriteMode "skip" `
        -CookiesPath $cookiesPath `
        -Rate $rate `
        -AudioFilter $audioFilter `
        -LogPath $logPath2 `
        -DownloadIdsOnly $missingAfter1 `
        -OpusMode "normal"

      Write-Ok "OPUS fallback log: $logPath2"
    } else {
      Write-Ok "No missing tracks after Opus copy/remux. No fallback needed."
    }
  }

  # ── Post-processing ──
  Write-Section "Post-processing"

  # Clean up leftover thumbnail files
  $thumbsRemoved = Remove-OrphanedThumbnails -PlaylistFolder $playlistFolder
  if ($thumbsRemoved -gt 0) { Write-Ok "Cleaned up $thumbsRemoved leftover thumbnail file(s)." }

  $postFailed = Write-FailedItemsReport -PlaylistInfo $pi -PlaylistFolder $playlistFolder -ReportPath $failedPath
  if ($postFailed -and $postFailed.Path) { Write-Ok "Failed-items report: $($postFailed.Path)" } else { Write-Warn "Failed-items report was not created (see above errors)." }

  $m3u = Export-M3U -PlaylistFolder $playlistFolder -PlaylistTitle $playlistTitle -PlaylistInfo $pi
  if ($m3u) { Write-Ok "M3U exported: $m3u" }

  Write-Section "Done"
  Write-Ok "Primary log: $logPath1"
  $finalExit = if ($exitCode1 -ne 0) { $exitCode1 } elseif ($exitCode2 -ne 0) { $exitCode2 } else { 0 }

  if ($finalExit -eq 0) { Write-Ok "Success." } else { Write-Warn "Completed with exit code $finalExit. See logs + failed report." }
  exit $finalExit
}
catch {
  Write-Bad $_.Exception.Message
  exit 1
}

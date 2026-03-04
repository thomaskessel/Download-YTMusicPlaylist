# Contributing

Contributions are welcome! Here's how to get involved.

## Reporting Issues

If you encounter a bug or have a feature request, please open an issue with:

- Your PowerShell version (`$PSVersionTable.PSVersion`)
- Your yt-dlp version (`yt-dlp --version`)
- Your OS (Windows, macOS, Linux distribution)
- The full error message or unexpected behavior
- Steps to reproduce the issue

## Submitting Changes

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/my-improvement`)
3. Make your changes
4. Test with at least one playlist in MP3 and one other format
5. Commit with a clear message describing the change
6. Push to your fork and open a Pull Request

## Code Style

- Use PowerShell 7 features (null coalescing `??`, ternary `? :`, etc.)
- Keep `Set-StrictMode -Version Latest` and `$ErrorActionPreference = "Stop"`
- Use `[ordered]@{}` for any hashtable displayed to users
- Avoid shadowing automatic variables (`$args`, `$input`, `$this`, etc.)
- Use `$null -ne $variable` (constant on the left) for null comparisons
- Add comments for non-obvious logic, especially yt-dlp flag interactions

## Testing Checklist

Before submitting a PR, verify:

- [ ] Script runs on a fresh PowerShell 7 session without errors
- [ ] MP3 downloads include embedded album art
- [ ] M3U export includes `#EXTINF` lines
- [ ] Resume mode correctly identifies and re-downloads only missing tracks
- [ ] Config save/load round-trips correctly
- [ ] Thumbnail cleanup removes `.jpg` files after embedding
- [ ] No leftover temp files in system temp directory

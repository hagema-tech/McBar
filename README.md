# McBar

Lightweight native **macOS menu bar system monitor** written in Swift for **Apple Silicon (M1 / M2 / M3 / M4)** — a fast, zero-bloat, free open-source alternative to iStat Menus and Stats.

Monitor real-time **CPU, GPU, RAM, SSD Storage, Network Speed, and Thermal Sensors** directly from your macOS menu bar without `sudo` and using only ~15–25 MB of RAM.

## Screenshots
| Storage & Disk Audit | Thermal Sensors & Top Processes | Dashboard |
| :---: | :---: | :---: |
| <img src="assets/storage.jpg" width="260" alt="McBar Storage & Menu Bar"> | <img src="assets/temperature.jpg" width="260" alt="McBar Thermal Sensors"> | <img src="assets/dashboard.jpg" width="320" alt="McBar Dashboard"> |

## Highlights
- **6 Independent Menu Bar Modules:** `TEMP`, `CPU`, `GPU`, `RAM`, SSD Storage (`F:` / `U:`), and Network Speed (`U:` / `D:`).
- **3-Tier Color Alert Levels:** Automatic visual indicators across all modules — Normal, Warning (Yellow), and Critical (Red).
- **On-Demand Process & Storage Audit:** Top 10 and full (`All`) lists with native app icons for CPU, GPU (Metal `IOAccelerator`), Memory (`App / Wired / Compressed / Swap`), Network (`nettop`), and Storage (`mdls` + one-shot manual directory `Scan` with Finder reveal).
- **Zero Background Bloat:** Hardware telemetry runs on a dedicated background queue with single-flight guards; process inspection runs strictly on-demand while a popover is open.
- **Native macOS UX:** Instant zero-highlight click, `Cmd + Drag` menu bar reordering, dual language (`English` / `Indonesia`), global font family (`System`, `Rounded`, `Mono`, `Serif`) & font size (`Small`, `Default`, `Large`), adaptive Light/Dark mode, Launch at Login, and hidden from Dock / `Cmd + Tab`.

## Requirements
- macOS 14.0 (Sonoma) or later
- Apple Silicon (`arm64` — M1, M2, M3, M4)

## Installation

### Download Release
1. Download `McBar-1.0.0.zip` from [GitHub Releases](https://github.com/hagema-tech/McBar/releases).
2. Unzip and move `McBar.app` into `/Applications`.
3. Open `McBar.app` (on first launch, right-click → Open if prompted by Gatekeeper).

### Build from Source
```bash
git clone https://github.com/hagema-tech/McBar.git
cd McBar
./Scripts/build.sh
cp -R build/McBar.app /Applications/
open /Applications/McBar.app
```

### Homebrew Cask (Tap)
A ready-to-use Homebrew Cask formula is included at [`Casks/mcbar.rb`](Casks/mcbar.rb). After publishing `dist/McBar-1.0.0.zip` to GitHub Releases and adding `Casks/mcbar.rb` to a `homebrew-tap` repository:
```bash
brew install --cask hagema-tech/tap/mcbar
```

## Project Structure
```text
McBar/
├── Casks/mcbar.rb              # Homebrew Cask formula
├── Resources/AppIcon.icns      # macOS application icon
├── Scripts/
│   ├── build.sh                # Compile release McBar.app -> build/McBar.app
│   ├── release.sh              # Package dist/McBar-1.0.0.zip + SHA256
│   └── generate-icon.swift     # Vector icon generator
├── Sources/
│   ├── SystemMonitor.swift     # Mach, IOKit, IOHID, getifaddrs & audit readers
│   ├── MenuBarRenderer.swift   # 2-row Retina menu bar renderer & alert levels
│   ├── PopoverView.swift       # Per-module popovers, Dashboard & Settings
│   └── main.swift              # AppDelegate & NSStatusItem lifecycle
├── LICENSE
└── README.md
```

## License
MIT License — see [LICENSE](LICENSE).

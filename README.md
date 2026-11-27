# MarkItDown GUI

A tiny native macOS app: **drop a file, get a Markdown file on your Desktop.**

It is a simple front end for Microsoft's [MarkItDown](https://github.com/microsoft/markitdown),
which converts Word, PDF, PowerPoint, Excel, HTML and many other formats to Markdown.
You don't need Python or MarkItDown installed: the app sets up its own private copy
the first time you open it.

- Drag and drop one or more files onto the window or the Dock icon
- `report.pdf` → `~/Desktop/report.md` (existing files are never overwritten: `report 2.md`, `report 3.md`, …)
- Batch progress ("Converting 2 of 5") and a list of recent conversions with "Show in Finder"
- Native SwiftUI, light and dark mode, VoiceOver and keyboard friendly

## Requirements

- macOS 14 (Sonoma) or later, Apple silicon or Intel
- Xcode Command Line Tools (to build the app). Install them with `xcode-select --install`
- An internet connection on first launch, and about 400 MB of free disk space for the engine

## Install

```bash
git clone https://github.com/Xelaflash/markitdown-gui.git
cd markitdown-gui
./install.sh
```

`install.sh` checks the requirements, downloads a pinned version of
[uv](https://github.com/astral-sh/uv) (and verifies its checksum), builds the app,
and copies it to `~/Applications/MarkItDown GUI.app`.

To update later: `git pull` and run `./install.sh` again.

## First launch

Open **MarkItDown GUI** from `~/Applications` (or Spotlight).

The first time, the app shows **"Setting up MarkItDown"** while it installs its engine
(Python + MarkItDown) into `~/Library/Application Support/markitdown-gui/`.
This takes about a minute and only happens once. If it fails (for example, no internet),
fix the problem and click **Retry**. **Copy Log** copies the details for troubleshooting.

macOS will ask once for permission to save files to your Desktop. Click **Allow**.

## Usage

| To… | Do this |
|---|---|
| Convert files | Drop them on the window, or on the app's Dock icon (works even if the app is closed) |
| Choose files instead | Click the drop zone, or press **⌘O** (multiple selection works) |
| Follow progress | A bar shows "Converting 2 of 5", the current file and how long it has been running |
| Find a result | Click the magnifying glass next to it (**Show in Finder**) |
| Reset the engine | **Engine → Reinstall Engine…** |
| See the engine files | **Engine → Open Engine Folder** |

Files are converted one at a time, in the order you added them. If a file can't be
converted (unsupported or corrupt), the app shows MarkItDown's error and does not
create an empty `.md` file.

Supported formats are whatever MarkItDown supports: PDF, Word (`.docx`), PowerPoint (`.pptx`),
Excel (`.xlsx`, `.xls`), HTML, CSV, JSON, XML, EPUB, ZIP, images (metadata), Outlook `.msg`, and more.

## Uninstall

1. Delete `~/Applications/MarkItDown GUI.app`
2. Delete the engine folder: `~/Library/Application Support/markitdown-gui`

```bash
rm -rf ~/Applications/"MarkItDown GUI.app" ~/Library/Application\ Support/markitdown-gui
```

Nothing else is written to your system.

## Troubleshooting

- **`install.sh` says the Command Line Tools are missing**: run `xcode-select --install`, then run `./install.sh` again.
- **Setup fails on first launch**: check your internet connection and click **Retry**. Behind a corporate proxy, the app uses the proxy variables (`HTTPS_PROXY`, …) from its launch environment and trusts certificates from your macOS keychain.
- **"Setup failed" keeps happening**: use **Engine → Reinstall Engine…**, or delete `~/Library/Application Support/markitdown-gui` and reopen the app.
- **Nothing appears on the Desktop**: make sure you allowed Desktop access in **System Settings → Privacy & Security → Files and Folders → MarkItDown GUI**.
- **"Checksum mismatch" during install**: the uv download was corrupt or altered. Try again. If it persists, don't override it: open an issue.
- **macOS says the app can't be opened**: this only happens if the `.app` was downloaded from somewhere rather than built locally. Build it yourself with `./install.sh`.
- **Check the engine from Terminal**:
  ```bash
  ~/Library/Application\ Support/markitdown-gui/bin/markitdown --version
  ```

## How it works

```
 MarkItDown GUI.app                       ~/Library/Application Support/markitdown-gui/
 ├─ SwiftUI app ──(first launch)──▶ uv ──▶ python/          uv-managed Python 3.12
 └─ Resources/uv                           tools/           markitdown[all] environment
                                           bin/markitdown

 dropped file ──▶ bin/markitdown <file> -o <temp>.md ──▶ ~/Desktop/<name>.md
```

- The app bundles a single binary, **uv**, downloaded at build time and verified against
  the SHA-256 checksums in `versions.env`.
- On first launch, uv installs Python and `markitdown[all]` into the engine folder with an
  explicit environment (`UV_PYTHON_INSTALL_DIR`, `UV_TOOL_DIR`, `UV_TOOL_BIN_DIR`, `UV_CACHE_DIR`,
  managed Python only, no config files), so it never touches your own Python setup, `~/.local` or `~/.cache`.
- Each conversion runs the `markitdown` command-line tool. The output goes to a temporary file
  first and is moved to the Desktop only if it succeeded and contains text.
- MarkItDown doesn't report progress inside a single file, so progress is shown per file
  (with elapsed time for the current one).
- The app is not sandboxed (a sandboxed app can't run other programs) and is signed ad hoc
  at build time. Locally built apps are not quarantined, so Gatekeeper doesn't block them.

### Why this design

- **SwiftUI + Swift Package Manager**: native look, tiny app, plain-text project that builds
  with the Command Line Tools only (no Xcode project).
- **uv instead of bundling Python**: the app stays small (about 30 MB instead of 200+ MB), the engine
  is isolated from your system, and updating MarkItDown means changing one line.
- **Pinned versions**: uv, Python and MarkItDown versions are pinned in `versions.env` and
  only change deliberately.

## Repository layout

```
markitdown-gui/
├── Package.swift                 # Swift package (app + tests)
├── Sources/MarkItDownGUI/
│   ├── App.swift                 # App entry, window, menus, Dock-drop handling
│   ├── RootView.swift            # Switches between setup and drop zone
│   ├── SetupView.swift           # First-run install progress and errors
│   ├── DropZoneView.swift        # Drop area, batch progress, recent conversions
│   ├── ConversionStore.swift     # FIFO conversion queue and job states
│   ├── EngineManager.swift       # uv bootstrap, health check, reinstall
│   ├── Converter.swift           # Runs markitdown, picks the output name
│   ├── ProcessRunner.swift       # Runs child processes off the main thread
│   └── Paths.swift               # Engine, bundled uv and Desktop paths
├── Tests/MarkItDownGUITests/     # Unit tests (output naming, error messages)
├── Resources/
│   ├── Info.plist                # Bundle info, Dock-drop document types
│   └── AppIcon.icns
├── scripts/
│   ├── fetch-uv.sh               # Download pinned uv, verify SHA-256 → build/uv
│   ├── build-app.sh              # swift build → .app bundle → ad-hoc sign
│   └── make-icon.swift           # Regenerates AppIcon.icns
├── install.sh                    # One-step build and install for users
├── versions.env                  # Pinned uv / Python / MarkItDown versions + checksums
├── licenses/                     # uv and MarkItDown license texts
├── LICENSE                       # MIT
├── THIRD_PARTY_NOTICES.md
└── .github/workflows/build.yml   # CI: test and build on macOS
```

## Development

```bash
./scripts/fetch-uv.sh            # once: download uv into build/
swift test                       # run unit tests
./scripts/build-app.sh           # build build/MarkItDown GUI.app
open "build/MarkItDown GUI.app"
```

**Updating MarkItDown or uv:** edit `versions.env`.
For uv, copy both checksums from the official release's `*.tar.gz.sha256` files
(`https://github.com/astral-sh/uv/releases/tag/<version>`). Rebuild with `./install.sh`.
On next launch, the app sees that the installed MarkItDown version doesn't match and reinstalls the engine.

**Changing the icon:** edit `scripts/make-icon.swift` and run `swift scripts/make-icon.swift`.

## License

MIT. See [LICENSE](LICENSE).
This app uses [MarkItDown](https://github.com/microsoft/markitdown) (MIT, Microsoft) and
[uv](https://github.com/astral-sh/uv) (MIT / Apache-2.0, Astral). See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

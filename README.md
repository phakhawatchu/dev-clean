# DevClean

A native SwiftUI storage inspector for Mac developers. See where builds and dependencies accumulate, compare scans, and review individual folders before moving them to Trash.

## Install

[Download DevClean 1.0.0](https://github.com/phakhawatchu/dev-clean/releases/tag/v1.0.0) for **Apple silicon, macOS 14 or newer**. Download the ZIP and its matching SHA-256 file into the same directory. From that directory run the following commands.

```sh
shasum -a 256 -c DevClean-1.0.0-arm64.zip.sha256
ditto -x -k DevClean-1.0.0-arm64.zip .
codesign --verify --deep --strict --verbose=2 DevClean.app
codesign -dv --verbose=4 DevClean.app
```

The app has an **Apple Development** signature (team M3YSQ6WG85). It lacks Developer ID distribution signing and notarization. Signature verification checks integrity and does not guarantee Gatekeeper acceptance. Move the app to Applications and open it. If blocked, verify the download and decide whether to trust it before using System Settings → Privacy & Security → Open Anyway if available. Alternatively build locally. Leave system security protections enabled.

## Explore storage

DevClean scans on launch. Choose **Add projects folder** for a trusted source tree. The Projects view groups Node and Cargo artifacts by parent path. Filter by category, path or inactivity, and reveal any result in Finder. Check Scan notes for missing paths, tools or permissions. Standard locations only, with no elevated access or project scripts.

| Source | What appears |
| --- | --- |
| Xcode | Individual directories under ~/Library/Developer/Xcode/DerivedData, including shared caches |
| Simulators | Local device directories for unavailable UUIDs from xcrun simctl list devices --json, inventory only |
| Docker | Build Cache size and reclaimable estimate from docker system df in the active context, inventory only and excluded from local totals |
| Homebrew | ~/Library/Caches/Homebrew |
| npm | ~/.npm/_cacache |
| pnpm | ~/Library/pnpm/store and ~/.local/share/pnpm/store |
| Node | node_modules beside a regular package.json |
| Cargo | target beside Cargo.toml with .rustc_info.json or CACHEDIR.TAG |

Docker and Xcode queries depend on local tools and may contact their configured services. No prune or simulator deletion commands run. Custom cache locations, hidden project directories, app bundles and linked directories are skipped. Tool detection checks common installation paths and may miss version managers.

Sizes are allocated blocks (512 bytes each), with hard links credited to the first measured folder. APFS shared extents, snapshots, external links and files changing during a scan can make actual recovery smaller. A project’s activity date uses the latest observed modification in its visible tree and artifacts. Other rows use the newest modification within the artifact. The 90-day indicator estimates inactivity, never whether data is safe to remove.

Scan history retains the last 100 local totals and project roots in user defaults, filtered by the current root. Changing permissions or cache availability can affect comparisons. Optional alerts check the home volume every five minutes while running and show an in-app warning below 10 GB.

## Cleanup boundaries

Nothing starts selected. Review includes selected items hidden by filters. Quit builds and package managers, inspect every path, then confirm. Entire folders move to the home volume’s Trash with unique suffixes. Restore manually by moving the folder back and removing its suffix. **Emptying Trash is irreversible** and is left to you. Cached downloads or custom files may be irreplaceable.

DevClean reopens directories without following symlinks, checks a tree metadata fingerprint and project markers, and uses an exclusive descriptor-relative rename. Changed, inaccessible or cross-volume targets can fail independently. There is no permanent-delete fallback. The check and move are separate operations, so use trusted trees without concurrent writers. Some macOS privacy settings restrict Trash access.

## Build and test

Use Xcode with Swift 6 or later and the macOS SDK. No package dependencies. The packaging script builds arm64 and generates the icon locally with AppKit.

```sh
swift test
Scripts/package.sh
dist/DevClean.app/Contents/MacOS/DevClean --smoke
```

Tests use isolated temporary directories and a mock Trash. Smoke mode opens the UI for two seconds without scanning. Packaging uses ad hoc signing by default. Set SIGN_IDENTITY to a local signing identity for certificate signing. Outputs are under dist/.

## License

DevClean is licensed under the [MIT License](LICENSE).

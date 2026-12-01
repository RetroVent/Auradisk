<img width="2816" height="1600" alt="cover" src="https://github.com/user-attachments/assets/86a78277-fd91-4273-b3f7-05edac1f82d4" />


# AuraDisk

A fast, native macOS disk space analyzer built in **Swift**, **SwiftUI**, **AppKit**, and low-level **Darwin / APFS** APIs—inspired by DaisyDisk, with built-in duplicate detection, semantic category coloring, APFS snapshot inspection, and zero third-party dependencies.

**macOS 14.0+ (Apple Silicon & Intel Universal)** · **Free & Open Source** · **100% Offline (Zero Telemetry)**

---

## Download & Install

> **[Download AuraDisk v1.0.0 (.dmg)](https://github.com/RetroVent/Auradisk/releases/download/v1.0.0/AuraDisk-1.0.0-macOS-universal.dmg)** · [All Downloads & Checksums](https://github.com/RetroVent/Auradisk/releases/latest) · [ZIP Archive](https://github.com/RetroVent/Auradisk/releases/download/v1.0.0/AuraDisk-1.0.0-macOS-universal.zip)

1. **Download** [`AuraDisk-1.0.0-macOS-universal.dmg`](https://github.com/RetroVent/Auradisk/releases/download/v1.0.0/AuraDisk-1.0.0-macOS-universal.dmg) and open it.
2. **Drag `AuraDisk.app` into the `Applications` folder** inside the disk image window.
3. **First Launch (macOS Gatekeeper):** Because AuraDisk is a free indie open-source app without a paid Apple Developer ID certificate, macOS may show *"AuraDisk cannot be opened because Apple cannot check it for malicious software"* the first time you open it:
   - Click **Done** (or **Cancel**).
   - Open **System Settings ▸ Privacy & Security**, scroll down to **Security**, and click **Open Anyway** next to **AuraDisk**.
   - *(Optional Terminal shortcut: `xattr -dr com.apple.quarantine /Applications/AuraDisk.app`)*
4. **Recommended — Enable Full Disk Access** so AuraDisk can inspect protected folders (`Mail`, `Messages`, `Safari`, and Time Machine metadata) instead of grouping them under *Hidden & Other Container Space*:
   - Click **APFS & Access** in AuraDisk's top-right toolbar ▸ **Open Full Disk Access Settings** ▸ toggle **AuraDisk** on, then click **Rescan**.

---

## Features

- **High-Speed Kernel Scanning (`getattrlistbulk`)**: Reads entry metadata, allocated physical block sizes, modification dates, hidden flags, link counts, and 64-bit APFS file IDs in 64 KB batches per syscall, with automatic `FileManager` fallback for network/FUSE volumes.
- **Accurate APFS & Hard-Link Accounting**:
  - Deduplicates hard-linked files (`nlink > 1`) and directory inodes by `(dev_t, fileID)`.
  - Respects `ATTR_FILE_ALLOCSIZE == 0` for sparse and cloud-evicted files.
  - Handles macOS XNU virtual VFS path-resolution aliases (`/.nofollow`, `/.resolve`, `/.vol`) and APFS firmlink boundaries (`/System/Volumes/Data` vs `/System/Volumes/Preboot`, `/Volumes/Recovery`, `/private/var/vm`).
- **Interactive Multi-Ring Sunburst Chart**:
  - Rendered via SwiftUI `Canvas` with up to 5 concentric rings, hover highlighting, curved/inner arc labels, and automatic folding of tiny tail items into **Smaller Objects**.
  - Toggle between **Hierarchy Hue** and **File Category** color palettes, plus **Show Free Space** and **Show Hidden** toggles.
- **Synchronized File Browser & Search**:
  - Clickable breadcrumb bar, live search, category distribution bar, and instant filter pills (`All`, `100 MB+`, `Dev & Caches`, `Media`, `Archives`, `Restricted`).
  - Quick Look (`⌘Y`), Reveal in Finder, drag-and-drop folder scanning, and drag-to-Collector staging.
- **Safe Collector Deletion Flow**:
  - Ancestor/descendant deduplication when staging items.
  - System path (`/System`, `/usr`, `/bin`, `/sbin`, `/Library/Apple`, etc.) and read-only volume guardrails.
  - **Move to Trash** by default, or **Delete Permanently** gated behind explicit confirmation and a cancellable 5-second countdown.
  - In-place tree pruning and ancestor size recalculation after deletion without requiring a full rescan.
- **3-Stage Duplicate File Inspector**:
  - Groups by exact byte size → hashes 4 KB head + 4 KB tail → verifies full streaming `SHA-256` (`CryptoKit`), with one-click staging (**Keep Newest** or **Keep Oldest**).
- **APFS, Purgeable Space & Full Disk Access Diagnostics**:
  - Displays mounted volume hardware/bus metadata via `DiskArbitration`, macOS purgeable space, APFS local snapshots (`fs_snapshot_list` / `tmutil`), restricted folder list, a copyable `tmutil` cleanup script, and a one-click deep link to **System Settings ▸ Privacy & Security ▸ Full Disk Access**.
- **Export Reports**: Export scanned trees to CSV or JSON.

---

## Security & Privacy

- **100% Offline & Local:** Zero network calls, zero telemetry, zero analytics, and zero third-party packages.
- **Deletion Safety Guardrails:** System directories (`/System`, `/usr`, `/bin`, `/sbin`, `/etc`, `/private/etc`, `/private/var/db`, `/Library/Apple`, `/Applications`, `/Users`, your home folder), read-only volumes, and symlink-resolved aliases targeting protected paths are blocked both at staging and immediately before deletion.
- **Trash First:** Uses **Move to Trash** by default; **Delete Permanently** requires explicit confirmation plus a cancellable 5-second countdown.
- **Safe Exports & Reports:** CSV exports neutralize formula prefixes (`=`, `+`, `-`, `@`), and Time Machine snapshot cleanup commands strictly validate timestamp tokens before generating Terminal snippets.
- **Verify Downloads:** Every GitHub release includes a `SHA256SUMS.txt` file so you can verify your `.dmg` or `.zip` (`shasum -a 256 -c SHA256SUMS.txt`).

---

## Architecture

```text
AuraDisk/
├── Package.swift
├── scripts/
│   └── build_app.sh                   # Release build + vector .icns generator + codesigned .app bundler
├── Sources/
│   ├── AuraDiskCore/                  # Platform & engine library (zero UI dependencies)
│   │   ├── Models/                    # FileNode, VolumeInfo, ScanProgress, FileCategory
│   │   ├── Scanner/                   # BulkDirectoryReader, DiskScanner, SpecialSpaceAnalyzer
│   │   ├── Analysis/                  # SunburstLayout, DuplicateDetector, ExportService
│   │   └── Collector/                 # CollectorStore (staging, safety guardrails, deletion)
│   └── AuraDisk/                      # Native SwiftUI + AppKit macOS desktop app
│       ├── ViewModels/                # WorkspaceViewModel
│       ├── Views/                     # VolumeSidebarView, SunburstChartView, FileHierarchyView,
│       │                              # CollectorDockView, DuplicatesSheetView, FullDiskAccessSheetView
│       └── Utilities/                 # ByteFormatters, QuickLookHelper
└── Tests/
    └── AuraDiskCoreTests/             # Swift Testing suite (20 tests across 6 suites)
```

---

## Building & Running Locally

**Requirements:** macOS 14.0+ and Xcode or Apple Command Line Tools (Swift 5.10+ toolchain).

### Build, Install & Package `.app` / `.dmg`
```bash
# Build Universal (arm64 + x86_64) AuraDisk.app and install to ~/Applications/AuraDisk.app
./scripts/build_app.sh
open ~/Applications/AuraDisk.app

# Also generate .dmg, .zip, and SHA256SUMS.txt in build/release/
./scripts/build_app.sh --package
```

### Run Unit & Benchmark Tests
With full Xcode installed:
```bash
swift test
```

With Command Line Tools only (without full Xcode):
```bash
swift test \
  --sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
  -Xswiftc -load-plugin-library \
  -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
```

---

## Engineering Notes & Lessons Learned

Built using an agentic engineering workflow paired with hands-on systems QA on a real 256 GB Apple Silicon Mac:
1. **`/.nofollow` VFS Alias Overcounting**: Initial `/` scans reported `469 GB` on a `256 GB` SSD because macOS XNU exposes `/.nofollow` and `/.resolve` at `/` that resolve back to the root VFS tree. Skipping VFS alias paths and deduplicating directory inodes `(st_dev, st_ino)` eliminated multi-traversal completely.
2. **APFS Container Splits & TCC**: Comparing output side-by-side against DaisyDisk surfaced how macOS separates `/System/Volumes/Data` (firmlinked user data), `/System/Volumes/Preboot`, `/Volumes/Recovery`, and TCC-protected user containers (requiring **Full Disk Access**).
3. **Sunburst 100% Invariant**: Synthetic nodes (`Purgeable Space`, `Hidden & Other Container Space`) are folded into the root total so ring arcs sweep cleanly to 360° without overlap.

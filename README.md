<img width="2816" height="1600" alt="cover" src="https://github.com/user-attachments/assets/86a78277-fd91-4273-b3f7-05edac1f82d4" />


# AuraDisk

A fast, native macOS disk space analyzer built in **Swift**, **SwiftUI**, **AppKit**, and low-level **Darwin / APFS** APIs—inspired by DaisyDisk, with built-in duplicate detection, semantic category coloring, APFS snapshot inspection, and zero third-party dependencies.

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
    └── AuraDiskCoreTests/             # Swift Testing suite (17 tests across 6 suites)
```

---

## Building & Running Locally

**Requirements:** macOS 14.0+ (Apple Silicon `arm64` / Swift 5.10+ toolchain).

### Run Unit & Benchmark Tests
```bash
swift test \
  --sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
  -Xswiftc -load-plugin-library \
  -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
```

*(If you have full Xcode active rather than CommandLineTools, `swift test` and `swift build` work directly without the `--sdk` / `-load-plugin-library` flags.)*

### Build & Install `AuraDisk.app`
```bash
./scripts/build_app.sh
open ~/Applications/AuraDisk.app
```

---

## Engineering Notes & Lessons Learned

Built using an agentic engineering workflow paired with hands-on systems QA on a real 256 GB Apple Silicon Mac:
1. **`/.nofollow` VFS Alias Overcounting**: Initial `/` scans reported `469 GB` on a `256 GB` SSD because macOS XNU exposes `/.nofollow` and `/.resolve` at `/` that resolve back to the root VFS tree. Skipping VFS alias paths and deduplicating directory inodes `(st_dev, st_ino)` eliminated multi-traversal completely.
2. **APFS Container Splits & TCC**: Comparing output side-by-side against DaisyDisk surfaced how macOS separates `/System/Volumes/Data` (firmlinked user data), `/System/Volumes/Preboot`, `/Volumes/Recovery`, and TCC-protected user containers (requiring **Full Disk Access**).
3. **Sunburst 100% Invariant**: Synthetic nodes (`Purgeable Space`, `Hidden & Other Container Space`) are folded into the root total so ring arcs sweep cleanly to 360° without overlap.

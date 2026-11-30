# Implementation Plan: AuraDisk — Native macOS Disk Space Analyzer

## Overview
AuraDisk is a native macOS disk space analyzer built with Swift, SwiftUI, AppKit, and low-level Darwin/APFS APIs (`getattrlistbulk`, `fs_snapshot_list`, `DiskArbitration`, `CryptoKit`), designed to be faster, cleaner, and more capable than DaisyDisk while maintaining strict safety guardrails.

## Architecture Decisions
- **Swift Package Manager (`Package.swift`)**: Builds `AuraDiskCore` (pure Swift + Darwin + DiskArbitration + CryptoKit), `AuraDisk` (SwiftUI + AppKit native macOS executable), and `AuraDiskCoreTests` (Swift Testing suite). Packaged into a real `AuraDisk.app` bundle via `scripts/build_app.sh`.
- **Low-Level Traversal (`BulkDirectoryReader`)**: Uses `getattrlistbulk` with a 64KB buffer to batch-fetch entry names, object types, inode IDs, link counts, modification times, flags, logical sizes, and physical allocated sizes, with automatic fallback to `FileManager` for network/FUSE volumes that return `ENOTSUP`.
- **Hard-Link Deduplication**: Tracks `(dev, inode)` pairs for files with `nlink > 1` using an `NSLock`-protected table so hard links are counted once.
- **Structured Concurrency (`DiskScanner`)**: Bounded `withTaskGroup` over subdirectories, cooperative cancellation (`Task.isCancelled`), throttled progress updates, and optional APFS/purgeable/hidden-space synthetic nodes.
- **Safe Collector (`CollectorStore`)**: Ancestor/descendant deduplication, system-path & read-only guardrails, Trash-by-default deletion, and explicit 5-second cancellable countdown for permanent deletion.

## Task List
### Phase 1: Project Setup & Core Models
- [ ] Create `Package.swift`, `tasks/plan.md`, `tasks/todo.md`
- [ ] Implement `FileCategory`, `FileNode`, `VolumeInfo`, `ScanProgress`

### Phase 2: Scanner, APFS & Volume Engine (TDD)
- [ ] Write failing tests for `BulkDirectoryReader` & `DiskScanner`
- [ ] Implement `BulkDirectoryReader`, `DiskScanner`, `SpecialSpaceAnalyzer`
- [ ] Verify scanner tests pass

### Phase 3: Analysis, Sunburst Layout & Collector (TDD)
- [ ] Write failing tests for `SunburstLayout`, `DuplicateDetector`, `CollectorStore`
- [ ] Implement `SunburstLayout`, `DuplicateDetector`, `ExportService`, `CollectorStore`
- [ ] Verify all core unit & integration tests pass

### Phase 4: Native macOS UI & Packaging
- [ ] Implement `WorkspaceViewModel` and `AuraDiskApp`
- [ ] Implement `MainWorkspaceView`, `VolumeSidebarView`, `SunburstChartView`, `FileHierarchyView`
- [ ] Implement `CollectorDockView`, `DuplicatesSheetView`, `FullDiskAccessSheetView`, `QuickLookHelper`, `ByteFormatters`
- [ ] Build `scripts/build_app.sh`, assemble `AuraDisk.app`, install to `~/Applications/AuraDisk.app`

### Phase 5: Verification, Benchmarking & Review
- [ ] Run full `swift test` suite and throughput benchmark
- [ ] Launch `AuraDisk.app` and verify runtime behavior
- [ ] Perform 5-axis code review & simplification pass and re-verify

# AuraDisk Task Checklist

## Step 1: Project Initialization
- [x] Create `tasks/plan.md` and `tasks/todo.md`
- [x] Create `Package.swift`

## Step 2: Core Models & Low-Level Scanner (TDD)
- [x] Write failing tests in `BulkDirectoryReaderTests.swift` and `DiskScannerTests.swift`
- [x] Implement `FileCategory.swift`, `FileNode.swift`, `VolumeInfo.swift`, `ScanProgress.swift`
- [x] Implement `BulkDirectoryReader.swift`, `SpecialSpaceAnalyzer.swift`, `DiskScanner.swift`
- [x] Checkpoint: Run `swift test` for scanner tests

## Step 3: Analysis, Layout & Collector (TDD)
- [x] Write failing tests in `SunburstLayoutTests.swift`, `DuplicateDetectorTests.swift`, `CollectorStoreTests.swift`
- [x] Implement `SunburstLayout.swift`, `DuplicateDetector.swift`, `ExportService.swift`, `CollectorStore.swift`
- [x] Checkpoint: Full `AuraDiskCoreTests` suite green

## Step 4: Native SwiftUI/AppKit Application
- [x] Implement `ByteFormatters.swift`, `QuickLookHelper.swift`, `WorkspaceViewModel.swift`
- [x] Implement `VolumeSidebarView.swift`, `SunburstChartView.swift`, `FileHierarchyView.swift`
- [x] Implement `CollectorDockView.swift`, `DuplicatesSheetView.swift`, `FullDiskAccessSheetView.swift`
- [x] Implement `MainWorkspaceView.swift` and `AuraDiskApp.swift`

## Step 5: App Bundle, Benchmark, Review & Final Verification
- [x] Create `scripts/build_app.sh` with custom icon generation, `Info.plist`, and codesigning
- [x] Build and launch `AuraDisk.app`
- [x] Benchmark throughput & run full test suite after final review/simplification

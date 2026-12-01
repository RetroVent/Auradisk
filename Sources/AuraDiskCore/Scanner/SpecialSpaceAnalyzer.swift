import Darwin
import DiskArbitration
import Foundation

/// Inspects mounted macOS volumes, DiskArbitration hardware metadata,
/// Full Disk Access status, APFS local snapshots, and purgeable/hidden space.
public enum SpecialSpaceAnalyzer {
    /// Discover all user-visible mounted volumes (startup disk, external drives, disk images, network shares).
    public static func discoverVolumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityForOpportunisticUsageKey,
            .volumeIsLocalKey,
            .volumeIsInternalKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey,
            .volumeIsReadOnlyKey,
            .volumeIsEncryptedKey,
            .volumeIsBrowsableKey,
            .volumeLocalizedFormatDescriptionKey
        ]

        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        let daSession = DASessionCreate(kCFAllocatorDefault)
        var volumes: [VolumeInfo] = []

        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            // Skip non-browsable internal subvolumes unless root
            if url.path != "/", values.volumeIsBrowsable == false {
                continue
            }

            let name = values.volumeName ?? (url.path == "/" ? "Macintosh HD" : url.lastPathComponent)
            let format = values.volumeLocalizedFormatDescription ?? ""
            let isAPFS = format.localizedCaseInsensitiveContains("APFS")
            let isLocal = values.volumeIsLocal ?? true
            let isInternal = values.volumeIsInternal ?? false
            let isRemovable = values.volumeIsRemovable ?? false
            let isEjectable = values.volumeIsEjectable ?? !isInternal
            let isReadOnly = values.volumeIsReadOnly ?? false
            let isEncrypted = values.volumeIsEncrypted ?? false

            var deviceModel = ""
            var connectionBus = ""
            var bsdName: String?
            var isDiskImage = false

            if let session = daSession,
               let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
               let desc = DADiskCopyDescription(disk) as? [String: Any] {
                if let model = desc[kDADiskDescriptionDeviceModelKey as String] as? String {
                    deviceModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
                    if model.localizedCaseInsensitiveContains("Disk Image") {
                        isDiskImage = true
                    }
                }
                if let proto = desc[kDADiskDescriptionDeviceProtocolKey as String] as? String {
                    connectionBus = proto
                }
                if let bsd = desc[kDADiskDescriptionMediaBSDNameKey as String] as? String {
                    bsdName = bsd
                }
            }

            let kind: VolumeKind
            if url.path == "/" {
                kind = .startup
            } else if !isLocal {
                kind = .network
            } else if isDiskImage {
                kind = .diskImage
            } else if isRemovable {
                kind = .removable
            } else if !isInternal {
                kind = .external
            } else {
                kind = .local
            }

            let total = Int64(values.volumeTotalCapacity ?? 0)
            let avail = Int64(values.volumeAvailableCapacity ?? 0)
            let importantAvail = values.volumeAvailableCapacityForImportantUsage ?? avail
            let opportunisticAvail = values.volumeAvailableCapacityForOpportunisticUsage ?? avail

            volumes.append(
                VolumeInfo(
                    name: name,
                    mountURL: url,
                    kind: kind,
                    fileSystemFormat: format,
                    deviceModel: deviceModel,
                    connectionBus: connectionBus,
                    bsdName: bsdName,
                    isAPFS: isAPFS,
                    isReadOnly: isReadOnly,
                    isEncrypted: isEncrypted,
                    isEjectable: isEjectable,
                    totalCapacity: total,
                    availableCapacity: avail,
                    availableForImportantUsage: importantAvail,
                    availableForOpportunisticUsage: opportunisticAvail
                )
            )
        }

        return volumes.sorted { lhs, rhs in
            if lhs.mountURL.path == "/" { return true }
            if rhs.mountURL.path == "/" { return false }
            return lhs.totalCapacity > rhs.totalCapacity
        }
    }

    /// Check whether the current process has Full Disk Access by probing TCC-protected directories.
    public static func hasFullDiskAccess() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let probes = [
            "/Library/Application Support/com.apple.TCC/TCC.db",
            "\(home)/Library/Mail",
            "\(home)/Library/Messages",
            "\(home)/Library/Safari"
        ]

        var checkedAtLeastOne = false
        for probe in probes {
            guard FileManager.default.fileExists(atPath: probe) else { continue }
            checkedAtLeastOne = true
            let fd = open(probe, O_RDONLY | O_NONBLOCK)
            if fd >= 0 {
                close(fd)
                return true
            }
        }
        return !checkedAtLeastOne ? true : false
    }

    /// List APFS local snapshots on `volumeURL` via `fs_snapshot_list` syscall
    /// with fallback/augmentation from `tmutil listlocalsnapshots`.
    public static func listAPFSSnapshots(at volumeURL: URL) -> [APFSSnapshotInfo] {
        var names = listSnapshotNamesViaSyscall(at: volumeURL.path)
        if names.isEmpty {
            names = listSnapshotNamesViaTmutil(at: volumeURL.path)
        }

        return names.map { name in
            let isTM = name.hasPrefix("com.apple.TimeMachine.")
            let dateLabel = extractSnapshotDateLabel(from: name)
            return APFSSnapshotInfo(
                name: name,
                dateLabel: dateLabel,
                mountPath: volumeURL.path,
                isTimeMachine: isTM
            )
        }
    }

    /// Generate a safe, explicit Terminal script that the user can copy and run to purge Time Machine local snapshots.
    public static func snapshotDeletionScript(for snapshots: [APFSSnapshotInfo]) -> String {
        let tmSnapshots = snapshots.filter(\.isTimeMachine)
        if tmSnapshots.isEmpty {
            return "# No Time Machine local snapshots detected.\n# Note: System APFS boot snapshots cannot be manually deleted."
        }
        let commands = tmSnapshots.compactMap { snap -> String? in
            let label = snap.dateLabel
            guard !label.isEmpty,
                  !label.hasPrefix("-"),
                  label.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "-") }) else {
                return nil
            }
            return "sudo tmutil deletelocalsnapshots \(label)"
        }
        return commands.isEmpty
            ? "sudo tmutil thinlocalsnapshots / 9999999999 4"
            : commands.joined(separator: "\n")
    }

    /// Build synthetic storage nodes (Purgeable Space, APFS Snapshots, Hidden Container Space)
    /// when scanning a volume root.
    public static func buildVirtualNodes(
        for volume: VolumeInfo,
        scannedBytes: Int64,
        snapshots: [APFSSnapshotInfo]
    ) -> [FileNode] {
        var virtualNodes: [FileNode] = []

        if volume.purgeableBytes > 16 * 1024 * 1024 {
            virtualNodes.append(
                FileNode(
                    id: "__virtual__purgeable__\(volume.mountURL.path)",
                    name: "Purgeable Space",
                    url: volume.mountURL,
                    isDirectory: false,
                    isVirtual: true,
                    virtualKind: .purgeableSpace,
                    physicalSize: volume.purgeableBytes,
                    logicalSize: volume.purgeableBytes,
                    fileCount: 0,
                    category: .system
                )
            )
        }

        if !snapshots.isEmpty {
            let children = snapshots.map { snap in
                FileNode(
                    id: "__virtual__snapshot__\(snap.id)",
                    name: snap.name,
                    url: volume.mountURL,
                    isDirectory: false,
                    isVirtual: true,
                    virtualKind: .snapshotEntry,
                    physicalSize: max(0, snap.estimatedSize),
                    logicalSize: max(0, snap.estimatedSize),
                    fileCount: 1,
                    category: .system
                )
            }
            virtualNodes.append(
                FileNode(
                    id: "__virtual__snapshots__\(volume.mountURL.path)",
                    name: "APFS Local Snapshots (\(snapshots.count))",
                    url: volume.mountURL,
                    isDirectory: true,
                    isVirtual: true,
                    virtualKind: .snapshots,
                    physicalSize: children.reduce(0) { $0 + $1.physicalSize },
                    logicalSize: children.reduce(0) { $0 + $1.logicalSize },
                    fileCount: snapshots.count,
                    category: .system,
                    children: children
                )
            )
        }

        // Hidden / Other APFS container volumes / inaccessible files gap
        let accountedBytes = scannedBytes + volume.purgeableBytes
        let gap = volume.usedBytes - accountedBytes
        if gap > 64 * 1024 * 1024 {
            virtualNodes.append(
                FileNode(
                    id: "__virtual__hidden__\(volume.mountURL.path)",
                    name: "Hidden & Other Container Space",
                    url: volume.mountURL,
                    isDirectory: false,
                    isVirtual: true,
                    virtualKind: .hiddenSpace,
                    physicalSize: gap,
                    logicalSize: gap,
                    fileCount: 0,
                    category: .system
                )
            )
        }

        return virtualNodes
    }

    private static func listSnapshotNamesViaSyscall(at path: String) -> [String] {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return [] }
        defer { close(fd) }

        var attrList = attrlist()
        attrList.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        attrList.commonattr = UInt32(ATTR_CMN_NAME)

        let bufferSize = 32 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: bufferSize,
            alignment: MemoryLayout<UInt64>.alignment
        )
        defer { buffer.deallocate() }

        typealias FSSnapshotListFn = @convention(c) (
            Int32,
            UnsafeMutablePointer<attrlist>?,
            UnsafeMutableRawPointer?,
            Int,
            UInt32
        ) -> Int32

        // RTLD_DEFAULT on macOS Darwin is (void *)-2
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "fs_snapshot_list") else {
            return []
        }
        let snapshotListFn = unsafeBitCast(sym, to: FSSnapshotListFn.self)

        var names: [String] = []
        while true {
            let count = snapshotListFn(fd, &attrList, buffer, bufferSize, 0)
            if count <= 0 { break }

            var cursor = buffer
            var remaining = bufferSize
            for _ in 0..<count {
                guard remaining >= MemoryLayout<UInt32>.size else { break }
                let len = Int(cursor.loadUnaligned(as: UInt32.self))
                let minLen = MemoryLayout<UInt32>.size + MemoryLayout<attrreference_t>.size
                guard len >= minLen, len <= remaining else { break }
                let refOffset = MemoryLayout<UInt32>.size
                let nameRef = cursor.loadUnaligned(fromByteOffset: refOffset, as: attrreference_t.self)
                let strStart = refOffset + Int(nameRef.attr_dataoffset)
                if strStart >= minLen && strStart < len {
                    let ptr = cursor.advanced(by: strStart).assumingMemoryBound(to: CChar.self)
                    let strLen = strnlen(ptr, len - strStart)
                    let bytes = UnsafeBufferPointer(
                        start: UnsafeRawPointer(ptr).assumingMemoryBound(to: UInt8.self),
                        count: strLen
                    )
                    let name = String(decoding: bytes, as: UTF8.self)
                    if !name.isEmpty {
                        names.append(name)
                    }
                }
                cursor = cursor.advanced(by: len)
                remaining -= len
            }
        }
        return names
    }

    private static func listSnapshotNamesViaTmutil(at path: String) -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
        process.arguments = ["listlocalsnapshots", path]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return []
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return [] }

        return output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("com.apple.") || $0.contains("Snapshot") }
    }

    private static func extractSnapshotDateLabel(from name: String) -> String {
        // Format: com.apple.TimeMachine.2026-11-30-150000.local
        // Restrict strictly to ASCII digits and hyphens so untrusted snapshot names cannot inject shell tokens.
        let parts = name.split(separator: ".")
        for part in parts where part.count >= 17 && !part.hasPrefix("-") {
            let isSafeDateToken = part.allSatisfy { $0.isASCII && ($0.isNumber || $0 == "-") }
            if isSafeDateToken && part.contains("-") {
                return String(part)
            }
        }
        return ""
    }
}

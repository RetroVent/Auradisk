import Darwin
import Foundation

/// Thread-safe deduplication table for hard-linked files (`nlink > 1`).
/// Keyed by `(deviceID, fileID)` so hard-linked physical bytes are counted once.
public final class HardLinkTracker: @unchecked Sendable {
    private struct Key: Hashable {
        let deviceID: Int32
        let fileID: UInt64
    }

    private let lock = NSLock()
    private var seenInodes = Set<Key>()
    private var seenDirectories = Set<Key>()

    public init() {}

    /// Returns `true` if this inode has already been accounted for.
    public func registerIfDuplicate(deviceID: Int32, fileID: UInt64, linkCount: UInt32) -> Bool {
        guard linkCount > 1, fileID != 0 else { return false }
        lock.lock()
        defer { lock.unlock() }
        let inserted = seenInodes.insert(Key(deviceID: deviceID, fileID: fileID)).inserted
        return !inserted
    }

    /// Returns `true` if this directory `(deviceID, fileID)` has already been visited in this scan.
    public func registerDirectoryIfVisited(deviceID: Int32, fileID: UInt64) -> Bool {
        guard fileID != 0 else { return false }
        lock.lock()
        defer { lock.unlock() }
        let inserted = seenDirectories.insert(Key(deviceID: deviceID, fileID: fileID)).inserted
        return !inserted
    }
}

/// Lightweight entry returned by `BulkDirectoryReader`.
public struct DirectoryEntry: Sendable {
    public let name: String
    public let url: URL
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let isHidden: Bool
    public let isHardLinkDuplicate: Bool
    public let physicalSize: Int64
    public let logicalSize: Int64
    public let modificationDate: Date?
}

/// Errors thrown by `BulkDirectoryReader` for directory-level permission or I/O failures.
public enum DirectoryReadError: Error, Sendable {
    case permissionDenied(String)
    case notADirectory(String)
    case ioFailure(String, Int32)
}

/// High-speed Darwin `getattrlistbulk` directory reader with `FileManager` fallback
/// for network/FUSE filesystems that do not support bulk attribute calls.
public enum BulkDirectoryReader {
    private static let bufferCapacity = 64 * 1024

    public static func readDirectory(
        at url: URL,
        hardLinkTracker: HardLinkTracker
    ) throws -> [DirectoryEntry] {
        let path = url.path
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NONBLOCK)
        if fd < 0 {
            let err = errno
            if err == EACCES || err == EPERM {
                throw DirectoryReadError.permissionDenied(path)
            }
            if err == ENOTDIR {
                throw DirectoryReadError.notADirectory(path)
            }
            throw DirectoryReadError.ioFailure(path, err)
        }
        defer { close(fd) }

        var attrList = attrlist()
        attrList.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        attrList.commonattr =
            UInt32(ATTR_CMN_RETURNED_ATTRS)
            | UInt32(ATTR_CMN_NAME)
            | UInt32(ATTR_CMN_DEVID)
            | UInt32(ATTR_CMN_ERROR)
            | UInt32(ATTR_CMN_OBJTYPE)
            | UInt32(ATTR_CMN_MODTIME)
            | UInt32(ATTR_CMN_FLAGS)
            | UInt32(ATTR_CMN_FILEID)
        attrList.fileattr =
            UInt32(ATTR_FILE_LINKCOUNT)
            | UInt32(ATTR_FILE_TOTALSIZE)
            | UInt32(ATTR_FILE_ALLOCSIZE)

        let rawBuffer = UnsafeMutableRawPointer.allocate(
            byteCount: bufferCapacity,
            alignment: MemoryLayout<UInt64>.alignment
        )
        defer { rawBuffer.deallocate() }

        var entries: [DirectoryEntry] = []

        while true {
            let count = getattrlistbulk(fd, &attrList, rawBuffer, bufferCapacity, 0)
            if count < 0 {
                let err = errno
                if err == ENOTSUP || err == EINVAL {
                    return try fallbackReadDirectory(at: url, hardLinkTracker: hardLinkTracker)
                }
                if err == EACCES || err == EPERM {
                    throw DirectoryReadError.permissionDenied(path)
                }
                throw DirectoryReadError.ioFailure(path, err)
            }
            if count == 0 {
                break
            }

            var cursor = rawBuffer
            var remaining = bufferCapacity
            for _ in 0..<count {
                guard remaining >= MemoryLayout<UInt32>.size else { break }
                let entryLength = Int(cursor.loadUnaligned(as: UInt32.self))
                guard entryLength >= MemoryLayout<UInt32>.size, entryLength <= remaining else { break }

                if let parsed = parseRecord(
                    recordPtr: cursor,
                    recordLength: entryLength,
                    parentURL: url,
                    hardLinkTracker: hardLinkTracker
                ) {
                    entries.append(parsed)
                }
                cursor = cursor.advanced(by: entryLength)
                remaining -= entryLength
            }
        }

        return entries
    }

    private static func parseRecord(
        recordPtr: UnsafeRawPointer,
        recordLength: Int,
        parentURL: URL,
        hardLinkTracker: HardLinkTracker
    ) -> DirectoryEntry? {
        var offset = MemoryLayout<UInt32>.size
        guard offset + MemoryLayout<attribute_set_t>.size <= recordLength else { return nil }

        let returned = recordPtr.loadUnaligned(fromByteOffset: offset, as: attribute_set_t.self)
        offset += MemoryLayout<attribute_set_t>.size

        // Per man 2 getattrlistbulk, ATTR_CMN_ERROR immediately follows ATTR_CMN_RETURNED_ATTRS.
        if (returned.commonattr & UInt32(ATTR_CMN_ERROR)) != 0 {
            guard offset + MemoryLayout<UInt32>.size <= recordLength else { return nil }
            let entryError = recordPtr.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            offset += MemoryLayout<UInt32>.size
            if entryError != 0 {
                return nil
            }
        }

        var name: String?
        if (returned.commonattr & UInt32(ATTR_CMN_NAME)) != 0 {
            guard offset + MemoryLayout<attrreference_t>.size <= recordLength else { return nil }
            let refOffset = offset
            let nameRef = recordPtr.loadUnaligned(fromByteOffset: offset, as: attrreference_t.self)
            offset += MemoryLayout<attrreference_t>.size
            let strStart = refOffset + Int(nameRef.attr_dataoffset)
            if strStart >= offset && strStart < recordLength {
                let maxBytes = recordLength - strStart
                let ptr = recordPtr.advanced(by: strStart).assumingMemoryBound(to: CChar.self)
                let length = strnlen(ptr, maxBytes)
                let bytes = UnsafeBufferPointer(start: UnsafeRawPointer(ptr).assumingMemoryBound(to: UInt8.self), count: length)
                name = String(decoding: bytes, as: UTF8.self)
            }
        }

        var devID: Int32 = 0
        if (returned.commonattr & UInt32(ATTR_CMN_DEVID)) != 0 {
            guard offset + MemoryLayout<Int32>.size <= recordLength else { return nil }
            devID = recordPtr.loadUnaligned(fromByteOffset: offset, as: Int32.self)
            offset += MemoryLayout<Int32>.size
        }

        var objType: UInt32 = 0
        if (returned.commonattr & UInt32(ATTR_CMN_OBJTYPE)) != 0 {
            guard offset + MemoryLayout<UInt32>.size <= recordLength else { return nil }
            objType = recordPtr.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            offset += MemoryLayout<UInt32>.size
        }

        var modDate: Date?
        if (returned.commonattr & UInt32(ATTR_CMN_MODTIME)) != 0 {
            guard offset + MemoryLayout<timespec>.size <= recordLength else { return nil }
            let ts = recordPtr.loadUnaligned(fromByteOffset: offset, as: timespec.self)
            modDate = Date(timeIntervalSince1970: TimeInterval(ts.tv_sec) + TimeInterval(ts.tv_nsec) / 1_000_000_000.0)
            offset += MemoryLayout<timespec>.size
        }

        var flags: UInt32 = 0
        if (returned.commonattr & UInt32(ATTR_CMN_FLAGS)) != 0 {
            guard offset + MemoryLayout<UInt32>.size <= recordLength else { return nil }
            flags = recordPtr.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            offset += MemoryLayout<UInt32>.size
        }

        var fileID: UInt64 = 0
        if (returned.commonattr & UInt32(ATTR_CMN_FILEID)) != 0 {
            guard offset + MemoryLayout<UInt64>.size <= recordLength else { return nil }
            fileID = recordPtr.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
            offset += MemoryLayout<UInt64>.size
        }

        guard let entryName = name,
              !entryName.isEmpty,
              entryName != ".",
              entryName != "..",
              !entryName.contains("/") else {
            return nil
        }

        var linkCount: UInt32 = 1
        if (returned.fileattr & UInt32(ATTR_FILE_LINKCOUNT)) != 0,
           offset + MemoryLayout<UInt32>.size <= recordLength {
            linkCount = recordPtr.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            offset += MemoryLayout<UInt32>.size
        }

        var totalSize: Int64 = 0
        if (returned.fileattr & UInt32(ATTR_FILE_TOTALSIZE)) != 0,
           offset + MemoryLayout<Int64>.size <= recordLength {
            totalSize = recordPtr.loadUnaligned(fromByteOffset: offset, as: Int64.self)
            offset += MemoryLayout<Int64>.size
        }

        var allocSize: Int64 = 0
        var hasAllocSize = false
        if (returned.fileattr & UInt32(ATTR_FILE_ALLOCSIZE)) != 0,
           offset + MemoryLayout<Int64>.size <= recordLength {
            allocSize = recordPtr.loadUnaligned(fromByteOffset: offset, as: Int64.self)
            hasAllocSize = true
            offset += MemoryLayout<Int64>.size
        }

        let isDir = objType == UInt32(VDIR.rawValue)
        let isSymlink = objType == UInt32(VLNK.rawValue)
        let isRegular = objType == UInt32(VREG.rawValue)
        let isHidden = entryName.hasPrefix(".") || (flags & UInt32(UF_HIDDEN)) != 0

        let childURL = parentURL.appendingPathComponent(entryName, isDirectory: isDir)
        let isDuplicateHardLink = isRegular && hardLinkTracker.registerIfDuplicate(
            deviceID: devID,
            fileID: fileID,
            linkCount: linkCount
        )

        let effectiveLogical = isRegular ? max(0, totalSize) : 0
        let effectivePhysical: Int64
        if !isRegular || isDuplicateHardLink {
            effectivePhysical = 0
        } else if hasAllocSize {
            effectivePhysical = max(0, allocSize)
        } else {
            effectivePhysical = max(0, totalSize)
        }

        return DirectoryEntry(
            name: entryName,
            url: childURL,
            isDirectory: isDir,
            isSymlink: isSymlink,
            isHidden: isHidden,
            isHardLinkDuplicate: isDuplicateHardLink,
            physicalSize: effectivePhysical,
            logicalSize: effectiveLogical,
            modificationDate: modDate
        )
    }

    private static func fallbackReadDirectory(
        at url: URL,
        hardLinkTracker: HardLinkTracker
    ) throws -> [DirectoryEntry] {
        let keys: [URLResourceKey] = [
            .nameKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .isHiddenKey,
            .fileSizeKey,
            .fileAllocatedSizeKey,
            .totalFileAllocatedSizeKey,
            .contentModificationDateKey,
            .fileResourceIdentifierKey
        ]

        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: keys,
                options: []
            )
        } catch let nsError as NSError {
            if nsError.domain == NSCocoaErrorDomain && (nsError.code == NSFileReadNoPermissionError || nsError.code == 257) {
                throw DirectoryReadError.permissionDenied(url.path)
            }
            if nsError.domain == NSPOSIXErrorDomain && (nsError.code == EACCES || nsError.code == EPERM) {
                throw DirectoryReadError.permissionDenied(url.path)
            }
            throw DirectoryReadError.ioFailure(url.path, Int32(nsError.code))
        }

        var entries: [DirectoryEntry] = []
        entries.reserveCapacity(urls.count)

        for itemURL in urls {
            guard let values = try? itemURL.resourceValues(forKeys: Set(keys)) else { continue }
            let name = values.name ?? itemURL.lastPathComponent
            if name == "." || name == ".." { continue }

            let isSymlink = values.isSymbolicLink ?? false
            let isDir = !isSymlink && (values.isDirectory ?? false)
            let isHidden = (values.isHidden ?? false) || name.hasPrefix(".")
            let logical = isDir || isSymlink ? 0 : Int64(values.fileSize ?? 0)
            let physical = isDir || isSymlink
                ? 0
                : Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)

            // Fallback cannot always retrieve linkCount directly; check via lstat when needed
            var isDup = false
            if !isDir && !isSymlink {
                var st = stat()
                if lstat(itemURL.path, &st) == 0 && st.st_nlink > 1 {
                    isDup = hardLinkTracker.registerIfDuplicate(
                        deviceID: st.st_dev,
                        fileID: UInt64(st.st_ino),
                        linkCount: UInt32(st.st_nlink)
                    )
                }
            }

            entries.append(
                DirectoryEntry(
                    name: name,
                    url: itemURL,
                    isDirectory: isDir,
                    isSymlink: isSymlink,
                    isHidden: isHidden,
                    isHardLinkDuplicate: isDup,
                    physicalSize: isDup ? 0 : physical,
                    logicalSize: logical,
                    modificationDate: values.contentModificationDate
                )
            )
        }

        return entries
    }
}

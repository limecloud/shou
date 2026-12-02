#if os(macOS)
import CSQLite
import Darwin
import Foundation
import ShouCore

public struct NativeSQLiteStorage: SQLiteStorageOperating {
    public init() {}

    public func inspect(path: String, expected: FileEntry) throws -> SQLiteStorageObservation {
        try withDatabase(path: path, expected: expected) { target in
            try target.observe()
        }
    }

    public func compact(path: String, reviewed: SQLiteStorageObservation) throws -> SQLiteStorageObservation {
        try withDatabase(path: path, expected: reviewed.file) { target in
            guard try target.observe() == reviewed, reviewed.blockingReason == nil, reviewed.reusableBytes > 0 else {
                throw SQLiteTarget.changed()
            }
            return try target.withConnection(writable: true) { connection in
                try connection.execute("PRAGMA synchronous=FULL; PRAGMA locking_mode=EXCLUSIVE; BEGIN EXCLUSIVE; COMMIT;")
                guard !Task.isCancelled, connection.exclusiveLock(), try target.currentFile() == reviewed.file,
                      try !target.hasSidecars(), try connection.preservesRowIDs(),
                      try connection.integer("PRAGMA freelist_count") > 0 else { throw SQLiteTarget.changed() }
                try target.requireWorkingSpace(reviewed.file.logicalBytes)
                try connection.execute("VACUUM")
                let file = try target.currentFile()
                return SQLiteStorageObservation(file: file, reusableBytes: 0,
                    blockingReason: "The database has no unused SQLite pages to reclaim.")
            }
        }
    }

    private func withDatabase<T>(path: String, expected: FileEntry, _ body: (SQLiteTarget) throws -> T) throws -> T {
        let (parent, name) = try SecurePaths.parent(path)
        defer { close(parent) }
        let file = openat(parent, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard file >= 0 else { throw SQLiteTarget.changed() }
        defer { close(file) }
        let target = SQLiteTarget(path: path, name: name, parent: parent, descriptor: file)
        let current = try target.currentFile()
        guard current.sameObject(as: expected), current.owner == getuid(), current.links == 1, current.kind == "file" else {
            throw SQLiteTarget.changed()
        }
        return try body(target)
    }
}

private struct SQLiteTarget {
    let path: String
    let name: String
    let parent: Int32
    let descriptor: Int32

    static func changed() -> ShouError {
        ShouError("plan_stale", "The SQLite database changed. Check it again.")
    }

    func currentFile() throws -> FileEntry {
        var held = stat(), linked = stat(), originalParent = stat(), currentParent = stat()
        let (freshParent, _) = try SecurePaths.parent(path, cancelled: { false })
        defer { close(freshParent) }
        guard fstat(parent, &originalParent) == 0, fstat(freshParent, &currentParent) == 0,
              originalParent.st_dev == currentParent.st_dev, originalParent.st_ino == currentParent.st_ino,
              fstat(descriptor, &held) == 0, fstatat(parent, name, &linked, AT_SYMLINK_NOFOLLOW) == 0,
              held.st_dev == linked.st_dev, held.st_ino == linked.st_ino, held.st_nlink == 1 else {
            throw Self.changed()
        }
        return SecurePaths.entry(held, path: ".")
    }

    func observe() throws -> SQLiteStorageObservation {
        let file = try currentFile()
        var header = [UInt8](repeating: 0, count: 100)
        let size = header.withUnsafeMutableBytes { pread(descriptor, $0.baseAddress, $0.count, 0) }
        guard size == header.count, header.starts(with: "SQLite format 3\0".utf8) else {
            throw ShouError("sqlite_database_unsupported", "This file is not a supported SQLite database.")
        }
        func number(at offset: Int, length: Int) -> Int64 {
            header[offset..<(offset + length)].reduce(0) { ($0 << 8) | Int64($1) }
        }
        let encodedSize = number(at: 16, length: 2)
        let pageSize = encodedSize == 1 ? 65_536 : encodedSize
        let pageCount = number(at: 28, length: 4)
        let freePages = number(at: 36, length: 4)
        guard (512...65_536).contains(pageSize), pageSize.nonzeroBitCount == 1 else {
            throw ShouError("sqlite_database_unsupported", "This file is not a supported SQLite database.")
        }
        let rollback = header[18] == 1 && header[19] == 1
        let auxiliaryFiles = try hasSidecars()
        let validPageCounts = pageCount > 0 && pageCount * pageSize <= file.logicalBytes && freePages < pageCount
            && number(at: 24, length: 4) == number(at: 92, length: 4)
        guard validPageCounts || !rollback || auxiliaryFiles else {
            throw ShouError("sqlite_database_unsupported", "This file is not a supported SQLite database.")
        }
        let bytes = validPageCounts ? freePages * pageSize : 0
        let reason: String?
        if !rollback || auxiliaryFiles {
            reason = "This database uses WAL or has SQLite journal files. Its main-file estimate may be out of date."
        } else if bytes == 0 {
            reason = "The database has no unused SQLite pages to reclaim."
        } else {
            let preservesRowIDs = try withConnection(writable: false) { try $0.preservesRowIDs() }
            reason = preservesRowIDs ? nil : "Compaction could change internal row IDs or affect virtual tables."
        }
        guard try currentFile() == file else { throw Self.changed() }
        return SQLiteStorageObservation(file: file, reusableBytes: bytes, blockingReason: reason)
    }

    func hasSidecars() throws -> Bool {
        for suffix in ["-journal", "-wal", "-shm"] {
            var metadata = stat()
            if fstatat(parent, name + suffix, &metadata, AT_SYMLINK_NOFOLLOW) == 0 { return true }
            if errno != ENOENT { throw Self.changed() }
        }
        return false
    }

    func requireWorkingSpace(_ logicalBytes: Int64) throws {
        var volume = statfs()
        guard fstatfs(descriptor, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else {
            throw ShouError("sqlite_database_unsupported", "SQLite compaction requires a local volume.")
        }
        let available = UInt64(volume.f_bavail).multipliedReportingOverflow(by: UInt64(volume.f_bsize))
        guard logicalBytes > 0, !available.overflow,
              UInt64(logicalBytes) <= available.partialValue / 2 else {
            throw ShouError("storage_full", "SQLite compaction needs up to twice the database size in free space.")
        }
    }

    func withConnection<T>(writable: Bool, _ body: (SQLiteConnection) throws -> T) throws -> T {
        var database: OpaquePointer?
        let flags = (writable ? SQLITE_OPEN_READWRITE : SQLITE_OPEN_READONLY) | SQLITE_OPEN_NOFOLLOW | SQLITE_OPEN_PRIVATECACHE
        let code = sqlite3_open_v2(path, &database, flags, nil)
        defer { if let database { sqlite3_close(database) } }
        guard let database, code == SQLITE_OK else { throw SQLiteConnection.failure(code) }
        sqlite3_progress_handler(database, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
        let connection = SQLiteConnection(database: database)
        try connection.execute("PRAGMA trusted_schema=OFF; PRAGMA mmap_size=0; PRAGMA cache_size=-4096;")
        return try body(connection)
    }
}

private struct SQLiteConnection {
    let database: OpaquePointer

    static func failure(_ code: Int32) -> ShouError {
        switch code & 0xff {
        case SQLITE_INTERRUPT:
            return ShouError("cancelled", "SQLite operation cancelled.")
        case SQLITE_BUSY, SQLITE_LOCKED:
            return ShouError("sqlite_database_busy", "This database is busy. Quit its application and check again.")
        case SQLITE_FULL:
            return ShouError("storage_full", "SQLite compaction needs up to twice the database size in free space.")
        default:
            return ShouError("sqlite_database_unavailable", "SQLite could not complete the requested operation.", details: ["sqlite_code": String(code)])
        }
    }

    func execute(_ sql: String) throws {
        let code = sqlite3_exec(database, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw Self.failure(code) }
    }

    func integer(_ sql: String) throws -> Int64 {
        var statement: OpaquePointer?
        let code = sqlite3_prepare_v2(database, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard code == SQLITE_OK, let statement else { throw Self.failure(code) }
        let result = sqlite3_step(statement)
        guard result == SQLITE_ROW else { throw Self.failure(result) }
        return sqlite3_column_int64(statement, 0)
    }

    func exclusiveLock() -> Bool {
        var lock: Int32 = 0, moved: Int32 = 0
        guard sqlite3_file_control(database, "main", SQLITE_FCNTL_LOCKSTATE, &lock) == SQLITE_OK,
              sqlite3_file_control(database, "main", SQLITE_FCNTL_HAS_MOVED, &moved) == SQLITE_OK else { return false }
        return lock == SQLITE_LOCK_EXCLUSIVE && moved == 0
    }

    func preservesRowIDs() throws -> Bool {
        // A DESC or compound primary key uses an index rather than aliasing ROWID.
        try integer("""
            SELECT NOT EXISTS (
                SELECT 1 FROM pragma_table_list AS t
                WHERE t.schema='main' AND substr(t.name,1,7)!='sqlite_' AND (
                    t.type IN ('virtual','shadow') OR (
                        t.type='table' AND t.wr=0 AND (
                            NOT EXISTS (SELECT 1 FROM pragma_table_info(t.name,'main') AS c WHERE c.pk=1 AND upper(c.type)='INTEGER')
                            OR EXISTS (SELECT 1 FROM pragma_index_list(t.name,'main') AS i WHERE i.origin='pk')
                        )
                    )
                )
            )
            """) == 1
    }
}
#endif

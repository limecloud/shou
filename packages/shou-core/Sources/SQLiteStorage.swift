import Foundation

public struct SQLiteStorageObservation: Sendable, Equatable {
    public let file: FileEntry
    public let reusableBytes: Int64
    public let blockingReason: String?

    public init(file: FileEntry, reusableBytes: Int64, blockingReason: String?) {
        self.file = file
        self.reusableBytes = reusableBytes
        self.blockingReason = blockingReason
    }
}

public struct SQLiteStorageReview: Sendable {
    let scanID: String
    let relativePath: String
    let expiresAt: Date
    public let path: String
    public let observation: SQLiteStorageObservation
}

public protocol SQLiteStorageOperating: Sendable {
    func inspect(path: String, expected: FileEntry) throws -> SQLiteStorageObservation
    func compact(path: String, reviewed: SQLiteStorageObservation) throws -> SQLiteStorageObservation
}

extension ShouEngine {
    public func reviewSQLiteStorage(scanID: String, path: String, platform: any SQLiteStorageOperating) throws -> SQLiteStorageReview {
        let (absolute, entry) = try sqliteStorageTarget(scanID: scanID, path: path)
        let observation = try platform.inspect(path: absolute, expected: entry)
        return SQLiteStorageReview(scanID: scanID, relativePath: path, expiresAt: now().addingTimeInterval(300),
                                   path: absolute, observation: observation)
    }

    public func compactSQLiteStorage(_ review: SQLiteStorageReview, platform: any SQLiteStorageOperating) throws -> SQLiteStorageObservation {
        let lease = try store.lock()
        defer { lease.release() }
        let (absolute, entry) = try sqliteStorageTarget(scanID: review.scanID, path: review.relativePath)
        guard !Task.isCancelled, now() < review.expiresAt, absolute == review.path,
              entry.sameObject(as: review.observation.file), review.observation.blockingReason == nil,
              review.observation.reusableBytes > 0 else {
            throw ShouError("plan_stale", "Check the SQLite database again before compacting it.")
        }
        return try platform.compact(path: absolute, reviewed: review.observation)
    }

    private func sqliteStorageTarget(scanID: String, path: String) throws -> (String, FileEntry) {
        let scan = try storageScan(scanID)
        guard StorageRemovalPolicy.validRelative(path),
              try filesystem.analysisRootIdentity(scan.rootPath).sameObject(as: scan.identity) else {
            throw ShouError("plan_stale", "Analysis root changed.")
        }
        let context = try storageReviewContext(scan: scan)
        guard let entry = try context.entry(path), entry.kind == "file", entry.links == 1 else {
            throw ShouError("protected_content", "SQLite maintenance requires one ordinary, unlinked file.")
        }
        if let reason = try storageRemovalReason(scan: scan, path: path, entry: entry, context: context) {
            throw ShouError("protected_content", reason)
        }
        let absolute = StorageRemovalPolicy.absolute(root: scan.rootPath, relative: path)
        guard !store.protectedPaths.contains(where: { StorageRemovalPolicy.isRemovableCatalog(absolute, entry: entry, recordDirectory: $0) }),
              ["sqlite", "sqlite3", "db"].contains(URL(fileURLWithPath: absolute).pathExtension.lowercased()),
              ["-journal", "-wal", "-shm"].allSatisfy({ !context.excludes(path + $0) }) else {
            throw ShouError("protected_content", "This SQLite database is protected.")
        }
        return (absolute, entry)
    }
}

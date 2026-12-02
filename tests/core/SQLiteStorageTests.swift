import Foundation
import ShouCore
import ShouPlatform

func sqliteStorageCompactsOnlyVerifiedDatabases() async throws {
    #if os(macOS)
    let fixture = try Fixture()
    let database = fixture.workspace.appendingPathComponent("generated.sqlite")
    let implicit = fixture.workspace.appendingPathComponent("implicit.sqlite")
    let wal = fixture.workspace.appendingPathComponent("wal.sqlite")

    func sqlite(_ url: URL, _ sql: String) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = ["-batch", url.path, sql]
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try expect(process.terminationStatus == 0)
        return String(decoding: data, as: UTF8.self)
    }

    let populate = """
        WITH RECURSIVE seq(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM seq WHERE i<100)
        INSERT INTO data SELECT i, printf('%04096d',i) FROM seq;
        DELETE FROM data WHERE id BETWEEN 2 AND 99;
        """
    let stableTable = "CREATE TABLE data(id INTEGER PRIMARY KEY, value TEXT);"
    _ = try sqlite(database, stableTable + populate)
    _ = try sqlite(implicit, "CREATE TABLE data(id INTEGER PRIMARY KEY DESC, value TEXT);" + populate)
    _ = try sqlite(wal, "PRAGMA journal_mode=WAL;" + stableTable + populate)
    let engine = ShouEngine(store: fixture.store, filesystem: fixture.fs)
    let scan = try await engine.scanStorage(path: fixture.workspace.path)
    let platform = NativeSQLiteStorage()
    let before = try sqlite(database, "SELECT rowid,id,length(value) FROM data ORDER BY id")
    let review = try await engine.reviewSQLiteStorage(scanID: scan.id, path: "generated.sqlite", platform: platform)
    try expect(review.observation.reusableBytes > 0 && review.observation.blockingReason == nil)
    let result = try await engine.compactSQLiteStorage(review, platform: platform)
    try expect(result.file.allocatedBytes < review.observation.file.allocatedBytes)
    try expect(try sqlite(database, "SELECT rowid,id,length(value) FROM data ORDER BY id") == before)
    try expect(try sqlite(database, "PRAGMA integrity_check") == "ok\n")
    try await expectThrows { try await engine.compactSQLiteStorage(review, platform: platform) }

    for url in [implicit, wal] {
        let original = try Data(contentsOf: url)
        let blocked = try await engine.reviewSQLiteStorage(scanID: scan.id, path: url.lastPathComponent, platform: platform)
        try expect(blocked.observation.blockingReason != nil)
        try await expectThrows { try await engine.compactSQLiteStorage(blocked, platform: platform) }
        try expect(try Data(contentsOf: url) == original)
    }
    #endif
}

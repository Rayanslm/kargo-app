import XCTest

final class SerialStoreWriterTests: XCTestCase {
    private func tempFileURL(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kargo-writer-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(name)
    }

    func testSlowOlderWriteNeverOverwritesNewerFlush() throws {
        let writer = SerialStoreWriter()
        let url = tempFileURL("store.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let oldWriteStarted = DispatchSemaphore(value: 0)
        let v1 = writer.nextVersion()
        writer.enqueue(
            version: v1,
            to: url,
            beforeWrite: {
                oldWriteStarted.signal()
                // Simule une écriture différée lente (encodage/disque).
                Thread.sleep(forTimeInterval: 0.25)
            },
            encode: { Data(#"{"version":"v1-ancien"}"#.utf8) }
        )

        // Attend que l'ancienne écriture soit bien engagée sur la file sérielle.
        XCTAssertEqual(oldWriteStarted.wait(timeout: .now() + 2), .success)

        // Pendant que v1 est en cours, un flush synchrone réserve v2 et doit l'emporter.
        let v2 = writer.nextVersion()
        writer.flush(
            version: v2,
            to: url,
            encode: { Data(#"{"version":"v2-nouveau"}"#.utf8) }
        )

        writer.drain()
        let finalContent = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(finalContent, #"{"version":"v2-nouveau"}"#)
    }

    func testQueuedStaleWriteIsSkippedWhenNewerVersionIsAlreadyReserved() throws {
        let writer = SerialStoreWriter()
        let url = tempFileURL("store-skip.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let blockerEntered = DispatchSemaphore(value: 0)
        let blockerRelease = DispatchSemaphore(value: 0)

        let v0 = writer.nextVersion()
        writer.enqueue(
            version: v0,
            to: url,
            beforeWrite: {
                blockerEntered.signal()
                _ = blockerRelease.wait(timeout: .now() + 2)
            },
            encode: { nil }
        )
        XCTAssertEqual(blockerEntered.wait(timeout: .now() + 2), .success)

        final class FlagBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            func set() { lock.lock(); value = true; lock.unlock() }
            func get() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
        }
        let staleEncoded = FlagBox()
        let v1 = writer.nextVersion()
        writer.enqueue(
            version: v1,
            to: url,
            encode: {
                staleEncoded.set()
                return Data(#"{"version":"v1-stale"}"#.utf8)
            }
        )

        let v2 = writer.nextVersion()
        let flushDone = expectation(description: "flush completes with v2")
        DispatchQueue.global(qos: .userInitiated).async {
            writer.flush(
                version: v2,
                to: url,
                encode: { Data(#"{"version":"v2-latest"}"#.utf8) }
            )
            flushDone.fulfill()
        }

        Thread.sleep(forTimeInterval: 0.05)
        blockerRelease.signal()
        wait(for: [flushDone], timeout: 3)

        XCTAssertFalse(staleEncoded.get(), "L'ancien snapshot v1 aurait dû être ignoré avant même l'encodage.")
        let finalContent = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(finalContent, #"{"version":"v2-latest"}"#)
    }
}

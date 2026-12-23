import Foundation

/// Écrivain disque sériel et versionné : garantit qu'un instantané plus ancien
/// ne peut jamais écraser un instantané plus récent, même si l'écriture différée
/// est lente et qu'un flush synchrone intervient avant sa fin.
final class SerialStoreWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.rayanslm.kargo.store-writer", qos: .utility)
    private let stateLock = NSLock()
    private var latestVersion: UInt64 = 0
    private var writtenVersion: UInt64 = 0

    /// Réserve la prochaine version monotone (à appeler au moment où l'instantané est figé).
    func nextVersion() -> UInt64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        latestVersion += 1
        return latestVersion
    }

    /// Programme une écriture asynchrone sérialisée.
    /// Si une version plus récente est déjà réservée ou écrite, cette écriture est ignorée.
    func enqueue(
        version: UInt64,
        to url: URL,
        beforeWrite: (@Sendable () -> Void)? = nil,
        encode: @escaping @Sendable () -> Data?
    ) {
        queue.async { [self] in
            beforeWrite?()
            guard self.canStartWrite(version: version) else { return }
            guard let data = encode() else { return }
            self.commitWrite(data: data, to: url, version: version)
        }
    }

    /// Écriture synchrone sérialisée (utilisée pour flush avant mise en veille).
    /// Attend la fin de toute écriture antérieure sur la file, puis écrit uniquement si cette version reste la plus récente.
    func flush(
        version: UInt64,
        to url: URL,
        encode: @escaping @Sendable () -> Data?
    ) {
        queue.sync { [self] in
            guard self.canStartWrite(version: version) else { return }
            guard let data = encode() else { return }
            self.commitWrite(data: data, to: url, version: version)
        }
    }

    /// Attend la fin de toutes les opérations en cours sur la file (utile pour les tests).
    func drain() {
        queue.sync {}
    }

    private func canStartWrite(version: UInt64) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return version >= latestVersion && version > writtenVersion
    }

    private func commitWrite(data: Data, to url: URL, version: UInt64) {
        stateLock.lock()
        let shouldWrite = version >= latestVersion && version > writtenVersion
        if shouldWrite {
            writtenVersion = version
        }
        stateLock.unlock()
        guard shouldWrite else { return }
        try? data.write(to: url, options: .atomic)
    }
}

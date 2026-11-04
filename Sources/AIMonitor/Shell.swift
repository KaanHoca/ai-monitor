import Foundation

enum Shell {
    struct Result {
        let status: Int32
        let stdout: String
    }

    /// Bir komutu çalıştırır; `onStart` alt sürecin pid'ini bildirir
    /// (etkinlik tespitinde kendi başlattığımız süreçleri ayırmak için).
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 30,
                    onStart: ((Int32) -> Void)? = nil) async throws -> Result {
        try await withCheckedThrowingContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["LC_ALL"] = "C"
            p.environment = env
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice

            // Pipe dolup süreci kilitlemesin diye çıktıyı akarken topla.
            let buffer = DataBuffer()
            out.fileHandleForReading.readabilityHandler = { h in buffer.append(h.availableData) }

            p.terminationHandler = { proc in
                out.fileHandleForReading.readabilityHandler = nil
                buffer.append(out.fileHandleForReading.readDataToEndOfFile())
                cont.resume(returning: Result(status: proc.terminationStatus,
                                              stdout: String(decoding: buffer.data, as: UTF8.self)))
            }
            do {
                try p.run()
            } catch {
                cont.resume(throwing: error)
                return
            }
            onStart?(p.processIdentifier)
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if p.isRunning { p.terminate() }
            }
        }
    }
}

private final class DataBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var _data = Data()
    var data: Data { lock.withLock { _data } }
    func append(_ d: Data) { lock.withLock { _data.append(d) } }
}

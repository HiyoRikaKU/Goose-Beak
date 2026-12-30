import Foundation

enum OutputSource: Sendable { case out, err }

/// 執行外部程式並逐行回傳輸出，Task 取消時會連同它開的子程式一起停掉
final class ChildProcess: @unchecked Sendable {
    private let process = Process()
    private let lock = NSLock()
    private var cancelled = false
    private var started = false
    private var pending: CheckedContinuation<Int32, Error>?
    private var openStreams = 2
    private var exitCode: Int32?

    func run(
        _ executable: URL,
        _ arguments: [String],
        environment: [String: String],
        onLine: @escaping @Sendable (OutputSource, String) -> Void
    ) async throws -> Int32 {
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err

        let code = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int32, Error>) in
                lock.withLock { pending = continuation }
                read(out.fileHandleForReading, as: .out, onLine)
                read(err.fileHandleForReading, as: .err, onLine)
                process.terminationHandler = { [self] finished in
                    lock.withLock { exitCode = finished.terminationStatus }
                    resumeIfDone(force: false)
                    // 孫程式可能還握著輸出管線，主程式結束後最多再等 2 秒
                    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { self.resumeIfDone(force: true) }
                }
                start()
            }
        } onCancel: {
            stop()
        }
        try Task.checkCancellation()
        return code
    }

    private func start() {
        let failure: Error? = lock.withLock {
            guard !cancelled else { return CancellationError() }
            do {
                try process.run()
                started = true
                return nil
            } catch {
                return error
            }
        }
        if let failure {
            let continuation = lock.withLock { () -> CheckedContinuation<Int32, Error>? in
                defer { pending = nil }
                return pending
            }
            continuation?.resume(throwing: failure)
        }
    }

    private func read(_ handle: FileHandle, as source: OutputSource, _ onLine: @escaping @Sendable (OutputSource, String) -> Void) {
        let splitter = LineSplitter()
        handle.readabilityHandler = { [self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                if let rest = splitter.flush() { onLine(source, rest) }
                lock.withLock { openStreams -= 1 }
                resumeIfDone(force: false)
            } else {
                for line in splitter.add(data) { onLine(source, line) }
            }
        }
    }

    private func resumeIfDone(force: Bool) {
        let ready = lock.withLock { () -> (CheckedContinuation<Int32, Error>, Int32)? in
            guard let exitCode, let continuation = pending, force || openStreams <= 0 else { return nil }
            pending = nil
            return (continuation, exitCode)
        }
        if let (continuation, code) = ready { continuation.resume(returning: code) }
    }

    private func stop() {
        let running = lock.withLock { () -> Bool in
            cancelled = true
            return started
        }
        guard running else { return }
        // 先請它自己收尾，不聽再強制結束
        signal(SIGINT)
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { self.signal(SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 4) { self.signal(SIGKILL) }
    }

    private func signal(_ number: Int32) {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        // Foundation 會替子程式開新的 process group，整組一起停才不會留下 ffmpeg
        kill(getpgid(pid) == pid ? -pid : pid, number)
    }
}

final class LineSplitter: @unchecked Sendable {
    private var buffer = Data()

    func add(_ data: Data) -> [String] {
        buffer.append(data)
        var lines: [String] = []
        while let end = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            let line = buffer[buffer.startIndex..<end]
            if !line.isEmpty { lines.append(String(decoding: line, as: UTF8.self)) }
            buffer = Data(buffer[buffer.index(after: end)...])
        }
        return lines
    }

    func flush() -> String? {
        defer { buffer.removeAll() }
        return buffer.isEmpty ? nil : String(decoding: buffer, as: UTF8.self)
    }
}

final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) { lock.withLock { lines.append(line) } }
    var all: [String] { lock.withLock { lines } }
}

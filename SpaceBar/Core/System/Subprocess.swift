import Foundation

struct ProcessOutput: Equatable {
    let status: Int32
    let stdout: String
    let stderr: String
    let timedOut: Bool

    var succeeded: Bool {
        status == 0 && !timedOut
    }

    static let notLaunched = ProcessOutput(status: -1, stdout: "", stderr: "", timedOut: false)
}

enum Subprocess {
    static let searchPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    static func run(_ executable: URL, _ arguments: [String] = [], timeout: TimeInterval = 30) -> ProcessOutput {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = executable.deletingLastPathComponent().path + ":" + searchPath
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            return .notLaunched
        }

        let output = PipeReader(stdout)
        let errors = PipeReader(stderr)
        let timedOut = exited.wait(timeout: .now() + timeout) == .timedOut
        if timedOut {
            process.terminate()
            if exited.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 1)
            }
        }
        let wait: TimeInterval = timedOut ? 0.2 : 2
        return ProcessOutput(
            status: timedOut ? -1 : process.terminationStatus,
            stdout: output.text(waitingUpTo: wait),
            stderr: errors.text(waitingUpTo: wait),
            timedOut: timedOut
        )
    }

    static func run(_ path: String, _ arguments: [String] = [], timeout: TimeInterval = 30) -> ProcessOutput {
        run(URL(fileURLWithPath: path), arguments, timeout: timeout)
    }
}

private final class PipeReader: @unchecked Sendable {
    private let finished = DispatchSemaphore(value: 0)
    private var data = Data()

    init(_ pipe: Pipe) {
        let handle = pipe.fileHandleForReading
        DispatchQueue.global(qos: .utility).async { [self] in
            data = handle.readDataToEndOfFile()
            finished.signal()
        }
    }

    func text(waitingUpTo seconds: TimeInterval) -> String {
        guard finished.wait(timeout: .now() + seconds) == .success else { return "" }
        return (String(bytes: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

import Foundation

enum BackgroundWork {
    static func run<T>(
        qos: DispatchQoS.QoSClass = .utility,
        _ work: @escaping () -> T
    ) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: qos).async {
                continuation.resume(returning: work())
            }
        }
    }

    static func runThrowing<T>(
        qos: DispatchQoS.QoSClass = .utility,
        _ work: @escaping () throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: qos).async {
                continuation.resume(with: Result { try work() })
            }
        }
    }
}

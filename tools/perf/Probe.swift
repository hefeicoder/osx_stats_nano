import AppKit

// Compiled only by the integration runner. Emit progress over a pipe, never to disk.
enum Probe {
    private static var ticks = 0
    private static var draws = 0
    static var creations = 0
    private static var wakes = 0

    static func drew() { draws += 1 }
    static func didWake() { wakes += 1 }

    static func sampled() {
        ticks += 1
        print(ticks, draws, creations, wakes)
        fflush(stdout)
    }

    static func start(_ controller: StatusBarController) {
        if CommandLine.arguments.contains("--wake") {
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            }
        }
        guard CommandLine.arguments.contains("--redraw") else { return }
        var n = 0
        Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { _ in
            n += 1
            controller.display(StatsSnapshot(
                cpu: Double(n % 101),
                memory: MemoryStats(totalBytes: 100, usedBytes: UInt64((3 * n) % 101)),
                gpu: Double((n * 7) % 101),
                network: NetworkThroughput(bytesInPerSec: UInt64(n * 3000), bytesOutPerSec: 1024)
            ))
        }
    }
}

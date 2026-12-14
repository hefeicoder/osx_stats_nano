import AppKit

// Compiled only by the integration runner. Emit progress over a pipe, never to disk.
enum Probe {
    private static var ticks = 0
    private static var draws = 0
    static var creations = 0
    private static var wakes = 0
    private static var updates = 0
    private static var redrawTimer: DispatchSourceTimer?

    static func drew() { draws += 1 }
    static func didWake() { wakes += 1 }

    static func sampled() {
        ticks += 1
        report()
    }

    private static func report() {
        print(ticks, draws, creations, wakes, updates)
        fflush(stdout)
    }

    static func start(_ controller: StatusBarController) {
        if CommandLine.arguments.contains("--wake") {
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            }
        }
        guard CommandLine.arguments.contains("--redraw") else { return }
        // Drive both builds with the same stress load even when the VM coalesces timers.
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.schedule(deadline: .now(), repeating: 1.0 / 30, leeway: .milliseconds(1))
        timer.setEventHandler {
            let n = updates + 1
            controller.display(StatsSnapshot(
                cpu: Double(n % 101),
                memory: MemoryStats(totalBytes: 100, usedBytes: UInt64((3 * n) % 101)),
                gpu: Double((n * 7) % 101),
                network: NetworkThroughput(bytesInPerSec: UInt64(n * 3000), bytesOutPerSec: 1024)
            ))
            updates = n
            // Polls can be two seconds apart. Keep the measurement boundaries fresh.
            if n % 6 == 0 { report() }
        }
        redrawTimer = timer
        timer.resume()
    }
}

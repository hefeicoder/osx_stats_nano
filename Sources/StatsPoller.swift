import Foundation

final class StatsPoller {
    private let cpuMonitor = CPUMonitor()
    private let memoryMonitor = MemoryMonitor()
    private let gpuMonitor = GPUMonitor()
    private let networkMonitor = NetworkMonitor()

    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.xishu.osx-stats-nano.poller", qos: .utility)

    /// Called on the main thread only when snapshot changes meaningfully.
    var onUpdate: ((StatsSnapshot) -> Void)?

    // Per-monitor intervals in seconds
    private let cpuInterval: TimeInterval?
    private let memoryInterval: TimeInterval?
    private let gpuInterval: TimeInterval?
    private let networkInterval: TimeInterval?

    // Only visible metrics drive the timer.
    let tickInterval: TimeInterval?

    // Elapsed time tracking per monitor
    private var cpuElapsed: TimeInterval = 0
    private var memoryElapsed: TimeInterval = 0
    private var gpuElapsed: TimeInterval = 0
    private var networkElapsed: TimeInterval = 0

    // Last polled values (reused when monitor is skipped this tick)
    private var lastCPU: Double = 0
    private var lastMemory: MemoryStats = MemoryStats(totalBytes: 0, usedBytes: 0)
    private var lastGPU: Double = -1
    private var lastNetwork: NetworkThroughput = NetworkThroughput(bytesInPerSec: 0, bytesOutPerSec: 0)
    private var previous: StatsSnapshot?

    init(config: AppConfig = AppConfig()) {
        cpuInterval = config.showCPU ? config.cpuInterval : nil
        memoryInterval = config.showMemory ? config.memoryInterval : nil
        gpuInterval = config.showGPU ? config.gpuInterval : nil
        networkInterval = config.showNetwork ? config.networkInterval : nil
        tickInterval = [cpuInterval, memoryInterval, gpuInterval, networkInterval].compactMap { $0 }.min()
    }

    func start() {
        stop()
        guard let tickInterval else { return }
        // Cancellation doesn't wait for an in-flight sample. Reset on its serial queue.
        queue.sync {
            cpuMonitor.reset()
            networkMonitor.reset()
            previous = nil
            cpuElapsed = cpuInterval ?? 0
            memoryElapsed = memoryInterval ?? 0
            gpuElapsed = gpuInterval ?? 0
            networkElapsed = networkInterval ?? 0
        }

        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: tickInterval)
        t.setEventHandler { [weak self] in
            self?.poll(tickInterval)
        }
        timer = t
        t.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    private func poll(_ tickInterval: TimeInterval) {
        cpuElapsed += tickInterval
        memoryElapsed += tickInterval
        gpuElapsed += tickInterval
        networkElapsed += tickInterval

        if let cpuInterval, cpuElapsed >= cpuInterval {
            lastCPU = cpuMonitor.currentUsage()
            cpuElapsed = 0
        }
        if let memoryInterval, memoryElapsed >= memoryInterval {
            lastMemory = memoryMonitor.currentUsage()
            memoryElapsed = 0
        }
        if let gpuInterval, gpuElapsed >= gpuInterval {
            lastGPU = gpuMonitor.currentUsage()
            gpuElapsed = 0
        }
        if let networkInterval, networkElapsed >= networkInterval {
            lastNetwork = networkMonitor.currentThroughput()
            networkElapsed = 0
        }

        let snapshot = StatsSnapshot(
            cpu: lastCPU, memory: lastMemory, gpu: lastGPU, network: lastNetwork
        )

        #if RESOURCE_TEST
        if lastMemory.totalBytes > 0 {
            DispatchQueue.main.async { Probe.sampled() }
        }
        #endif

        // Skip dispatch if nothing changed meaningfully
        if let previous, !snapshot.isDifferent(from: previous) { return }
        previous = snapshot

        DispatchQueue.main.async { [weak self] in
            self?.onUpdate?(snapshot)
        }
    }
}

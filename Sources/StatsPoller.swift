import Foundation

/// One timer, independently phased deadlines. Rounding every interval to a
/// multiple of the fastest visible interval would turn 2s + 3s into 2s + 4s.
struct PollSchedule {
    struct Channel {
        let interval: TimeInterval
        private(set) var next: DispatchTime

        init(_ interval: TimeInterval, enabled: Bool, start: DispatchTime) {
            self.interval = interval
            next = enabled ? start : .distantFuture
        }

        mutating func takeIfDue(at now: DispatchTime) -> Bool {
            guard now >= next else { return false }
            let following = next + interval
            // Keep the original phase under ordinary jitter. Skip missed samples
            // after a long delay instead of issuing a burst of catch-up reads.
            next = following > now ? following : now + interval
            return true
        }
    }

    var cpu, memory, gpu, network: Channel

    init(config: AppConfig, start: DispatchTime) {
        cpu = Channel(config.cpuInterval, enabled: config.showCPU, start: start)
        memory = Channel(config.memoryInterval, enabled: config.showMemory, start: start)
        gpu = Channel(config.gpuInterval, enabled: config.showGPU, start: start)
        network = Channel(config.networkInterval, enabled: config.showNetwork, start: start)
    }

    var next: DispatchTime { min(cpu.next, memory.next, gpu.next, network.next) }
}

final class StatsPoller {
    private let cpuMonitor = CPUMonitor()
    private let memoryMonitor = MemoryMonitor()
    private let gpuMonitor = GPUMonitor()
    private let networkMonitor = NetworkMonitor()

    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.xishu.osx-stats-nano.poller", qos: .utility)
    private let config: AppConfig

    /// Called on the main thread only when snapshot changes meaningfully.
    var onUpdate: ((StatsSnapshot) -> Void)?

    private var latest = StatsSnapshot.empty
    private var previous: StatsSnapshot?

    init(config: AppConfig = AppConfig()) {
        self.config = config
    }

    func start() {
        queue.sync {
            cancelTimer()
            var schedule = PollSchedule(config: config, start: .now())
            guard schedule.next != .distantFuture else { return }
            cpuMonitor.reset()
            networkMonitor.reset()
            previous = nil
            latest = .empty

            let source = DispatchSource.makeTimerSource(queue: queue)
            source.setEventHandler { [weak self] in
                guard let self, let timer = self.timer else { return }
                let now = DispatchTime.now()
                if now >= schedule.next {
                    self.poll(&schedule, at: now, source: timer)
                }
                timer.schedule(deadline: schedule.next)
            }
            timer = source
            source.schedule(deadline: schedule.next)
            source.resume()
        }
    }

    func stop() {
        queue.sync { cancelTimer() }
    }

    private func cancelTimer() {
        timer?.cancel()
        timer = nil
    }

    private func poll(_ schedule: inout PollSchedule, at now: DispatchTime, source: DispatchSourceTimer) {
        let snapshot = StatsSnapshot(
            cpu: schedule.cpu.takeIfDue(at: now) ? cpuMonitor.currentUsage() : latest.cpu,
            memory: schedule.memory.takeIfDue(at: now) ? memoryMonitor.currentUsage() : latest.memory,
            gpu: schedule.gpu.takeIfDue(at: now) ? gpuMonitor.currentUsage() : latest.gpu,
            network: schedule.network.takeIfDue(at: now) ? networkMonitor.currentThroughput() : latest.network
        )
        latest = snapshot

        #if RESOURCE_TEST
        if snapshot.memory.totalBytes > 0 {
            DispatchQueue.main.async { Probe.sampled() }
        }
        #endif

        if let previous, !snapshot.isDifferent(from: previous) { return }
        previous = snapshot

        DispatchQueue.main.async { [weak self] in
            // A wake or stop may have cancelled this run while delivery was queued.
            guard !source.isCancelled else { return }
            self?.onUpdate?(snapshot)
        }
    }
}

import Foundation

enum ProcessMetric: Sendable {
    case cpu, memory
}

struct ProcessReading: Sendable {
    let pid: pid_t
    let name: String
    let value: Double  // Percent of one core, or bytes of physical footprint.
}

final class ProcessSampler {
    static let limit = 5
    private var timer: DispatchSourceTimer?

    struct Sample: Sendable {
        let pid: pid_t
        let start: UInt64
        let cpu: UInt64
        let memory: UInt64
    }

    deinit { timer?.cancel() }

    // The menu owns one sampler for the lifetime of an open submenu.
    func start(_ metric: ProcessMetric, interval: DispatchTimeInterval = .seconds(2),
               read: @escaping () -> [Sample] = samples,
               completion: @escaping ([ProcessReading]) -> Void) {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
        // A dispatch source never overlaps its own handlers. Keep the baseline
        // here so a new opening always starts with fresh counters.
        var previous = [pid_t: Sample]()
        var lastTime: UInt64?
        source.setEventHandler {
            guard !source.isCancelled else { return }
            let now = mach_absolute_time()
            let current = read()
            guard !source.isCancelled else { return }
            let top = Self.ranked(metric, current: current, previous: previous,
                                  elapsed: lastTime.map { now - $0 } ?? 0)
            if metric == .cpu {
                previous.removeAll(keepingCapacity: true)
                for sample in current { previous[sample.pid] = sample }
                let first = lastTime == nil
                lastTime = now
                if first {
                    source.schedule(deadline: .now() + .milliseconds(500), repeating: interval)
                    return
                }
            }
            let results = top.map { ProcessReading(pid: $0.pid, name: Self.name($0.pid), value: $0.value) }
            // AppKit tracks an open menu without draining the main dispatch queue.
            RunLoop.main.perform(inModes: [.eventTracking, .default]) {
                if !source.isCancelled { completion(results) }
            }
        }
        timer = source
        source.schedule(deadline: .now(), repeating: interval)
        source.activate()
    }

    static func ranked(_ metric: ProcessMetric, current: [Sample],
                       previous: [pid_t: Sample] = [:], elapsed: UInt64 = 0) -> [(pid: pid_t, value: Double)] {
        if metric == .cpu && elapsed == 0 { return [] }
        var top = [(pid: pid_t, value: Double)]()
        for sample in current {
            let value: Double
            switch metric {
            case .memory:
                value = Double(sample.memory)
            case .cpu:
                // CPU and elapsed time use the same Mach ticks. A reused PID has a new start time.
                guard let prior = previous[sample.pid], prior.start == sample.start,
                      sample.cpu > prior.cpu else { continue }
                value = 100 * Double(sample.cpu - prior.cpu) / Double(elapsed)
            }
            guard value > 0 else { continue }
            let index = top.firstIndex {
                value > $0.value || (value == $0.value && sample.pid < $0.pid)
            } ?? top.count
            if index < limit {
                top.insert((sample.pid, value), at: index)
                if top.count > limit { top.removeLast() }
            }
        }
        return top
    }

    private static func samples() -> [Sample] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        // Leave room for processes launched between the size query and the read.
        var ids = [pid_t](repeating: 0, count: Int(count) + 64)
        let written = ids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard written > 0 else { return [] }
        return ids.prefix(Int(written)).compactMap { $0 > 0 ? sample($0) : nil }
    }

    private static func sample(_ pid: pid_t) -> Sample? {
        var info = rusage_info_v0()
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V0, $0)
            }
        }
        guard result == 0, info.ri_proc_exit_abstime == 0 else { return nil }
        return Sample(pid: pid, start: info.ri_proc_start_abstime,
                      cpu: info.ri_user_time + info.ri_system_time, memory: info.ri_phys_footprint)
    }

    private static func name(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return "PID \(pid)" }
        let title = String(cString: buffer).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return title.isEmpty ? "PID \(pid)" : title
    }
}

import Foundation

enum ProcessMetric: Sendable {
    case cpu, memory
}

struct ProcessReading: Sendable {
    let pid: pid_t
    let name: String
    let value: Double  // Percent of one core, or bytes of physical footprint.
}

final class ProcessSampler: Sendable {
    static let limit = 5

    struct Sample: Sendable {
        let pid: pid_t
        let start: UInt64
        let cpu: UInt64
        let memory: UInt64
    }

    // The menu owns the request only while visible. Queued work holds it weakly,
    // so closing or reopening discards both pending reads and undelivered results.
    func start(_ metric: ProcessMetric, read: @escaping () -> [Sample] = samples,
               completion: @escaping ([ProcessReading]) -> Void) {
        let queue = DispatchQueue.global(qos: .userInitiated)
        queue.async { [weak self] in
            guard self != nil else { return }
            let start = mach_absolute_time()
            let first = read()
            let finish: @Sendable () -> Void = { [weak self] in
                guard self != nil else { return }
                let top = Self.ranked(metric, first: first, elapsed: mach_absolute_time() - start)
                let results = top.map { ProcessReading(pid: $0.pid, name: Self.name($0.pid), value: $0.value) }
                // The main dispatch queue can be deferred while AppKit tracks a menu.
                RunLoop.main.perform(inModes: [.eventTracking, .default]) { [weak self] in
                    if self != nil { completion(results) }
                }
            }
            if metric == .cpu {
                queue.asyncAfter(deadline: .now() + .milliseconds(500), execute: finish)
            } else {
                finish()
            }
        }
    }

    static func ranked(_ metric: ProcessMetric, first: [Sample], elapsed: UInt64 = 0,
                       reread: (pid_t) -> Sample? = sample) -> [(pid: pid_t, value: Double)] {
        var top = [(pid: pid_t, value: Double)]()
        for sample in first {
            let value: Double
            switch metric {
            case .memory:
                value = Double(sample.memory)
            case .cpu:
                // CPU and elapsed time use the same Mach ticks. A reused PID has a new start time.
                guard elapsed > 0, let next = reread(sample.pid), next.start == sample.start,
                      next.cpu > sample.cpu else { continue }
                value = 100 * Double(next.cpu - sample.cpu) / Double(elapsed)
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

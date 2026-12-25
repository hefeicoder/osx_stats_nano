import Foundation

/// One nettop stream for the open network submenu. Request process totals only,
/// without DNS lookups, socket addresses, or loopback traffic.
final class NetworkProcessMonitor {
    private let process = makeTask()

    deinit {
        if process.isRunning { process.terminate() }
    }

    static func makeTask() -> Process {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        task.arguments = ["-P", "-n", "-x", "-d", "-L", "0", "-s", "2",
                          "-t", "external", "-J", "bytes_in,bytes_out"]
        task.environment = ["LC_ALL": "C", "NSUnbufferedIO": "YES"]
        task.standardError = FileHandle.nullDevice
        // An EOF on stdin makes nettop continuously poll even in CSV mode.
        task.standardInput = Pipe()
        return task
    }

    func start(download: Bool, completion: @escaping ProcessSampler.Completion) {
        let task = process
        let pipe = Pipe()
        task.standardOutput = pipe
        // Avoid spawning a process when the pointer just passes over a row.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(120)) { [weak self] in
            guard self != nil else { return }
            defer { if task.isRunning { task.terminate() } }
            do {
                try task.run()
                var previous: UInt64?
                while self != nil, let frame = Self.readFrame(pipe.fileHandleForReading) {
                    let now = DispatchTime.now().uptimeNanoseconds
                    defer { previous = now }
                    // Delta mode starts with lifetime totals. Only subsequent
                    // frames represent bytes transferred during an interval.
                    guard let previous else { continue }
                    let seconds = Double(now - previous) / 1_000_000_000
                    let results = Self.rank(frame, download: download, seconds: seconds)
                    RunLoop.main.perform(inModes: [.eventTracking, .default]) { [weak self] in
                        if self != nil { completion(results) }
                    }
                }
            } catch {
                // A launch failure and an unexpectedly closed pipe both mean unavailable.
            }
            RunLoop.main.perform(inModes: [.eventTracking, .default]) { [weak self] in
                if self != nil { completion(nil) }
            }
        }
    }

    // nettop writes a header and a burst of rows without an end marker. A short
    // quiet period collects split writes without waiting for the next interval.
    private static func readFrame(_ input: FileHandle) -> String? {
        var data = Data()
        var fd = pollfd(fd: input.fileDescriptor, events: Int16(POLLIN), revents: 0)
        while true {
            let ready = poll(&fd, 1, data.isEmpty ? 5_000 : 50)
            if ready == 0 { break }
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0, fd.revents & Int16(POLLIN) != 0 else { return nil }
            let chunk = input.availableData
            guard !chunk.isEmpty else { return nil }
            data.append(chunk)
        }
        return data.isEmpty ? nil : String(decoding: data, as: UTF8.self)
    }

    static func rank(_ frame: String, download: Bool, seconds: Double) -> [ProcessReading]? {
        let lines = frame.split(whereSeparator: \.isNewline)
        guard seconds.isFinite, seconds > 0, let header = lines.first,
              header.split(separator: ",") == ["bytes_in", "bytes_out"] else { return nil }
        var results = [ProcessReading]()
        for line in lines.dropFirst() {
            // Read from the right because process names may contain commas or periods.
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            let end = fields.last == "" ? fields.count - 1 : fields.count
            guard end >= 3, let bytes = UInt64(fields[end - (download ? 2 : 1)]), bytes > 0 else { continue }
            let rate = Double(bytes) / seconds
            guard rate < Double(UInt64.max) else { continue }
            let owner = fields[..<(end - 2)].joined(separator: ",")
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            guard let dot = owner.lastIndex(of: "."),
                  let pid = pid_t(owner[owner.index(after: dot)...]), pid > 0 else { continue }
            let name = String(owner[..<dot])
            results.append(ProcessReading(pid: pid, name: name.isEmpty ? "PID \(pid)" : name,
                                          value: rate))
        }
        return ProcessReading.top(results)
    }
}

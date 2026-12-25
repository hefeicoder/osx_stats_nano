import Foundation
import IOKit

/// Driver-reported work per GPU client. The device-wide busy percentage is a
/// different counter, so process percentages need not sum to the menu bar value.
struct GPUProcessMonitor {
    struct Client {
        let pid: pid_t
        let name: String
        let nanoseconds: UInt64
    }

    private var previous: [UInt64: Client]?
    private var previousTime: UInt64 = 0

    mutating func sample() -> [ProcessReading]? {
        update(at: DispatchTime.now().uptimeNanoseconds, clients: Self.clients())
    }

    mutating func update(at now: UInt64, clients: [UInt64: Client]?) -> [ProcessReading]? {
        defer {
            previous = clients
            previousTime = now
        }
        guard let clients, let previous, now > previousTime else { return nil }
        // A process can own several queues. Difference each stable client before
        // grouping by PID so opening or losing a queue cannot create a spike.
        var totals = [pid_t: ProcessReading]()
        for (id, client) in clients {
            guard let prior = previous[id], prior.pid == client.pid,
                  client.nanoseconds > prior.nanoseconds else { continue }
            let usage = 100 * Double(client.nanoseconds - prior.nanoseconds) / Double(now - previousTime)
            totals[client.pid] = ProcessReading(pid: client.pid, name: client.name,
                                                value: (totals[client.pid]?.value ?? 0) + usage)
        }
        return ProcessReading.top(totals.values)
    }

    private static func clients() -> [UInt64: Client]? {
        var devices: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"),
                                           &devices) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(devices) }
        var clients = [UInt64: Client]()
        while case let device = IOIteratorNext(devices), device != 0 {
            defer { IOObjectRelease(device) }
            var children: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(device, kIOServicePlane, &children) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(children) }
            while case let child = IOIteratorNext(children), child != 0 {
                defer { IOObjectRelease(child) }
                guard let usage = IORegistryEntryCreateCFProperty(child, "AppUsage" as CFString, nil, 0)?
                        .takeRetainedValue() as? [[String: Any]], !usage.isEmpty,
                      let owner = IORegistryEntryCreateCFProperty(child, "IOUserClientCreator" as CFString, nil, 0)?
                        .takeRetainedValue() as? String,
                      let client = parse(owner: owner, usage: usage) else { continue }
                var id: UInt64 = 0
                if IORegistryEntryGetRegistryEntryID(child, &id) == KERN_SUCCESS { clients[id] = client }
            }
        }
        return clients.isEmpty ? nil : clients
    }

    static func parse(owner: String, usage: [[String: Any]]) -> Client? {
        guard owner.hasPrefix("pid "), let comma = owner.firstIndex(of: ","),
              let pid = pid_t(owner[owner.index(owner.startIndex, offsetBy: 4)..<comma]), pid > 0 else { return nil }
        let name = owner[owner.index(after: comma)...].trimmingCharacters(in: .whitespacesAndNewlines)
        var total: UInt64 = 0
        var found = false
        for entry in usage {
            guard let time = entry["accumulatedGPUTime"] as? NSNumber, time.int64Value >= 0 else { continue }
            let (sum, overflow) = total.addingReportingOverflow(time.uint64Value)
            guard !overflow else { return nil }
            total = sum
            found = true
        }
        guard found else { return nil }
        return Client(pid: pid, name: name.isEmpty ? "PID \(pid)" : name, nanoseconds: total)
    }
}

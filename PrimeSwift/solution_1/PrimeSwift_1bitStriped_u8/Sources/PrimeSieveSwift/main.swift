import Foundation
import ArgumentParser
import BenchmarkObserver

// Every timed pass allocates, initializes, calculates, observes, and releases its
// own sieve. The separate observer module keeps the completed storage observable.
@inline(never)
func completedPass(limit: Int, offset: Int) -> UInt64 {
    let sieve = PrimeSieve(limit: limit)
    sieve.runSieve()
    return sieve.withStorage { observe($0, at: offset) }
}

/// Each worker runs for the full duration. Parallel elapsed times overlap.
private struct Measurement: Sendable {
    var passes = 0
    var checksum: UInt64 = 0
    var elapsed: UInt64 = 0

    mutating func include(_ worker: Measurement) {
        passes += worker.passes
        checksum &+= worker.checksum
        elapsed = max(elapsed, worker.elapsed)
    }
}

/// Only completed measurements cross threads. All mutable state is private and
/// protected by the same condition, including the final read. No lock is taken
/// inside a timed pass.
private final class Results: @unchecked Sendable {
    private let condition = NSCondition()
    private var remaining: Int
    private var total = Measurement()

    init(workers: Int) {
        remaining = workers
    }

    func submit(_ measurement: Measurement) {
        condition.lock()
        defer { condition.unlock() }
        total.include(measurement)
        remaining -= 1
        if remaining == 0 { condition.signal() }
    }

    func waitForAll() -> Measurement {
        condition.lock()
        defer { condition.unlock() }
        while remaining > 0 { condition.wait() }
        return total
    }
}

private struct Benchmark: Sendable {
    let limit: Int
    let targetNanoseconds: UInt64

    func run(threads: Int) -> Measurement {
        if threads == 1 { return measure() }

        // The reported thread count requires a dedicated thread for each run.
        let results = Results(workers: threads)
        for _ in 0..<threads {
            Thread.detachNewThread { results.submit(self.measure()) }
        }
        return results.waitForAll()
    }

    private func measure() -> Measurement {
        let byteCount = PrimeSieve.storageLayout(for: limit).byteCount
        var result = Measurement()
        let start = DispatchTime.now().uptimeNanoseconds
        repeat {
            // withStorage passes nil to the observer when the sieve has no bytes.
            let offset = byteCount == 0 ? 0 : result.passes % byteCount
            result.checksum &+= completedPass(limit: limit, offset: offset)
            result.passes += 1
            result.elapsed = DispatchTime.now().uptimeNanoseconds - start
        } while result.elapsed < targetNanoseconds
        return result
    }
}

struct PrimeSieveSwift: ParsableCommand {
    public static let configuration = CommandConfiguration(abstract: "Generate Primes")

    @Option(name: [.customLong("upper-limit"), .customShort("n")], help: "Compute all primes below this limit.")
    private var upperLimit = 1_000_000

    @Option(name: [.customLong("time"), .customShort("t")], help: "Minimum running time in seconds.")
    private var maxTime = 5.0

    @Option(name: [.customLong("list-results"), .customShort("l")], help: "List all computed primes.")
    private var listResults = false

    @Option(name: [.customLong("threads")], help: "Threads, each running its own sieves for the full time; 0 selects the active processor count.")
    private var threads = 1

    func validate() throws {
        guard upperLimit >= 0 else {
            throw ValidationError("The upper limit must be nonnegative.")
        }
        guard threads >= 0 else {
            throw ValidationError("The thread count must be nonnegative; 0 selects the active processor count.")
        }
        _ = try validatedNanoseconds(for: maxTime)
    }

    func run() throws {
        let benchmark = Benchmark(limit: upperLimit, targetNanoseconds: try validatedNanoseconds(for: maxTime))
        let threadCount = threads == 0 ? ProcessInfo.processInfo.activeProcessorCount : threads
        let result = benchmark.run(threads: threadCount)
        try report(result, threads: threadCount)
    }

    private func report(_ result: Measurement, threads threadCount: Int) throws {
        let limit = upperLimit
        let passes = result.passes
        let duration = Double(result.elapsed) / 1_000_000_000

        // Keep the benchmark's numeric bound unchanged. The class includes its
        // limit; the existing CLI lists and counts only primes below upperLimit.
        // Validation, enumeration, and printing are outside the timed interval.
        let check = PrimeSieve(limit: limit)
        check.runSieve()
        let inclusivePrimes = check.primes()
        // Sorted inclusive output can exceed the CLI's exclusive bound only at
        // its final element. Keep a slice instead of allocating a filtered array.
        let primes = inclusivePrimes.dropLast(inclusivePrimes.last == limit ? 1 : 0)
        let primeCounts = [
                     10:         4,
                    100:        25,
                  1_000:       168,
                 10_000:     1_229,
                100_000:     9_592,
              1_000_000:    78_498,
             10_000_000:   664_579,
            100_000_000: 5_761_455,
        ]
        let valid = primeCounts[limit].map { $0 == primes.count }
        if let valid, !valid {
            throw ValidationError("Unexpected prime count: \(primes.count) below \(limit).")
        }
        if listResults {
            FileHandle.standardError.write(Data((primes.map(String.init).joined(separator: ", ") + "\n").utf8))
        }
        let validation = valid.map { String($0) } ?? "unknown"
        let diagnostic = "Passes: \(passes), Time: \(duration), Avg: \(duration / Double(passes)), "
            + "Threads: \(threadCount), Limit: \(limit), Count: \(primes.count), "
            + "Valid: \(validation), Checksum: \(result.checksum)\n"
        FileHandle.standardError.write(Data(diagnostic.utf8))
        let label = threadCount == 1 ? "yellowcub_fahlman_striped_UInt8" : "yellowcub_fahlman_striped_UInt8_threaded"
        print("\(label);\(passes);\(duration);\(threadCount);algorithm=base,faithful=yes,bits=1")
    }
}

PrimeSieveSwift.main()

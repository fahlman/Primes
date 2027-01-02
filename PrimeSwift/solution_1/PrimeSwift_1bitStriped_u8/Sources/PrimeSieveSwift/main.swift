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

private struct Measurement {
    var passes = 0
    var checksum: UInt64 = 0
    var elapsed: UInt64 = 0
}

private func measure(limit: Int, targetNanoseconds: UInt64) -> Measurement {
    let byteCount = PrimeSieve.storageLayout(for: limit).byteCount
    var result = Measurement()
    let start = DispatchTime.now().uptimeNanoseconds
    repeat {
        // Cycle through the storage one byte per pass. An empty sieve has no byte to read.
        let offset = byteCount == 0 ? 0 : result.passes % byteCount
        result.checksum &+= completedPass(limit: limit, offset: offset)
        result.passes += 1
        result.elapsed = DispatchTime.now().uptimeNanoseconds - start
    } while result.elapsed < targetNanoseconds
    return result
}

struct PrimeSieveSwift: ParsableCommand {
    public static let configuration = CommandConfiguration(abstract: "Generate Primes")

    @Option(name: [.customLong("upper-limit"), .customShort("n")], help: "Compute all primes below this limit.")
    private var upperLimit = 1_000_000

    @Option(name: [.customLong("time"), .customShort("t")], help: "Minimum running time in seconds.")
    private var minimumTime = 5.0

    @Option(name: [.customLong("list-results"), .customShort("l")], help: "List all computed primes.")
    private var listResults = false

    func run() throws {
        guard upperLimit >= 0 else {
            throw ValidationError("The upper limit must be nonnegative.")
        }
        let duration = try validatedNanoseconds(for: minimumTime)
        try report(measure(limit: upperLimit, targetNanoseconds: duration))
    }

    private func report(_ result: Measurement) throws {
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
            + "Threads: 1, Limit: \(limit), Count: \(primes.count), "
            + "Valid: \(validation), Checksum: \(result.checksum)\n"
        FileHandle.standardError.write(Data(diagnostic.utf8))
        let label = "yellowcub_fahlman_striped_UInt8"
        print("\(label);\(passes);\(duration);1;algorithm=base,faithful=yes,bits=1")
    }
}

PrimeSieveSwift.main()

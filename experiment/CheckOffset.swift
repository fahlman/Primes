// Appended to the worker declarations in an untimed copy only. A test clock
// advances once per checked observation. Each worker gets its own reference
// counter, independent of the index that the runner passes to the observer.
private final class CheckClock: NSObject {
    var uptimeNanoseconds: UInt64 = 0

    static func now() -> CheckClock {
        let cache = Thread.current.threadDictionary
        if let clock = cache["striped.offset.clock"] as? CheckClock { return clock }
        let clock = CheckClock()
        cache["striped.offset.clock"] = clock
        return clock
    }
}

private let testLimit = Int(CommandLine.arguments[1])!
private let expectedCount = Int(CommandLine.arguments[2])!
private let workers = Int(CommandLine.arguments[3])!
private let passes = 2 * expectedCount + 7
private let reference: [UInt8] = {
    precondition(PrimeSieve.storageLayout(for: testLimit).byteCount == expectedCount)
    let sieve = PrimeSieve(limit: testLimit)
    sieve.runSieve()
    return sieve.withStorage { storage in
        precondition((storage == nil) == (expectedCount == 0))
        return Array(UnsafeRawBufferPointer(start: storage, count: expectedCount))
    }
}()

private func checkedObserve(_ storage: UnsafeRawPointer?, at index: Int) -> UInt64 {
    let clock = CheckClock.now()
    let n = Int(clock.uptimeNanoseconds)
    let expected = expectedCount == 0 ? 0 : n % expectedCount
    precondition(n < passes && index == expected)
    precondition((storage == nil) == reference.isEmpty)
    let actual = observe(storage, at: index)
    precondition(actual == (reference.isEmpty ? 0 : UInt64(reference[expected])))
    clock.uptimeNanoseconds += 1
    return actual
}

private var expectedSum: UInt64 = 0
if !reference.isEmpty {
    for i in 0..<passes { expectedSum &+= UInt64(reference[i % reference.count]) }
}
private let result = Benchmark(limit: testLimit, targetNanoseconds: UInt64(passes)).run(threads: workers)
precondition(result.elapsed == UInt64(passes))
precondition(result.passes == passes * workers)
precondition(result.checksum == expectedSum &* UInt64(workers))
print("verified bytes=\(expectedCount) threads=\(workers) passes=\(result.passes) checksum=\(result.checksum)")

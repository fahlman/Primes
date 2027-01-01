// The cost of every factor inside whole passes, by how its multiples are marked. One
// thread, limit 1,000,000. A diagnosis, not a benchmark entry. The workflow compiles it
// with the files Generate.swift writes and this branch's sieve, whose members it makes
// internal.
import Dispatch

typealias Raw = UnsafeMutableRawPointer

/// Alignment of the next sieve's buffer. 16 is what the entry gets today.
var storageAlignment = 16

/// The multiples of p in one 64-bit lane, one bit at a time.
@inline(__always)
func bits(_ first: Int, _ p: Int) -> UInt64 {
    var value: UInt64 = 0
    var bit = first
    while bit < 64 {
        value |= 1 << UInt64(truncatingIfNeeded: bit)
        bit &+= p
    }
    return value
}

/// One multiple, in its own word.
@inline(__always)
func mark64(_ group: Raw, _ word: Int, _ bit: Int) {
    let value = group.loadUnaligned(fromByteOffset: word &* 8, as: UInt64.self)
    group.storeBytes(of: value | 1 &<< UInt64(truncatingIfNeeded: bit), toByteOffset: word &* 8, as: UInt64.self)
}

@inline(__always)
func mark128(_ group: Raw, _ chunk: Int, _ a: Int, _ b: Int, _ p: Int) {
    let value = group.loadUnaligned(fromByteOffset: chunk &* 16, as: SIMD2<UInt64>.self)
    group.storeBytes(of: value | SIMD2(bits(a, p), bits(b, p)), toByteOffset: chunk &* 16, as: SIMD2<UInt64>.self)
}

func wide(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool, width: Int) {
    let end = sieve.oddCount
    var bit = (p * p - 3) / 2
    while bit < end && bit & (width - 1) != 0 {
        sieve.storage[bit >> 3] |= UInt8(1) << (bit & 7)
        bit += p
    }
    let groups = (end / width - bit / width) / p
    let sweep = PrimeSieve.Sweep(from: bit >> 3, groups: groups, groupBytes: width / 8 * p, descending: descending)
    let tail = bit + groups * width * p
    if descending { sieve.markSingles(of: p, from: tail, to: end) }
    let bytes = Raw(sieve.storage)
    if width == 128 { wide128(bytes, sweep, p) } else { wide64(bytes, sweep, p) }
    if !descending { sieve.markSingles(of: p, from: tail, to: end) }
}

func today(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool) {
    if p < 64 { sieve.markWordDenseMultiples(of: p, descending: descending) }
    else if p < 112 { sieve.markVectorDenseMultiples(of: p, descending: descending) }
    else { sieve.markSparseMultiples(of: p, descending: descending) }
}

/// How the single-mark loop through 64-bit words is written.
enum Shape { case chained, falling, falling8, separate }

/// Single marks through 64-bit words: each multiple sets its own bit in its own word.
@inline(__always)
func words(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool, _ shape: Shape) {
    let words = UnsafeMutableRawPointer(sieve.storage).assumingMemoryBound(to: UInt64.self)
    let end = (sieve.byteCount >> 3) << 6
    let first = (p * p - 3) / 2
    let count = shape == .falling8 ? 8 : 4
    let groups = first < end ? ((end - first + p - 1) / p) / count : 0
    let length = count * p
    let tail = first + groups * length
    @inline(__always) func mark(_ bit: Int) {
        words[bit >> 6] |= 1 &<< UInt64(truncatingIfNeeded: bit)
    }
    if descending { sieve.markSingles(of: p, from: tail, to: sieve.byteCount << 3) }
    var bit = descending ? tail - length : first
    let stop = descending ? first - length : tail
    let step = descending ? -length : length
    switch shape {
    case .chained:
        // The previous run's two loops.
        if descending {
            while bit != stop {
                mark(bit &+ 3 &* p)
                mark(bit &+ 2 &* p)
                mark(bit &+ p)
                mark(bit)
                bit &-= 4 &* p
            }
        } else {
            while bit != stop {
                mark(bit)
                mark(bit &+ p)
                mark(bit &+ 2 &* p)
                mark(bit &+ 3 &* p)
                bit &+= 4 &* p
            }
        }
    case .falling:
        // One loop for both directions, each group marked from its last multiple.
        while bit != stop {
            mark(bit &+ 3 &* p)
            mark(bit &+ 2 &* p)
            mark(bit &+ p)
            mark(bit)
            bit &+= step
        }
    case .falling8:
        while bit != stop {
            mark(bit &+ 7 &* p)
            mark(bit &+ 6 &* p)
            mark(bit &+ 5 &* p)
            mark(bit &+ 4 &* p)
            mark(bit &+ 3 &* p)
            mark(bit &+ 2 &* p)
            mark(bit &+ p)
            mark(bit)
            bit &+= step
        }
    case .separate:
        // Each of the four marks keeps its own position.
        var second = bit &+ p, third = bit &+ 2 &* p, fourth = bit &+ 3 &* p
        while bit != stop {
            mark(bit)
            mark(second)
            mark(third)
            mark(fourth)
            bit &+= step
            second &+= step
            third &+= step
            fourth &+= step
        }
    }
    if !descending { sieve.markSingles(of: p, from: tail, to: sieve.byteCount << 3) }
}

@inline(never) func chained(_ s: PrimeSieve, _ p: Int, _ d: Bool) { words(s, p, d, .chained) }
@inline(never) func falling(_ s: PrimeSieve, _ p: Int, _ d: Bool) { words(s, p, d, .falling) }
@inline(never) func falling8(_ s: PrimeSieve, _ p: Int, _ d: Bool) { words(s, p, d, .falling8) }
@inline(never) func separate(_ s: PrimeSieve, _ p: Int, _ d: Bool) { words(s, p, d, .separate) }

/// One sieve and the way its factors are marked.
struct Run {
    let bytes: UnsafeMutablePointer<UInt8>
    let owner: AnyObject
    let mark: (Int, Bool) -> Void
}

let limit = 1_000_000

func run(alignment: Int, _ mark: @escaping (PrimeSieve, Int, Bool) -> Void) -> Run {
    storageAlignment = alignment
    let sieve = PrimeSieve(limit: limit)
    return Run(bytes: sieve.storage, owner: sieve) { mark(sieve, $0, $1) }
}


/// Today's way up to 111, another sparse loop above it.
func sparsely(_ mark: @escaping (PrimeSieve, Int, Bool) -> Void) -> (PrimeSieve, Int, Bool) -> Void {
    { sieve, p, descending in
        if p < 112 { today(sieve, p, descending) } else { mark(sieve, p, descending) }
    }
}

@inline(never)
func pass(_ make: () -> Run, _ times: inout [UInt64]) -> Run {
    let run = make()
    var descending = false
    var index = 0
    var p = 3
    while p <= limit / p {
        let candidate = (p - 3) / 2
        if run.bytes[candidate >> 3] & (UInt8(1) << (candidate & 7)) == 0 {
            let start = DispatchTime.now().uptimeNanoseconds
            run.mark(p, descending)
            times[index] += DispatchTime.now().uptimeNanoseconds - start
            descending.toggle()
            index += 1
        }
        p += 2
    }
    return run
}

@main
struct WidthBench {
    static func main() {
        let ways: [(name: String, make: () -> Run)] = [
            ("today", { run(alignment: 16, today) }),
            ("chained", { run(alignment: 16, sparsely(chained)) }),
            ("falling", { run(alignment: 16, sparsely(falling)) }),
            ("falling8", { run(alignment: 16, sparsely(falling8)) }),
            ("separate", { run(alignment: 16, sparsely(separate)) }),
            ("g64", { run(alignment: 16, sparsely { s, p, d in
                if p < 256 { wide(s, p, d, width: 64) } else { falling(s, p, d) }
            }) }),
            ("g128", { run(alignment: 16, sparsely { s, p, d in
                if p < 256 { wide(s, p, d, width: 128) } else { falling(s, p, d) }
            }) }),
        ]
        let factors = (3...999).filter { n in n % 2 == 1 && !(3..<n).prefix { $0 * $0 <= n }.contains { n % $0 == 0 } }
        let byteCount = PrimeSieve.storageLayout(for: limit).byteCount

        // Every way must leave the same flags. The last byte's top bit is padding.
        var unused = [UInt64](repeating: 0, count: factors.count)
        let reference = pass(ways[0].make, &unused)
        for way in ways {
            let result = pass(way.make, &unused)
            for byte in 0..<byteCount {
                let valid: UInt8 = byte == byteCount - 1 ? 0x7F : 0xFF
                precondition(result.bytes[byte] & valid == reference.bytes[byte] & valid, "\(way.name) at byte \(byte)")
            }
        }
        withExtendedLifetime(reference) {}
        print("checked \(ways.count) ways")

        let rounds = 15, passes = 500
        var samples = [[[Double]]](repeating: .init(repeating: [], count: factors.count + 1), count: ways.count)
        for round in 0..<rounds {
            for offset in ways.indices {
                let way = (offset + round) % ways.count
                for _ in 0..<20 { _ = pass(ways[way].make, &unused) }
                var times = [UInt64](repeating: 0, count: factors.count)
                let start = DispatchTime.now().uptimeNanoseconds
                for _ in 0..<passes { _ = pass(ways[way].make, &times) }
                let whole = DispatchTime.now().uptimeNanoseconds - start
                for (index, time) in (times + [whole]).enumerated() {
                    samples[way][index].append(Double(time) / Double(passes))
                }
            }
        }
        let medians = samples.map { $0.map { $0.sorted()[rounds / 2] } }
        print("ns factor " + ways.map(\.name).joined(separator: " "))
        for (index, p) in factors.enumerated() {
            print("ns \(p) " + medians.map { String(Int($0[index].rounded())) }.joined(separator: " "))
        }
        for band in [3...31, 37...61, 67...109, 113...151, 157...199, 211...251, 257...509, 521...997] {
            let sums = medians.map { row in
                factors.enumerated().reduce(0.0) { band.contains($1.element) ? $0 + row[$1.offset] : $0 }
            }
            print("ns \(band.lowerBound)-\(band.upperBound) " + sums.map { String(Int($0.rounded())) }.joined(separator: " "))
        }
        print("ns pass " + medians.map { String(Int($0[factors.count].rounded())) }.joined(separator: " "))
    }
}

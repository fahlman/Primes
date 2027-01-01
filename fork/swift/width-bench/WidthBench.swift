// The cost of every factor inside whole passes, by how its multiples are marked. One
// thread, limit 1,000,000. A diagnosis, not a benchmark entry. The workflow compiles it
// with the files Generate.swift writes and two sieves whose members it makes internal: this branch's, and
// the earlier mask version, renamed MaskSieve, with masks up to 255.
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

@inline(__always)
func mark64(_ group: Raw, _ chunk: Int, _ a: Int, _ p: Int) {
    let value = group.loadUnaligned(fromByteOffset: chunk &* 8, as: UInt64.self)
    group.storeBytes(of: value | bits(a, p), toByteOffset: chunk &* 8, as: UInt64.self)
}

@inline(__always)
func mark128(_ group: Raw, _ chunk: Int, _ a: Int, _ b: Int, _ p: Int) {
    let value = group.loadUnaligned(fromByteOffset: chunk &* 16, as: SIMD2<UInt64>.self)
    group.storeBytes(of: value | SIMD2(bits(a, p), bits(b, p)), toByteOffset: chunk &* 16, as: SIMD2<UInt64>.self)
}

@inline(__always)
func mark256(_ group: Raw, _ chunk: Int, _ a: Int, _ b: Int, _ c: Int, _ d: Int, _ p: Int) {
    let value = group.loadUnaligned(fromByteOffset: chunk &* 32, as: SIMD4<UInt64>.self)
    group.storeBytes(of: value | SIMD4(bits(a, p), bits(b, p), bits(c, p), bits(d, p)),
                     toByteOffset: chunk &* 32, as: SIMD4<UInt64>.self)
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
    switch width {
    case 64: wide64(bytes, sweep, p)
    case 128: wide128(bytes, sweep, p)
    default: wide256(bytes, sweep, p)
    }
    if !descending { sieve.markSingles(of: p, from: tail, to: end) }
}

func today(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool) {
    if p < 64 { sieve.markWordDenseMultiples(of: p, descending: descending) }
    else if p < 112 { sieve.markVectorDenseMultiples(of: p, descending: descending) }
    else { sieve.markSparseMultiples(of: p, descending: descending) }
}

/// The sparse loop with sixteen marks per iteration instead of eight.
func sixteen(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool) {
    switch p & 7 {
    case 1: sixteenGroups(sieve, p, descending, 0x80, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40)
    case 3: sixteenGroups(sieve, p, descending, 0x08, 0x40, 0x02, 0x10, 0x80, 0x04, 0x20, 0x01)
    case 5: sixteenGroups(sieve, p, descending, 0x08, 0x01, 0x20, 0x04, 0x80, 0x10, 0x02, 0x40)
    default: sixteenGroups(sieve, p, descending, 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01)
    }
}

@inline(__always)
func sixteenGroups(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool,
                   _ m0: UInt8, _ m1: UInt8, _ m2: UInt8, _ m3: UInt8,
                   _ m4: UInt8, _ m5: UInt8, _ m6: UInt8, _ m7: UInt8) {
    let bytes = sieve.storage
    let first = (p * p - 3) / 2
    let bit = first & 7
    let r1 = (bit + p) >> 3, r2 = (bit + 2 * p) >> 3, r3 = (bit + 3 * p) >> 3
    let r4 = (bit + 4 * p) >> 3, r5 = (bit + 5 * p) >> 3, r6 = (bit + 6 * p) >> 3
    let r7 = (bit + 7 * p) >> 3
    let room = sieve.byteCount - p - r7 - (first >> 3)
    let groups = room > 0 ? (room + 2 * p - 1) / (2 * p) : 0
    let sweep = PrimeSieve.Sweep(from: first >> 3, groups: groups, groupBytes: 2 * p, descending: descending)
    let tail = first + groups * 16 * p
    if descending { sieve.markSingles(of: p, from: tail, to: sieve.byteCount << 3) }
    var byte = sweep.start
    while byte != sweep.stop {
        bytes[byte] |= m0
        bytes[byte &+ r1] |= m1
        bytes[byte &+ r2] |= m2
        bytes[byte &+ r3] |= m3
        bytes[byte &+ r4] |= m4
        bytes[byte &+ r5] |= m5
        bytes[byte &+ r6] |= m6
        bytes[byte &+ r7] |= m7
        let next = byte &+ p
        bytes[next] |= m0
        bytes[next &+ r1] |= m1
        bytes[next &+ r2] |= m2
        bytes[next &+ r3] |= m3
        bytes[next &+ r4] |= m4
        bytes[next &+ r5] |= m5
        bytes[next &+ r6] |= m6
        bytes[next &+ r7] |= m7
        byte &+= sweep.stride
    }
    if !descending { sieve.markSingles(of: p, from: tail, to: sieve.byteCount << 3) }
}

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

func widest(_ width: Int) -> (PrimeSieve, Int, Bool) -> Void {
    { sieve, p, descending in
        if p < width { wide(sieve, p, descending, width: width) }
        else { today(sieve, p, descending) }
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
            ("today-64", { run(alignment: 64, today) }),
            ("w64", { run(alignment: 16, widest(64)) }),
            ("w128", { run(alignment: 16, widest(128)) }),
            ("w256", { run(alignment: 64, widest(256)) }),
            ("w256-16", { run(alignment: 16, widest(256)) }),
            ("mask", {
                let sieve = MaskSieve(limit: limit)
                return Run(bytes: sieve.storage, owner: sieve) {
                    if $0 < 256 { sieve.markMaskedMultiples(of: $0, descending: $1) }
                    else { sieve.markSparseMultiples(of: $0, descending: $1) }
                }
            }),
            ("sixteen", {
                run(alignment: 16) { sieve, p, descending in
                    if p < 112 { today(sieve, p, descending) } else { sixteen(sieve, p, descending) }
                }
            }),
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
        for (index, p) in factors.enumerated() where p < 260 {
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

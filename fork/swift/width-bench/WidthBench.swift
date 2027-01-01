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

/// One vector, whose lanes are marked in place.
@inline(__always)
func mark256(_ group: Raw, _ chunk: Int, _ a: Int, _ b: Int, _ c: Int, _ d: Int, _ p: Int) {
    var value = group.loadUnaligned(fromByteOffset: chunk &* 32, as: SIMD4<UInt64>.self)
    value[0] |= bits(a, p)
    value[1] |= bits(b, p)
    value[2] |= bits(c, p)
    value[3] |= bits(d, p)
    group.storeBytes(of: value, toByteOffset: chunk &* 32, as: SIMD4<UInt64>.self)
}

/// Four words, which the compiler may join into a vector.
@inline(__always)
func mark4064(_ group: Raw, _ chunk: Int, _ a: Int, _ b: Int, _ c: Int, _ d: Int, _ p: Int) {
    mark64(group, chunk &* 4, a, p)
    mark64(group, chunk &* 4 &+ 1, b, p)
    mark64(group, chunk &* 4 &+ 2, c, p)
    mark64(group, chunk &* 4 &+ 3, d, p)
}

func wide(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool, style: Int) {
    let width = style == 4064 ? 256 : style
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
    switch style {
    case 128: wide128(bytes, sweep, p)
    case 256: wide256(bytes, sweep, p)
    default: wide4064(bytes, sweep, p)
    }
    if !descending { sieve.markSingles(of: p, from: tail, to: end) }
}

func today(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool) {
    if p < 64 { sieve.markWordDenseMultiples(of: p, descending: descending) }
    else if p < 112 { sieve.markVectorDenseMultiples(of: p, descending: descending) }
    else { sieve.markSparseMultiples(of: p, descending: descending) }
}

typealias SparseGroup = (UnsafeMutablePointer<UInt8>, Int, Offsets, Masks) -> Void
typealias Offsets = (Int, Int, Int, Int, Int, Int, Int)
typealias Masks = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)

/// The sieve's own sparse loop, with each group of eight marks left to `up` or `down`.
@inline(__always)
func sparse(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool, up: SparseGroup, down: SparseGroup) {
    switch p & 7 {
    case 1: sparse(sieve, p, descending, (0x80, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40), up, down)
    case 3: sparse(sieve, p, descending, (0x08, 0x40, 0x02, 0x10, 0x80, 0x04, 0x20, 0x01), up, down)
    case 5: sparse(sieve, p, descending, (0x08, 0x01, 0x20, 0x04, 0x80, 0x10, 0x02, 0x40), up, down)
    default: sparse(sieve, p, descending, (0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01), up, down)
    }
}

@inline(__always)
func sparse(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool, _ m: Masks, _ up: SparseGroup, _ down: SparseGroup) {
    let first = (p * p - 3) / 2
    let bit = first & 7
    let r = ((bit + p) >> 3, (bit + 2 * p) >> 3, (bit + 3 * p) >> 3, (bit + 4 * p) >> 3,
             (bit + 5 * p) >> 3, (bit + 6 * p) >> 3, (bit + 7 * p) >> 3)
    let room = sieve.byteCount - r.6 - (first >> 3)
    let groups = room > 0 ? (room + p - 1) / p : 0
    let tail = first + groups * 8 * p
    var byte = first >> 3
    if descending {
        sieve.markSingles(of: p, from: tail, to: sieve.byteCount << 3)
        let stop = byte - p
        byte = stop + groups * p
        while byte != stop { down(sieve.storage, byte, r, m); byte &-= p }
    } else {
        let stop = byte + groups * p
        while byte != stop { up(sieve.storage, byte, r, m); byte &+= p }
        sieve.markSingles(of: p, from: tail, to: sieve.byteCount << 3)
    }
}

@inline(__always)
func rising(_ bytes: UnsafeMutablePointer<UInt8>, _ byte: Int, _ r: Offsets, _ m: Masks) {
    bytes[byte] |= m.0
    bytes[byte &+ r.0] |= m.1
    bytes[byte &+ r.1] |= m.2
    bytes[byte &+ r.2] |= m.3
    bytes[byte &+ r.3] |= m.4
    bytes[byte &+ r.4] |= m.5
    bytes[byte &+ r.5] |= m.6
    bytes[byte &+ r.6] |= m.7
}

/// The same marks from the last to the first, so a downward sweep never turns back.
@inline(__always)
func falling(_ bytes: UnsafeMutablePointer<UInt8>, _ byte: Int, _ r: Offsets, _ m: Masks) {
    bytes[byte &+ r.6] |= m.7
    bytes[byte &+ r.5] |= m.6
    bytes[byte &+ r.4] |= m.5
    bytes[byte &+ r.3] |= m.4
    bytes[byte &+ r.2] |= m.3
    bytes[byte &+ r.1] |= m.2
    bytes[byte &+ r.0] |= m.1
    bytes[byte] |= m.0
}

/// The same marks with all eight bytes read before any is written. They are distinct.
@inline(__always)
func readFirst(_ bytes: UnsafeMutablePointer<UInt8>, _ byte: Int, _ r: Offsets, _ m: Masks) {
    let b0 = bytes[byte], b1 = bytes[byte &+ r.0], b2 = bytes[byte &+ r.1], b3 = bytes[byte &+ r.2]
    let b4 = bytes[byte &+ r.3], b5 = bytes[byte &+ r.4], b6 = bytes[byte &+ r.5], b7 = bytes[byte &+ r.6]
    bytes[byte] = b0 | m.0
    bytes[byte &+ r.0] = b1 | m.1
    bytes[byte &+ r.1] = b2 | m.2
    bytes[byte &+ r.2] = b3 | m.3
    bytes[byte &+ r.3] = b4 | m.4
    bytes[byte &+ r.4] = b5 | m.5
    bytes[byte &+ r.5] = b6 | m.6
    bytes[byte &+ r.6] = b7 | m.7
}

/// Single marks through whole words: each multiple sets its own bit in its own word.
@inline(__always)
func words<Word: FixedWidthInteger>(_ sieve: PrimeSieve, _ p: Int, _ descending: Bool, _: Word.Type) {
    let words = UnsafeMutableRawPointer(sieve.storage).assumingMemoryBound(to: Word.self)
    let width = Word.bitWidth
    let shift = width.trailingZeroBitCount
    let end = sieve.byteCount * 8 / width * width
    let first = (p * p - 3) / 2
    let groups = first < end ? ((end - first + p - 1) / p) / 4 : 0
    let tail = first + groups * 4 * p
    @inline(__always) func mark(_ bit: Int) {
        words[bit >> shift] |= 1 &<< Word(truncatingIfNeeded: bit)
    }
    if descending {
        sieve.markSingles(of: p, from: tail, to: sieve.byteCount << 3)
        let stop = first - 4 * p
        var bit = tail - 4 * p
        while bit != stop {
            mark(bit &+ 3 &* p)
            mark(bit &+ 2 &* p)
            mark(bit &+ p)
            mark(bit)
            bit &-= 4 &* p
        }
    } else {
        var bit = first
        while bit != tail {
            mark(bit)
            mark(bit &+ p)
            mark(bit &+ 2 &* p)
            mark(bit &+ 3 &* p)
            bit &+= 4 &* p
        }
        sieve.markSingles(of: p, from: tail, to: sieve.byteCount << 3)
    }
}

@inline(never) func sparseFalling(_ s: PrimeSieve, _ p: Int, _ d: Bool) { sparse(s, p, d, up: rising, down: falling) }
@inline(never) func sparseReadFirst(_ s: PrimeSieve, _ p: Int, _ d: Bool) { sparse(s, p, d, up: readFirst, down: readFirst) }
@inline(never) func sparseWords64(_ s: PrimeSieve, _ p: Int, _ d: Bool) { words(s, p, d, UInt64.self) }
@inline(never) func sparseWords32(_ s: PrimeSieve, _ p: Int, _ d: Bool) { words(s, p, d, UInt32.self) }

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

/// Today's way from `last` up, generated handlers below it.
func widest(_ style: Int, below last: Int) -> (PrimeSieve, Int, Bool) -> Void {
    { sieve, p, descending in
        if p < last { wide(sieve, p, descending, style: style) } else { today(sieve, p, descending) }
    }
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
            ("w128", { run(alignment: 16, widest(128, below: 256)) }),
            ("w256", { run(alignment: 64, widest(256, below: 112)) }),
            ("w4x64", { run(alignment: 64, widest(4064, below: 112)) }),
            ("falling", { run(alignment: 16, sparsely(sparseFalling)) }),
            ("readfirst", { run(alignment: 16, sparsely(sparseReadFirst)) }),
            ("words64", { run(alignment: 16, sparsely(sparseWords64)) }),
            ("words32", { run(alignment: 16, sparsely(sparseWords32)) }),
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

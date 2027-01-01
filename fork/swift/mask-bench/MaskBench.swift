// Cost of marking one small factor through today's generated handlers and through
// masks, in one sieve on one thread. A diagnosis, not a benchmark entry. The workflow
// compiles it with two copies of PrimeSieve.swift whose methods it makes internal:
// today's, renamed GeneratedSieve, and this branch's.
import Dispatch

typealias Bytes = UnsafeMutablePointer<UInt8>

@inline(never)
func generated(_ sieve: GeneratedSieve, _ p: Int) {
    if p == 3 { sieve.markDenseMultiples(of: p) }
    else if p < 64 { sieve.markWordDenseMultiples(of: p) }
    else { sieve.markVectorDenseMultiples(of: p) }
}

@inline(never)
func mask(_ sieve: PrimeSieve, _ p: Int) { sieve.markMaskedMultiples(of: p, descending: false) }

/// One mask of 16 periods, so that every mask chunk starts on a 16-byte boundary.
/// It is composed one multiple at a time, like the sieve's own.
@inline(never)
func aligned(_ bytes: Bytes, _ end: Int, _ p: Int) {
    alignedMask(bytes, end, p, block: 128) { mask, target in
        for chunk in 0..<8 {
            let offset = chunk * 16
            let value = target.load(fromByteOffset: offset, as: SIMD2<UInt64>.self)
                | mask.load(fromByteOffset: offset, as: SIMD2<UInt64>.self)
            target.storeBytes(of: value, toByteOffset: offset, as: SIMD2<UInt64>.self)
        }
    }
}

/// `aligned`, with 64-bit words in place of vectors.
@inline(never)
func words(_ bytes: Bytes, _ end: Int, _ p: Int) {
    alignedMask(bytes, end, p, block: 64) { mask, target in
        for chunk in 0..<8 {
            let offset = chunk * 8
            let value = target.load(fromByteOffset: offset, as: UInt64.self)
                | mask.load(fromByteOffset: offset, as: UInt64.self)
            target.storeBytes(of: value, toByteOffset: offset, as: UInt64.self)
        }
    }
}

@inline(__always)
func alignedMask(_ bytes: Bytes, _ end: Int, _ p: Int, block: Int,
                 _ apply: (UnsafeRawPointer, UnsafeMutableRawPointer) -> Void) {
    var bit = (p * p - 3) / 2
    let first = (((bit + 7) >> 3) + 15) & ~15
    while bit < min(first, end) << 3 {
        bytes[bit >> 3] |= UInt8(1) << (bit & 7)
        bit += p
    }
    guard first < end else { return }
    let period = 16 * p
    withUnsafeTemporaryAllocation(byteCount: 16 * 112 + 128, alignment: 64) { buffer in
        let mask = buffer.baseAddress!.initializeMemory(as: UInt8.self, repeating: 0, count: period + block)
        var maskBit = bit - (first << 3)
        while maskBit < (period + block) << 3 {
            mask[maskBit >> 3] |= UInt8(1) << (maskBit & 7)
            maskBit += p
        }
        let advance = block % period
        var byte = first, phase = 0
        while byte <= end - block {
            apply(UnsafeRawPointer(mask + phase), UnsafeMutableRawPointer(bytes + byte))
            byte &+= block
            phase &+= advance
            if phase >= period { phase &-= period }
        }
        while byte < end {
            bytes[byte] |= mask[phase]
            byte &+= 1
            phase &+= 1
        }
    }
}

@main
struct MaskBench {
    static func main() {
        let limit = 1_000_000
        let today = GeneratedSieve(limit: limit), branch = PrimeSieve(limit: limit)
        let count = PrimeSieve.storageLayout(for: limit).byteCount
        let scratch = UnsafeMutableRawPointer.allocate(byteCount: count, alignment: 16)
            .initializeMemory(as: UInt8.self, repeating: 0, count: count)
        let ways: [(name: String, mark: (Int) -> Void)] = [
            ("generated", { generated(today, $0) }), ("mask", { mask(branch, $0) }),
            ("aligned", { aligned(scratch, count, $0) }), ("words", { words(scratch, count, $0) }),
        ]
        let factors = (3...109).filter { n in n % 2 == 1 && !(3..<n).prefix { $0 * $0 <= n }.contains { n % $0 == 0 } }

        // All factors marked in turn must leave the same flags each way. The last
        // byte's top bit is padding.
        for p in factors { for way in ways { way.mark(p) } }
        today.withStorage { a in
            branch.withStorage { b in
                for byte in 0..<count {
                    let valid: UInt8 = byte == count - 1 ? 0x7F : 0xFF
                    let flags = a!.load(fromByteOffset: byte, as: UInt8.self) & valid
                    precondition(flags == b!.load(fromByteOffset: byte, as: UInt8.self) & valid, "mask at byte \(byte)")
                    precondition(flags == scratch[byte] & valid, "aligned or words at byte \(byte)")
                }
            }
        }
        print("checked \(factors.count) factors")

        let rounds = 9, repeats = 400
        var samples = [[[Double]]](repeating: .init(repeating: [], count: ways.count), count: factors.count)
        for round in 0..<rounds {
            for (row, p) in factors.enumerated() {
                for offset in ways.indices {
                    let way = (offset + round) % ways.count
                    for _ in 0..<20 { ways[way].mark(p) }
                    let start = DispatchTime.now().uptimeNanoseconds
                    for _ in 0..<repeats { ways[way].mark(p) }
                    let elapsed = DispatchTime.now().uptimeNanoseconds - start
                    samples[row][way].append(Double(elapsed) / Double(repeats))
                }
            }
        }
        print("ns factor " + ways.map(\.name).joined(separator: " "))
        var totals = [Double](repeating: 0, count: ways.count)
        for (row, p) in factors.enumerated() {
            let medians = samples[row].map { $0.sorted()[rounds / 2] }
            for way in ways.indices { totals[way] += medians[way] }
            print("ns \(p) " + medians.map { String(Int($0.rounded())) }.joined(separator: " "))
        }
        print("ns total " + totals.map { String(Int($0.rounded())) }.joined(separator: " "))
    }
}

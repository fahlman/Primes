// Cost of marking one factor, for several ways of marking it, in one 62,500-byte
// sieve on one thread. A diagnosis of loops in isolation, not a benchmark entry.
// Build with Fixed.swift: swiftc -O -whole-module-optimization LoopBench.swift Fixed.swift
import Dispatch

typealias Bytes = UnsafeMutablePointer<UInt8>
let bitCount = 499_999
let byteCount = 62_500
let sparePadding = 1_024

@inline(__always)
func finish(_ bytes: Bytes, _ end: Int, from first: Int, step p: Int) {
    var index = first
    while index < end << 3 {
        bytes[index >> 3] |= UInt8(1) << (index & 7)
        index &+= p
    }
}

/// Passes the eight single-bit masks for p, as the sieve's own dispatch does.
@inline(__always)
func withMasks(_ p: Int, _ body: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> Void) {
    switch p & 7 {
    case 1: body(0x80, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40)
    case 3: body(0x08, 0x40, 0x02, 0x10, 0x80, 0x04, 0x20, 0x01)
    case 5: body(0x08, 0x01, 0x20, 0x04, 0x80, 0x10, 0x02, 0x40)
    default: body(0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01)
    }
}

@inline(never)
func sixteen(_ bytes: Bytes, _ end: Int, _ p: Int) {
    let start = (p * p - 3) / 2
    withMasks(p) { m0, m1, m2, m3, m4, m5, m6, m7 in
        let bit = start & 7
        let r1 = (bit + p) >> 3, r2 = (bit + 2 * p) >> 3, r3 = (bit + 3 * p) >> 3
        let r4 = (bit + 4 * p) >> 3, r5 = (bit + 5 * p) >> 3, r6 = (bit + 6 * p) >> 3
        let r7 = (bit + 7 * p) >> 3
        let groupEnd = end - r7, doubleGroupEnd = groupEnd - p
        var byte = start >> 3
        while byte < doubleGroupEnd {
            bytes[byte] |= m0; bytes[byte &+ r1] |= m1; bytes[byte &+ r2] |= m2; bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4; bytes[byte &+ r5] |= m5; bytes[byte &+ r6] |= m6; bytes[byte &+ r7] |= m7
            byte &+= p
            bytes[byte] |= m0; bytes[byte &+ r1] |= m1; bytes[byte &+ r2] |= m2; bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4; bytes[byte &+ r5] |= m5; bytes[byte &+ r6] |= m6; bytes[byte &+ r7] |= m7
            byte &+= p
        }
        if byte < groupEnd {
            bytes[byte] |= m0; bytes[byte &+ r1] |= m1; bytes[byte &+ r2] |= m2; bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4; bytes[byte &+ r5] |= m5; bytes[byte &+ r6] |= m6; bytes[byte &+ r7] |= m7
            byte &+= p
        }
        finish(bytes, end, from: (byte << 3) + bit, step: p)
    }
}

@inline(never)
func eight(_ bytes: Bytes, _ end: Int, _ p: Int) {
    let start = (p * p - 3) / 2
    withMasks(p) { m0, m1, m2, m3, m4, m5, m6, m7 in
        let bit = start & 7
        let r1 = (bit + p) >> 3, r2 = (bit + 2 * p) >> 3, r3 = (bit + 3 * p) >> 3
        let r4 = (bit + 4 * p) >> 3, r5 = (bit + 5 * p) >> 3, r6 = (bit + 6 * p) >> 3
        let r7 = (bit + 7 * p) >> 3
        let groupEnd = end - r7
        var byte = start >> 3
        while byte < groupEnd {
            bytes[byte] |= m0; bytes[byte &+ r1] |= m1; bytes[byte &+ r2] |= m2; bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4; bytes[byte &+ r5] |= m5; bytes[byte &+ r6] |= m6; bytes[byte &+ r7] |= m7
            byte &+= p
        }
        finish(bytes, end, from: (byte << 3) + bit, step: p)
    }
}

/// `eight` without a tail: the last group may run up to p bytes past `end`.
@inline(never)
func overrun(_ bytes: Bytes, _ end: Int, _ p: Int) {
    let start = (p * p - 3) / 2
    withMasks(p) { m0, m1, m2, m3, m4, m5, m6, m7 in
        let bit = start & 7
        let r1 = (bit + p) >> 3, r2 = (bit + 2 * p) >> 3, r3 = (bit + 3 * p) >> 3
        let r4 = (bit + 4 * p) >> 3, r5 = (bit + 5 * p) >> 3, r6 = (bit + 6 * p) >> 3
        let r7 = (bit + 7 * p) >> 3
        var byte = start >> 3
        while byte < end {
            bytes[byte] |= m0; bytes[byte &+ r1] |= m1; bytes[byte &+ r2] |= m2; bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4; bytes[byte &+ r5] |= m5; bytes[byte &+ r6] |= m6; bytes[byte &+ r7] |= m7
            byte &+= p
        }
    }
}

@inline(__always)
func masked<Chunk: SIMD>(_ bytes: Bytes, _ end: Int, _ p: Int, _: Chunk.Type) where Chunk.Scalar == UInt64 {
    let width = MemoryLayout<Chunk>.size
    let block = 4 * width
    var bit = (p * p - 3) / 2
    let address = Int(bitPattern: bytes)
    var byte = ((address + ((bit + 7) >> 3) + width - 1) & ~(width - 1)) - address
    while bit < min(byte, end) << 3 {
        bytes[bit >> 3] |= UInt8(1) << (bit & 7)
        bit += p
    }
    guard byte < end else { return }
    withUnsafeTemporaryAllocation(byteCount: 1_024 + 256, alignment: 64) { buffer in
        let mask = buffer.baseAddress!.initializeMemory(as: UInt8.self, repeating: 0, count: p + block)
        finish(mask, p + block, from: bit - (byte << 3), step: p)
        var phase = 0
        while byte <= end - block {
            for chunk in 0..<4 {
                let target = UnsafeMutableRawPointer(bytes + byte + chunk * width)
                let source = UnsafeRawPointer(mask + phase + chunk * width)
                target.storeBytes(of: target.loadUnaligned(as: Chunk.self) | source.loadUnaligned(as: Chunk.self),
                                  as: Chunk.self)
            }
            byte &+= block
            phase &+= block
            while phase >= p { phase &-= p }
        }
        while byte < end {
            bytes[byte] |= mask[phase]
            byte &+= 1
            phase &+= 1
        }
    }
}

@inline(never) func mask32(_ bytes: Bytes, _ end: Int, _ p: Int) { masked(bytes, end, p, SIMD4<UInt64>.self) }
@inline(never) func mask64(_ bytes: Bytes, _ end: Int, _ p: Int) { masked(bytes, end, p, SIMD8<UInt64>.self) }

@main
struct LoopBench {
    static func main() {
        let raw = UnsafeMutableRawPointer.allocate(byteCount: byteCount + sparePadding + 16, alignment: 64)
        // Offset 16 is what the C library's allocator gives a large request.
        let bytes = (raw + 16).bindMemory(to: UInt8.self, capacity: byteCount + sparePadding)
        func clear() { bytes.initialize(repeating: 0, count: byteCount + sparePadding) }

        let ways: [(name: String, mark: (Bytes, Int, Int) -> Void, handles: (Int) -> Bool)] = [
            ("sixteen", sixteen, { _ in true }), ("eight", eight, { _ in true }),
            ("overrun", overrun, { _ in true }), ("mask32", mask32, { $0 < 520 }),
            ("mask64", mask64, { $0 < 520 }), ("fixed", fixed, { fixedFactors.contains($0) }),
        ]
        let factors = (67...997).filter { n in n % 2 == 1 && !(3..<n).prefix { $0 * $0 <= n }.contains { n % $0 == 0 } }

        for p in factors {
            clear()
            var index = (p * p - 3) / 2
            while index < bitCount { bytes[index >> 3] |= UInt8(1) << (index & 7); index += p }
            let expected = Array(UnsafeBufferPointer(start: bytes, count: byteCount))
            for way in ways where way.handles(p) {
                clear()
                way.mark(bytes, byteCount, p)
                // Only the last byte holds padding bits, above its seven flags.
                precondition((0..<byteCount).allSatisfy { bytes[$0] & ($0 == byteCount - 1 ? 0x7F : 0xFF) == expected[$0] },
                             "\(way.name) is wrong at \(p)")
            }
        }
        print("checked \(factors.count) factors")

        let rounds = 9, repeats = 400
        var samples = [String: [Double]]()
        clear()
        for round in 0..<rounds {
            for p in factors {
                for offset in ways.indices {
                    let way = ways[(offset + round) % ways.count]
                    guard way.handles(p) else { continue }
                    for _ in 0..<20 { way.mark(bytes, byteCount, p) }
                    let start = DispatchTime.now().uptimeNanoseconds
                    for _ in 0..<repeats { way.mark(bytes, byteCount, p) }
                    let elapsed = DispatchTime.now().uptimeNanoseconds - start
                    samples["\(way.name) \(p)", default: []].append(Double(elapsed) / Double(repeats))
                }
            }
        }
        print("ns factor " + ways.map(\.name).joined(separator: " "))
        for p in factors {
            let row = ways.map { way -> String in
                guard let values = samples["\(way.name) \(p)"]?.sorted() else { return "-" }
                return String(Int(values[values.count / 2].rounded()))
            }
            print("ns \(p) " + row.joined(separator: " "))
        }
        print("sum of bytes \((0..<byteCount).reduce(0) { $0 + Int(bytes[$1]) })")
    }
}

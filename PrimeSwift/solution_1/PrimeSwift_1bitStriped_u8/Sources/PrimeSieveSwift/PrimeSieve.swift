/// An odd-only Eratosthenes sieve with byte-striped composite marking.
/// Every instance owns a freshly allocated sieve; no sieve state is cached.
final class PrimeSieve {
    private let limit: Int
    private let oddCount: Int
    private let byteCount: Int
    private let storage: UnsafeMutablePointer<UInt8>

    /// Odd factors below this bound are marked through a mask, the rest sparsely.
    private static var maskUpperBound: Int { 112 }
    /// Sieve bytes marked per loop iteration: four 32-byte chunks.
    private static var blockBytes: Int { 128 }
    /// Room for one period plus one block for any factor below the bound.
    private static var maskCapacity: Int { maskUpperBound + blockBytes }

    /// Logical counts only; an empty sieve still allocates one physical byte.
    struct StorageLayout {
        let oddCount: Int

        var byteCount: Int {
            @inline(__always) get {
                oddCount / 8 + (oddCount % 8 == 0 ? 0 : 1)
            }
        }
    }

    @inline(__always)
    static func storageLayout(for limit: Int) -> StorageLayout {
        StorageLayout(oddCount: limit >= 3 ? (limit - 1) / 2 : 0)
    }

    init(limit: Int) {
        let layout = Self.storageLayout(for: limit)
        self.limit = limit
        oddCount = layout.oddCount
        byteCount = layout.byteCount
        storage = .allocate(capacity: max(1, byteCount))
        storage.initialize(repeating: 0, count: byteCount)
    }

    deinit {
        storage.deinitialize(count: byteCount)
        storage.deallocate()
    }

    func runSieve() {
        let bytes = storage
        let end = byteCount
        var p = 3

        while p <= limit / p {
            let candidate = (p - 3) / 2
            if bytes[candidate >> 3] & (UInt8(1) << (candidate & 7)) == 0 {
                if p < Self.maskUpperBound {
                    markMaskedMultiples(of: p)
                    p += 2
                    continue
                }

                // Larger factors leave too few multiples in a chunk to gain from a mask.
                // Eight consecutive multiples fall on all eight bit offsets within
                // a byte, and their byte offsets repeat every p bytes, so one loop
                // marks two groups of eight multiples per iteration, each with its own single-bit
                // mask. The first multiple, p², falls at bit offset 7 when p ≡ 1 or
                // 7 (mod 8) and at 3 when p ≡ 3 or 5, which fixes the masks; these
                // four cases cover every odd factor.
                let start = (p * p - 3) / 2
                switch p & 7 {
                case 1:
                    markSparseMultiples(bytes, end: end, start: start, step: p,
                                        0x80, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40)
                case 3:
                    markSparseMultiples(bytes, end: end, start: start, step: p,
                                        0x08, 0x40, 0x02, 0x10, 0x80, 0x04, 0x20, 0x01)
                case 5:
                    markSparseMultiples(bytes, end: end, start: start, step: p,
                                        0x08, 0x01, 0x20, 0x04, 0x80, 0x10, 0x02, 0x40)
                default: // p & 7 == 7
                    markSparseMultiples(bytes, end: end, start: start, step: p,
                                        0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01)
                }
            }
            p += 2
        }
    }

    /// Fused byte marking for odd factors from `maskUpperBound` up, from bit `start` onward. Each
    /// iteration marks two groups of eight multiples, each group visiting every
    /// bit offset with its single-bit mask `m0`...`m7`. Their byte offsets
    /// `r1`...`r7` repeat every p bytes. Each multiple gets its own OR.
    @inline(__always)
    private func markSparseMultiples(
        _ bytes: UnsafeMutablePointer<UInt8>, end: Int, start: Int, step p: Int,
        _ m0: UInt8, _ m1: UInt8, _ m2: UInt8, _ m3: UInt8,
        _ m4: UInt8, _ m5: UInt8, _ m6: UInt8, _ m7: UInt8
    ) {
        let bit = start & 7
        let r1 = (bit + p) >> 3
        let r2 = (bit + 2 * p) >> 3
        let r3 = (bit + 3 * p) >> 3
        let r4 = (bit + 4 * p) >> 3
        let r5 = (bit + 5 * p) >> 3
        let r6 = (bit + 6 * p) >> 3
        let r7 = (bit + 7 * p) >> 3
        let groupEnd = end - r7
        let doubleGroupEnd = groupEnd - p
        var byte = start >> 3

        // Wrapping additions change no result here; they only drop overflow checks.
        // The byte index stays below end + p and the bit index below 8 * end + p,
        // both far from Int.max.
        // The second group's last address is byte + p + r7, bounded by end.
        // Advance the index between groups while reusing the eight source offsets.
        while byte < doubleGroupEnd {
            bytes[byte] |= m0
            bytes[byte &+ r1] |= m1
            bytes[byte &+ r2] |= m2
            bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4
            bytes[byte &+ r5] |= m5
            bytes[byte &+ r6] |= m6
            bytes[byte &+ r7] |= m7
            byte &+= p

            bytes[byte] |= m0
            bytes[byte &+ r1] |= m1
            bytes[byte &+ r2] |= m2
            bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4
            bytes[byte &+ r5] |= m5
            bytes[byte &+ r6] |= m6
            bytes[byte &+ r7] |= m7
            byte &+= p
        }

        // At most one complete eight-mark group remains before the scalar tail.
        if byte < groupEnd {
            bytes[byte] |= m0
            bytes[byte &+ r1] |= m1
            bytes[byte &+ r2] |= m2
            bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4
            bytes[byte &+ r5] |= m5
            bytes[byte &+ r6] |= m6
            bytes[byte &+ r7] |= m7
            byte &+= p
        }

        // At most seven multiples remain. Like the group loop, the tail runs to the
        // end of the last byte, so it can also set padding bits past the last
        // candidate; enumeration ignores them.
        let bitEnd = end << 3
        var index = (byte << 3) + bit
        while index < bitEnd {
            bytes[index >> 3] |= UInt8(1) << (index & 7)
            index &+= p
        }
    }

    /// Dense marking for one odd factor below `maskUpperBound`, called when the
    /// sieve finds that factor.
    ///
    /// Multiples of p are p bits apart, so their bit positions repeat every p
    /// bytes. This composes that pattern at run time, one multiple of p at a time,
    /// then applies it in 32-byte chunks up to the end of the sieve. The mask holds
    /// multiples of p alone and lasts only for this call, so it is built again for
    /// every factor in every pass. Nothing here depends on which factors are prime.
    private func markMaskedMultiples(of p: Int) {
        let bytes = storage
        let end = byteCount
        let blockBytes = Self.blockBytes
        var bit = (p * p - 3) / 2

        // Mark single multiples up to the first 32-byte boundary in memory, so no
        // later store crosses a cache line. Like the sparse loop, marking runs to the
        // end of the last byte and can set padding bits; enumeration ignores them.
        let address = Int(bitPattern: bytes)
        var byte = ((address + ((bit + 7) >> 3) + 31) & ~31) - address
        let prefixEnd = min(byte, end) << 3
        while bit < prefixEnd {
            bytes[bit >> 3] |= UInt8(1) << (bit & 7)
            bit += p
        }
        guard byte < end else { return }

        withUnsafeTemporaryAllocation(byteCount: Self.maskCapacity, alignment: 32) { buffer in
            let mask = buffer.baseAddress!.initializeMemory(
                as: UInt8.self, repeating: 0, count: Self.maskCapacity)

            // One period is p bytes. Another block follows it, so a block can be read
            // from any position in the period without wrapping.
            let maskEnd = (p + blockBytes) << 3
            var maskBit = bit - (byte << 3)
            while maskBit < maskEnd {
                mask[maskBit >> 3] |= UInt8(1) << (maskBit & 7)
                maskBit += p
            }

            // `phase` is the position in the period of the sieve byte at `byte`.
            var phase = 0
            let advance = blockBytes % p
            while byte <= end - blockBytes {
                applyMask(mask + phase, to: bytes + byte)
                applyMask(mask + phase + 32, to: bytes + byte + 32)
                applyMask(mask + phase + 64, to: bytes + byte + 64)
                applyMask(mask + phase + 96, to: bytes + byte + 96)
                byte &+= blockBytes
                phase &+= advance
                if phase >= p { phase &-= p }
            }

            // Less than one block remains, which the mask covers from `phase` on.
            while byte <= end - 32 {
                applyMask(mask + phase, to: bytes + byte)
                byte &+= 32
                phase &+= 32
            }
            while byte < end {
                bytes[byte] |= mask[phase]
                byte &+= 1
                phase &+= 1
            }
        }
    }

    /// Marks in 32 sieve bytes the multiples set in 32 mask bytes. Raw unaligned
    /// access is needed because the mask is read from any byte position.
    @inline(__always)
    private func applyMask(_ mask: UnsafeMutablePointer<UInt8>, to bytes: UnsafeMutablePointer<UInt8>) {
        let source = UnsafeRawPointer(mask).loadUnaligned(as: SIMD4<UInt64>.self)
        let target = UnsafeMutableRawPointer(bytes)
        target.storeBytes(of: target.loadUnaligned(as: SIMD4<UInt64>.self) | source,
                          as: SIMD4<UInt64>.self)
    }

    func primes() -> [Int] {
        guard limit >= 2 else { return [] }
        var result = [2]
        for byte in 0..<byteCount {
            var candidates = ~storage[byte]
            if byte == byteCount - 1, oddCount & 7 != 0 {
                candidates &= (UInt8(1) << (oddCount & 7)) - 1
            }
            while candidates != 0 {
                let index = byte * 8 + candidates.trailingZeroBitCount
                result.append(index * 2 + 3)
                candidates &= candidates - 1
            }
        }
        return result
    }

    func withStorage<R>(_ body: (UnsafeRawPointer?) -> R) -> R {
        body(byteCount == 0 ? nil : UnsafeRawPointer(storage))
    }
}

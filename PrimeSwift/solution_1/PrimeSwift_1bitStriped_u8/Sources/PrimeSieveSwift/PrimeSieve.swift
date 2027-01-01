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
        var descending = false
        var p = 3

        while p <= limit / p {
            let candidate = (p - 3) / 2
            if storage[candidate >> 3] & (UInt8(1) << (candidate & 7)) == 0 {
                // Mark every multiple of p before looking for the next factor. The
                // sieve is larger than most L1 data caches, so every second factor
                // is marked from the end down: it starts on the bytes the previous
                // factor marked last, which are still in the cache.
                if p < Self.maskUpperBound {
                    markMaskedMultiples(of: p, descending: descending)
                } else {
                    markSparseMultiples(of: p, descending: descending)
                }
                descending.toggle()
            }
            p += 2
        }
    }

    /// Byte marking for one odd factor from `maskUpperBound` up. Eight consecutive
    /// multiples fall on all eight bit offsets within a byte, and their byte offsets
    /// repeat every p bytes, so one loop marks a group of eight per iteration, each
    /// with its own single-bit mask. The first multiple, p², falls at bit offset 7
    /// when p ≡ 1 or 7 (mod 8) and at 3 when p ≡ 3 or 5, which fixes the masks;
    /// these four cases cover every odd factor.
    private func markSparseMultiples(of p: Int, descending: Bool) {
        switch p & 7 {
        case 1:
            markGroups(of: p, descending, 0x80, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40)
        case 3:
            markGroups(of: p, descending, 0x08, 0x40, 0x02, 0x10, 0x80, 0x04, 0x20, 0x01)
        case 5:
            markGroups(of: p, descending, 0x08, 0x01, 0x20, 0x04, 0x80, 0x10, 0x02, 0x40)
        default: // p & 7 == 7
            markGroups(of: p, descending, 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01)
        }
    }

    /// Marks all groups of eight multiples of p, upward or downward, and the up to
    /// eight multiples after the last whole group. Each multiple gets its own OR.
    @inline(__always)
    private func markGroups(
        of p: Int, _ descending: Bool,
        _ m0: UInt8, _ m1: UInt8, _ m2: UInt8, _ m3: UInt8,
        _ m4: UInt8, _ m5: UInt8, _ m6: UInt8, _ m7: UInt8
    ) {
        let bytes = storage
        let start = (p * p - 3) / 2
        let bit = start & 7
        let r1 = (bit + p) >> 3
        let r2 = (bit + 2 * p) >> 3
        let r3 = (bit + 3 * p) >> 3
        let r4 = (bit + 4 * p) >> 3
        let r5 = (bit + 5 * p) >> 3
        let r6 = (bit + 6 * p) >> 3
        let r7 = (bit + 7 * p) >> 3

        // A group at `byte` fits when byte + r7 is inside the sieve.
        let first = start >> 3
        let room = byteCount - r7 - first
        let groupsEnd = first + (room > 0 ? (room + p - 1) / p : 0) * p

        if descending { markSingles(of: p, from: (groupsEnd << 3) + bit) }

        // Wrapping additions change no result here; they only drop overflow checks.
        var byte = descending ? groupsEnd - p : first
        let stop = descending ? first - p : groupsEnd
        let stride = descending ? -p : p
        while byte != stop {
            bytes[byte] |= m0
            bytes[byte &+ r1] |= m1
            bytes[byte &+ r2] |= m2
            bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4
            bytes[byte &+ r5] |= m5
            bytes[byte &+ r6] |= m6
            bytes[byte &+ r7] |= m7
            byte &+= stride
        }

        if !descending { markSingles(of: p, from: (groupsEnd << 3) + bit) }
    }

    /// Marks single multiples of p from bit `start` to the end of the last byte. This
    /// can set padding bits past the last candidate; enumeration ignores them.
    @inline(__always)
    private func markSingles(of p: Int, from start: Int) {
        let end = byteCount << 3
        var index = start
        while index < end {
            storage[index >> 3] |= UInt8(1) << (index & 7)
            index &+= p
        }
    }

    /// Dense marking for one odd factor below `maskUpperBound`.
    ///
    /// Multiples of p are p bits apart, so their bit positions repeat every p
    /// bytes. This composes that pattern at run time, one multiple of p at a time,
    /// then applies it in 32-byte chunks across the sieve. The mask holds multiples
    /// of p alone and lasts only for this call, so it is built again for every
    /// factor in every pass. Nothing here depends on which factors are prime.
    private func markMaskedMultiples(of p: Int, descending: Bool) {
        let bytes = storage
        let end = byteCount
        let blockBytes = Self.blockBytes
        var bit = (p * p - 3) / 2

        // Mark single multiples up to the first 32-byte boundary in memory, so no
        // later store crosses a cache line.
        let address = Int(bitPattern: bytes)
        let first = ((address + ((bit + 7) >> 3) + 31) & ~31) - address
        let prefixEnd = min(first, end) << 3
        while bit < prefixEnd {
            bytes[bit >> 3] |= UInt8(1) << (bit & 7)
            bit += p
        }
        guard first < end else { return }

        withUnsafeTemporaryAllocation(byteCount: Self.maskCapacity, alignment: 32) { buffer in
            let mask = buffer.baseAddress!.initializeMemory(
                as: UInt8.self, repeating: 0, count: Self.maskCapacity)

            // One period is p bytes. Another block follows it, so a block can be read
            // from any position in the period without wrapping.
            let maskEnd = (p + blockBytes) << 3
            var maskBit = bit - (first << 3)
            while maskBit < maskEnd {
                mask[maskBit >> 3] |= UInt8(1) << (maskBit & 7)
                maskBit += p
            }

            // Less than one block follows the whole blocks. `phase` is the position
            // in the period of the sieve byte at `byte`.
            let blocksEnd = first + (end - first) / blockBytes * blockBytes
            var byte = blocksEnd
            var phase = (blocksEnd - first) % p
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

            // Stepping down one block moves the phase back by `advance`, which is
            // the same as moving it forward by p - advance within the period.
            let advance = blockBytes % p
            byte = descending ? blocksEnd - blockBytes : first
            phase = descending ? (byte - first) % p : 0
            let stop = descending ? first - blockBytes : blocksEnd
            let stride = descending ? -blockBytes : blockBytes
            let phaseStep = descending ? p - advance : advance
            while byte != stop {
                applyMask(mask + phase, to: bytes + byte)
                applyMask(mask + phase + 32, to: bytes + byte + 32)
                applyMask(mask + phase + 64, to: bytes + byte + 64)
                applyMask(mask + phase + 96, to: bytes + byte + 96)
                byte &+= stride
                phase &+= phaseStep
                if phase >= p { phase &-= p }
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

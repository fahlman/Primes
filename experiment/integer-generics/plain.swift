// Each pass owns a fresh odd-only Eratosthenes sieve. Bit i represents 2i + 3,
// so the next odd multiple of p is p bits away. A set bit means composite.
final class PrimeSieve {
    private let limit: Int
    private let oddCount: Int
    private let byteCount: Int
    private let storage: UnsafeMutablePointer<UInt8>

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
        // Empty sieves expose zero bytes but still need a valid allocation.
        // At 64-byte alignment every full chunk fits in one 64-byte cache line.
        let capacity = max(1, byteCount)
        storage = UnsafeMutableRawPointer
            .allocate(byteCount: capacity, alignment: 64)
            .bindMemory(to: UInt8.self, capacity: capacity)
        storage.initialize(repeating: 0, count: byteCount)
    }

    deinit {
        storage.deinitialize(count: byteCount)
        storage.deallocate()
    }

    func runSieve() {
        var p = 3

        // The bit of p * p. Consecutive odd squares differ by 4p + 4, so their bits by 2p + 2.
        var square = 3
        while square < oddCount {
            let candidate = (p - 3) / 2
            if storage[candidate >> 3] & (UInt8(1) << (candidate & 7)) == 0 {
                // Finish p², p² + 2p, … in ascending order before testing the next p.
                markMultiples(of: p, from: square)
            }
            square += 2 * p + 2
            p += 2
        }
    }

    /// Every odd factor in the range has a case, composites such as 9 included, so
    /// this is no list of primes. Only the sieve decides which cases run.
    private func markMultiples(of p: Int, from square: Int) {
        switch p {
        case 3: Dense(p: 3).mark(self)
        case 5: Dense(p: 5).mark(self)
        case 7: Dense(p: 7).mark(self)
        case 9: Dense(p: 9).mark(self)
        case 11: Dense(p: 11).mark(self)
        case 13: Dense(p: 13).mark(self)
        case 15: Dense(p: 15).mark(self)
        case 17: Dense(p: 17).mark(self)
        case 19: Dense(p: 19).mark(self)
        case 21: Dense(p: 21).mark(self)
        case 23: Dense(p: 23).mark(self)
        case 25: Dense(p: 25).mark(self)
        case 27: Dense(p: 27).mark(self)
        case 29: Dense(p: 29).mark(self)
        case 31: Dense(p: 31).mark(self)
        case 33: Dense(p: 33).mark(self)
        case 35: Dense(p: 35).mark(self)
        case 37: Dense(p: 37).mark(self)
        case 39: Dense(p: 39).mark(self)
        case 41: Dense(p: 41).mark(self)
        case 43: Dense(p: 43).mark(self)
        case 45: Dense(p: 45).mark(self)
        case 47: Dense(p: 47).mark(self)
        case 49: Dense(p: 49).mark(self)
        case 51: Dense(p: 51).mark(self)
        case 53: Dense(p: 53).mark(self)
        case 55: Dense(p: 55).mark(self)
        case 57: Dense(p: 57).mark(self)
        case 59: Dense(p: 59).mark(self)
        case 61: Dense(p: 61).mark(self)
        case 63: Dense(p: 63).mark(self)
        case 65: Dense(p: 65).mark(self)
        case 67: Dense(p: 67).mark(self)
        case 69: Dense(p: 69).mark(self)
        case 71: Dense(p: 71).mark(self)
        case 73: Dense(p: 73).mark(self)
        case 75: Dense(p: 75).mark(self)
        case 77: Dense(p: 77).mark(self)
        case 79: Dense(p: 79).mark(self)
        case 81: Dense(p: 81).mark(self)
        case 83: Dense(p: 83).mark(self)
        case 85: Dense(p: 85).mark(self)
        case 87: Dense(p: 87).mark(self)
        case 89: Dense(p: 89).mark(self)
        case 91: Dense(p: 91).mark(self)
        case 93: Dense(p: 93).mark(self)
        case 95: Dense(p: 95).mark(self)
        case 97: Dense(p: 97).mark(self)
        case 99: Dense(p: 99).mark(self)
        case 101: Dense(p: 101).mark(self)
        case 103: Dense(p: 103).mark(self)
        case 105: Dense(p: 105).mark(self)
        case 107: Dense(p: 107).mark(self)
        case 109: Dense(p: 109).mark(self)
        case 111: Dense(p: 111).mark(self)
        #if arch(arm64)
        case 113: Dense(p: 113).mark(self)
        case 115: Dense(p: 115).mark(self)
        case 117: Dense(p: 117).mark(self)
        case 119: Dense(p: 119).mark(self)
        case 121: Dense(p: 121).mark(self)
        case 123: Dense(p: 123).mark(self)
        case 125: Dense(p: 125).mark(self)
        case 127: Dense(p: 127).mark(self)
        case 129: Dense(p: 129).mark(self)
        case 131: Dense(p: 131).mark(self)
        case 133: Dense(p: 133).mark(self)
        case 135: Dense(p: 135).mark(self)
        case 137: Dense(p: 137).mark(self)
        case 139: Dense(p: 139).mark(self)
        case 141: Dense(p: 141).mark(self)
        case 143: Dense(p: 143).mark(self)
        case 145: Dense(p: 145).mark(self)
        case 147: Dense(p: 147).mark(self)
        case 149: Dense(p: 149).mark(self)
        case 151: Dense(p: 151).mark(self)
        case 153: Dense(p: 153).mark(self)
        case 155: Dense(p: 155).mark(self)
        case 157: Dense(p: 157).mark(self)
        case 159: Dense(p: 159).mark(self)
        case 161: Dense(p: 161).mark(self)
        case 163: Dense(p: 163).mark(self)
        case 165: Dense(p: 165).mark(self)
        case 167: Dense(p: 167).mark(self)
        case 169: Dense(p: 169).mark(self)
        case 171: Dense(p: 171).mark(self)
        case 173: Dense(p: 173).mark(self)
        case 175: Dense(p: 175).mark(self)
        case 177: Dense(p: 177).mark(self)
        case 179: Dense(p: 179).mark(self)
        case 181: Dense(p: 181).mark(self)
        case 183: Dense(p: 183).mark(self)
        case 185: Dense(p: 185).mark(self)
        case 187: Dense(p: 187).mark(self)
        case 189: Dense(p: 189).mark(self)
        case 191: Dense(p: 191).mark(self)
        case 193: Dense(p: 193).mark(self)
        case 195: Dense(p: 195).mark(self)
        case 197: Dense(p: 197).mark(self)
        case 199: Dense(p: 199).mark(self)
        case 201: Dense(p: 201).mark(self)
        case 203: Dense(p: 203).mark(self)
        case 205: Dense(p: 205).mark(self)
        case 207: Dense(p: 207).mark(self)
        case 209: Dense(p: 209).mark(self)
        case 211: Dense(p: 211).mark(self)
        case 213: Dense(p: 213).mark(self)
        case 215: Dense(p: 215).mark(self)
        case 217: Dense(p: 217).mark(self)
        case 219: Dense(p: 219).mark(self)
        case 221: Dense(p: 221).mark(self)
        case 223: Dense(p: 223).mark(self)
        case 225: Dense(p: 225).mark(self)
        case 227: Dense(p: 227).mark(self)
        case 229: Dense(p: 229).mark(self)
        case 231: Dense(p: 231).mark(self)
        case 233: Dense(p: 233).mark(self)
        case 235: Dense(p: 235).mark(self)
        case 237: Dense(p: 237).mark(self)
        case 239: Dense(p: 239).mark(self)
        case 241: Dense(p: 241).mark(self)
        case 243: Dense(p: 243).mark(self)
        case 245: Dense(p: 245).mark(self)
        case 247: Dense(p: 247).mark(self)
        case 249: Dense(p: 249).mark(self)
        case 251: Dense(p: 251).mark(self)
        case 253: Dense(p: 253).mark(self)
        case 255: Dense(p: 255).mark(self)
        #endif
        default: markSparseMultiples(of: p, from: square)
        }
    }

    /// The marking code for one odd factor. Swift compiles a separate copy for each
    /// `p`, in which everything that follows from `p` alone is a constant.
    ///
    /// Multiples are marked in chunks of `width` bits, each loaded and stored once.
    /// From a multiple on a chunk boundary, the next `width` multiples span p chunks,
    /// and the one after them starts an identical group.
    private struct Dense {
        let p: Int

        @inline(__always)
        var width: Int { p < 32 ? 256 : p < 64 ? 64 : p < 112 ? 128 : 64 }

        /// The bit of p².
        @inline(__always)
        var square: Int { (p * p - 3) / 2 }

        /// The first multiple from p² on a chunk boundary, fewer than `width` steps on.
        @inline(__always)
        var boundary: Int {
            // p is its own inverse modulo 8. Each step doubles the number of correct bits.
            var inverse = p
            inverse = inverse * (2 - p * inverse) & 255
            inverse = inverse * (2 - p * inverse) & 255
            return square + (-square * inverse & (width - 1)) * p
        }

        @inline(__always)
        func mark(_ sieve: PrimeSieve) {
            let bytes = UnsafeMutableRawPointer(sieve.storage)
            // Small factors stop at the last candidate. Larger ones also mark the
            // padding in the last byte, which enumeration ignores.
            let end = p < 64 ? sieve.oddCount : sieve.byteCount << 3

            // From p² to the boundary: in chunks, if all of them are in the sieve.
            var bit = square
            if p < 112 && square + (width - 1) * p < end {
                bit = boundary
                markChunks(sieve, bytes, square / width, count: boundary / width - square / width, from: square)
            } else {
                while bit < end && bit & (width - 1) != 0 {
                    sieve.storage[bit >> 3] |= UInt8(1) << (bit & 7)
                    bit += p
                }
                guard bit < end else { return }
            }

            // Whole groups of p chunks.
            let groups = (end / width - bit / width) / p
            let tail = bit + groups * width * p
            var offset = bit >> 3
            while offset != tail >> 3 {
                if p < 112 {
                    markChunks(sieve, bytes + offset, 0, count: p, from: 0)
                } else {
                    markWords(sieve, bytes + offset)
                }
                offset &+= width / 8 * p
            }

            // Fewer than p whole chunks remain, plus any partial one.
            #if !arch(arm64)
            if p < 32 {
                let chunks = end / 256 - tail / 256
                markChunks(sieve, bytes + offset, 0, count: chunks, from: 0)
                bit = tail + (256 * chunks + p - 1) / p * p
                sieve.markSingles(of: p, from: bit, to: end)
                return
            }
            #endif
            sieve.markSingles(of: p, from: tail, to: end)
        }

        /// Marks `count` consecutive chunks, at most p, whose multiples are counted
        /// from bit `start`. Each chunk has its own call instead of a loop, so that the
        /// compiler knows every offset. In a loop it would work them out at run time.
        @inline(__always)
        func markChunks(_ sieve: PrimeSieve, _ base: UnsafeMutableRawPointer,
                               _ first: Int, count: Int, from start: Int) {
            @inline(__always)
            func one(_ i: Int) {
                if i < p && i < count { markChunk(sieve, base, first + i, from: start) }
            }
            @inline(__always)
            func eight(_ i: Int) {
                one(i); one(i + 1); one(i + 2); one(i + 3)
                one(i + 4); one(i + 5); one(i + 6); one(i + 7)
            }
            eight(0); eight(8); eight(16); eight(24)
            if p > 32 { eight(32); eight(40); eight(48); eight(56) }
            if p > 64 { eight(64); eight(72); eight(80); eight(88); eight(96); eight(104) }
        }

        @inline(__always)
        func markChunk(_ sieve: PrimeSieve, _ base: UnsafeMutableRawPointer, _ index: Int, from start: Int) {
            /// The offset from `bit` of the first multiple at or after it.
            @inline(__always)
            func first(_ bit: Int) -> Int {
                (bit > start ? (bit - start + p - 1) / p : 0) * p + start - bit
            }
            let bit = index * width
            if p < 32 {
                sieve.markWideWord(base, index, first: first(bit), first(bit + 64), first(bit + 128), first(bit + 192), step: p)
            } else if p < 64 {
                sieve.markWord(base, index, first: first(bit), step: p)
            } else {
                sieve.markVectorWord(base, index, first: first(bit), step: p)
            }
        }

        /// A group for factors above 111, whose multiples each have a word of their own.
        @inline(__always)
        func markWords(_ sieve: PrimeSieve, _ group: UnsafeMutableRawPointer) {
            #if arch(arm64)
            @inline(__always)
            func one(_ i: Int) { sieve.markSpacedWord(group, i * p / 64, i * p % 64) }
            @inline(__always)
            func eight(_ i: Int) {
                one(i); one(i + 1); one(i + 2); one(i + 3)
                one(i + 4); one(i + 5); one(i + 6); one(i + 7)
            }
            eight(0); eight(8); eight(16); eight(24); eight(32); eight(40); eight(48); eight(56)
            #endif
        }
    }

    /// Marks single multiples of p from bit `start` up to bit `end`.
    @inline(__always)
    private func markSingles(of p: Int, from start: Int, to end: Int) {
        var bit = start
        while bit < end {
            storage[bit >> 3] |= UInt8(1) << (bit & 7)
            bit &+= p
        }
    }

    #if arch(arm64)
    /// On arm64, updating 64-bit words measured faster than updating bytes.
    /// Beyond the dense range each group marks four distinct full words.
    /// Only single-byte marks can touch the partial word at the end.
    private func markSparseMultiples(of p: Int, from square: Int) {
        // Groups of four multiples that lie in complete words.
        let first = square
        let wordEnd = (byteCount >> 3) << 6
        let groups = first < wordEnd ? (wordEnd - first + p - 1) / p / 4 : 0
        let length = 4 * p
        let tail = first + groups * length

        // Each group fits in the complete words before wordEnd.
        var bit = first
        while bit < tail {
            markSparseWord(containing: bit)
            markSparseWord(containing: bit &+ p)
            markSparseWord(containing: bit &+ 2 &* p)
            markSparseWord(containing: bit &+ 3 &* p)
            bit &+= length
        }
        markSingles(of: p, from: tail, to: byteCount << 3)
    }

    /// Marks one multiple through the 64-bit word that holds it.
    @inline(__always)
    private func markSparseWord(containing bit: Int) {
        let bytes = UnsafeMutableRawPointer(storage)
        let wordOffset = (bit >> 6) &<< 3
        let value = UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: wordOffset, as: UInt64.self))
        let marked = value | 1 &<< UInt64(truncatingIfNeeded: bit)
        bytes.storeBytes(of: marked.littleEndian, toByteOffset: wordOffset, as: UInt64.self)
    }
    #else
    /// Eight consecutive multiples fall on all eight bit offsets
    /// within a byte, and their byte offsets repeat every p bytes, so one loop marks
    /// a group of eight per iteration, each with its own single-bit mask. The first
    /// multiple, p², falls at bit offset 7 when p ≡ 1 or 7 (mod 8) and at 3 when
    /// p ≡ 3 or 5, which fixes the masks; these four cases cover every odd factor.
    private func markSparseMultiples(of p: Int, from square: Int) {
        switch p & 7 {
        case 1:
            markSparseGroups(of: p, from: square, 0x80, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40)
        case 3:
            markSparseGroups(of: p, from: square, 0x08, 0x40, 0x02, 0x10, 0x80, 0x04, 0x20, 0x01)
        case 5:
            markSparseGroups(of: p, from: square, 0x08, 0x01, 0x20, 0x04, 0x80, 0x10, 0x02, 0x40)
        default: // p & 7 == 7
            markSparseGroups(of: p, from: square, 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01)
        }
    }

    /// Mark groups of eight in ascending order, then up to seven remaining
    /// multiples. Enumeration ignores any padding bits in the last byte.
    @inline(__always)
    private func markSparseGroups(
        of p: Int, from first: Int,
        _ m0: UInt8, _ m1: UInt8, _ m2: UInt8, _ m3: UInt8,
        _ m4: UInt8, _ m5: UInt8, _ m6: UInt8, _ m7: UInt8
    ) {
        let bytes = storage
        let bit = first & 7
        let r1 = (bit + p) >> 3
        let r2 = (bit + 2 * p) >> 3
        let r3 = (bit + 3 * p) >> 3
        let r4 = (bit + 4 * p) >> 3
        let r5 = (bit + 5 * p) >> 3
        let r6 = (bit + 6 * p) >> 3
        let r7 = (bit + 7 * p) >> 3

        // A group fits while its last multiple, r7 bytes on, is inside the sieve.
        let room = byteCount - r7 - (first >> 3)
        let groups = room > 0 ? (room + p - 1) / p : 0
        let tail = first + groups * 8 * p

        // Wrapping additions change no result here; they only drop overflow checks.
        var byte = first >> 3
        let stop = byte + groups * p
        while byte != stop {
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
        markSingles(of: p, from: tail, to: byteCount << 3)
    }
    #endif

    #if arch(arm64)
    /// Marks one multiple, the only one in its 64-bit word.
    @inline(__always)
    private func markSpacedWord(_ group: UnsafeMutableRawPointer, _ word: Int, _ bit: Int) {
        let value = UInt64(littleEndian: group.loadUnaligned(fromByteOffset: word * 8, as: UInt64.self))
        let marked = value | 1 << bit
        group.storeBytes(of: marked.littleEndian, toByteOffset: word * 8, as: UInt64.self)
    }
    #endif

    /// Marks each multiple of p within a 64-bit value individually, from bit `first`.
    @inline(__always)
    private func marked(_ word: UInt64, first: Int, step p: Int) -> UInt64 {
        var value = UInt64(littleEndian: word)
        var bit = first
        while bit < 64 {
            value |= 1 << bit
            bit += p
        }
        return value.littleEndian
    }

    /// Marks one 64-bit word of a group. The word is read and written little-endian,
    /// so its bit i is bit i & 7 of its byte i >> 3, as elsewhere.
    @inline(__always)
    private func markWord(_ group: UnsafeMutableRawPointer, _ word: Int, first: Int, step p: Int) {
        let offset = word * 8
        let value = group.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
        group.storeBytes(of: marked(value, first: first, step: p), toByteOffset: offset, as: UInt64.self)
    }

    /// Marks one 256-bit chunk of a group, in four 64-bit lanes.
    @inline(__always)
    private func markWideWord(
        _ group: UnsafeMutableRawPointer, _ chunk: Int,
        first a: Int, _ b: Int, _ c: Int, _ d: Int, step p: Int
    ) {
        let offset = chunk * 32
        var value = group.loadUnaligned(fromByteOffset: offset, as: SIMD4<UInt64>.self)
        value[0] = marked(value[0], first: a, step: p)
        value[1] = marked(value[1], first: b, step: p)
        value[2] = marked(value[2], first: c, step: p)
        value[3] = marked(value[3], first: d, step: p)
        group.storeBytes(of: value, toByteOffset: offset, as: SIMD4<UInt64>.self)
    }

    /// A 128-bit local value with two UInt64 lanes. Each multiple receives its own
    /// single-bit OR; the compiler may combine those operations. Unaligned raw
    /// access avoids assuming the byte allocation has SIMD alignment. Convert each
    /// lane separately so the byte/bit order remains little-endian on every host.
    @inline(__always)
    private func markVectorWord(
        _ group: UnsafeMutableRawPointer, _ word: Int, first: Int, step p: Int
    ) {
        let offset = word * 16
        var value = group.loadUnaligned(fromByteOffset: offset, as: SIMD2<UInt64>.self)
        value[0] = UInt64(littleEndian: value[0])
        value[1] = UInt64(littleEndian: value[1])
        var bit = first
        while bit < 128 {
            value[bit >> 6] |= UInt64(1) << (bit & 63)
            bit += p
        }
        value[0] = value[0].littleEndian
        value[1] = value[1].littleEndian
        group.storeBytes(of: value, toByteOffset: offset, as: SIMD2<UInt64>.self)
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

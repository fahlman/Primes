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
            @inline(always) get {
                oddCount / 8 + (oddCount % 8 == 0 ? 0 : 1)
            }
        }
    }

    @inline(always)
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
        case 3: Dense(p: 3).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 5: Dense(p: 5).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 7: Dense(p: 7).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 9: Dense(p: 9).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 11: Dense(p: 11).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 13: Dense(p: 13).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 15: Dense(p: 15).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 17: Dense(p: 17).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 19: Dense(p: 19).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 21: Dense(p: 21).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 23: Dense(p: 23).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 25: Dense(p: 25).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 27: Dense(p: 27).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 29: Dense(p: 29).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 31: Dense(p: 31).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 33: Dense(p: 33).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 35: Dense(p: 35).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 37: Dense(p: 37).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 39: Dense(p: 39).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 41: Dense(p: 41).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 43: Dense(p: 43).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 45: Dense(p: 45).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 47: Dense(p: 47).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 49: Dense(p: 49).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 51: Dense(p: 51).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 53: Dense(p: 53).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 55: Dense(p: 55).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 57: Dense(p: 57).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 59: Dense(p: 59).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 61: Dense(p: 61).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 63: Dense(p: 63).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 65: Dense(p: 65).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 67: Dense(p: 67).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 69: Dense(p: 69).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 71: Dense(p: 71).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 73: Dense(p: 73).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 75: Dense(p: 75).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 77: Dense(p: 77).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 79: Dense(p: 79).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 81: Dense(p: 81).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 83: Dense(p: 83).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 85: Dense(p: 85).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 87: Dense(p: 87).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 89: Dense(p: 89).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 91: Dense(p: 91).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 93: Dense(p: 93).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 95: Dense(p: 95).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 97: Dense(p: 97).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 99: Dense(p: 99).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 101: Dense(p: 101).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 103: Dense(p: 103).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 105: Dense(p: 105).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 107: Dense(p: 107).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 109: Dense(p: 109).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 111: Dense(p: 111).mark(storage, oddCount: oddCount, byteCount: byteCount)
        #if arch(arm64)
        case 113: Dense(p: 113).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 115: Dense(p: 115).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 117: Dense(p: 117).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 119: Dense(p: 119).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 121: Dense(p: 121).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 123: Dense(p: 123).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 125: Dense(p: 125).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 127: Dense(p: 127).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 129: Dense(p: 129).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 131: Dense(p: 131).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 133: Dense(p: 133).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 135: Dense(p: 135).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 137: Dense(p: 137).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 139: Dense(p: 139).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 141: Dense(p: 141).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 143: Dense(p: 143).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 145: Dense(p: 145).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 147: Dense(p: 147).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 149: Dense(p: 149).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 151: Dense(p: 151).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 153: Dense(p: 153).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 155: Dense(p: 155).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 157: Dense(p: 157).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 159: Dense(p: 159).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 161: Dense(p: 161).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 163: Dense(p: 163).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 165: Dense(p: 165).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 167: Dense(p: 167).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 169: Dense(p: 169).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 171: Dense(p: 171).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 173: Dense(p: 173).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 175: Dense(p: 175).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 177: Dense(p: 177).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 179: Dense(p: 179).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 181: Dense(p: 181).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 183: Dense(p: 183).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 185: Dense(p: 185).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 187: Dense(p: 187).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 189: Dense(p: 189).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 191: Dense(p: 191).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 193: Dense(p: 193).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 195: Dense(p: 195).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 197: Dense(p: 197).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 199: Dense(p: 199).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 201: Dense(p: 201).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 203: Dense(p: 203).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 205: Dense(p: 205).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 207: Dense(p: 207).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 209: Dense(p: 209).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 211: Dense(p: 211).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 213: Dense(p: 213).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 215: Dense(p: 215).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 217: Dense(p: 217).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 219: Dense(p: 219).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 221: Dense(p: 221).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 223: Dense(p: 223).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 225: Dense(p: 225).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 227: Dense(p: 227).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 229: Dense(p: 229).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 231: Dense(p: 231).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 233: Dense(p: 233).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 235: Dense(p: 235).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 237: Dense(p: 237).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 239: Dense(p: 239).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 241: Dense(p: 241).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 243: Dense(p: 243).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 245: Dense(p: 245).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 247: Dense(p: 247).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 249: Dense(p: 249).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 251: Dense(p: 251).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 253: Dense(p: 253).mark(storage, oddCount: oddCount, byteCount: byteCount)
        case 255: Dense(p: 255).mark(storage, oddCount: oddCount, byteCount: byteCount)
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

        @inline(always)
        var width: Int { p < 32 ? 256 : p < 64 ? 64 : p < 112 ? 128 : 64 }

        /// The bit of p².
        @inline(always)
        var square: Int { (p * p - 3) / 2 }

        /// The first multiple from p² on a chunk boundary, fewer than `width` steps on.
        @inline(always)
        var boundary: Int {
            // p is its own inverse modulo 8. Each step doubles the number of correct bits.
            var inverse = p
            inverse = inverse * (2 - p * inverse) & 255
            inverse = inverse * (2 - p * inverse) & 255
            return square + (-square * inverse & (width - 1)) * p
        }

        @inline(always)
        func mark(_ storage: UnsafeMutablePointer<UInt8>, oddCount: Int, byteCount: Int) {
            let bytes = UnsafeMutableRawPointer(storage)
            // Small factors stop at the last candidate. Larger ones also mark the
            // padding in the last byte, which enumeration ignores.
            let end = p < 64 ? oddCount : byteCount << 3

            // From p² to the boundary: in chunks, if all of them are in the sieve.
            if p < 112 && square + (width - 1) * p < end {
                markChunks(bytes, square / width, count: boundary / width - square / width, from: square)
            } else {
                markSingles(storage, of: p, from: square, to: min(boundary, end))
                guard boundary < end else { return }
            }

            // Whole groups of p chunks.
            let groups = (end / width - boundary / width) / p
            var tail = boundary + groups * width * p
            var group = bytes + boundary / 8
            for _ in 0..<groups {
                if p < 112 { markChunks(group, 0, count: p, from: 0) } else { markWords(group) }
                group += width / 8 * p
            }

            // Fewer than p whole chunks remain, plus any partial one.
            #if !arch(arm64)
            if p < 32 {
                let chunks = end / width - tail / width
                markChunks(group, 0, count: chunks, from: 0)
                tail += (width * chunks + p - 1) / p * p
            }
            #endif
            markSingles(storage, of: p, from: tail, to: end)
        }

        /// Marks `count` consecutive chunks, at most p, whose multiples are counted
        /// from bit `start`. Each chunk has its own call instead of a loop, so that the
        /// compiler knows every offset. In a loop it would work them out at run time.
        @inline(always)
        func markChunks(_ base: UnsafeMutableRawPointer, _ first: Int, count: Int, from start: Int) {
            @inline(always)
            func one(_ i: Int) {
                if i < p && i < count { markChunk(base, first + i, from: start) }
            }
            @inline(always)
            func eight(_ i: Int) {
                one(i); one(i + 1); one(i + 2); one(i + 3)
                one(i + 4); one(i + 5); one(i + 6); one(i + 7)
            }
            eight(0); eight(8); eight(16); eight(24)
            if p > 32 { eight(32); eight(40); eight(48); eight(56) }
            if p > 64 { eight(64); eight(72); eight(80); eight(88); eight(96); eight(104) }
        }

        @inline(always)
        func markChunk(_ base: UnsafeMutableRawPointer, _ index: Int, from start: Int) {
            /// The offset from `bit` of the first multiple at or after it.
            @inline(always)
            func first(_ bit: Int) -> Int {
                (bit > start ? (bit - start + p - 1) / p : 0) * p + start - bit
            }
            let bit = index * width
            if p < 32 {
                markWideWord(base, index, first: first(bit), first(bit + 64), first(bit + 128), first(bit + 192))
            } else if p < 64 {
                markWord(base, index, first: first(bit))
            } else {
                markVectorWord(base, index, first: first(bit))
            }
        }

        /// A group for factors above 111, whose multiples each have a word of their own.
        @inline(always)
        func markWords(_ group: UnsafeMutableRawPointer) {
            #if arch(arm64)
            @inline(always)
            func one(_ i: Int) { markSpacedWord(group, i * p / 64, i * p % 64) }
            @inline(always)
            func eight(_ i: Int) {
                one(i); one(i + 1); one(i + 2); one(i + 3)
                one(i + 4); one(i + 5); one(i + 6); one(i + 7)
            }
            eight(0); eight(8); eight(16); eight(24); eight(32); eight(40); eight(48); eight(56)
            #endif
        }

        #if arch(arm64)
        /// Marks one multiple, the only one in its 64-bit word.
        @inline(always)
        func markSpacedWord(_ group: UnsafeMutableRawPointer, _ word: Int, _ bit: Int) {
            let value = UInt64(littleEndian: group.loadUnaligned(fromByteOffset: word * 8, as: UInt64.self))
            let marked = value | 1 << bit
            group.storeBytes(of: marked.littleEndian, toByteOffset: word * 8, as: UInt64.self)
        }
        #endif

        /// Marks each multiple of p within a 64-bit value individually, from bit `first`.
        @inline(always)
        func marked(_ word: UInt64, first: Int) -> UInt64 {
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
        @inline(always)
        func markWord(_ group: UnsafeMutableRawPointer, _ word: Int, first: Int) {
            let offset = word * 8
            let value = group.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
            group.storeBytes(of: marked(value, first: first), toByteOffset: offset, as: UInt64.self)
        }

        /// Marks one 256-bit chunk of a group, in four 64-bit lanes.
        @inline(always)
        func markWideWord(
            _ group: UnsafeMutableRawPointer, _ chunk: Int,
            first a: Int, _ b: Int, _ c: Int, _ d: Int
        ) {
            let offset = chunk * 32
            var value = group.loadUnaligned(fromByteOffset: offset, as: SIMD4<UInt64>.self)
            value[0] = marked(value[0], first: a)
            value[1] = marked(value[1], first: b)
            value[2] = marked(value[2], first: c)
            value[3] = marked(value[3], first: d)
            group.storeBytes(of: value, toByteOffset: offset, as: SIMD4<UInt64>.self)
        }

        /// A 128-bit local value with two UInt64 lanes. Each multiple receives its own
        /// single-bit OR; the compiler may combine those operations. Unaligned raw
        /// access avoids assuming the byte allocation has SIMD alignment. Convert each
        /// lane separately so the byte/bit order remains little-endian on every host.
        @inline(always)
        func markVectorWord(
            _ group: UnsafeMutableRawPointer, _ word: Int, first: Int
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
        markSingles(storage, of: p, from: tail, to: byteCount << 3)
    }

    /// Marks one multiple through the 64-bit word that holds it.
    @inline(always)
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
    @inline(always)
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
        markSingles(storage, of: p, from: tail, to: byteCount << 3)
    }
    #endif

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

/// Marks single multiples of p from bit `start` up to bit `end`.
@inline(always)
private func markSingles(_ storage: UnsafeMutablePointer<UInt8>, of p: Int, from start: Int, to end: Int) {
    var bit = start
    while bit < end {
        storage[bit >> 3] |= UInt8(1) << (bit & 7)
        bit &+= p
    }
}

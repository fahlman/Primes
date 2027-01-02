// Source template: Tools/PrimeSieve.swift.in. Regenerate with Tools/generate-dense.swift.
//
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
                // Test every odd candidate here. Generated cases include composites
                // such as 9 so the code never needs a precomputed list of primes.
                // Finish p², p² + 2p, … in ascending order before testing the next p.
                if p < 48 {
                    markDenseMultiples(of: p, from: square, using: .wide)
                } else if p < 64 {
                    markDenseMultiples(of: p, from: square, using: .word)
                } else if p < 112 {
                    markDenseMultiples(of: p, from: square, using: .vector)
                } else {
                    markSparseMultiples(of: p, from: square)
                }
            }
            square += 2 * p + 2
            p += 2
        }
    }

    /// The byte offsets of equal groups that lie end to end, in marking order.
    private struct Sweep {
        let start: Int
        let stop: Int
        let stride: Int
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
    /// Beyond the generated range each group marks four distinct full words.
    /// Only single-byte marks can touch the partial word at the end.
    private func markSparseMultiples(of p: Int, from square: Int) {
        if p < 256 {
            markDenseMultiples(of: p, from: square, using: .spaced)
            return
        }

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

    /// The call site selects one schedule. Its chunk size determines which addresses
    /// are safe for that schedule, so callers cannot supply a width independently.
    private enum Schedule {
        case wide, word, vector
        #if arch(arm64)
        case spaced
        #endif

        var chunkBits: Int {
            switch self {
            case .wide: return 256
            case .word: return 64
            case .vector: return 128
            #if arch(arm64)
            case .spaced: return 64
            #endif
            }
        }
    }

    /// A complete group spans p chunks. First mark up to the next aligned multiple,
    /// then mark consecutive whole groups and finally the remaining multiples.
    @inline(__always)
    private func markDenseMultiples(
        of p: Int, from square: Int, using schedule: Schedule
    ) {
        let chunkBits = schedule.chunkBits
        // Preserve the observer's byte values, including padding. Small factors
        // stop at the last candidate. Larger ones mark through the last byte
        // (for example, 101 marks 1,000,001 when the limit is one million).
        let bitEnd = p < 64 ? oddCount : byteCount << 3

        // Odd p is coprime to the chunk size. At least one of the first
        // chunkBits multiples is aligned, so the bound below guarantees every
        // chunk touched by a generated start fits. Spaced groups start singly.
        var bit = square
        if bit + (chunkBits - 1) * p < bitEnd && p < 112 {
            bit = chunkBits == 256 ? markWideStart(of: p) : chunkBits == 64 ? markWordStart(of: p) : markVectorStart(of: p)
        } else {
            while bit < bitEnd && bit & (chunkBits - 1) != 0 {
                storage[bit >> 3] |= UInt8(1) << (bit & 7)
                bit += p
            }
            guard bit < bitEnd else { return }
        }

        // From a boundary, as many successive multiples as a chunk has bits span p
        // chunks, and the next multiple starts the next group of p chunks. Fewer than
        // p complete chunks remain after the last group, plus any partial one.
        let groups = (bitEnd / chunkBits - bit / chunkBits) / p
        let tail = bit + groups * chunkBits * p
        let sweep = Sweep(start: bit >> 3, stop: tail >> 3, stride: chunkBits / 8 * p)
        switch schedule {
        case .wide: markWideGroups(of: p, sweep)
        case .word: markWordGroups(of: p, sweep)
        case .vector: markVectorGroups(of: p, sweep)
        #if arch(arm64)
        case .spaced: markSpacedGroups(of: p, sweep)
        #endif
        }

        // Only the non-arm64 wide path handles whole chunks in the tail.
        // The last incomplete chunk always uses individual marks.
        #if arch(arm64)
        markSingles(of: p, from: tail, to: bitEnd)
        #else
        guard chunkBits == 256 else { return markSingles(of: p, from: tail, to: bitEnd) }
        let chunks = bitEnd / 256 - tail / 256
        markWideTail(of: p, at: tail >> 3, chunks: chunks)
        markSingles(of: p, from: tail + (256 * chunks + p - 1) / p * p, to: bitEnd)
        #endif
    }

    /// Marks the multiples of p from p² up to the first that falls on a 256-bit boundary,
    /// each individually, in the chunks that hold them. Returns that boundary's bit.
    private func markWideStart(of p: Int) -> Int {
        let group = UnsafeMutableRawPointer(storage)
        // BEGIN GENERATED START 256
        switch p {
        case 3:
            markWideWord(group, 0, first: 3, 2, 1, 0, step: 3)
            markWideWord(group, 1, first: 2, 1, 0, 2, step: 3)
            markWideWord(group, 2, first: 1, 0, 2, 1, step: 3)
            return 768
        case 5:
            markWideWord(group, 0, first: 11, 2, 3, 4, step: 5)
            return 256
        case 7:
            markWideWord(group, 0, first: 23, 1, 0, 6, step: 7)
            markWideWord(group, 1, first: 5, 4, 3, 2, step: 7)
            markWideWord(group, 2, first: 1, 0, 6, 5, step: 7)
            markWideWord(group, 3, first: 4, 3, 2, 1, step: 7)
            return 1024
        case 9:
            markWideWord(group, 0, first: 39, 2, 1, 0, step: 9)
            markWideWord(group, 1, first: 8, 7, 6, 5, step: 9)
            markWideWord(group, 2, first: 4, 3, 2, 1, step: 9)
            return 768
        case 11:
            markWideWord(group, 0, first: 59, 6, 8, 10, step: 11)
            markWideWord(group, 1, first: 1, 3, 5, 7, step: 11)
            markWideWord(group, 2, first: 9, 0, 2, 4, step: 11)
            markWideWord(group, 3, first: 6, 8, 10, 1, step: 11)
            markWideWord(group, 4, first: 3, 5, 7, 9, step: 11)
            return 1280
        case 13:
            markWideWord(group, 0, first: 83, 19, 7, 8, step: 13)
            markWideWord(group, 1, first: 9, 10, 11, 12, step: 13)
            return 512
        case 15:
            markWideWord(group, 0, first: 111, 47, 13, 9, step: 15)
            markWideWord(group, 1, first: 5, 1, 12, 8, step: 15)
            markWideWord(group, 2, first: 4, 0, 11, 7, step: 15)
            markWideWord(group, 3, first: 3, 14, 10, 6, step: 15)
            markWideWord(group, 4, first: 2, 13, 9, 5, step: 15)
            markWideWord(group, 5, first: 1, 12, 8, 4, step: 15)
            return 1536
        case 17:
            markWideWord(group, 0, first: 143, 79, 15, 2, step: 17)
            markWideWord(group, 1, first: 6, 10, 14, 1, step: 17)
            markWideWord(group, 2, first: 5, 9, 13, 0, step: 17)
            markWideWord(group, 3, first: 4, 8, 12, 16, step: 17)
            markWideWord(group, 4, first: 3, 7, 11, 15, step: 17)
            markWideWord(group, 5, first: 2, 6, 10, 14, step: 17)
            markWideWord(group, 6, first: 1, 5, 9, 13, step: 17)
            return 1792
        case 19:
            markWideWord(group, 0, first: 179, 115, 51, 6, step: 19)
            markWideWord(group, 1, first: 18, 11, 4, 16, step: 19)
            markWideWord(group, 2, first: 9, 2, 14, 7, step: 19)
            return 768
        case 21:
            markWideWord(group, 0, first: 219, 155, 91, 27, step: 21)
            markWideWord(group, 1, first: 5, 4, 3, 2, step: 21)
            markWideWord(group, 2, first: 1, 0, 20, 19, step: 21)
            markWideWord(group, 3, first: 18, 17, 16, 15, step: 21)
            markWideWord(group, 4, first: 14, 13, 12, 11, step: 21)
            markWideWord(group, 5, first: 10, 9, 8, 7, step: 21)
            markWideWord(group, 6, first: 6, 5, 4, 3, step: 21)
            markWideWord(group, 7, first: 2, 1, 0, 20, step: 21)
            markWideWord(group, 8, first: 19, 18, 17, 16, step: 21)
            markWideWord(group, 9, first: 15, 14, 13, 12, step: 21)
            markWideWord(group, 10, first: 11, 10, 9, 8, step: 21)
            markWideWord(group, 11, first: 7, 6, 5, 4, step: 21)
            markWideWord(group, 12, first: 3, 2, 1, 0, step: 21)
            markWideWord(group, 13, first: 20, 19, 18, 17, step: 21)
            markWideWord(group, 14, first: 16, 15, 14, 13, step: 21)
            markWideWord(group, 15, first: 12, 11, 10, 9, step: 21)
            markWideWord(group, 16, first: 8, 7, 6, 5, step: 21)
            markWideWord(group, 17, first: 4, 3, 2, 1, step: 21)
            return 4608
        case 23:
            markWideWord(group, 1, first: 7, 12, 17, 22, step: 23)
            markWideWord(group, 2, first: 4, 9, 14, 19, step: 23)
            markWideWord(group, 3, first: 1, 6, 11, 16, step: 23)
            markWideWord(group, 4, first: 21, 3, 8, 13, step: 23)
            markWideWord(group, 5, first: 18, 0, 5, 10, step: 23)
            markWideWord(group, 6, first: 15, 20, 2, 7, step: 23)
            markWideWord(group, 7, first: 12, 17, 22, 4, step: 23)
            markWideWord(group, 8, first: 9, 14, 19, 1, step: 23)
            markWideWord(group, 9, first: 6, 11, 16, 21, step: 23)
            markWideWord(group, 10, first: 3, 8, 13, 18, step: 23)
            return 2816
        case 25:
            markWideWord(group, 1, first: 55, 16, 2, 13, step: 25)
            markWideWord(group, 2, first: 24, 10, 21, 7, step: 25)
            markWideWord(group, 3, first: 18, 4, 15, 1, step: 25)
            markWideWord(group, 4, first: 12, 23, 9, 20, step: 25)
            markWideWord(group, 5, first: 6, 17, 3, 14, step: 25)
            return 1536
        case 27:
            markWideWord(group, 1, first: 107, 43, 6, 23, step: 27)
            markWideWord(group, 2, first: 13, 3, 20, 10, step: 27)
            return 768
        case 29:
            markWideWord(group, 1, first: 163, 99, 35, 0, step: 29)
            markWideWord(group, 2, first: 23, 17, 11, 5, step: 29)
            markWideWord(group, 3, first: 28, 22, 16, 10, step: 29)
            markWideWord(group, 4, first: 4, 27, 21, 15, step: 29)
            markWideWord(group, 5, first: 9, 3, 26, 20, step: 29)
            markWideWord(group, 6, first: 14, 8, 2, 25, step: 29)
            markWideWord(group, 7, first: 19, 13, 7, 1, step: 29)
            markWideWord(group, 8, first: 24, 18, 12, 6, step: 29)
            return 2304
        case 31:
            markWideWord(group, 1, first: 223, 159, 95, 31, step: 31)
            markWideWord(group, 2, first: 29, 27, 25, 23, step: 31)
            markWideWord(group, 3, first: 21, 19, 17, 15, step: 31)
            markWideWord(group, 4, first: 13, 11, 9, 7, step: 31)
            markWideWord(group, 5, first: 5, 3, 1, 30, step: 31)
            markWideWord(group, 6, first: 28, 26, 24, 22, step: 31)
            markWideWord(group, 7, first: 20, 18, 16, 14, step: 31)
            markWideWord(group, 8, first: 12, 10, 8, 6, step: 31)
            markWideWord(group, 9, first: 4, 2, 0, 29, step: 31)
            markWideWord(group, 10, first: 27, 25, 23, 21, step: 31)
            markWideWord(group, 11, first: 19, 17, 15, 13, step: 31)
            markWideWord(group, 12, first: 11, 9, 7, 5, step: 31)
            markWideWord(group, 13, first: 3, 1, 30, 28, step: 31)
            markWideWord(group, 14, first: 26, 24, 22, 20, step: 31)
            markWideWord(group, 15, first: 18, 16, 14, 12, step: 31)
            markWideWord(group, 16, first: 10, 8, 6, 4, step: 31)
            markWideWord(group, 17, first: 2, 0, 29, 27, step: 31)
            markWideWord(group, 18, first: 25, 23, 21, 19, step: 31)
            markWideWord(group, 19, first: 17, 15, 13, 11, step: 31)
            markWideWord(group, 20, first: 9, 7, 5, 3, step: 31)
            markWideWord(group, 21, first: 1, 30, 28, 26, step: 31)
            markWideWord(group, 22, first: 24, 22, 20, 18, step: 31)
            markWideWord(group, 23, first: 16, 14, 12, 10, step: 31)
            markWideWord(group, 24, first: 8, 6, 4, 2, step: 31)
            return 6400
        case 33:
            markWideWord(group, 2, first: 31, 0, 2, 4, step: 33)
            markWideWord(group, 3, first: 6, 8, 10, 12, step: 33)
            markWideWord(group, 4, first: 14, 16, 18, 20, step: 33)
            markWideWord(group, 5, first: 22, 24, 26, 28, step: 33)
            markWideWord(group, 6, first: 30, 32, 1, 3, step: 33)
            markWideWord(group, 7, first: 5, 7, 9, 11, step: 33)
            markWideWord(group, 8, first: 13, 15, 17, 19, step: 33)
            markWideWord(group, 9, first: 21, 23, 25, 27, step: 33)
            markWideWord(group, 10, first: 29, 31, 0, 2, step: 33)
            markWideWord(group, 11, first: 4, 6, 8, 10, step: 33)
            markWideWord(group, 12, first: 12, 14, 16, 18, step: 33)
            markWideWord(group, 13, first: 20, 22, 24, 26, step: 33)
            markWideWord(group, 14, first: 28, 30, 32, 1, step: 33)
            markWideWord(group, 15, first: 3, 5, 7, 9, step: 33)
            markWideWord(group, 16, first: 11, 13, 15, 17, step: 33)
            markWideWord(group, 17, first: 19, 21, 23, 25, step: 33)
            markWideWord(group, 18, first: 27, 29, 31, 0, step: 33)
            markWideWord(group, 19, first: 2, 4, 6, 8, step: 33)
            markWideWord(group, 20, first: 10, 12, 14, 16, step: 33)
            markWideWord(group, 21, first: 18, 20, 22, 24, step: 33)
            markWideWord(group, 22, first: 26, 28, 30, 32, step: 33)
            markWideWord(group, 23, first: 1, 3, 5, 7, step: 33)
            markWideWord(group, 24, first: 9, 11, 13, 15, step: 33)
            markWideWord(group, 25, first: 17, 19, 21, 23, step: 33)
            markWideWord(group, 26, first: 25, 27, 29, 31, step: 33)
            return 6912
        case 35:
            markWideWord(group, 2, first: 99, 35, 6, 12, step: 35)
            markWideWord(group, 3, first: 18, 24, 30, 1, step: 35)
            markWideWord(group, 4, first: 7, 13, 19, 25, step: 35)
            markWideWord(group, 5, first: 31, 2, 8, 14, step: 35)
            markWideWord(group, 6, first: 20, 26, 32, 3, step: 35)
            markWideWord(group, 7, first: 9, 15, 21, 27, step: 35)
            markWideWord(group, 8, first: 33, 4, 10, 16, step: 35)
            markWideWord(group, 9, first: 22, 28, 34, 5, step: 35)
            markWideWord(group, 10, first: 11, 17, 23, 29, step: 35)
            return 2816
        case 37:
            markWideWord(group, 2, first: 171, 107, 43, 16, step: 37)
            markWideWord(group, 3, first: 26, 36, 9, 19, step: 37)
            markWideWord(group, 4, first: 29, 2, 12, 22, step: 37)
            markWideWord(group, 5, first: 32, 5, 15, 25, step: 37)
            markWideWord(group, 6, first: 35, 8, 18, 28, step: 37)
            markWideWord(group, 7, first: 1, 11, 21, 31, step: 37)
            markWideWord(group, 8, first: 4, 14, 24, 34, step: 37)
            markWideWord(group, 9, first: 7, 17, 27, 0, step: 37)
            markWideWord(group, 10, first: 10, 20, 30, 3, step: 37)
            markWideWord(group, 11, first: 13, 23, 33, 6, step: 37)
            markWideWord(group, 12, first: 16, 26, 36, 9, step: 37)
            markWideWord(group, 13, first: 19, 29, 2, 12, step: 37)
            markWideWord(group, 14, first: 22, 32, 5, 15, step: 37)
            markWideWord(group, 15, first: 25, 35, 8, 18, step: 37)
            markWideWord(group, 16, first: 28, 1, 11, 21, step: 37)
            markWideWord(group, 17, first: 31, 4, 14, 24, step: 37)
            markWideWord(group, 18, first: 34, 7, 17, 27, step: 37)
            return 4864
        case 39:
            markWideWord(group, 2, first: 247, 183, 119, 55, step: 39)
            markWideWord(group, 3, first: 30, 5, 19, 33, step: 39)
            markWideWord(group, 4, first: 8, 22, 36, 11, step: 39)
            markWideWord(group, 5, first: 25, 0, 14, 28, step: 39)
            markWideWord(group, 6, first: 3, 17, 31, 6, step: 39)
            markWideWord(group, 7, first: 20, 34, 9, 23, step: 39)
            markWideWord(group, 8, first: 37, 12, 26, 1, step: 39)
            markWideWord(group, 9, first: 15, 29, 4, 18, step: 39)
            markWideWord(group, 10, first: 32, 7, 21, 35, step: 39)
            markWideWord(group, 11, first: 10, 24, 38, 13, step: 39)
            markWideWord(group, 12, first: 27, 2, 16, 30, step: 39)
            markWideWord(group, 13, first: 5, 19, 33, 8, step: 39)
            markWideWord(group, 14, first: 22, 36, 11, 25, step: 39)
            return 3840
        case 41:
            markWideWord(group, 3, first: 71, 7, 25, 2, step: 41)
            markWideWord(group, 4, first: 20, 38, 15, 33, step: 41)
            markWideWord(group, 5, first: 10, 28, 5, 23, step: 41)
            return 1536
        case 43:
            markWideWord(group, 3, first: 155, 91, 27, 6, step: 43)
            markWideWord(group, 4, first: 28, 7, 29, 8, step: 43)
            markWideWord(group, 5, first: 30, 9, 31, 10, step: 43)
            markWideWord(group, 6, first: 32, 11, 33, 12, step: 43)
            markWideWord(group, 7, first: 34, 13, 35, 14, step: 43)
            markWideWord(group, 8, first: 36, 15, 37, 16, step: 43)
            markWideWord(group, 9, first: 38, 17, 39, 18, step: 43)
            markWideWord(group, 10, first: 40, 19, 41, 20, step: 43)
            markWideWord(group, 11, first: 42, 21, 0, 22, step: 43)
            markWideWord(group, 12, first: 1, 23, 2, 24, step: 43)
            markWideWord(group, 13, first: 3, 25, 4, 26, step: 43)
            markWideWord(group, 14, first: 5, 27, 6, 28, step: 43)
            markWideWord(group, 15, first: 7, 29, 8, 30, step: 43)
            markWideWord(group, 16, first: 9, 31, 10, 32, step: 43)
            markWideWord(group, 17, first: 11, 33, 12, 34, step: 43)
            markWideWord(group, 18, first: 13, 35, 14, 36, step: 43)
            markWideWord(group, 19, first: 15, 37, 16, 38, step: 43)
            markWideWord(group, 20, first: 17, 39, 18, 40, step: 43)
            markWideWord(group, 21, first: 19, 41, 20, 42, step: 43)
            markWideWord(group, 22, first: 21, 0, 22, 1, step: 43)
            markWideWord(group, 23, first: 23, 2, 24, 3, step: 43)
            markWideWord(group, 24, first: 25, 4, 26, 5, step: 43)
            markWideWord(group, 25, first: 27, 6, 28, 7, step: 43)
            markWideWord(group, 26, first: 29, 8, 30, 9, step: 43)
            markWideWord(group, 27, first: 31, 10, 32, 11, step: 43)
            markWideWord(group, 28, first: 33, 12, 34, 13, step: 43)
            markWideWord(group, 29, first: 35, 14, 36, 15, step: 43)
            markWideWord(group, 30, first: 37, 16, 38, 17, step: 43)
            markWideWord(group, 31, first: 39, 18, 40, 19, step: 43)
            markWideWord(group, 32, first: 41, 20, 42, 21, step: 43)
            return 8448
        case 45:
            markWideWord(group, 3, first: 243, 179, 115, 51, step: 45)
            markWideWord(group, 4, first: 32, 13, 39, 20, step: 45)
            markWideWord(group, 5, first: 1, 27, 8, 34, step: 45)
            markWideWord(group, 6, first: 15, 41, 22, 3, step: 45)
            markWideWord(group, 7, first: 29, 10, 36, 17, step: 45)
            markWideWord(group, 8, first: 43, 24, 5, 31, step: 45)
            markWideWord(group, 9, first: 12, 38, 19, 0, step: 45)
            markWideWord(group, 10, first: 26, 7, 33, 14, step: 45)
            markWideWord(group, 11, first: 40, 21, 2, 28, step: 45)
            markWideWord(group, 12, first: 9, 35, 16, 42, step: 45)
            markWideWord(group, 13, first: 23, 4, 30, 11, step: 45)
            markWideWord(group, 14, first: 37, 18, 44, 25, step: 45)
            markWideWord(group, 15, first: 6, 32, 13, 39, step: 45)
            markWideWord(group, 16, first: 20, 1, 27, 8, step: 45)
            markWideWord(group, 17, first: 34, 15, 41, 22, step: 45)
            markWideWord(group, 18, first: 3, 29, 10, 36, step: 45)
            markWideWord(group, 19, first: 17, 43, 24, 5, step: 45)
            markWideWord(group, 20, first: 31, 12, 38, 19, step: 45)
            return 5376
        case 47:
            markWideWord(group, 4, first: 79, 15, 45, 28, step: 47)
            markWideWord(group, 5, first: 11, 41, 24, 7, step: 47)
            markWideWord(group, 6, first: 37, 20, 3, 33, step: 47)
            markWideWord(group, 7, first: 16, 46, 29, 12, step: 47)
            markWideWord(group, 8, first: 42, 25, 8, 38, step: 47)
            markWideWord(group, 9, first: 21, 4, 34, 17, step: 47)
            return 2560
        default:
            preconditionFailure("Wide-dense marking requires an odd factor from 3 to 47")
        }
        // END GENERATED START 256
    }

    /// As markWideStart, up to a 64-bit boundary.
    private func markWordStart(of p: Int) -> Int {
        let group = UnsafeMutableRawPointer(storage)
        // BEGIN GENERATED START 64
        switch p {
        case 49:
            markWord(group, 18, first: 47, step: 49)
            markWord(group, 19, first: 32, step: 49)
            markWord(group, 20, first: 17, step: 49)
            markWord(group, 21, first: 2, step: 49)
            markWord(group, 22, first: 36, step: 49)
            markWord(group, 23, first: 21, step: 49)
            markWord(group, 24, first: 6, step: 49)
            markWord(group, 25, first: 40, step: 49)
            markWord(group, 26, first: 25, step: 49)
            markWord(group, 27, first: 10, step: 49)
            markWord(group, 28, first: 44, step: 49)
            markWord(group, 29, first: 29, step: 49)
            markWord(group, 30, first: 14, step: 49)
            markWord(group, 31, first: 48, step: 49)
            markWord(group, 32, first: 33, step: 49)
            markWord(group, 33, first: 18, step: 49)
            markWord(group, 34, first: 3, step: 49)
            markWord(group, 35, first: 37, step: 49)
            markWord(group, 36, first: 22, step: 49)
            markWord(group, 37, first: 7, step: 49)
            markWord(group, 38, first: 41, step: 49)
            markWord(group, 39, first: 26, step: 49)
            markWord(group, 40, first: 11, step: 49)
            markWord(group, 41, first: 45, step: 49)
            markWord(group, 42, first: 30, step: 49)
            markWord(group, 43, first: 15, step: 49)
            return 2816
        case 51:
            markWord(group, 20, first: 19, step: 51)
            markWord(group, 21, first: 6, step: 51)
            markWord(group, 22, first: 44, step: 51)
            markWord(group, 23, first: 31, step: 51)
            markWord(group, 24, first: 18, step: 51)
            markWord(group, 25, first: 5, step: 51)
            markWord(group, 26, first: 43, step: 51)
            markWord(group, 27, first: 30, step: 51)
            markWord(group, 28, first: 17, step: 51)
            markWord(group, 29, first: 4, step: 51)
            markWord(group, 30, first: 42, step: 51)
            markWord(group, 31, first: 29, step: 51)
            markWord(group, 32, first: 16, step: 51)
            markWord(group, 33, first: 3, step: 51)
            markWord(group, 34, first: 41, step: 51)
            markWord(group, 35, first: 28, step: 51)
            markWord(group, 36, first: 15, step: 51)
            markWord(group, 37, first: 2, step: 51)
            markWord(group, 38, first: 40, step: 51)
            markWord(group, 39, first: 27, step: 51)
            markWord(group, 40, first: 14, step: 51)
            markWord(group, 41, first: 1, step: 51)
            markWord(group, 42, first: 39, step: 51)
            markWord(group, 43, first: 26, step: 51)
            markWord(group, 44, first: 13, step: 51)
            return 2880
        case 53:
            markWord(group, 21, first: 59, step: 53)
            markWord(group, 22, first: 48, step: 53)
            markWord(group, 23, first: 37, step: 53)
            markWord(group, 24, first: 26, step: 53)
            markWord(group, 25, first: 15, step: 53)
            markWord(group, 26, first: 4, step: 53)
            markWord(group, 27, first: 46, step: 53)
            markWord(group, 28, first: 35, step: 53)
            markWord(group, 29, first: 24, step: 53)
            markWord(group, 30, first: 13, step: 53)
            markWord(group, 31, first: 2, step: 53)
            markWord(group, 32, first: 44, step: 53)
            markWord(group, 33, first: 33, step: 53)
            markWord(group, 34, first: 22, step: 53)
            markWord(group, 35, first: 11, step: 53)
            return 2304
        case 55:
            markWord(group, 23, first: 39, step: 55)
            markWord(group, 24, first: 30, step: 55)
            markWord(group, 25, first: 21, step: 55)
            markWord(group, 26, first: 12, step: 55)
            markWord(group, 27, first: 3, step: 55)
            markWord(group, 28, first: 49, step: 55)
            markWord(group, 29, first: 40, step: 55)
            markWord(group, 30, first: 31, step: 55)
            markWord(group, 31, first: 22, step: 55)
            markWord(group, 32, first: 13, step: 55)
            markWord(group, 33, first: 4, step: 55)
            markWord(group, 34, first: 50, step: 55)
            markWord(group, 35, first: 41, step: 55)
            markWord(group, 36, first: 32, step: 55)
            markWord(group, 37, first: 23, step: 55)
            markWord(group, 38, first: 14, step: 55)
            markWord(group, 39, first: 5, step: 55)
            markWord(group, 40, first: 51, step: 55)
            markWord(group, 41, first: 42, step: 55)
            markWord(group, 42, first: 33, step: 55)
            markWord(group, 43, first: 24, step: 55)
            markWord(group, 44, first: 15, step: 55)
            markWord(group, 45, first: 6, step: 55)
            markWord(group, 46, first: 52, step: 55)
            markWord(group, 47, first: 43, step: 55)
            markWord(group, 48, first: 34, step: 55)
            markWord(group, 49, first: 25, step: 55)
            markWord(group, 50, first: 16, step: 55)
            markWord(group, 51, first: 7, step: 55)
            markWord(group, 52, first: 53, step: 55)
            markWord(group, 53, first: 44, step: 55)
            markWord(group, 54, first: 35, step: 55)
            markWord(group, 55, first: 26, step: 55)
            markWord(group, 56, first: 17, step: 55)
            markWord(group, 57, first: 8, step: 55)
            markWord(group, 58, first: 54, step: 55)
            markWord(group, 59, first: 45, step: 55)
            markWord(group, 60, first: 36, step: 55)
            markWord(group, 61, first: 27, step: 55)
            markWord(group, 62, first: 18, step: 55)
            markWord(group, 63, first: 9, step: 55)
            return 4096
        case 57:
            markWord(group, 25, first: 23, step: 57)
            markWord(group, 26, first: 16, step: 57)
            markWord(group, 27, first: 9, step: 57)
            markWord(group, 28, first: 2, step: 57)
            markWord(group, 29, first: 52, step: 57)
            markWord(group, 30, first: 45, step: 57)
            markWord(group, 31, first: 38, step: 57)
            markWord(group, 32, first: 31, step: 57)
            markWord(group, 33, first: 24, step: 57)
            markWord(group, 34, first: 17, step: 57)
            markWord(group, 35, first: 10, step: 57)
            markWord(group, 36, first: 3, step: 57)
            markWord(group, 37, first: 53, step: 57)
            markWord(group, 38, first: 46, step: 57)
            markWord(group, 39, first: 39, step: 57)
            markWord(group, 40, first: 32, step: 57)
            markWord(group, 41, first: 25, step: 57)
            markWord(group, 42, first: 18, step: 57)
            markWord(group, 43, first: 11, step: 57)
            markWord(group, 44, first: 4, step: 57)
            markWord(group, 45, first: 54, step: 57)
            markWord(group, 46, first: 47, step: 57)
            markWord(group, 47, first: 40, step: 57)
            markWord(group, 48, first: 33, step: 57)
            markWord(group, 49, first: 26, step: 57)
            markWord(group, 50, first: 19, step: 57)
            markWord(group, 51, first: 12, step: 57)
            markWord(group, 52, first: 5, step: 57)
            markWord(group, 53, first: 55, step: 57)
            markWord(group, 54, first: 48, step: 57)
            markWord(group, 55, first: 41, step: 57)
            markWord(group, 56, first: 34, step: 57)
            markWord(group, 57, first: 27, step: 57)
            markWord(group, 58, first: 20, step: 57)
            markWord(group, 59, first: 13, step: 57)
            markWord(group, 60, first: 6, step: 57)
            markWord(group, 61, first: 56, step: 57)
            markWord(group, 62, first: 49, step: 57)
            markWord(group, 63, first: 42, step: 57)
            markWord(group, 64, first: 35, step: 57)
            markWord(group, 65, first: 28, step: 57)
            markWord(group, 66, first: 21, step: 57)
            markWord(group, 67, first: 14, step: 57)
            markWord(group, 68, first: 7, step: 57)
            return 4416
        case 59:
            markWord(group, 27, first: 11, step: 59)
            markWord(group, 28, first: 6, step: 59)
            markWord(group, 29, first: 1, step: 59)
            markWord(group, 30, first: 55, step: 59)
            markWord(group, 31, first: 50, step: 59)
            markWord(group, 32, first: 45, step: 59)
            markWord(group, 33, first: 40, step: 59)
            markWord(group, 34, first: 35, step: 59)
            markWord(group, 35, first: 30, step: 59)
            markWord(group, 36, first: 25, step: 59)
            markWord(group, 37, first: 20, step: 59)
            markWord(group, 38, first: 15, step: 59)
            markWord(group, 39, first: 10, step: 59)
            markWord(group, 40, first: 5, step: 59)
            return 2624
        case 61:
            markWord(group, 29, first: 3, step: 61)
            return 1920
        case 63:
            markWord(group, 30, first: 63, step: 63)
            markWord(group, 31, first: 62, step: 63)
            markWord(group, 32, first: 61, step: 63)
            markWord(group, 33, first: 60, step: 63)
            markWord(group, 34, first: 59, step: 63)
            markWord(group, 35, first: 58, step: 63)
            markWord(group, 36, first: 57, step: 63)
            markWord(group, 37, first: 56, step: 63)
            markWord(group, 38, first: 55, step: 63)
            markWord(group, 39, first: 54, step: 63)
            markWord(group, 40, first: 53, step: 63)
            markWord(group, 41, first: 52, step: 63)
            markWord(group, 42, first: 51, step: 63)
            markWord(group, 43, first: 50, step: 63)
            markWord(group, 44, first: 49, step: 63)
            markWord(group, 45, first: 48, step: 63)
            markWord(group, 46, first: 47, step: 63)
            markWord(group, 47, first: 46, step: 63)
            markWord(group, 48, first: 45, step: 63)
            markWord(group, 49, first: 44, step: 63)
            markWord(group, 50, first: 43, step: 63)
            markWord(group, 51, first: 42, step: 63)
            markWord(group, 52, first: 41, step: 63)
            markWord(group, 53, first: 40, step: 63)
            markWord(group, 54, first: 39, step: 63)
            markWord(group, 55, first: 38, step: 63)
            markWord(group, 56, first: 37, step: 63)
            markWord(group, 57, first: 36, step: 63)
            markWord(group, 58, first: 35, step: 63)
            markWord(group, 59, first: 34, step: 63)
            markWord(group, 60, first: 33, step: 63)
            markWord(group, 61, first: 32, step: 63)
            markWord(group, 62, first: 31, step: 63)
            markWord(group, 63, first: 30, step: 63)
            markWord(group, 64, first: 29, step: 63)
            markWord(group, 65, first: 28, step: 63)
            markWord(group, 66, first: 27, step: 63)
            markWord(group, 67, first: 26, step: 63)
            markWord(group, 68, first: 25, step: 63)
            markWord(group, 69, first: 24, step: 63)
            markWord(group, 70, first: 23, step: 63)
            markWord(group, 71, first: 22, step: 63)
            markWord(group, 72, first: 21, step: 63)
            markWord(group, 73, first: 20, step: 63)
            markWord(group, 74, first: 19, step: 63)
            markWord(group, 75, first: 18, step: 63)
            markWord(group, 76, first: 17, step: 63)
            markWord(group, 77, first: 16, step: 63)
            markWord(group, 78, first: 15, step: 63)
            markWord(group, 79, first: 14, step: 63)
            markWord(group, 80, first: 13, step: 63)
            markWord(group, 81, first: 12, step: 63)
            markWord(group, 82, first: 11, step: 63)
            markWord(group, 83, first: 10, step: 63)
            markWord(group, 84, first: 9, step: 63)
            markWord(group, 85, first: 8, step: 63)
            markWord(group, 86, first: 7, step: 63)
            markWord(group, 87, first: 6, step: 63)
            markWord(group, 88, first: 5, step: 63)
            markWord(group, 89, first: 4, step: 63)
            markWord(group, 90, first: 3, step: 63)
            markWord(group, 91, first: 2, step: 63)
            markWord(group, 92, first: 1, step: 63)
            return 5952
        default:
            preconditionFailure("Word-dense marking requires an odd factor from 49 to 63")
        }
        // END GENERATED START 64
    }

    /// As markWideStart, up to a 128-bit boundary.
    private func markVectorStart(of p: Int) -> Int {
        let group = UnsafeMutableRawPointer(storage)
        // BEGIN GENERATED START 128
        switch p {
        case 65:
            markVectorWord(group, 16, first: 63, step: 65)
            return 2176
        case 67:
            markVectorWord(group, 17, first: 67, step: 67)
            markVectorWord(group, 18, first: 6, step: 67)
            markVectorWord(group, 19, first: 12, step: 67)
            markVectorWord(group, 20, first: 18, step: 67)
            markVectorWord(group, 21, first: 24, step: 67)
            markVectorWord(group, 22, first: 30, step: 67)
            markVectorWord(group, 23, first: 36, step: 67)
            markVectorWord(group, 24, first: 42, step: 67)
            markVectorWord(group, 25, first: 48, step: 67)
            markVectorWord(group, 26, first: 54, step: 67)
            markVectorWord(group, 27, first: 60, step: 67)
            markVectorWord(group, 28, first: 66, step: 67)
            markVectorWord(group, 29, first: 5, step: 67)
            markVectorWord(group, 30, first: 11, step: 67)
            markVectorWord(group, 31, first: 17, step: 67)
            markVectorWord(group, 32, first: 23, step: 67)
            markVectorWord(group, 33, first: 29, step: 67)
            markVectorWord(group, 34, first: 35, step: 67)
            markVectorWord(group, 35, first: 41, step: 67)
            markVectorWord(group, 36, first: 47, step: 67)
            markVectorWord(group, 37, first: 53, step: 67)
            markVectorWord(group, 38, first: 59, step: 67)
            markVectorWord(group, 39, first: 65, step: 67)
            markVectorWord(group, 40, first: 4, step: 67)
            markVectorWord(group, 41, first: 10, step: 67)
            markVectorWord(group, 42, first: 16, step: 67)
            markVectorWord(group, 43, first: 22, step: 67)
            markVectorWord(group, 44, first: 28, step: 67)
            markVectorWord(group, 45, first: 34, step: 67)
            markVectorWord(group, 46, first: 40, step: 67)
            markVectorWord(group, 47, first: 46, step: 67)
            markVectorWord(group, 48, first: 52, step: 67)
            markVectorWord(group, 49, first: 58, step: 67)
            markVectorWord(group, 50, first: 64, step: 67)
            markVectorWord(group, 51, first: 3, step: 67)
            markVectorWord(group, 52, first: 9, step: 67)
            markVectorWord(group, 53, first: 15, step: 67)
            markVectorWord(group, 54, first: 21, step: 67)
            markVectorWord(group, 55, first: 27, step: 67)
            markVectorWord(group, 56, first: 33, step: 67)
            markVectorWord(group, 57, first: 39, step: 67)
            markVectorWord(group, 58, first: 45, step: 67)
            markVectorWord(group, 59, first: 51, step: 67)
            markVectorWord(group, 60, first: 57, step: 67)
            markVectorWord(group, 61, first: 63, step: 67)
            markVectorWord(group, 62, first: 2, step: 67)
            markVectorWord(group, 63, first: 8, step: 67)
            markVectorWord(group, 64, first: 14, step: 67)
            markVectorWord(group, 65, first: 20, step: 67)
            markVectorWord(group, 66, first: 26, step: 67)
            markVectorWord(group, 67, first: 32, step: 67)
            markVectorWord(group, 68, first: 38, step: 67)
            markVectorWord(group, 69, first: 44, step: 67)
            markVectorWord(group, 70, first: 50, step: 67)
            markVectorWord(group, 71, first: 56, step: 67)
            markVectorWord(group, 72, first: 62, step: 67)
            markVectorWord(group, 73, first: 1, step: 67)
            markVectorWord(group, 74, first: 7, step: 67)
            markVectorWord(group, 75, first: 13, step: 67)
            markVectorWord(group, 76, first: 19, step: 67)
            markVectorWord(group, 77, first: 25, step: 67)
            markVectorWord(group, 78, first: 31, step: 67)
            markVectorWord(group, 79, first: 37, step: 67)
            markVectorWord(group, 80, first: 43, step: 67)
            markVectorWord(group, 81, first: 49, step: 67)
            markVectorWord(group, 82, first: 55, step: 67)
            markVectorWord(group, 83, first: 61, step: 67)
            return 10752
        case 69:
            markVectorWord(group, 18, first: 75, step: 69)
            markVectorWord(group, 19, first: 16, step: 69)
            markVectorWord(group, 20, first: 26, step: 69)
            markVectorWord(group, 21, first: 36, step: 69)
            markVectorWord(group, 22, first: 46, step: 69)
            markVectorWord(group, 23, first: 56, step: 69)
            markVectorWord(group, 24, first: 66, step: 69)
            markVectorWord(group, 25, first: 7, step: 69)
            markVectorWord(group, 26, first: 17, step: 69)
            markVectorWord(group, 27, first: 27, step: 69)
            markVectorWord(group, 28, first: 37, step: 69)
            markVectorWord(group, 29, first: 47, step: 69)
            markVectorWord(group, 30, first: 57, step: 69)
            markVectorWord(group, 31, first: 67, step: 69)
            markVectorWord(group, 32, first: 8, step: 69)
            markVectorWord(group, 33, first: 18, step: 69)
            markVectorWord(group, 34, first: 28, step: 69)
            markVectorWord(group, 35, first: 38, step: 69)
            markVectorWord(group, 36, first: 48, step: 69)
            markVectorWord(group, 37, first: 58, step: 69)
            markVectorWord(group, 38, first: 68, step: 69)
            markVectorWord(group, 39, first: 9, step: 69)
            markVectorWord(group, 40, first: 19, step: 69)
            markVectorWord(group, 41, first: 29, step: 69)
            markVectorWord(group, 42, first: 39, step: 69)
            markVectorWord(group, 43, first: 49, step: 69)
            markVectorWord(group, 44, first: 59, step: 69)
            return 5760
        case 71:
            markVectorWord(group, 19, first: 87, step: 71)
            markVectorWord(group, 20, first: 30, step: 71)
            markVectorWord(group, 21, first: 44, step: 71)
            markVectorWord(group, 22, first: 58, step: 71)
            markVectorWord(group, 23, first: 1, step: 71)
            markVectorWord(group, 24, first: 15, step: 71)
            markVectorWord(group, 25, first: 29, step: 71)
            markVectorWord(group, 26, first: 43, step: 71)
            markVectorWord(group, 27, first: 57, step: 71)
            return 3584
        case 73:
            markVectorWord(group, 20, first: 103, step: 73)
            markVectorWord(group, 21, first: 48, step: 73)
            markVectorWord(group, 22, first: 66, step: 73)
            markVectorWord(group, 23, first: 11, step: 73)
            markVectorWord(group, 24, first: 29, step: 73)
            markVectorWord(group, 25, first: 47, step: 73)
            markVectorWord(group, 26, first: 65, step: 73)
            markVectorWord(group, 27, first: 10, step: 73)
            markVectorWord(group, 28, first: 28, step: 73)
            markVectorWord(group, 29, first: 46, step: 73)
            markVectorWord(group, 30, first: 64, step: 73)
            markVectorWord(group, 31, first: 9, step: 73)
            markVectorWord(group, 32, first: 27, step: 73)
            markVectorWord(group, 33, first: 45, step: 73)
            markVectorWord(group, 34, first: 63, step: 73)
            markVectorWord(group, 35, first: 8, step: 73)
            markVectorWord(group, 36, first: 26, step: 73)
            markVectorWord(group, 37, first: 44, step: 73)
            markVectorWord(group, 38, first: 62, step: 73)
            markVectorWord(group, 39, first: 7, step: 73)
            markVectorWord(group, 40, first: 25, step: 73)
            markVectorWord(group, 41, first: 43, step: 73)
            markVectorWord(group, 42, first: 61, step: 73)
            markVectorWord(group, 43, first: 6, step: 73)
            markVectorWord(group, 44, first: 24, step: 73)
            markVectorWord(group, 45, first: 42, step: 73)
            markVectorWord(group, 46, first: 60, step: 73)
            markVectorWord(group, 47, first: 5, step: 73)
            markVectorWord(group, 48, first: 23, step: 73)
            markVectorWord(group, 49, first: 41, step: 73)
            markVectorWord(group, 50, first: 59, step: 73)
            markVectorWord(group, 51, first: 4, step: 73)
            markVectorWord(group, 52, first: 22, step: 73)
            markVectorWord(group, 53, first: 40, step: 73)
            markVectorWord(group, 54, first: 58, step: 73)
            markVectorWord(group, 55, first: 3, step: 73)
            markVectorWord(group, 56, first: 21, step: 73)
            markVectorWord(group, 57, first: 39, step: 73)
            markVectorWord(group, 58, first: 57, step: 73)
            markVectorWord(group, 59, first: 2, step: 73)
            markVectorWord(group, 60, first: 20, step: 73)
            markVectorWord(group, 61, first: 38, step: 73)
            markVectorWord(group, 62, first: 56, step: 73)
            markVectorWord(group, 63, first: 1, step: 73)
            markVectorWord(group, 64, first: 19, step: 73)
            markVectorWord(group, 65, first: 37, step: 73)
            markVectorWord(group, 66, first: 55, step: 73)
            return 8576
        case 75:
            markVectorWord(group, 21, first: 123, step: 75)
            markVectorWord(group, 22, first: 70, step: 75)
            markVectorWord(group, 23, first: 17, step: 75)
            markVectorWord(group, 24, first: 39, step: 75)
            markVectorWord(group, 25, first: 61, step: 75)
            markVectorWord(group, 26, first: 8, step: 75)
            markVectorWord(group, 27, first: 30, step: 75)
            markVectorWord(group, 28, first: 52, step: 75)
            markVectorWord(group, 29, first: 74, step: 75)
            markVectorWord(group, 30, first: 21, step: 75)
            markVectorWord(group, 31, first: 43, step: 75)
            markVectorWord(group, 32, first: 65, step: 75)
            markVectorWord(group, 33, first: 12, step: 75)
            markVectorWord(group, 34, first: 34, step: 75)
            markVectorWord(group, 35, first: 56, step: 75)
            markVectorWord(group, 36, first: 3, step: 75)
            markVectorWord(group, 37, first: 25, step: 75)
            markVectorWord(group, 38, first: 47, step: 75)
            markVectorWord(group, 39, first: 69, step: 75)
            markVectorWord(group, 40, first: 16, step: 75)
            markVectorWord(group, 41, first: 38, step: 75)
            markVectorWord(group, 42, first: 60, step: 75)
            markVectorWord(group, 43, first: 7, step: 75)
            markVectorWord(group, 44, first: 29, step: 75)
            markVectorWord(group, 45, first: 51, step: 75)
            markVectorWord(group, 46, first: 73, step: 75)
            markVectorWord(group, 47, first: 20, step: 75)
            markVectorWord(group, 48, first: 42, step: 75)
            markVectorWord(group, 49, first: 64, step: 75)
            markVectorWord(group, 50, first: 11, step: 75)
            markVectorWord(group, 51, first: 33, step: 75)
            markVectorWord(group, 52, first: 55, step: 75)
            markVectorWord(group, 53, first: 2, step: 75)
            markVectorWord(group, 54, first: 24, step: 75)
            markVectorWord(group, 55, first: 46, step: 75)
            markVectorWord(group, 56, first: 68, step: 75)
            markVectorWord(group, 57, first: 15, step: 75)
            markVectorWord(group, 58, first: 37, step: 75)
            markVectorWord(group, 59, first: 59, step: 75)
            markVectorWord(group, 60, first: 6, step: 75)
            markVectorWord(group, 61, first: 28, step: 75)
            markVectorWord(group, 62, first: 50, step: 75)
            markVectorWord(group, 63, first: 72, step: 75)
            markVectorWord(group, 64, first: 19, step: 75)
            markVectorWord(group, 65, first: 41, step: 75)
            markVectorWord(group, 66, first: 63, step: 75)
            markVectorWord(group, 67, first: 10, step: 75)
            markVectorWord(group, 68, first: 32, step: 75)
            markVectorWord(group, 69, first: 54, step: 75)
            markVectorWord(group, 70, first: 1, step: 75)
            markVectorWord(group, 71, first: 23, step: 75)
            markVectorWord(group, 72, first: 45, step: 75)
            markVectorWord(group, 73, first: 67, step: 75)
            markVectorWord(group, 74, first: 14, step: 75)
            markVectorWord(group, 75, first: 36, step: 75)
            markVectorWord(group, 76, first: 58, step: 75)
            markVectorWord(group, 77, first: 5, step: 75)
            markVectorWord(group, 78, first: 27, step: 75)
            markVectorWord(group, 79, first: 49, step: 75)
            markVectorWord(group, 80, first: 71, step: 75)
            markVectorWord(group, 81, first: 18, step: 75)
            markVectorWord(group, 82, first: 40, step: 75)
            markVectorWord(group, 83, first: 62, step: 75)
            markVectorWord(group, 84, first: 9, step: 75)
            markVectorWord(group, 85, first: 31, step: 75)
            markVectorWord(group, 86, first: 53, step: 75)
            return 11136
        case 77:
            markVectorWord(group, 23, first: 19, step: 77)
            markVectorWord(group, 24, first: 45, step: 77)
            markVectorWord(group, 25, first: 71, step: 77)
            markVectorWord(group, 26, first: 20, step: 77)
            markVectorWord(group, 27, first: 46, step: 77)
            markVectorWord(group, 28, first: 72, step: 77)
            markVectorWord(group, 29, first: 21, step: 77)
            markVectorWord(group, 30, first: 47, step: 77)
            markVectorWord(group, 31, first: 73, step: 77)
            markVectorWord(group, 32, first: 22, step: 77)
            markVectorWord(group, 33, first: 48, step: 77)
            markVectorWord(group, 34, first: 74, step: 77)
            markVectorWord(group, 35, first: 23, step: 77)
            markVectorWord(group, 36, first: 49, step: 77)
            markVectorWord(group, 37, first: 75, step: 77)
            markVectorWord(group, 38, first: 24, step: 77)
            markVectorWord(group, 39, first: 50, step: 77)
            markVectorWord(group, 40, first: 76, step: 77)
            markVectorWord(group, 41, first: 25, step: 77)
            markVectorWord(group, 42, first: 51, step: 77)
            return 5504
        case 79:
            markVectorWord(group, 24, first: 47, step: 79)
            markVectorWord(group, 25, first: 77, step: 79)
            markVectorWord(group, 26, first: 28, step: 79)
            markVectorWord(group, 27, first: 58, step: 79)
            markVectorWord(group, 28, first: 9, step: 79)
            markVectorWord(group, 29, first: 39, step: 79)
            markVectorWord(group, 30, first: 69, step: 79)
            markVectorWord(group, 31, first: 20, step: 79)
            markVectorWord(group, 32, first: 50, step: 79)
            markVectorWord(group, 33, first: 1, step: 79)
            markVectorWord(group, 34, first: 31, step: 79)
            markVectorWord(group, 35, first: 61, step: 79)
            markVectorWord(group, 36, first: 12, step: 79)
            markVectorWord(group, 37, first: 42, step: 79)
            markVectorWord(group, 38, first: 72, step: 79)
            markVectorWord(group, 39, first: 23, step: 79)
            markVectorWord(group, 40, first: 53, step: 79)
            markVectorWord(group, 41, first: 4, step: 79)
            markVectorWord(group, 42, first: 34, step: 79)
            markVectorWord(group, 43, first: 64, step: 79)
            markVectorWord(group, 44, first: 15, step: 79)
            markVectorWord(group, 45, first: 45, step: 79)
            markVectorWord(group, 46, first: 75, step: 79)
            markVectorWord(group, 47, first: 26, step: 79)
            markVectorWord(group, 48, first: 56, step: 79)
            markVectorWord(group, 49, first: 7, step: 79)
            markVectorWord(group, 50, first: 37, step: 79)
            markVectorWord(group, 51, first: 67, step: 79)
            markVectorWord(group, 52, first: 18, step: 79)
            markVectorWord(group, 53, first: 48, step: 79)
            markVectorWord(group, 54, first: 78, step: 79)
            markVectorWord(group, 55, first: 29, step: 79)
            markVectorWord(group, 56, first: 59, step: 79)
            markVectorWord(group, 57, first: 10, step: 79)
            markVectorWord(group, 58, first: 40, step: 79)
            markVectorWord(group, 59, first: 70, step: 79)
            markVectorWord(group, 60, first: 21, step: 79)
            markVectorWord(group, 61, first: 51, step: 79)
            markVectorWord(group, 62, first: 2, step: 79)
            markVectorWord(group, 63, first: 32, step: 79)
            markVectorWord(group, 64, first: 62, step: 79)
            markVectorWord(group, 65, first: 13, step: 79)
            markVectorWord(group, 66, first: 43, step: 79)
            markVectorWord(group, 67, first: 73, step: 79)
            markVectorWord(group, 68, first: 24, step: 79)
            markVectorWord(group, 69, first: 54, step: 79)
            markVectorWord(group, 70, first: 5, step: 79)
            markVectorWord(group, 71, first: 35, step: 79)
            markVectorWord(group, 72, first: 65, step: 79)
            markVectorWord(group, 73, first: 16, step: 79)
            markVectorWord(group, 74, first: 46, step: 79)
            markVectorWord(group, 75, first: 76, step: 79)
            markVectorWord(group, 76, first: 27, step: 79)
            markVectorWord(group, 77, first: 57, step: 79)
            markVectorWord(group, 78, first: 8, step: 79)
            markVectorWord(group, 79, first: 38, step: 79)
            markVectorWord(group, 80, first: 68, step: 79)
            markVectorWord(group, 81, first: 19, step: 79)
            markVectorWord(group, 82, first: 49, step: 79)
            return 10624
        case 81:
            markVectorWord(group, 25, first: 79, step: 81)
            markVectorWord(group, 26, first: 32, step: 81)
            markVectorWord(group, 27, first: 66, step: 81)
            markVectorWord(group, 28, first: 19, step: 81)
            markVectorWord(group, 29, first: 53, step: 81)
            markVectorWord(group, 30, first: 6, step: 81)
            markVectorWord(group, 31, first: 40, step: 81)
            markVectorWord(group, 32, first: 74, step: 81)
            markVectorWord(group, 33, first: 27, step: 81)
            markVectorWord(group, 34, first: 61, step: 81)
            markVectorWord(group, 35, first: 14, step: 81)
            markVectorWord(group, 36, first: 48, step: 81)
            markVectorWord(group, 37, first: 1, step: 81)
            markVectorWord(group, 38, first: 35, step: 81)
            markVectorWord(group, 39, first: 69, step: 81)
            markVectorWord(group, 40, first: 22, step: 81)
            markVectorWord(group, 41, first: 56, step: 81)
            markVectorWord(group, 42, first: 9, step: 81)
            markVectorWord(group, 43, first: 43, step: 81)
            markVectorWord(group, 44, first: 77, step: 81)
            markVectorWord(group, 45, first: 30, step: 81)
            markVectorWord(group, 46, first: 64, step: 81)
            markVectorWord(group, 47, first: 17, step: 81)
            markVectorWord(group, 48, first: 51, step: 81)
            markVectorWord(group, 49, first: 4, step: 81)
            markVectorWord(group, 50, first: 38, step: 81)
            markVectorWord(group, 51, first: 72, step: 81)
            markVectorWord(group, 52, first: 25, step: 81)
            markVectorWord(group, 53, first: 59, step: 81)
            markVectorWord(group, 54, first: 12, step: 81)
            markVectorWord(group, 55, first: 46, step: 81)
            markVectorWord(group, 56, first: 80, step: 81)
            markVectorWord(group, 57, first: 33, step: 81)
            markVectorWord(group, 58, first: 67, step: 81)
            markVectorWord(group, 59, first: 20, step: 81)
            markVectorWord(group, 60, first: 54, step: 81)
            markVectorWord(group, 61, first: 7, step: 81)
            markVectorWord(group, 62, first: 41, step: 81)
            markVectorWord(group, 63, first: 75, step: 81)
            markVectorWord(group, 64, first: 28, step: 81)
            markVectorWord(group, 65, first: 62, step: 81)
            markVectorWord(group, 66, first: 15, step: 81)
            markVectorWord(group, 67, first: 49, step: 81)
            markVectorWord(group, 68, first: 2, step: 81)
            markVectorWord(group, 69, first: 36, step: 81)
            markVectorWord(group, 70, first: 70, step: 81)
            markVectorWord(group, 71, first: 23, step: 81)
            markVectorWord(group, 72, first: 57, step: 81)
            markVectorWord(group, 73, first: 10, step: 81)
            markVectorWord(group, 74, first: 44, step: 81)
            markVectorWord(group, 75, first: 78, step: 81)
            markVectorWord(group, 76, first: 31, step: 81)
            markVectorWord(group, 77, first: 65, step: 81)
            markVectorWord(group, 78, first: 18, step: 81)
            markVectorWord(group, 79, first: 52, step: 81)
            markVectorWord(group, 80, first: 5, step: 81)
            markVectorWord(group, 81, first: 39, step: 81)
            markVectorWord(group, 82, first: 73, step: 81)
            markVectorWord(group, 83, first: 26, step: 81)
            markVectorWord(group, 84, first: 60, step: 81)
            markVectorWord(group, 85, first: 13, step: 81)
            markVectorWord(group, 86, first: 47, step: 81)
            return 11136
        case 83:
            markVectorWord(group, 26, first: 115, step: 83)
            markVectorWord(group, 27, first: 70, step: 83)
            markVectorWord(group, 28, first: 25, step: 83)
            markVectorWord(group, 29, first: 63, step: 83)
            markVectorWord(group, 30, first: 18, step: 83)
            markVectorWord(group, 31, first: 56, step: 83)
            markVectorWord(group, 32, first: 11, step: 83)
            markVectorWord(group, 33, first: 49, step: 83)
            markVectorWord(group, 34, first: 4, step: 83)
            markVectorWord(group, 35, first: 42, step: 83)
            markVectorWord(group, 36, first: 80, step: 83)
            markVectorWord(group, 37, first: 35, step: 83)
            markVectorWord(group, 38, first: 73, step: 83)
            markVectorWord(group, 39, first: 28, step: 83)
            markVectorWord(group, 40, first: 66, step: 83)
            markVectorWord(group, 41, first: 21, step: 83)
            markVectorWord(group, 42, first: 59, step: 83)
            markVectorWord(group, 43, first: 14, step: 83)
            markVectorWord(group, 44, first: 52, step: 83)
            markVectorWord(group, 45, first: 7, step: 83)
            markVectorWord(group, 46, first: 45, step: 83)
            return 6016
        case 85:
            markVectorWord(group, 28, first: 27, step: 85)
            markVectorWord(group, 29, first: 69, step: 85)
            markVectorWord(group, 30, first: 26, step: 85)
            markVectorWord(group, 31, first: 68, step: 85)
            markVectorWord(group, 32, first: 25, step: 85)
            markVectorWord(group, 33, first: 67, step: 85)
            markVectorWord(group, 34, first: 24, step: 85)
            markVectorWord(group, 35, first: 66, step: 85)
            markVectorWord(group, 36, first: 23, step: 85)
            markVectorWord(group, 37, first: 65, step: 85)
            markVectorWord(group, 38, first: 22, step: 85)
            markVectorWord(group, 39, first: 64, step: 85)
            markVectorWord(group, 40, first: 21, step: 85)
            markVectorWord(group, 41, first: 63, step: 85)
            markVectorWord(group, 42, first: 20, step: 85)
            markVectorWord(group, 43, first: 62, step: 85)
            markVectorWord(group, 44, first: 19, step: 85)
            markVectorWord(group, 45, first: 61, step: 85)
            markVectorWord(group, 46, first: 18, step: 85)
            markVectorWord(group, 47, first: 60, step: 85)
            markVectorWord(group, 48, first: 17, step: 85)
            markVectorWord(group, 49, first: 59, step: 85)
            markVectorWord(group, 50, first: 16, step: 85)
            markVectorWord(group, 51, first: 58, step: 85)
            markVectorWord(group, 52, first: 15, step: 85)
            markVectorWord(group, 53, first: 57, step: 85)
            markVectorWord(group, 54, first: 14, step: 85)
            markVectorWord(group, 55, first: 56, step: 85)
            markVectorWord(group, 56, first: 13, step: 85)
            markVectorWord(group, 57, first: 55, step: 85)
            markVectorWord(group, 58, first: 12, step: 85)
            markVectorWord(group, 59, first: 54, step: 85)
            markVectorWord(group, 60, first: 11, step: 85)
            markVectorWord(group, 61, first: 53, step: 85)
            markVectorWord(group, 62, first: 10, step: 85)
            markVectorWord(group, 63, first: 52, step: 85)
            markVectorWord(group, 64, first: 9, step: 85)
            markVectorWord(group, 65, first: 51, step: 85)
            markVectorWord(group, 66, first: 8, step: 85)
            markVectorWord(group, 67, first: 50, step: 85)
            markVectorWord(group, 68, first: 7, step: 85)
            markVectorWord(group, 69, first: 49, step: 85)
            markVectorWord(group, 70, first: 6, step: 85)
            markVectorWord(group, 71, first: 48, step: 85)
            markVectorWord(group, 72, first: 5, step: 85)
            markVectorWord(group, 73, first: 47, step: 85)
            markVectorWord(group, 74, first: 4, step: 85)
            markVectorWord(group, 75, first: 46, step: 85)
            markVectorWord(group, 76, first: 3, step: 85)
            markVectorWord(group, 77, first: 45, step: 85)
            markVectorWord(group, 78, first: 2, step: 85)
            markVectorWord(group, 79, first: 44, step: 85)
            markVectorWord(group, 80, first: 1, step: 85)
            markVectorWord(group, 81, first: 43, step: 85)
            return 10496
        case 87:
            markVectorWord(group, 29, first: 71, step: 87)
            markVectorWord(group, 30, first: 30, step: 87)
            markVectorWord(group, 31, first: 76, step: 87)
            markVectorWord(group, 32, first: 35, step: 87)
            markVectorWord(group, 33, first: 81, step: 87)
            markVectorWord(group, 34, first: 40, step: 87)
            markVectorWord(group, 35, first: 86, step: 87)
            markVectorWord(group, 36, first: 45, step: 87)
            markVectorWord(group, 37, first: 4, step: 87)
            markVectorWord(group, 38, first: 50, step: 87)
            markVectorWord(group, 39, first: 9, step: 87)
            markVectorWord(group, 40, first: 55, step: 87)
            markVectorWord(group, 41, first: 14, step: 87)
            markVectorWord(group, 42, first: 60, step: 87)
            markVectorWord(group, 43, first: 19, step: 87)
            markVectorWord(group, 44, first: 65, step: 87)
            markVectorWord(group, 45, first: 24, step: 87)
            markVectorWord(group, 46, first: 70, step: 87)
            markVectorWord(group, 47, first: 29, step: 87)
            markVectorWord(group, 48, first: 75, step: 87)
            markVectorWord(group, 49, first: 34, step: 87)
            markVectorWord(group, 50, first: 80, step: 87)
            markVectorWord(group, 51, first: 39, step: 87)
            markVectorWord(group, 52, first: 85, step: 87)
            markVectorWord(group, 53, first: 44, step: 87)
            markVectorWord(group, 54, first: 3, step: 87)
            markVectorWord(group, 55, first: 49, step: 87)
            markVectorWord(group, 56, first: 8, step: 87)
            markVectorWord(group, 57, first: 54, step: 87)
            markVectorWord(group, 58, first: 13, step: 87)
            markVectorWord(group, 59, first: 59, step: 87)
            markVectorWord(group, 60, first: 18, step: 87)
            markVectorWord(group, 61, first: 64, step: 87)
            markVectorWord(group, 62, first: 23, step: 87)
            markVectorWord(group, 63, first: 69, step: 87)
            markVectorWord(group, 64, first: 28, step: 87)
            markVectorWord(group, 65, first: 74, step: 87)
            markVectorWord(group, 66, first: 33, step: 87)
            markVectorWord(group, 67, first: 79, step: 87)
            markVectorWord(group, 68, first: 38, step: 87)
            markVectorWord(group, 69, first: 84, step: 87)
            markVectorWord(group, 70, first: 43, step: 87)
            markVectorWord(group, 71, first: 2, step: 87)
            markVectorWord(group, 72, first: 48, step: 87)
            markVectorWord(group, 73, first: 7, step: 87)
            markVectorWord(group, 74, first: 53, step: 87)
            markVectorWord(group, 75, first: 12, step: 87)
            markVectorWord(group, 76, first: 58, step: 87)
            markVectorWord(group, 77, first: 17, step: 87)
            markVectorWord(group, 78, first: 63, step: 87)
            markVectorWord(group, 79, first: 22, step: 87)
            markVectorWord(group, 80, first: 68, step: 87)
            markVectorWord(group, 81, first: 27, step: 87)
            markVectorWord(group, 82, first: 73, step: 87)
            markVectorWord(group, 83, first: 32, step: 87)
            markVectorWord(group, 84, first: 78, step: 87)
            markVectorWord(group, 85, first: 37, step: 87)
            markVectorWord(group, 86, first: 83, step: 87)
            markVectorWord(group, 87, first: 42, step: 87)
            markVectorWord(group, 88, first: 1, step: 87)
            markVectorWord(group, 89, first: 47, step: 87)
            markVectorWord(group, 90, first: 6, step: 87)
            markVectorWord(group, 91, first: 52, step: 87)
            markVectorWord(group, 92, first: 11, step: 87)
            markVectorWord(group, 93, first: 57, step: 87)
            markVectorWord(group, 94, first: 16, step: 87)
            markVectorWord(group, 95, first: 62, step: 87)
            markVectorWord(group, 96, first: 21, step: 87)
            markVectorWord(group, 97, first: 67, step: 87)
            markVectorWord(group, 98, first: 26, step: 87)
            markVectorWord(group, 99, first: 72, step: 87)
            markVectorWord(group, 100, first: 31, step: 87)
            markVectorWord(group, 101, first: 77, step: 87)
            markVectorWord(group, 102, first: 36, step: 87)
            markVectorWord(group, 103, first: 82, step: 87)
            markVectorWord(group, 104, first: 41, step: 87)
            return 13440
        case 89:
            markVectorWord(group, 30, first: 119, step: 89)
            markVectorWord(group, 31, first: 80, step: 89)
            markVectorWord(group, 32, first: 41, step: 89)
            markVectorWord(group, 33, first: 2, step: 89)
            markVectorWord(group, 34, first: 52, step: 89)
            markVectorWord(group, 35, first: 13, step: 89)
            markVectorWord(group, 36, first: 63, step: 89)
            markVectorWord(group, 37, first: 24, step: 89)
            markVectorWord(group, 38, first: 74, step: 89)
            markVectorWord(group, 39, first: 35, step: 89)
            markVectorWord(group, 40, first: 85, step: 89)
            markVectorWord(group, 41, first: 46, step: 89)
            markVectorWord(group, 42, first: 7, step: 89)
            markVectorWord(group, 43, first: 57, step: 89)
            markVectorWord(group, 44, first: 18, step: 89)
            markVectorWord(group, 45, first: 68, step: 89)
            markVectorWord(group, 46, first: 29, step: 89)
            markVectorWord(group, 47, first: 79, step: 89)
            markVectorWord(group, 48, first: 40, step: 89)
            markVectorWord(group, 49, first: 1, step: 89)
            markVectorWord(group, 50, first: 51, step: 89)
            markVectorWord(group, 51, first: 12, step: 89)
            markVectorWord(group, 52, first: 62, step: 89)
            markVectorWord(group, 53, first: 23, step: 89)
            markVectorWord(group, 54, first: 73, step: 89)
            markVectorWord(group, 55, first: 34, step: 89)
            markVectorWord(group, 56, first: 84, step: 89)
            markVectorWord(group, 57, first: 45, step: 89)
            markVectorWord(group, 58, first: 6, step: 89)
            markVectorWord(group, 59, first: 56, step: 89)
            markVectorWord(group, 60, first: 17, step: 89)
            markVectorWord(group, 61, first: 67, step: 89)
            markVectorWord(group, 62, first: 28, step: 89)
            markVectorWord(group, 63, first: 78, step: 89)
            markVectorWord(group, 64, first: 39, step: 89)
            return 8320
        case 91:
            markVectorWord(group, 32, first: 43, step: 91)
            markVectorWord(group, 33, first: 6, step: 91)
            markVectorWord(group, 34, first: 60, step: 91)
            markVectorWord(group, 35, first: 23, step: 91)
            markVectorWord(group, 36, first: 77, step: 91)
            markVectorWord(group, 37, first: 40, step: 91)
            markVectorWord(group, 38, first: 3, step: 91)
            markVectorWord(group, 39, first: 57, step: 91)
            markVectorWord(group, 40, first: 20, step: 91)
            markVectorWord(group, 41, first: 74, step: 91)
            markVectorWord(group, 42, first: 37, step: 91)
            return 5504
        case 93:
            markVectorWord(group, 33, first: 99, step: 93)
            markVectorWord(group, 34, first: 64, step: 93)
            markVectorWord(group, 35, first: 29, step: 93)
            markVectorWord(group, 36, first: 87, step: 93)
            markVectorWord(group, 37, first: 52, step: 93)
            markVectorWord(group, 38, first: 17, step: 93)
            markVectorWord(group, 39, first: 75, step: 93)
            markVectorWord(group, 40, first: 40, step: 93)
            markVectorWord(group, 41, first: 5, step: 93)
            markVectorWord(group, 42, first: 63, step: 93)
            markVectorWord(group, 43, first: 28, step: 93)
            markVectorWord(group, 44, first: 86, step: 93)
            markVectorWord(group, 45, first: 51, step: 93)
            markVectorWord(group, 46, first: 16, step: 93)
            markVectorWord(group, 47, first: 74, step: 93)
            markVectorWord(group, 48, first: 39, step: 93)
            markVectorWord(group, 49, first: 4, step: 93)
            markVectorWord(group, 50, first: 62, step: 93)
            markVectorWord(group, 51, first: 27, step: 93)
            markVectorWord(group, 52, first: 85, step: 93)
            markVectorWord(group, 53, first: 50, step: 93)
            markVectorWord(group, 54, first: 15, step: 93)
            markVectorWord(group, 55, first: 73, step: 93)
            markVectorWord(group, 56, first: 38, step: 93)
            markVectorWord(group, 57, first: 3, step: 93)
            markVectorWord(group, 58, first: 61, step: 93)
            markVectorWord(group, 59, first: 26, step: 93)
            markVectorWord(group, 60, first: 84, step: 93)
            markVectorWord(group, 61, first: 49, step: 93)
            markVectorWord(group, 62, first: 14, step: 93)
            markVectorWord(group, 63, first: 72, step: 93)
            markVectorWord(group, 64, first: 37, step: 93)
            markVectorWord(group, 65, first: 2, step: 93)
            markVectorWord(group, 66, first: 60, step: 93)
            markVectorWord(group, 67, first: 25, step: 93)
            markVectorWord(group, 68, first: 83, step: 93)
            markVectorWord(group, 69, first: 48, step: 93)
            markVectorWord(group, 70, first: 13, step: 93)
            markVectorWord(group, 71, first: 71, step: 93)
            markVectorWord(group, 72, first: 36, step: 93)
            markVectorWord(group, 73, first: 1, step: 93)
            markVectorWord(group, 74, first: 59, step: 93)
            markVectorWord(group, 75, first: 24, step: 93)
            markVectorWord(group, 76, first: 82, step: 93)
            markVectorWord(group, 77, first: 47, step: 93)
            markVectorWord(group, 78, first: 12, step: 93)
            markVectorWord(group, 79, first: 70, step: 93)
            markVectorWord(group, 80, first: 35, step: 93)
            return 10368
        case 95:
            markVectorWord(group, 35, first: 31, step: 95)
            markVectorWord(group, 36, first: 93, step: 95)
            markVectorWord(group, 37, first: 60, step: 95)
            markVectorWord(group, 38, first: 27, step: 95)
            markVectorWord(group, 39, first: 89, step: 95)
            markVectorWord(group, 40, first: 56, step: 95)
            markVectorWord(group, 41, first: 23, step: 95)
            markVectorWord(group, 42, first: 85, step: 95)
            markVectorWord(group, 43, first: 52, step: 95)
            markVectorWord(group, 44, first: 19, step: 95)
            markVectorWord(group, 45, first: 81, step: 95)
            markVectorWord(group, 46, first: 48, step: 95)
            markVectorWord(group, 47, first: 15, step: 95)
            markVectorWord(group, 48, first: 77, step: 95)
            markVectorWord(group, 49, first: 44, step: 95)
            markVectorWord(group, 50, first: 11, step: 95)
            markVectorWord(group, 51, first: 73, step: 95)
            markVectorWord(group, 52, first: 40, step: 95)
            markVectorWord(group, 53, first: 7, step: 95)
            markVectorWord(group, 54, first: 69, step: 95)
            markVectorWord(group, 55, first: 36, step: 95)
            markVectorWord(group, 56, first: 3, step: 95)
            markVectorWord(group, 57, first: 65, step: 95)
            markVectorWord(group, 58, first: 32, step: 95)
            markVectorWord(group, 59, first: 94, step: 95)
            markVectorWord(group, 60, first: 61, step: 95)
            markVectorWord(group, 61, first: 28, step: 95)
            markVectorWord(group, 62, first: 90, step: 95)
            markVectorWord(group, 63, first: 57, step: 95)
            markVectorWord(group, 64, first: 24, step: 95)
            markVectorWord(group, 65, first: 86, step: 95)
            markVectorWord(group, 66, first: 53, step: 95)
            markVectorWord(group, 67, first: 20, step: 95)
            markVectorWord(group, 68, first: 82, step: 95)
            markVectorWord(group, 69, first: 49, step: 95)
            markVectorWord(group, 70, first: 16, step: 95)
            markVectorWord(group, 71, first: 78, step: 95)
            markVectorWord(group, 72, first: 45, step: 95)
            markVectorWord(group, 73, first: 12, step: 95)
            markVectorWord(group, 74, first: 74, step: 95)
            markVectorWord(group, 75, first: 41, step: 95)
            markVectorWord(group, 76, first: 8, step: 95)
            markVectorWord(group, 77, first: 70, step: 95)
            markVectorWord(group, 78, first: 37, step: 95)
            markVectorWord(group, 79, first: 4, step: 95)
            markVectorWord(group, 80, first: 66, step: 95)
            markVectorWord(group, 81, first: 33, step: 95)
            return 10496
        case 97:
            markVectorWord(group, 36, first: 95, step: 97)
            markVectorWord(group, 37, first: 64, step: 97)
            markVectorWord(group, 38, first: 33, step: 97)
            markVectorWord(group, 39, first: 2, step: 97)
            markVectorWord(group, 40, first: 68, step: 97)
            markVectorWord(group, 41, first: 37, step: 97)
            markVectorWord(group, 42, first: 6, step: 97)
            markVectorWord(group, 43, first: 72, step: 97)
            markVectorWord(group, 44, first: 41, step: 97)
            markVectorWord(group, 45, first: 10, step: 97)
            markVectorWord(group, 46, first: 76, step: 97)
            markVectorWord(group, 47, first: 45, step: 97)
            markVectorWord(group, 48, first: 14, step: 97)
            markVectorWord(group, 49, first: 80, step: 97)
            markVectorWord(group, 50, first: 49, step: 97)
            markVectorWord(group, 51, first: 18, step: 97)
            markVectorWord(group, 52, first: 84, step: 97)
            markVectorWord(group, 53, first: 53, step: 97)
            markVectorWord(group, 54, first: 22, step: 97)
            markVectorWord(group, 55, first: 88, step: 97)
            markVectorWord(group, 56, first: 57, step: 97)
            markVectorWord(group, 57, first: 26, step: 97)
            markVectorWord(group, 58, first: 92, step: 97)
            markVectorWord(group, 59, first: 61, step: 97)
            markVectorWord(group, 60, first: 30, step: 97)
            markVectorWord(group, 61, first: 96, step: 97)
            markVectorWord(group, 62, first: 65, step: 97)
            markVectorWord(group, 63, first: 34, step: 97)
            markVectorWord(group, 64, first: 3, step: 97)
            markVectorWord(group, 65, first: 69, step: 97)
            markVectorWord(group, 66, first: 38, step: 97)
            markVectorWord(group, 67, first: 7, step: 97)
            markVectorWord(group, 68, first: 73, step: 97)
            markVectorWord(group, 69, first: 42, step: 97)
            markVectorWord(group, 70, first: 11, step: 97)
            markVectorWord(group, 71, first: 77, step: 97)
            markVectorWord(group, 72, first: 46, step: 97)
            markVectorWord(group, 73, first: 15, step: 97)
            markVectorWord(group, 74, first: 81, step: 97)
            markVectorWord(group, 75, first: 50, step: 97)
            markVectorWord(group, 76, first: 19, step: 97)
            markVectorWord(group, 77, first: 85, step: 97)
            markVectorWord(group, 78, first: 54, step: 97)
            markVectorWord(group, 79, first: 23, step: 97)
            markVectorWord(group, 80, first: 89, step: 97)
            markVectorWord(group, 81, first: 58, step: 97)
            markVectorWord(group, 82, first: 27, step: 97)
            markVectorWord(group, 83, first: 93, step: 97)
            markVectorWord(group, 84, first: 62, step: 97)
            markVectorWord(group, 85, first: 31, step: 97)
            return 11008
        case 99:
            markVectorWord(group, 38, first: 35, step: 99)
            markVectorWord(group, 39, first: 6, step: 99)
            markVectorWord(group, 40, first: 76, step: 99)
            markVectorWord(group, 41, first: 47, step: 99)
            markVectorWord(group, 42, first: 18, step: 99)
            markVectorWord(group, 43, first: 88, step: 99)
            markVectorWord(group, 44, first: 59, step: 99)
            markVectorWord(group, 45, first: 30, step: 99)
            markVectorWord(group, 46, first: 1, step: 99)
            markVectorWord(group, 47, first: 71, step: 99)
            markVectorWord(group, 48, first: 42, step: 99)
            markVectorWord(group, 49, first: 13, step: 99)
            markVectorWord(group, 50, first: 83, step: 99)
            markVectorWord(group, 51, first: 54, step: 99)
            markVectorWord(group, 52, first: 25, step: 99)
            markVectorWord(group, 53, first: 95, step: 99)
            markVectorWord(group, 54, first: 66, step: 99)
            markVectorWord(group, 55, first: 37, step: 99)
            markVectorWord(group, 56, first: 8, step: 99)
            markVectorWord(group, 57, first: 78, step: 99)
            markVectorWord(group, 58, first: 49, step: 99)
            markVectorWord(group, 59, first: 20, step: 99)
            markVectorWord(group, 60, first: 90, step: 99)
            markVectorWord(group, 61, first: 61, step: 99)
            markVectorWord(group, 62, first: 32, step: 99)
            markVectorWord(group, 63, first: 3, step: 99)
            markVectorWord(group, 64, first: 73, step: 99)
            markVectorWord(group, 65, first: 44, step: 99)
            markVectorWord(group, 66, first: 15, step: 99)
            markVectorWord(group, 67, first: 85, step: 99)
            markVectorWord(group, 68, first: 56, step: 99)
            markVectorWord(group, 69, first: 27, step: 99)
            markVectorWord(group, 70, first: 97, step: 99)
            markVectorWord(group, 71, first: 68, step: 99)
            markVectorWord(group, 72, first: 39, step: 99)
            markVectorWord(group, 73, first: 10, step: 99)
            markVectorWord(group, 74, first: 80, step: 99)
            markVectorWord(group, 75, first: 51, step: 99)
            markVectorWord(group, 76, first: 22, step: 99)
            markVectorWord(group, 77, first: 92, step: 99)
            markVectorWord(group, 78, first: 63, step: 99)
            markVectorWord(group, 79, first: 34, step: 99)
            markVectorWord(group, 80, first: 5, step: 99)
            markVectorWord(group, 81, first: 75, step: 99)
            markVectorWord(group, 82, first: 46, step: 99)
            markVectorWord(group, 83, first: 17, step: 99)
            markVectorWord(group, 84, first: 87, step: 99)
            markVectorWord(group, 85, first: 58, step: 99)
            markVectorWord(group, 86, first: 29, step: 99)
            return 11136
        case 101:
            markVectorWord(group, 39, first: 107, step: 101)
            markVectorWord(group, 40, first: 80, step: 101)
            markVectorWord(group, 41, first: 53, step: 101)
            markVectorWord(group, 42, first: 26, step: 101)
            markVectorWord(group, 43, first: 100, step: 101)
            markVectorWord(group, 44, first: 73, step: 101)
            markVectorWord(group, 45, first: 46, step: 101)
            markVectorWord(group, 46, first: 19, step: 101)
            markVectorWord(group, 47, first: 93, step: 101)
            markVectorWord(group, 48, first: 66, step: 101)
            markVectorWord(group, 49, first: 39, step: 101)
            markVectorWord(group, 50, first: 12, step: 101)
            markVectorWord(group, 51, first: 86, step: 101)
            markVectorWord(group, 52, first: 59, step: 101)
            markVectorWord(group, 53, first: 32, step: 101)
            markVectorWord(group, 54, first: 5, step: 101)
            markVectorWord(group, 55, first: 79, step: 101)
            markVectorWord(group, 56, first: 52, step: 101)
            markVectorWord(group, 57, first: 25, step: 101)
            markVectorWord(group, 58, first: 99, step: 101)
            markVectorWord(group, 59, first: 72, step: 101)
            markVectorWord(group, 60, first: 45, step: 101)
            markVectorWord(group, 61, first: 18, step: 101)
            markVectorWord(group, 62, first: 92, step: 101)
            markVectorWord(group, 63, first: 65, step: 101)
            markVectorWord(group, 64, first: 38, step: 101)
            markVectorWord(group, 65, first: 11, step: 101)
            markVectorWord(group, 66, first: 85, step: 101)
            markVectorWord(group, 67, first: 58, step: 101)
            markVectorWord(group, 68, first: 31, step: 101)
            markVectorWord(group, 69, first: 4, step: 101)
            markVectorWord(group, 70, first: 78, step: 101)
            markVectorWord(group, 71, first: 51, step: 101)
            markVectorWord(group, 72, first: 24, step: 101)
            markVectorWord(group, 73, first: 98, step: 101)
            markVectorWord(group, 74, first: 71, step: 101)
            markVectorWord(group, 75, first: 44, step: 101)
            markVectorWord(group, 76, first: 17, step: 101)
            markVectorWord(group, 77, first: 91, step: 101)
            markVectorWord(group, 78, first: 64, step: 101)
            markVectorWord(group, 79, first: 37, step: 101)
            markVectorWord(group, 80, first: 10, step: 101)
            markVectorWord(group, 81, first: 84, step: 101)
            markVectorWord(group, 82, first: 57, step: 101)
            markVectorWord(group, 83, first: 30, step: 101)
            markVectorWord(group, 84, first: 3, step: 101)
            markVectorWord(group, 85, first: 77, step: 101)
            markVectorWord(group, 86, first: 50, step: 101)
            markVectorWord(group, 87, first: 23, step: 101)
            markVectorWord(group, 88, first: 97, step: 101)
            markVectorWord(group, 89, first: 70, step: 101)
            markVectorWord(group, 90, first: 43, step: 101)
            markVectorWord(group, 91, first: 16, step: 101)
            markVectorWord(group, 92, first: 90, step: 101)
            markVectorWord(group, 93, first: 63, step: 101)
            markVectorWord(group, 94, first: 36, step: 101)
            markVectorWord(group, 95, first: 9, step: 101)
            markVectorWord(group, 96, first: 83, step: 101)
            markVectorWord(group, 97, first: 56, step: 101)
            markVectorWord(group, 98, first: 29, step: 101)
            markVectorWord(group, 99, first: 2, step: 101)
            markVectorWord(group, 100, first: 76, step: 101)
            markVectorWord(group, 101, first: 49, step: 101)
            markVectorWord(group, 102, first: 22, step: 101)
            markVectorWord(group, 103, first: 96, step: 101)
            markVectorWord(group, 104, first: 69, step: 101)
            markVectorWord(group, 105, first: 42, step: 101)
            markVectorWord(group, 106, first: 15, step: 101)
            markVectorWord(group, 107, first: 89, step: 101)
            markVectorWord(group, 108, first: 62, step: 101)
            markVectorWord(group, 109, first: 35, step: 101)
            markVectorWord(group, 110, first: 8, step: 101)
            markVectorWord(group, 111, first: 82, step: 101)
            markVectorWord(group, 112, first: 55, step: 101)
            markVectorWord(group, 113, first: 28, step: 101)
            markVectorWord(group, 114, first: 1, step: 101)
            markVectorWord(group, 115, first: 75, step: 101)
            markVectorWord(group, 116, first: 48, step: 101)
            markVectorWord(group, 117, first: 21, step: 101)
            markVectorWord(group, 118, first: 95, step: 101)
            markVectorWord(group, 119, first: 68, step: 101)
            markVectorWord(group, 120, first: 41, step: 101)
            markVectorWord(group, 121, first: 14, step: 101)
            markVectorWord(group, 122, first: 88, step: 101)
            markVectorWord(group, 123, first: 61, step: 101)
            markVectorWord(group, 124, first: 34, step: 101)
            markVectorWord(group, 125, first: 7, step: 101)
            markVectorWord(group, 126, first: 81, step: 101)
            markVectorWord(group, 127, first: 54, step: 101)
            markVectorWord(group, 128, first: 27, step: 101)
            return 16512
        case 103:
            markVectorWord(group, 41, first: 55, step: 103)
            markVectorWord(group, 42, first: 30, step: 103)
            markVectorWord(group, 43, first: 5, step: 103)
            markVectorWord(group, 44, first: 83, step: 103)
            markVectorWord(group, 45, first: 58, step: 103)
            markVectorWord(group, 46, first: 33, step: 103)
            markVectorWord(group, 47, first: 8, step: 103)
            markVectorWord(group, 48, first: 86, step: 103)
            markVectorWord(group, 49, first: 61, step: 103)
            markVectorWord(group, 50, first: 36, step: 103)
            markVectorWord(group, 51, first: 11, step: 103)
            markVectorWord(group, 52, first: 89, step: 103)
            markVectorWord(group, 53, first: 64, step: 103)
            markVectorWord(group, 54, first: 39, step: 103)
            markVectorWord(group, 55, first: 14, step: 103)
            markVectorWord(group, 56, first: 92, step: 103)
            markVectorWord(group, 57, first: 67, step: 103)
            markVectorWord(group, 58, first: 42, step: 103)
            markVectorWord(group, 59, first: 17, step: 103)
            markVectorWord(group, 60, first: 95, step: 103)
            markVectorWord(group, 61, first: 70, step: 103)
            markVectorWord(group, 62, first: 45, step: 103)
            markVectorWord(group, 63, first: 20, step: 103)
            markVectorWord(group, 64, first: 98, step: 103)
            markVectorWord(group, 65, first: 73, step: 103)
            markVectorWord(group, 66, first: 48, step: 103)
            markVectorWord(group, 67, first: 23, step: 103)
            markVectorWord(group, 68, first: 101, step: 103)
            markVectorWord(group, 69, first: 76, step: 103)
            markVectorWord(group, 70, first: 51, step: 103)
            markVectorWord(group, 71, first: 26, step: 103)
            markVectorWord(group, 72, first: 1, step: 103)
            markVectorWord(group, 73, first: 79, step: 103)
            markVectorWord(group, 74, first: 54, step: 103)
            markVectorWord(group, 75, first: 29, step: 103)
            markVectorWord(group, 76, first: 4, step: 103)
            markVectorWord(group, 77, first: 82, step: 103)
            markVectorWord(group, 78, first: 57, step: 103)
            markVectorWord(group, 79, first: 32, step: 103)
            markVectorWord(group, 80, first: 7, step: 103)
            markVectorWord(group, 81, first: 85, step: 103)
            markVectorWord(group, 82, first: 60, step: 103)
            markVectorWord(group, 83, first: 35, step: 103)
            markVectorWord(group, 84, first: 10, step: 103)
            markVectorWord(group, 85, first: 88, step: 103)
            markVectorWord(group, 86, first: 63, step: 103)
            markVectorWord(group, 87, first: 38, step: 103)
            markVectorWord(group, 88, first: 13, step: 103)
            markVectorWord(group, 89, first: 91, step: 103)
            markVectorWord(group, 90, first: 66, step: 103)
            markVectorWord(group, 91, first: 41, step: 103)
            markVectorWord(group, 92, first: 16, step: 103)
            markVectorWord(group, 93, first: 94, step: 103)
            markVectorWord(group, 94, first: 69, step: 103)
            markVectorWord(group, 95, first: 44, step: 103)
            markVectorWord(group, 96, first: 19, step: 103)
            markVectorWord(group, 97, first: 97, step: 103)
            markVectorWord(group, 98, first: 72, step: 103)
            markVectorWord(group, 99, first: 47, step: 103)
            markVectorWord(group, 100, first: 22, step: 103)
            markVectorWord(group, 101, first: 100, step: 103)
            markVectorWord(group, 102, first: 75, step: 103)
            markVectorWord(group, 103, first: 50, step: 103)
            markVectorWord(group, 104, first: 25, step: 103)
            return 13440
        case 105:
            markVectorWord(group, 43, first: 7, step: 105)
            markVectorWord(group, 44, first: 89, step: 105)
            markVectorWord(group, 45, first: 66, step: 105)
            markVectorWord(group, 46, first: 43, step: 105)
            markVectorWord(group, 47, first: 20, step: 105)
            markVectorWord(group, 48, first: 102, step: 105)
            markVectorWord(group, 49, first: 79, step: 105)
            markVectorWord(group, 50, first: 56, step: 105)
            markVectorWord(group, 51, first: 33, step: 105)
            markVectorWord(group, 52, first: 10, step: 105)
            markVectorWord(group, 53, first: 92, step: 105)
            markVectorWord(group, 54, first: 69, step: 105)
            markVectorWord(group, 55, first: 46, step: 105)
            markVectorWord(group, 56, first: 23, step: 105)
            return 7296
        case 107:
            markVectorWord(group, 44, first: 91, step: 107)
            markVectorWord(group, 45, first: 70, step: 107)
            markVectorWord(group, 46, first: 49, step: 107)
            markVectorWord(group, 47, first: 28, step: 107)
            markVectorWord(group, 48, first: 7, step: 107)
            markVectorWord(group, 49, first: 93, step: 107)
            markVectorWord(group, 50, first: 72, step: 107)
            markVectorWord(group, 51, first: 51, step: 107)
            markVectorWord(group, 52, first: 30, step: 107)
            markVectorWord(group, 53, first: 9, step: 107)
            markVectorWord(group, 54, first: 95, step: 107)
            markVectorWord(group, 55, first: 74, step: 107)
            markVectorWord(group, 56, first: 53, step: 107)
            markVectorWord(group, 57, first: 32, step: 107)
            markVectorWord(group, 58, first: 11, step: 107)
            markVectorWord(group, 59, first: 97, step: 107)
            markVectorWord(group, 60, first: 76, step: 107)
            markVectorWord(group, 61, first: 55, step: 107)
            markVectorWord(group, 62, first: 34, step: 107)
            markVectorWord(group, 63, first: 13, step: 107)
            markVectorWord(group, 64, first: 99, step: 107)
            markVectorWord(group, 65, first: 78, step: 107)
            markVectorWord(group, 66, first: 57, step: 107)
            markVectorWord(group, 67, first: 36, step: 107)
            markVectorWord(group, 68, first: 15, step: 107)
            markVectorWord(group, 69, first: 101, step: 107)
            markVectorWord(group, 70, first: 80, step: 107)
            markVectorWord(group, 71, first: 59, step: 107)
            markVectorWord(group, 72, first: 38, step: 107)
            markVectorWord(group, 73, first: 17, step: 107)
            markVectorWord(group, 74, first: 103, step: 107)
            markVectorWord(group, 75, first: 82, step: 107)
            markVectorWord(group, 76, first: 61, step: 107)
            markVectorWord(group, 77, first: 40, step: 107)
            markVectorWord(group, 78, first: 19, step: 107)
            markVectorWord(group, 79, first: 105, step: 107)
            markVectorWord(group, 80, first: 84, step: 107)
            markVectorWord(group, 81, first: 63, step: 107)
            markVectorWord(group, 82, first: 42, step: 107)
            markVectorWord(group, 83, first: 21, step: 107)
            return 10752
        case 109:
            markVectorWord(group, 46, first: 51, step: 109)
            markVectorWord(group, 47, first: 32, step: 109)
            markVectorWord(group, 48, first: 13, step: 109)
            markVectorWord(group, 49, first: 103, step: 109)
            markVectorWord(group, 50, first: 84, step: 109)
            markVectorWord(group, 51, first: 65, step: 109)
            markVectorWord(group, 52, first: 46, step: 109)
            markVectorWord(group, 53, first: 27, step: 109)
            markVectorWord(group, 54, first: 8, step: 109)
            markVectorWord(group, 55, first: 98, step: 109)
            markVectorWord(group, 56, first: 79, step: 109)
            markVectorWord(group, 57, first: 60, step: 109)
            markVectorWord(group, 58, first: 41, step: 109)
            markVectorWord(group, 59, first: 22, step: 109)
            markVectorWord(group, 60, first: 3, step: 109)
            markVectorWord(group, 61, first: 93, step: 109)
            markVectorWord(group, 62, first: 74, step: 109)
            markVectorWord(group, 63, first: 55, step: 109)
            markVectorWord(group, 64, first: 36, step: 109)
            markVectorWord(group, 65, first: 17, step: 109)
            markVectorWord(group, 66, first: 107, step: 109)
            markVectorWord(group, 67, first: 88, step: 109)
            markVectorWord(group, 68, first: 69, step: 109)
            markVectorWord(group, 69, first: 50, step: 109)
            markVectorWord(group, 70, first: 31, step: 109)
            markVectorWord(group, 71, first: 12, step: 109)
            markVectorWord(group, 72, first: 102, step: 109)
            markVectorWord(group, 73, first: 83, step: 109)
            markVectorWord(group, 74, first: 64, step: 109)
            markVectorWord(group, 75, first: 45, step: 109)
            markVectorWord(group, 76, first: 26, step: 109)
            markVectorWord(group, 77, first: 7, step: 109)
            markVectorWord(group, 78, first: 97, step: 109)
            markVectorWord(group, 79, first: 78, step: 109)
            markVectorWord(group, 80, first: 59, step: 109)
            markVectorWord(group, 81, first: 40, step: 109)
            markVectorWord(group, 82, first: 21, step: 109)
            markVectorWord(group, 83, first: 2, step: 109)
            markVectorWord(group, 84, first: 92, step: 109)
            markVectorWord(group, 85, first: 73, step: 109)
            markVectorWord(group, 86, first: 54, step: 109)
            markVectorWord(group, 87, first: 35, step: 109)
            markVectorWord(group, 88, first: 16, step: 109)
            markVectorWord(group, 89, first: 106, step: 109)
            markVectorWord(group, 90, first: 87, step: 109)
            markVectorWord(group, 91, first: 68, step: 109)
            markVectorWord(group, 92, first: 49, step: 109)
            markVectorWord(group, 93, first: 30, step: 109)
            markVectorWord(group, 94, first: 11, step: 109)
            markVectorWord(group, 95, first: 101, step: 109)
            markVectorWord(group, 96, first: 82, step: 109)
            markVectorWord(group, 97, first: 63, step: 109)
            markVectorWord(group, 98, first: 44, step: 109)
            markVectorWord(group, 99, first: 25, step: 109)
            markVectorWord(group, 100, first: 6, step: 109)
            markVectorWord(group, 101, first: 96, step: 109)
            markVectorWord(group, 102, first: 77, step: 109)
            markVectorWord(group, 103, first: 58, step: 109)
            markVectorWord(group, 104, first: 39, step: 109)
            markVectorWord(group, 105, first: 20, step: 109)
            markVectorWord(group, 106, first: 1, step: 109)
            markVectorWord(group, 107, first: 91, step: 109)
            markVectorWord(group, 108, first: 72, step: 109)
            markVectorWord(group, 109, first: 53, step: 109)
            markVectorWord(group, 110, first: 34, step: 109)
            markVectorWord(group, 111, first: 15, step: 109)
            markVectorWord(group, 112, first: 105, step: 109)
            markVectorWord(group, 113, first: 86, step: 109)
            markVectorWord(group, 114, first: 67, step: 109)
            markVectorWord(group, 115, first: 48, step: 109)
            markVectorWord(group, 116, first: 29, step: 109)
            markVectorWord(group, 117, first: 10, step: 109)
            markVectorWord(group, 118, first: 100, step: 109)
            markVectorWord(group, 119, first: 81, step: 109)
            markVectorWord(group, 120, first: 62, step: 109)
            markVectorWord(group, 121, first: 43, step: 109)
            markVectorWord(group, 122, first: 24, step: 109)
            markVectorWord(group, 123, first: 5, step: 109)
            markVectorWord(group, 124, first: 95, step: 109)
            markVectorWord(group, 125, first: 76, step: 109)
            markVectorWord(group, 126, first: 57, step: 109)
            markVectorWord(group, 127, first: 38, step: 109)
            markVectorWord(group, 128, first: 19, step: 109)
            return 16512
        case 111:
            markVectorWord(group, 48, first: 15, step: 111)
            markVectorWord(group, 49, first: 109, step: 111)
            markVectorWord(group, 50, first: 92, step: 111)
            markVectorWord(group, 51, first: 75, step: 111)
            markVectorWord(group, 52, first: 58, step: 111)
            markVectorWord(group, 53, first: 41, step: 111)
            markVectorWord(group, 54, first: 24, step: 111)
            markVectorWord(group, 55, first: 7, step: 111)
            markVectorWord(group, 56, first: 101, step: 111)
            markVectorWord(group, 57, first: 84, step: 111)
            markVectorWord(group, 58, first: 67, step: 111)
            markVectorWord(group, 59, first: 50, step: 111)
            markVectorWord(group, 60, first: 33, step: 111)
            markVectorWord(group, 61, first: 16, step: 111)
            markVectorWord(group, 62, first: 110, step: 111)
            markVectorWord(group, 63, first: 93, step: 111)
            markVectorWord(group, 64, first: 76, step: 111)
            markVectorWord(group, 65, first: 59, step: 111)
            markVectorWord(group, 66, first: 42, step: 111)
            markVectorWord(group, 67, first: 25, step: 111)
            markVectorWord(group, 68, first: 8, step: 111)
            markVectorWord(group, 69, first: 102, step: 111)
            markVectorWord(group, 70, first: 85, step: 111)
            markVectorWord(group, 71, first: 68, step: 111)
            markVectorWord(group, 72, first: 51, step: 111)
            markVectorWord(group, 73, first: 34, step: 111)
            markVectorWord(group, 74, first: 17, step: 111)
            return 9600
        default:
            preconditionFailure("Vector-dense marking requires an odd factor from 65 to 111")
        }
        // END GENERATED START 128
    }

    #if !arch(arm64)
    /// Mark the first `chunks` whole chunks in increasing order, stopping
    /// before the partial chunk. Fewer than p whole chunks remain.
    private func markWideTail(of p: Int, at offset: Int, chunks: Int) {
        let group = UnsafeMutableRawPointer(storage) + offset
        // BEGIN GENERATED TAIL 256
        switch p {
        case 3:
            if chunks > 0 { markWideWord(group, 0, first: 0, 2, 1, 0, step: 3) }
            if chunks > 1 { markWideWord(group, 1, first: 2, 1, 0, 2, step: 3) }
        case 5:
            if chunks > 0 { markWideWord(group, 0, first: 0, 1, 2, 3, step: 5) }
            if chunks > 1 { markWideWord(group, 1, first: 4, 0, 1, 2, step: 5) }
            if chunks > 2 { markWideWord(group, 2, first: 3, 4, 0, 1, step: 5) }
            if chunks > 3 { markWideWord(group, 3, first: 2, 3, 4, 0, step: 5) }
        case 7:
            if chunks > 0 { markWideWord(group, 0, first: 0, 6, 5, 4, step: 7) }
            if chunks > 1 { markWideWord(group, 1, first: 3, 2, 1, 0, step: 7) }
            if chunks > 2 { markWideWord(group, 2, first: 6, 5, 4, 3, step: 7) }
            if chunks > 3 { markWideWord(group, 3, first: 2, 1, 0, 6, step: 7) }
            if chunks > 4 { markWideWord(group, 4, first: 5, 4, 3, 2, step: 7) }
            if chunks > 5 { markWideWord(group, 5, first: 1, 0, 6, 5, step: 7) }
        case 9:
            if chunks > 0 { markWideWord(group, 0, first: 0, 8, 7, 6, step: 9) }
            if chunks > 1 { markWideWord(group, 1, first: 5, 4, 3, 2, step: 9) }
            if chunks > 2 { markWideWord(group, 2, first: 1, 0, 8, 7, step: 9) }
            if chunks > 3 { markWideWord(group, 3, first: 6, 5, 4, 3, step: 9) }
            if chunks > 4 { markWideWord(group, 4, first: 2, 1, 0, 8, step: 9) }
            if chunks > 5 { markWideWord(group, 5, first: 7, 6, 5, 4, step: 9) }
            if chunks > 6 { markWideWord(group, 6, first: 3, 2, 1, 0, step: 9) }
            if chunks > 7 { markWideWord(group, 7, first: 8, 7, 6, 5, step: 9) }
        case 11:
            if chunks > 0 { markWideWord(group, 0, first: 0, 2, 4, 6, step: 11) }
            if chunks > 1 { markWideWord(group, 1, first: 8, 10, 1, 3, step: 11) }
            if chunks > 2 { markWideWord(group, 2, first: 5, 7, 9, 0, step: 11) }
            if chunks > 3 { markWideWord(group, 3, first: 2, 4, 6, 8, step: 11) }
            if chunks > 4 { markWideWord(group, 4, first: 10, 1, 3, 5, step: 11) }
            if chunks > 5 { markWideWord(group, 5, first: 7, 9, 0, 2, step: 11) }
            if chunks > 6 { markWideWord(group, 6, first: 4, 6, 8, 10, step: 11) }
            if chunks > 7 { markWideWord(group, 7, first: 1, 3, 5, 7, step: 11) }
            if chunks > 8 { markWideWord(group, 8, first: 9, 0, 2, 4, step: 11) }
            if chunks > 9 { markWideWord(group, 9, first: 6, 8, 10, 1, step: 11) }
        case 13:
            if chunks > 0 { markWideWord(group, 0, first: 0, 1, 2, 3, step: 13) }
            if chunks > 1 { markWideWord(group, 1, first: 4, 5, 6, 7, step: 13) }
            if chunks > 2 { markWideWord(group, 2, first: 8, 9, 10, 11, step: 13) }
            if chunks > 3 { markWideWord(group, 3, first: 12, 0, 1, 2, step: 13) }
            if chunks > 4 { markWideWord(group, 4, first: 3, 4, 5, 6, step: 13) }
            if chunks > 5 { markWideWord(group, 5, first: 7, 8, 9, 10, step: 13) }
            if chunks > 6 { markWideWord(group, 6, first: 11, 12, 0, 1, step: 13) }
            if chunks > 7 { markWideWord(group, 7, first: 2, 3, 4, 5, step: 13) }
            if chunks > 8 { markWideWord(group, 8, first: 6, 7, 8, 9, step: 13) }
            if chunks > 9 { markWideWord(group, 9, first: 10, 11, 12, 0, step: 13) }
            if chunks > 10 { markWideWord(group, 10, first: 1, 2, 3, 4, step: 13) }
            if chunks > 11 { markWideWord(group, 11, first: 5, 6, 7, 8, step: 13) }
        case 15:
            if chunks > 0 { markWideWord(group, 0, first: 0, 11, 7, 3, step: 15) }
            if chunks > 1 { markWideWord(group, 1, first: 14, 10, 6, 2, step: 15) }
            if chunks > 2 { markWideWord(group, 2, first: 13, 9, 5, 1, step: 15) }
            if chunks > 3 { markWideWord(group, 3, first: 12, 8, 4, 0, step: 15) }
            if chunks > 4 { markWideWord(group, 4, first: 11, 7, 3, 14, step: 15) }
            if chunks > 5 { markWideWord(group, 5, first: 10, 6, 2, 13, step: 15) }
            if chunks > 6 { markWideWord(group, 6, first: 9, 5, 1, 12, step: 15) }
            if chunks > 7 { markWideWord(group, 7, first: 8, 4, 0, 11, step: 15) }
            if chunks > 8 { markWideWord(group, 8, first: 7, 3, 14, 10, step: 15) }
            if chunks > 9 { markWideWord(group, 9, first: 6, 2, 13, 9, step: 15) }
            if chunks > 10 { markWideWord(group, 10, first: 5, 1, 12, 8, step: 15) }
            if chunks > 11 { markWideWord(group, 11, first: 4, 0, 11, 7, step: 15) }
            if chunks > 12 { markWideWord(group, 12, first: 3, 14, 10, 6, step: 15) }
            if chunks > 13 { markWideWord(group, 13, first: 2, 13, 9, 5, step: 15) }
        case 17:
            if chunks > 0 { markWideWord(group, 0, first: 0, 4, 8, 12, step: 17) }
            if chunks > 1 { markWideWord(group, 1, first: 16, 3, 7, 11, step: 17) }
            if chunks > 2 { markWideWord(group, 2, first: 15, 2, 6, 10, step: 17) }
            if chunks > 3 { markWideWord(group, 3, first: 14, 1, 5, 9, step: 17) }
            if chunks > 4 { markWideWord(group, 4, first: 13, 0, 4, 8, step: 17) }
            if chunks > 5 { markWideWord(group, 5, first: 12, 16, 3, 7, step: 17) }
            if chunks > 6 { markWideWord(group, 6, first: 11, 15, 2, 6, step: 17) }
            if chunks > 7 { markWideWord(group, 7, first: 10, 14, 1, 5, step: 17) }
            if chunks > 8 { markWideWord(group, 8, first: 9, 13, 0, 4, step: 17) }
            if chunks > 9 { markWideWord(group, 9, first: 8, 12, 16, 3, step: 17) }
            if chunks > 10 { markWideWord(group, 10, first: 7, 11, 15, 2, step: 17) }
            if chunks > 11 { markWideWord(group, 11, first: 6, 10, 14, 1, step: 17) }
            if chunks > 12 { markWideWord(group, 12, first: 5, 9, 13, 0, step: 17) }
            if chunks > 13 { markWideWord(group, 13, first: 4, 8, 12, 16, step: 17) }
            if chunks > 14 { markWideWord(group, 14, first: 3, 7, 11, 15, step: 17) }
            if chunks > 15 { markWideWord(group, 15, first: 2, 6, 10, 14, step: 17) }
        case 19:
            if chunks > 0 { markWideWord(group, 0, first: 0, 12, 5, 17, step: 19) }
            if chunks > 1 { markWideWord(group, 1, first: 10, 3, 15, 8, step: 19) }
            if chunks > 2 { markWideWord(group, 2, first: 1, 13, 6, 18, step: 19) }
            if chunks > 3 { markWideWord(group, 3, first: 11, 4, 16, 9, step: 19) }
            if chunks > 4 { markWideWord(group, 4, first: 2, 14, 7, 0, step: 19) }
            if chunks > 5 { markWideWord(group, 5, first: 12, 5, 17, 10, step: 19) }
            if chunks > 6 { markWideWord(group, 6, first: 3, 15, 8, 1, step: 19) }
            if chunks > 7 { markWideWord(group, 7, first: 13, 6, 18, 11, step: 19) }
            if chunks > 8 { markWideWord(group, 8, first: 4, 16, 9, 2, step: 19) }
            if chunks > 9 { markWideWord(group, 9, first: 14, 7, 0, 12, step: 19) }
            if chunks > 10 { markWideWord(group, 10, first: 5, 17, 10, 3, step: 19) }
            if chunks > 11 { markWideWord(group, 11, first: 15, 8, 1, 13, step: 19) }
            if chunks > 12 { markWideWord(group, 12, first: 6, 18, 11, 4, step: 19) }
            if chunks > 13 { markWideWord(group, 13, first: 16, 9, 2, 14, step: 19) }
            if chunks > 14 { markWideWord(group, 14, first: 7, 0, 12, 5, step: 19) }
            if chunks > 15 { markWideWord(group, 15, first: 17, 10, 3, 15, step: 19) }
            if chunks > 16 { markWideWord(group, 16, first: 8, 1, 13, 6, step: 19) }
            if chunks > 17 { markWideWord(group, 17, first: 18, 11, 4, 16, step: 19) }
        case 21:
            if chunks > 0 { markWideWord(group, 0, first: 0, 20, 19, 18, step: 21) }
            if chunks > 1 { markWideWord(group, 1, first: 17, 16, 15, 14, step: 21) }
            if chunks > 2 { markWideWord(group, 2, first: 13, 12, 11, 10, step: 21) }
            if chunks > 3 { markWideWord(group, 3, first: 9, 8, 7, 6, step: 21) }
            if chunks > 4 { markWideWord(group, 4, first: 5, 4, 3, 2, step: 21) }
            if chunks > 5 { markWideWord(group, 5, first: 1, 0, 20, 19, step: 21) }
            if chunks > 6 { markWideWord(group, 6, first: 18, 17, 16, 15, step: 21) }
            if chunks > 7 { markWideWord(group, 7, first: 14, 13, 12, 11, step: 21) }
            if chunks > 8 { markWideWord(group, 8, first: 10, 9, 8, 7, step: 21) }
            if chunks > 9 { markWideWord(group, 9, first: 6, 5, 4, 3, step: 21) }
            if chunks > 10 { markWideWord(group, 10, first: 2, 1, 0, 20, step: 21) }
            if chunks > 11 { markWideWord(group, 11, first: 19, 18, 17, 16, step: 21) }
            if chunks > 12 { markWideWord(group, 12, first: 15, 14, 13, 12, step: 21) }
            if chunks > 13 { markWideWord(group, 13, first: 11, 10, 9, 8, step: 21) }
            if chunks > 14 { markWideWord(group, 14, first: 7, 6, 5, 4, step: 21) }
            if chunks > 15 { markWideWord(group, 15, first: 3, 2, 1, 0, step: 21) }
            if chunks > 16 { markWideWord(group, 16, first: 20, 19, 18, 17, step: 21) }
            if chunks > 17 { markWideWord(group, 17, first: 16, 15, 14, 13, step: 21) }
            if chunks > 18 { markWideWord(group, 18, first: 12, 11, 10, 9, step: 21) }
            if chunks > 19 { markWideWord(group, 19, first: 8, 7, 6, 5, step: 21) }
        case 23:
            if chunks > 0 { markWideWord(group, 0, first: 0, 5, 10, 15, step: 23) }
            if chunks > 1 { markWideWord(group, 1, first: 20, 2, 7, 12, step: 23) }
            if chunks > 2 { markWideWord(group, 2, first: 17, 22, 4, 9, step: 23) }
            if chunks > 3 { markWideWord(group, 3, first: 14, 19, 1, 6, step: 23) }
            if chunks > 4 { markWideWord(group, 4, first: 11, 16, 21, 3, step: 23) }
            if chunks > 5 { markWideWord(group, 5, first: 8, 13, 18, 0, step: 23) }
            if chunks > 6 { markWideWord(group, 6, first: 5, 10, 15, 20, step: 23) }
            if chunks > 7 { markWideWord(group, 7, first: 2, 7, 12, 17, step: 23) }
            if chunks > 8 { markWideWord(group, 8, first: 22, 4, 9, 14, step: 23) }
            if chunks > 9 { markWideWord(group, 9, first: 19, 1, 6, 11, step: 23) }
            if chunks > 10 { markWideWord(group, 10, first: 16, 21, 3, 8, step: 23) }
            if chunks > 11 { markWideWord(group, 11, first: 13, 18, 0, 5, step: 23) }
            if chunks > 12 { markWideWord(group, 12, first: 10, 15, 20, 2, step: 23) }
            if chunks > 13 { markWideWord(group, 13, first: 7, 12, 17, 22, step: 23) }
            if chunks > 14 { markWideWord(group, 14, first: 4, 9, 14, 19, step: 23) }
            if chunks > 15 { markWideWord(group, 15, first: 1, 6, 11, 16, step: 23) }
            if chunks > 16 { markWideWord(group, 16, first: 21, 3, 8, 13, step: 23) }
            if chunks > 17 { markWideWord(group, 17, first: 18, 0, 5, 10, step: 23) }
            if chunks > 18 { markWideWord(group, 18, first: 15, 20, 2, 7, step: 23) }
            if chunks > 19 { markWideWord(group, 19, first: 12, 17, 22, 4, step: 23) }
            if chunks > 20 { markWideWord(group, 20, first: 9, 14, 19, 1, step: 23) }
            if chunks > 21 { markWideWord(group, 21, first: 6, 11, 16, 21, step: 23) }
        case 25:
            if chunks > 0 { markWideWord(group, 0, first: 0, 11, 22, 8, step: 25) }
            if chunks > 1 { markWideWord(group, 1, first: 19, 5, 16, 2, step: 25) }
            if chunks > 2 { markWideWord(group, 2, first: 13, 24, 10, 21, step: 25) }
            if chunks > 3 { markWideWord(group, 3, first: 7, 18, 4, 15, step: 25) }
            if chunks > 4 { markWideWord(group, 4, first: 1, 12, 23, 9, step: 25) }
            if chunks > 5 { markWideWord(group, 5, first: 20, 6, 17, 3, step: 25) }
            if chunks > 6 { markWideWord(group, 6, first: 14, 0, 11, 22, step: 25) }
            if chunks > 7 { markWideWord(group, 7, first: 8, 19, 5, 16, step: 25) }
            if chunks > 8 { markWideWord(group, 8, first: 2, 13, 24, 10, step: 25) }
            if chunks > 9 { markWideWord(group, 9, first: 21, 7, 18, 4, step: 25) }
            if chunks > 10 { markWideWord(group, 10, first: 15, 1, 12, 23, step: 25) }
            if chunks > 11 { markWideWord(group, 11, first: 9, 20, 6, 17, step: 25) }
            if chunks > 12 { markWideWord(group, 12, first: 3, 14, 0, 11, step: 25) }
            if chunks > 13 { markWideWord(group, 13, first: 22, 8, 19, 5, step: 25) }
            if chunks > 14 { markWideWord(group, 14, first: 16, 2, 13, 24, step: 25) }
            if chunks > 15 { markWideWord(group, 15, first: 10, 21, 7, 18, step: 25) }
            if chunks > 16 { markWideWord(group, 16, first: 4, 15, 1, 12, step: 25) }
            if chunks > 17 { markWideWord(group, 17, first: 23, 9, 20, 6, step: 25) }
            if chunks > 18 { markWideWord(group, 18, first: 17, 3, 14, 0, step: 25) }
            if chunks > 19 { markWideWord(group, 19, first: 11, 22, 8, 19, step: 25) }
            if chunks > 20 { markWideWord(group, 20, first: 5, 16, 2, 13, step: 25) }
            if chunks > 21 { markWideWord(group, 21, first: 24, 10, 21, 7, step: 25) }
            if chunks > 22 { markWideWord(group, 22, first: 18, 4, 15, 1, step: 25) }
            if chunks > 23 { markWideWord(group, 23, first: 12, 23, 9, 20, step: 25) }
        case 27:
            if chunks > 0 { markWideWord(group, 0, first: 0, 17, 7, 24, step: 27) }
            if chunks > 1 { markWideWord(group, 1, first: 14, 4, 21, 11, step: 27) }
            if chunks > 2 { markWideWord(group, 2, first: 1, 18, 8, 25, step: 27) }
            if chunks > 3 { markWideWord(group, 3, first: 15, 5, 22, 12, step: 27) }
            if chunks > 4 { markWideWord(group, 4, first: 2, 19, 9, 26, step: 27) }
            if chunks > 5 { markWideWord(group, 5, first: 16, 6, 23, 13, step: 27) }
            if chunks > 6 { markWideWord(group, 6, first: 3, 20, 10, 0, step: 27) }
            if chunks > 7 { markWideWord(group, 7, first: 17, 7, 24, 14, step: 27) }
            if chunks > 8 { markWideWord(group, 8, first: 4, 21, 11, 1, step: 27) }
            if chunks > 9 { markWideWord(group, 9, first: 18, 8, 25, 15, step: 27) }
            if chunks > 10 { markWideWord(group, 10, first: 5, 22, 12, 2, step: 27) }
            if chunks > 11 { markWideWord(group, 11, first: 19, 9, 26, 16, step: 27) }
            if chunks > 12 { markWideWord(group, 12, first: 6, 23, 13, 3, step: 27) }
            if chunks > 13 { markWideWord(group, 13, first: 20, 10, 0, 17, step: 27) }
            if chunks > 14 { markWideWord(group, 14, first: 7, 24, 14, 4, step: 27) }
            if chunks > 15 { markWideWord(group, 15, first: 21, 11, 1, 18, step: 27) }
            if chunks > 16 { markWideWord(group, 16, first: 8, 25, 15, 5, step: 27) }
            if chunks > 17 { markWideWord(group, 17, first: 22, 12, 2, 19, step: 27) }
            if chunks > 18 { markWideWord(group, 18, first: 9, 26, 16, 6, step: 27) }
            if chunks > 19 { markWideWord(group, 19, first: 23, 13, 3, 20, step: 27) }
            if chunks > 20 { markWideWord(group, 20, first: 10, 0, 17, 7, step: 27) }
            if chunks > 21 { markWideWord(group, 21, first: 24, 14, 4, 21, step: 27) }
            if chunks > 22 { markWideWord(group, 22, first: 11, 1, 18, 8, step: 27) }
            if chunks > 23 { markWideWord(group, 23, first: 25, 15, 5, 22, step: 27) }
            if chunks > 24 { markWideWord(group, 24, first: 12, 2, 19, 9, step: 27) }
            if chunks > 25 { markWideWord(group, 25, first: 26, 16, 6, 23, step: 27) }
        case 29:
            if chunks > 0 { markWideWord(group, 0, first: 0, 23, 17, 11, step: 29) }
            if chunks > 1 { markWideWord(group, 1, first: 5, 28, 22, 16, step: 29) }
            if chunks > 2 { markWideWord(group, 2, first: 10, 4, 27, 21, step: 29) }
            if chunks > 3 { markWideWord(group, 3, first: 15, 9, 3, 26, step: 29) }
            if chunks > 4 { markWideWord(group, 4, first: 20, 14, 8, 2, step: 29) }
            if chunks > 5 { markWideWord(group, 5, first: 25, 19, 13, 7, step: 29) }
            if chunks > 6 { markWideWord(group, 6, first: 1, 24, 18, 12, step: 29) }
            if chunks > 7 { markWideWord(group, 7, first: 6, 0, 23, 17, step: 29) }
            if chunks > 8 { markWideWord(group, 8, first: 11, 5, 28, 22, step: 29) }
            if chunks > 9 { markWideWord(group, 9, first: 16, 10, 4, 27, step: 29) }
            if chunks > 10 { markWideWord(group, 10, first: 21, 15, 9, 3, step: 29) }
            if chunks > 11 { markWideWord(group, 11, first: 26, 20, 14, 8, step: 29) }
            if chunks > 12 { markWideWord(group, 12, first: 2, 25, 19, 13, step: 29) }
            if chunks > 13 { markWideWord(group, 13, first: 7, 1, 24, 18, step: 29) }
            if chunks > 14 { markWideWord(group, 14, first: 12, 6, 0, 23, step: 29) }
            if chunks > 15 { markWideWord(group, 15, first: 17, 11, 5, 28, step: 29) }
            if chunks > 16 { markWideWord(group, 16, first: 22, 16, 10, 4, step: 29) }
            if chunks > 17 { markWideWord(group, 17, first: 27, 21, 15, 9, step: 29) }
            if chunks > 18 { markWideWord(group, 18, first: 3, 26, 20, 14, step: 29) }
            if chunks > 19 { markWideWord(group, 19, first: 8, 2, 25, 19, step: 29) }
            if chunks > 20 { markWideWord(group, 20, first: 13, 7, 1, 24, step: 29) }
            if chunks > 21 { markWideWord(group, 21, first: 18, 12, 6, 0, step: 29) }
            if chunks > 22 { markWideWord(group, 22, first: 23, 17, 11, 5, step: 29) }
            if chunks > 23 { markWideWord(group, 23, first: 28, 22, 16, 10, step: 29) }
            if chunks > 24 { markWideWord(group, 24, first: 4, 27, 21, 15, step: 29) }
            if chunks > 25 { markWideWord(group, 25, first: 9, 3, 26, 20, step: 29) }
            if chunks > 26 { markWideWord(group, 26, first: 14, 8, 2, 25, step: 29) }
            if chunks > 27 { markWideWord(group, 27, first: 19, 13, 7, 1, step: 29) }
        case 31:
            if chunks > 0 { markWideWord(group, 0, first: 0, 29, 27, 25, step: 31) }
            if chunks > 1 { markWideWord(group, 1, first: 23, 21, 19, 17, step: 31) }
            if chunks > 2 { markWideWord(group, 2, first: 15, 13, 11, 9, step: 31) }
            if chunks > 3 { markWideWord(group, 3, first: 7, 5, 3, 1, step: 31) }
            if chunks > 4 { markWideWord(group, 4, first: 30, 28, 26, 24, step: 31) }
            if chunks > 5 { markWideWord(group, 5, first: 22, 20, 18, 16, step: 31) }
            if chunks > 6 { markWideWord(group, 6, first: 14, 12, 10, 8, step: 31) }
            if chunks > 7 { markWideWord(group, 7, first: 6, 4, 2, 0, step: 31) }
            if chunks > 8 { markWideWord(group, 8, first: 29, 27, 25, 23, step: 31) }
            if chunks > 9 { markWideWord(group, 9, first: 21, 19, 17, 15, step: 31) }
            if chunks > 10 { markWideWord(group, 10, first: 13, 11, 9, 7, step: 31) }
            if chunks > 11 { markWideWord(group, 11, first: 5, 3, 1, 30, step: 31) }
            if chunks > 12 { markWideWord(group, 12, first: 28, 26, 24, 22, step: 31) }
            if chunks > 13 { markWideWord(group, 13, first: 20, 18, 16, 14, step: 31) }
            if chunks > 14 { markWideWord(group, 14, first: 12, 10, 8, 6, step: 31) }
            if chunks > 15 { markWideWord(group, 15, first: 4, 2, 0, 29, step: 31) }
            if chunks > 16 { markWideWord(group, 16, first: 27, 25, 23, 21, step: 31) }
            if chunks > 17 { markWideWord(group, 17, first: 19, 17, 15, 13, step: 31) }
            if chunks > 18 { markWideWord(group, 18, first: 11, 9, 7, 5, step: 31) }
            if chunks > 19 { markWideWord(group, 19, first: 3, 1, 30, 28, step: 31) }
            if chunks > 20 { markWideWord(group, 20, first: 26, 24, 22, 20, step: 31) }
            if chunks > 21 { markWideWord(group, 21, first: 18, 16, 14, 12, step: 31) }
            if chunks > 22 { markWideWord(group, 22, first: 10, 8, 6, 4, step: 31) }
            if chunks > 23 { markWideWord(group, 23, first: 2, 0, 29, 27, step: 31) }
            if chunks > 24 { markWideWord(group, 24, first: 25, 23, 21, 19, step: 31) }
            if chunks > 25 { markWideWord(group, 25, first: 17, 15, 13, 11, step: 31) }
            if chunks > 26 { markWideWord(group, 26, first: 9, 7, 5, 3, step: 31) }
            if chunks > 27 { markWideWord(group, 27, first: 1, 30, 28, 26, step: 31) }
            if chunks > 28 { markWideWord(group, 28, first: 24, 22, 20, 18, step: 31) }
            if chunks > 29 { markWideWord(group, 29, first: 16, 14, 12, 10, step: 31) }
        case 33:
            if chunks > 0 { markWideWord(group, 0, first: 0, 2, 4, 6, step: 33) }
            if chunks > 1 { markWideWord(group, 1, first: 8, 10, 12, 14, step: 33) }
            if chunks > 2 { markWideWord(group, 2, first: 16, 18, 20, 22, step: 33) }
            if chunks > 3 { markWideWord(group, 3, first: 24, 26, 28, 30, step: 33) }
            if chunks > 4 { markWideWord(group, 4, first: 32, 1, 3, 5, step: 33) }
            if chunks > 5 { markWideWord(group, 5, first: 7, 9, 11, 13, step: 33) }
            if chunks > 6 { markWideWord(group, 6, first: 15, 17, 19, 21, step: 33) }
            if chunks > 7 { markWideWord(group, 7, first: 23, 25, 27, 29, step: 33) }
            if chunks > 8 { markWideWord(group, 8, first: 31, 0, 2, 4, step: 33) }
            if chunks > 9 { markWideWord(group, 9, first: 6, 8, 10, 12, step: 33) }
            if chunks > 10 { markWideWord(group, 10, first: 14, 16, 18, 20, step: 33) }
            if chunks > 11 { markWideWord(group, 11, first: 22, 24, 26, 28, step: 33) }
            if chunks > 12 { markWideWord(group, 12, first: 30, 32, 1, 3, step: 33) }
            if chunks > 13 { markWideWord(group, 13, first: 5, 7, 9, 11, step: 33) }
            if chunks > 14 { markWideWord(group, 14, first: 13, 15, 17, 19, step: 33) }
            if chunks > 15 { markWideWord(group, 15, first: 21, 23, 25, 27, step: 33) }
            if chunks > 16 { markWideWord(group, 16, first: 29, 31, 0, 2, step: 33) }
            if chunks > 17 { markWideWord(group, 17, first: 4, 6, 8, 10, step: 33) }
            if chunks > 18 { markWideWord(group, 18, first: 12, 14, 16, 18, step: 33) }
            if chunks > 19 { markWideWord(group, 19, first: 20, 22, 24, 26, step: 33) }
            if chunks > 20 { markWideWord(group, 20, first: 28, 30, 32, 1, step: 33) }
            if chunks > 21 { markWideWord(group, 21, first: 3, 5, 7, 9, step: 33) }
            if chunks > 22 { markWideWord(group, 22, first: 11, 13, 15, 17, step: 33) }
            if chunks > 23 { markWideWord(group, 23, first: 19, 21, 23, 25, step: 33) }
            if chunks > 24 { markWideWord(group, 24, first: 27, 29, 31, 0, step: 33) }
            if chunks > 25 { markWideWord(group, 25, first: 2, 4, 6, 8, step: 33) }
            if chunks > 26 { markWideWord(group, 26, first: 10, 12, 14, 16, step: 33) }
            if chunks > 27 { markWideWord(group, 27, first: 18, 20, 22, 24, step: 33) }
            if chunks > 28 { markWideWord(group, 28, first: 26, 28, 30, 32, step: 33) }
            if chunks > 29 { markWideWord(group, 29, first: 1, 3, 5, 7, step: 33) }
            if chunks > 30 { markWideWord(group, 30, first: 9, 11, 13, 15, step: 33) }
            if chunks > 31 { markWideWord(group, 31, first: 17, 19, 21, 23, step: 33) }
        case 35:
            if chunks > 0 { markWideWord(group, 0, first: 0, 6, 12, 18, step: 35) }
            if chunks > 1 { markWideWord(group, 1, first: 24, 30, 1, 7, step: 35) }
            if chunks > 2 { markWideWord(group, 2, first: 13, 19, 25, 31, step: 35) }
            if chunks > 3 { markWideWord(group, 3, first: 2, 8, 14, 20, step: 35) }
            if chunks > 4 { markWideWord(group, 4, first: 26, 32, 3, 9, step: 35) }
            if chunks > 5 { markWideWord(group, 5, first: 15, 21, 27, 33, step: 35) }
            if chunks > 6 { markWideWord(group, 6, first: 4, 10, 16, 22, step: 35) }
            if chunks > 7 { markWideWord(group, 7, first: 28, 34, 5, 11, step: 35) }
            if chunks > 8 { markWideWord(group, 8, first: 17, 23, 29, 0, step: 35) }
            if chunks > 9 { markWideWord(group, 9, first: 6, 12, 18, 24, step: 35) }
            if chunks > 10 { markWideWord(group, 10, first: 30, 1, 7, 13, step: 35) }
            if chunks > 11 { markWideWord(group, 11, first: 19, 25, 31, 2, step: 35) }
            if chunks > 12 { markWideWord(group, 12, first: 8, 14, 20, 26, step: 35) }
            if chunks > 13 { markWideWord(group, 13, first: 32, 3, 9, 15, step: 35) }
            if chunks > 14 { markWideWord(group, 14, first: 21, 27, 33, 4, step: 35) }
            if chunks > 15 { markWideWord(group, 15, first: 10, 16, 22, 28, step: 35) }
            if chunks > 16 { markWideWord(group, 16, first: 34, 5, 11, 17, step: 35) }
            if chunks > 17 { markWideWord(group, 17, first: 23, 29, 0, 6, step: 35) }
            if chunks > 18 { markWideWord(group, 18, first: 12, 18, 24, 30, step: 35) }
            if chunks > 19 { markWideWord(group, 19, first: 1, 7, 13, 19, step: 35) }
            if chunks > 20 { markWideWord(group, 20, first: 25, 31, 2, 8, step: 35) }
            if chunks > 21 { markWideWord(group, 21, first: 14, 20, 26, 32, step: 35) }
            if chunks > 22 { markWideWord(group, 22, first: 3, 9, 15, 21, step: 35) }
            if chunks > 23 { markWideWord(group, 23, first: 27, 33, 4, 10, step: 35) }
            if chunks > 24 { markWideWord(group, 24, first: 16, 22, 28, 34, step: 35) }
            if chunks > 25 { markWideWord(group, 25, first: 5, 11, 17, 23, step: 35) }
            if chunks > 26 { markWideWord(group, 26, first: 29, 0, 6, 12, step: 35) }
            if chunks > 27 { markWideWord(group, 27, first: 18, 24, 30, 1, step: 35) }
            if chunks > 28 { markWideWord(group, 28, first: 7, 13, 19, 25, step: 35) }
            if chunks > 29 { markWideWord(group, 29, first: 31, 2, 8, 14, step: 35) }
            if chunks > 30 { markWideWord(group, 30, first: 20, 26, 32, 3, step: 35) }
            if chunks > 31 { markWideWord(group, 31, first: 9, 15, 21, 27, step: 35) }
            if chunks > 32 { markWideWord(group, 32, first: 33, 4, 10, 16, step: 35) }
            if chunks > 33 { markWideWord(group, 33, first: 22, 28, 34, 5, step: 35) }
        case 37:
            if chunks > 0 { markWideWord(group, 0, first: 0, 10, 20, 30, step: 37) }
            if chunks > 1 { markWideWord(group, 1, first: 3, 13, 23, 33, step: 37) }
            if chunks > 2 { markWideWord(group, 2, first: 6, 16, 26, 36, step: 37) }
            if chunks > 3 { markWideWord(group, 3, first: 9, 19, 29, 2, step: 37) }
            if chunks > 4 { markWideWord(group, 4, first: 12, 22, 32, 5, step: 37) }
            if chunks > 5 { markWideWord(group, 5, first: 15, 25, 35, 8, step: 37) }
            if chunks > 6 { markWideWord(group, 6, first: 18, 28, 1, 11, step: 37) }
            if chunks > 7 { markWideWord(group, 7, first: 21, 31, 4, 14, step: 37) }
            if chunks > 8 { markWideWord(group, 8, first: 24, 34, 7, 17, step: 37) }
            if chunks > 9 { markWideWord(group, 9, first: 27, 0, 10, 20, step: 37) }
            if chunks > 10 { markWideWord(group, 10, first: 30, 3, 13, 23, step: 37) }
            if chunks > 11 { markWideWord(group, 11, first: 33, 6, 16, 26, step: 37) }
            if chunks > 12 { markWideWord(group, 12, first: 36, 9, 19, 29, step: 37) }
            if chunks > 13 { markWideWord(group, 13, first: 2, 12, 22, 32, step: 37) }
            if chunks > 14 { markWideWord(group, 14, first: 5, 15, 25, 35, step: 37) }
            if chunks > 15 { markWideWord(group, 15, first: 8, 18, 28, 1, step: 37) }
            if chunks > 16 { markWideWord(group, 16, first: 11, 21, 31, 4, step: 37) }
            if chunks > 17 { markWideWord(group, 17, first: 14, 24, 34, 7, step: 37) }
            if chunks > 18 { markWideWord(group, 18, first: 17, 27, 0, 10, step: 37) }
            if chunks > 19 { markWideWord(group, 19, first: 20, 30, 3, 13, step: 37) }
            if chunks > 20 { markWideWord(group, 20, first: 23, 33, 6, 16, step: 37) }
            if chunks > 21 { markWideWord(group, 21, first: 26, 36, 9, 19, step: 37) }
            if chunks > 22 { markWideWord(group, 22, first: 29, 2, 12, 22, step: 37) }
            if chunks > 23 { markWideWord(group, 23, first: 32, 5, 15, 25, step: 37) }
            if chunks > 24 { markWideWord(group, 24, first: 35, 8, 18, 28, step: 37) }
            if chunks > 25 { markWideWord(group, 25, first: 1, 11, 21, 31, step: 37) }
            if chunks > 26 { markWideWord(group, 26, first: 4, 14, 24, 34, step: 37) }
            if chunks > 27 { markWideWord(group, 27, first: 7, 17, 27, 0, step: 37) }
            if chunks > 28 { markWideWord(group, 28, first: 10, 20, 30, 3, step: 37) }
            if chunks > 29 { markWideWord(group, 29, first: 13, 23, 33, 6, step: 37) }
            if chunks > 30 { markWideWord(group, 30, first: 16, 26, 36, 9, step: 37) }
            if chunks > 31 { markWideWord(group, 31, first: 19, 29, 2, 12, step: 37) }
            if chunks > 32 { markWideWord(group, 32, first: 22, 32, 5, 15, step: 37) }
            if chunks > 33 { markWideWord(group, 33, first: 25, 35, 8, 18, step: 37) }
            if chunks > 34 { markWideWord(group, 34, first: 28, 1, 11, 21, step: 37) }
            if chunks > 35 { markWideWord(group, 35, first: 31, 4, 14, 24, step: 37) }
        case 39:
            if chunks > 0 { markWideWord(group, 0, first: 0, 14, 28, 3, step: 39) }
            if chunks > 1 { markWideWord(group, 1, first: 17, 31, 6, 20, step: 39) }
            if chunks > 2 { markWideWord(group, 2, first: 34, 9, 23, 37, step: 39) }
            if chunks > 3 { markWideWord(group, 3, first: 12, 26, 1, 15, step: 39) }
            if chunks > 4 { markWideWord(group, 4, first: 29, 4, 18, 32, step: 39) }
            if chunks > 5 { markWideWord(group, 5, first: 7, 21, 35, 10, step: 39) }
            if chunks > 6 { markWideWord(group, 6, first: 24, 38, 13, 27, step: 39) }
            if chunks > 7 { markWideWord(group, 7, first: 2, 16, 30, 5, step: 39) }
            if chunks > 8 { markWideWord(group, 8, first: 19, 33, 8, 22, step: 39) }
            if chunks > 9 { markWideWord(group, 9, first: 36, 11, 25, 0, step: 39) }
            if chunks > 10 { markWideWord(group, 10, first: 14, 28, 3, 17, step: 39) }
            if chunks > 11 { markWideWord(group, 11, first: 31, 6, 20, 34, step: 39) }
            if chunks > 12 { markWideWord(group, 12, first: 9, 23, 37, 12, step: 39) }
            if chunks > 13 { markWideWord(group, 13, first: 26, 1, 15, 29, step: 39) }
            if chunks > 14 { markWideWord(group, 14, first: 4, 18, 32, 7, step: 39) }
            if chunks > 15 { markWideWord(group, 15, first: 21, 35, 10, 24, step: 39) }
            if chunks > 16 { markWideWord(group, 16, first: 38, 13, 27, 2, step: 39) }
            if chunks > 17 { markWideWord(group, 17, first: 16, 30, 5, 19, step: 39) }
            if chunks > 18 { markWideWord(group, 18, first: 33, 8, 22, 36, step: 39) }
            if chunks > 19 { markWideWord(group, 19, first: 11, 25, 0, 14, step: 39) }
            if chunks > 20 { markWideWord(group, 20, first: 28, 3, 17, 31, step: 39) }
            if chunks > 21 { markWideWord(group, 21, first: 6, 20, 34, 9, step: 39) }
            if chunks > 22 { markWideWord(group, 22, first: 23, 37, 12, 26, step: 39) }
            if chunks > 23 { markWideWord(group, 23, first: 1, 15, 29, 4, step: 39) }
            if chunks > 24 { markWideWord(group, 24, first: 18, 32, 7, 21, step: 39) }
            if chunks > 25 { markWideWord(group, 25, first: 35, 10, 24, 38, step: 39) }
            if chunks > 26 { markWideWord(group, 26, first: 13, 27, 2, 16, step: 39) }
            if chunks > 27 { markWideWord(group, 27, first: 30, 5, 19, 33, step: 39) }
            if chunks > 28 { markWideWord(group, 28, first: 8, 22, 36, 11, step: 39) }
            if chunks > 29 { markWideWord(group, 29, first: 25, 0, 14, 28, step: 39) }
            if chunks > 30 { markWideWord(group, 30, first: 3, 17, 31, 6, step: 39) }
            if chunks > 31 { markWideWord(group, 31, first: 20, 34, 9, 23, step: 39) }
            if chunks > 32 { markWideWord(group, 32, first: 37, 12, 26, 1, step: 39) }
            if chunks > 33 { markWideWord(group, 33, first: 15, 29, 4, 18, step: 39) }
            if chunks > 34 { markWideWord(group, 34, first: 32, 7, 21, 35, step: 39) }
            if chunks > 35 { markWideWord(group, 35, first: 10, 24, 38, 13, step: 39) }
            if chunks > 36 { markWideWord(group, 36, first: 27, 2, 16, 30, step: 39) }
            if chunks > 37 { markWideWord(group, 37, first: 5, 19, 33, 8, step: 39) }
        case 41:
            if chunks > 0 { markWideWord(group, 0, first: 0, 18, 36, 13, step: 41) }
            if chunks > 1 { markWideWord(group, 1, first: 31, 8, 26, 3, step: 41) }
            if chunks > 2 { markWideWord(group, 2, first: 21, 39, 16, 34, step: 41) }
            if chunks > 3 { markWideWord(group, 3, first: 11, 29, 6, 24, step: 41) }
            if chunks > 4 { markWideWord(group, 4, first: 1, 19, 37, 14, step: 41) }
            if chunks > 5 { markWideWord(group, 5, first: 32, 9, 27, 4, step: 41) }
            if chunks > 6 { markWideWord(group, 6, first: 22, 40, 17, 35, step: 41) }
            if chunks > 7 { markWideWord(group, 7, first: 12, 30, 7, 25, step: 41) }
            if chunks > 8 { markWideWord(group, 8, first: 2, 20, 38, 15, step: 41) }
            if chunks > 9 { markWideWord(group, 9, first: 33, 10, 28, 5, step: 41) }
            if chunks > 10 { markWideWord(group, 10, first: 23, 0, 18, 36, step: 41) }
            if chunks > 11 { markWideWord(group, 11, first: 13, 31, 8, 26, step: 41) }
            if chunks > 12 { markWideWord(group, 12, first: 3, 21, 39, 16, step: 41) }
            if chunks > 13 { markWideWord(group, 13, first: 34, 11, 29, 6, step: 41) }
            if chunks > 14 { markWideWord(group, 14, first: 24, 1, 19, 37, step: 41) }
            if chunks > 15 { markWideWord(group, 15, first: 14, 32, 9, 27, step: 41) }
            if chunks > 16 { markWideWord(group, 16, first: 4, 22, 40, 17, step: 41) }
            if chunks > 17 { markWideWord(group, 17, first: 35, 12, 30, 7, step: 41) }
            if chunks > 18 { markWideWord(group, 18, first: 25, 2, 20, 38, step: 41) }
            if chunks > 19 { markWideWord(group, 19, first: 15, 33, 10, 28, step: 41) }
            if chunks > 20 { markWideWord(group, 20, first: 5, 23, 0, 18, step: 41) }
            if chunks > 21 { markWideWord(group, 21, first: 36, 13, 31, 8, step: 41) }
            if chunks > 22 { markWideWord(group, 22, first: 26, 3, 21, 39, step: 41) }
            if chunks > 23 { markWideWord(group, 23, first: 16, 34, 11, 29, step: 41) }
            if chunks > 24 { markWideWord(group, 24, first: 6, 24, 1, 19, step: 41) }
            if chunks > 25 { markWideWord(group, 25, first: 37, 14, 32, 9, step: 41) }
            if chunks > 26 { markWideWord(group, 26, first: 27, 4, 22, 40, step: 41) }
            if chunks > 27 { markWideWord(group, 27, first: 17, 35, 12, 30, step: 41) }
            if chunks > 28 { markWideWord(group, 28, first: 7, 25, 2, 20, step: 41) }
            if chunks > 29 { markWideWord(group, 29, first: 38, 15, 33, 10, step: 41) }
            if chunks > 30 { markWideWord(group, 30, first: 28, 5, 23, 0, step: 41) }
            if chunks > 31 { markWideWord(group, 31, first: 18, 36, 13, 31, step: 41) }
            if chunks > 32 { markWideWord(group, 32, first: 8, 26, 3, 21, step: 41) }
            if chunks > 33 { markWideWord(group, 33, first: 39, 16, 34, 11, step: 41) }
            if chunks > 34 { markWideWord(group, 34, first: 29, 6, 24, 1, step: 41) }
            if chunks > 35 { markWideWord(group, 35, first: 19, 37, 14, 32, step: 41) }
            if chunks > 36 { markWideWord(group, 36, first: 9, 27, 4, 22, step: 41) }
            if chunks > 37 { markWideWord(group, 37, first: 40, 17, 35, 12, step: 41) }
            if chunks > 38 { markWideWord(group, 38, first: 30, 7, 25, 2, step: 41) }
            if chunks > 39 { markWideWord(group, 39, first: 20, 38, 15, 33, step: 41) }
        case 43:
            if chunks > 0 { markWideWord(group, 0, first: 0, 22, 1, 23, step: 43) }
            if chunks > 1 { markWideWord(group, 1, first: 2, 24, 3, 25, step: 43) }
            if chunks > 2 { markWideWord(group, 2, first: 4, 26, 5, 27, step: 43) }
            if chunks > 3 { markWideWord(group, 3, first: 6, 28, 7, 29, step: 43) }
            if chunks > 4 { markWideWord(group, 4, first: 8, 30, 9, 31, step: 43) }
            if chunks > 5 { markWideWord(group, 5, first: 10, 32, 11, 33, step: 43) }
            if chunks > 6 { markWideWord(group, 6, first: 12, 34, 13, 35, step: 43) }
            if chunks > 7 { markWideWord(group, 7, first: 14, 36, 15, 37, step: 43) }
            if chunks > 8 { markWideWord(group, 8, first: 16, 38, 17, 39, step: 43) }
            if chunks > 9 { markWideWord(group, 9, first: 18, 40, 19, 41, step: 43) }
            if chunks > 10 { markWideWord(group, 10, first: 20, 42, 21, 0, step: 43) }
            if chunks > 11 { markWideWord(group, 11, first: 22, 1, 23, 2, step: 43) }
            if chunks > 12 { markWideWord(group, 12, first: 24, 3, 25, 4, step: 43) }
            if chunks > 13 { markWideWord(group, 13, first: 26, 5, 27, 6, step: 43) }
            if chunks > 14 { markWideWord(group, 14, first: 28, 7, 29, 8, step: 43) }
            if chunks > 15 { markWideWord(group, 15, first: 30, 9, 31, 10, step: 43) }
            if chunks > 16 { markWideWord(group, 16, first: 32, 11, 33, 12, step: 43) }
            if chunks > 17 { markWideWord(group, 17, first: 34, 13, 35, 14, step: 43) }
            if chunks > 18 { markWideWord(group, 18, first: 36, 15, 37, 16, step: 43) }
            if chunks > 19 { markWideWord(group, 19, first: 38, 17, 39, 18, step: 43) }
            if chunks > 20 { markWideWord(group, 20, first: 40, 19, 41, 20, step: 43) }
            if chunks > 21 { markWideWord(group, 21, first: 42, 21, 0, 22, step: 43) }
            if chunks > 22 { markWideWord(group, 22, first: 1, 23, 2, 24, step: 43) }
            if chunks > 23 { markWideWord(group, 23, first: 3, 25, 4, 26, step: 43) }
            if chunks > 24 { markWideWord(group, 24, first: 5, 27, 6, 28, step: 43) }
            if chunks > 25 { markWideWord(group, 25, first: 7, 29, 8, 30, step: 43) }
            if chunks > 26 { markWideWord(group, 26, first: 9, 31, 10, 32, step: 43) }
            if chunks > 27 { markWideWord(group, 27, first: 11, 33, 12, 34, step: 43) }
            if chunks > 28 { markWideWord(group, 28, first: 13, 35, 14, 36, step: 43) }
            if chunks > 29 { markWideWord(group, 29, first: 15, 37, 16, 38, step: 43) }
            if chunks > 30 { markWideWord(group, 30, first: 17, 39, 18, 40, step: 43) }
            if chunks > 31 { markWideWord(group, 31, first: 19, 41, 20, 42, step: 43) }
            if chunks > 32 { markWideWord(group, 32, first: 21, 0, 22, 1, step: 43) }
            if chunks > 33 { markWideWord(group, 33, first: 23, 2, 24, 3, step: 43) }
            if chunks > 34 { markWideWord(group, 34, first: 25, 4, 26, 5, step: 43) }
            if chunks > 35 { markWideWord(group, 35, first: 27, 6, 28, 7, step: 43) }
            if chunks > 36 { markWideWord(group, 36, first: 29, 8, 30, 9, step: 43) }
            if chunks > 37 { markWideWord(group, 37, first: 31, 10, 32, 11, step: 43) }
            if chunks > 38 { markWideWord(group, 38, first: 33, 12, 34, 13, step: 43) }
            if chunks > 39 { markWideWord(group, 39, first: 35, 14, 36, 15, step: 43) }
            if chunks > 40 { markWideWord(group, 40, first: 37, 16, 38, 17, step: 43) }
            if chunks > 41 { markWideWord(group, 41, first: 39, 18, 40, 19, step: 43) }
        case 45:
            if chunks > 0 { markWideWord(group, 0, first: 0, 26, 7, 33, step: 45) }
            if chunks > 1 { markWideWord(group, 1, first: 14, 40, 21, 2, step: 45) }
            if chunks > 2 { markWideWord(group, 2, first: 28, 9, 35, 16, step: 45) }
            if chunks > 3 { markWideWord(group, 3, first: 42, 23, 4, 30, step: 45) }
            if chunks > 4 { markWideWord(group, 4, first: 11, 37, 18, 44, step: 45) }
            if chunks > 5 { markWideWord(group, 5, first: 25, 6, 32, 13, step: 45) }
            if chunks > 6 { markWideWord(group, 6, first: 39, 20, 1, 27, step: 45) }
            if chunks > 7 { markWideWord(group, 7, first: 8, 34, 15, 41, step: 45) }
            if chunks > 8 { markWideWord(group, 8, first: 22, 3, 29, 10, step: 45) }
            if chunks > 9 { markWideWord(group, 9, first: 36, 17, 43, 24, step: 45) }
            if chunks > 10 { markWideWord(group, 10, first: 5, 31, 12, 38, step: 45) }
            if chunks > 11 { markWideWord(group, 11, first: 19, 0, 26, 7, step: 45) }
            if chunks > 12 { markWideWord(group, 12, first: 33, 14, 40, 21, step: 45) }
            if chunks > 13 { markWideWord(group, 13, first: 2, 28, 9, 35, step: 45) }
            if chunks > 14 { markWideWord(group, 14, first: 16, 42, 23, 4, step: 45) }
            if chunks > 15 { markWideWord(group, 15, first: 30, 11, 37, 18, step: 45) }
            if chunks > 16 { markWideWord(group, 16, first: 44, 25, 6, 32, step: 45) }
            if chunks > 17 { markWideWord(group, 17, first: 13, 39, 20, 1, step: 45) }
            if chunks > 18 { markWideWord(group, 18, first: 27, 8, 34, 15, step: 45) }
            if chunks > 19 { markWideWord(group, 19, first: 41, 22, 3, 29, step: 45) }
            if chunks > 20 { markWideWord(group, 20, first: 10, 36, 17, 43, step: 45) }
            if chunks > 21 { markWideWord(group, 21, first: 24, 5, 31, 12, step: 45) }
            if chunks > 22 { markWideWord(group, 22, first: 38, 19, 0, 26, step: 45) }
            if chunks > 23 { markWideWord(group, 23, first: 7, 33, 14, 40, step: 45) }
            if chunks > 24 { markWideWord(group, 24, first: 21, 2, 28, 9, step: 45) }
            if chunks > 25 { markWideWord(group, 25, first: 35, 16, 42, 23, step: 45) }
            if chunks > 26 { markWideWord(group, 26, first: 4, 30, 11, 37, step: 45) }
            if chunks > 27 { markWideWord(group, 27, first: 18, 44, 25, 6, step: 45) }
            if chunks > 28 { markWideWord(group, 28, first: 32, 13, 39, 20, step: 45) }
            if chunks > 29 { markWideWord(group, 29, first: 1, 27, 8, 34, step: 45) }
            if chunks > 30 { markWideWord(group, 30, first: 15, 41, 22, 3, step: 45) }
            if chunks > 31 { markWideWord(group, 31, first: 29, 10, 36, 17, step: 45) }
            if chunks > 32 { markWideWord(group, 32, first: 43, 24, 5, 31, step: 45) }
            if chunks > 33 { markWideWord(group, 33, first: 12, 38, 19, 0, step: 45) }
            if chunks > 34 { markWideWord(group, 34, first: 26, 7, 33, 14, step: 45) }
            if chunks > 35 { markWideWord(group, 35, first: 40, 21, 2, 28, step: 45) }
            if chunks > 36 { markWideWord(group, 36, first: 9, 35, 16, 42, step: 45) }
            if chunks > 37 { markWideWord(group, 37, first: 23, 4, 30, 11, step: 45) }
            if chunks > 38 { markWideWord(group, 38, first: 37, 18, 44, 25, step: 45) }
            if chunks > 39 { markWideWord(group, 39, first: 6, 32, 13, 39, step: 45) }
            if chunks > 40 { markWideWord(group, 40, first: 20, 1, 27, 8, step: 45) }
            if chunks > 41 { markWideWord(group, 41, first: 34, 15, 41, 22, step: 45) }
            if chunks > 42 { markWideWord(group, 42, first: 3, 29, 10, 36, step: 45) }
            if chunks > 43 { markWideWord(group, 43, first: 17, 43, 24, 5, step: 45) }
        case 47:
            if chunks > 0 { markWideWord(group, 0, first: 0, 30, 13, 43, step: 47) }
            if chunks > 1 { markWideWord(group, 1, first: 26, 9, 39, 22, step: 47) }
            if chunks > 2 { markWideWord(group, 2, first: 5, 35, 18, 1, step: 47) }
            if chunks > 3 { markWideWord(group, 3, first: 31, 14, 44, 27, step: 47) }
            if chunks > 4 { markWideWord(group, 4, first: 10, 40, 23, 6, step: 47) }
            if chunks > 5 { markWideWord(group, 5, first: 36, 19, 2, 32, step: 47) }
            if chunks > 6 { markWideWord(group, 6, first: 15, 45, 28, 11, step: 47) }
            if chunks > 7 { markWideWord(group, 7, first: 41, 24, 7, 37, step: 47) }
            if chunks > 8 { markWideWord(group, 8, first: 20, 3, 33, 16, step: 47) }
            if chunks > 9 { markWideWord(group, 9, first: 46, 29, 12, 42, step: 47) }
            if chunks > 10 { markWideWord(group, 10, first: 25, 8, 38, 21, step: 47) }
            if chunks > 11 { markWideWord(group, 11, first: 4, 34, 17, 0, step: 47) }
            if chunks > 12 { markWideWord(group, 12, first: 30, 13, 43, 26, step: 47) }
            if chunks > 13 { markWideWord(group, 13, first: 9, 39, 22, 5, step: 47) }
            if chunks > 14 { markWideWord(group, 14, first: 35, 18, 1, 31, step: 47) }
            if chunks > 15 { markWideWord(group, 15, first: 14, 44, 27, 10, step: 47) }
            if chunks > 16 { markWideWord(group, 16, first: 40, 23, 6, 36, step: 47) }
            if chunks > 17 { markWideWord(group, 17, first: 19, 2, 32, 15, step: 47) }
            if chunks > 18 { markWideWord(group, 18, first: 45, 28, 11, 41, step: 47) }
            if chunks > 19 { markWideWord(group, 19, first: 24, 7, 37, 20, step: 47) }
            if chunks > 20 { markWideWord(group, 20, first: 3, 33, 16, 46, step: 47) }
            if chunks > 21 { markWideWord(group, 21, first: 29, 12, 42, 25, step: 47) }
            if chunks > 22 { markWideWord(group, 22, first: 8, 38, 21, 4, step: 47) }
            if chunks > 23 { markWideWord(group, 23, first: 34, 17, 0, 30, step: 47) }
            if chunks > 24 { markWideWord(group, 24, first: 13, 43, 26, 9, step: 47) }
            if chunks > 25 { markWideWord(group, 25, first: 39, 22, 5, 35, step: 47) }
            if chunks > 26 { markWideWord(group, 26, first: 18, 1, 31, 14, step: 47) }
            if chunks > 27 { markWideWord(group, 27, first: 44, 27, 10, 40, step: 47) }
            if chunks > 28 { markWideWord(group, 28, first: 23, 6, 36, 19, step: 47) }
            if chunks > 29 { markWideWord(group, 29, first: 2, 32, 15, 45, step: 47) }
            if chunks > 30 { markWideWord(group, 30, first: 28, 11, 41, 24, step: 47) }
            if chunks > 31 { markWideWord(group, 31, first: 7, 37, 20, 3, step: 47) }
            if chunks > 32 { markWideWord(group, 32, first: 33, 16, 46, 29, step: 47) }
            if chunks > 33 { markWideWord(group, 33, first: 12, 42, 25, 8, step: 47) }
            if chunks > 34 { markWideWord(group, 34, first: 38, 21, 4, 34, step: 47) }
            if chunks > 35 { markWideWord(group, 35, first: 17, 0, 30, 13, step: 47) }
            if chunks > 36 { markWideWord(group, 36, first: 43, 26, 9, 39, step: 47) }
            if chunks > 37 { markWideWord(group, 37, first: 22, 5, 35, 18, step: 47) }
            if chunks > 38 { markWideWord(group, 38, first: 1, 31, 14, 44, step: 47) }
            if chunks > 39 { markWideWord(group, 39, first: 27, 10, 40, 23, step: 47) }
            if chunks > 40 { markWideWord(group, 40, first: 6, 36, 19, 2, step: 47) }
            if chunks > 41 { markWideWord(group, 41, first: 32, 15, 45, 28, step: 47) }
            if chunks > 42 { markWideWord(group, 42, first: 11, 41, 24, 7, step: 47) }
            if chunks > 43 { markWideWord(group, 43, first: 37, 20, 3, 33, step: 47) }
            if chunks > 44 { markWideWord(group, 44, first: 16, 46, 29, 12, step: 47) }
            if chunks > 45 { markWideWord(group, 45, first: 42, 25, 8, 38, step: 47) }
        default:
            preconditionFailure("Wide-dense marking requires an odd factor from 3 to 47")
        }
        // END GENERATED TAIL 256
    }
    #endif

    /// Each markWideWord call marks the multiples in one 256-bit chunk of the group
    /// individually and stores that chunk once. `first` holds the bit offset of the
    /// first multiple in, or after, each of its four 64-bit lanes.
    private func markWideGroups(of p: Int, _ sweep: Sweep) {
        let bytes = UnsafeMutableRawPointer(storage)
        var offset = sweep.start
        // BEGIN GENERATED DENSE 256
        switch p {
        case 3:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 2, 1, 0, step: 3)
                markWideWord(group, 1, first: 2, 1, 0, 2, step: 3)
                markWideWord(group, 2, first: 1, 0, 2, 1, step: 3)
                offset &+= sweep.stride
            }
        case 5:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 1, 2, 3, step: 5)
                markWideWord(group, 1, first: 4, 0, 1, 2, step: 5)
                markWideWord(group, 2, first: 3, 4, 0, 1, step: 5)
                markWideWord(group, 3, first: 2, 3, 4, 0, step: 5)
                markWideWord(group, 4, first: 1, 2, 3, 4, step: 5)
                offset &+= sweep.stride
            }
        case 7:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 6, 5, 4, step: 7)
                markWideWord(group, 1, first: 3, 2, 1, 0, step: 7)
                markWideWord(group, 2, first: 6, 5, 4, 3, step: 7)
                markWideWord(group, 3, first: 2, 1, 0, 6, step: 7)
                markWideWord(group, 4, first: 5, 4, 3, 2, step: 7)
                markWideWord(group, 5, first: 1, 0, 6, 5, step: 7)
                markWideWord(group, 6, first: 4, 3, 2, 1, step: 7)
                offset &+= sweep.stride
            }
        case 9:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 8, 7, 6, step: 9)
                markWideWord(group, 1, first: 5, 4, 3, 2, step: 9)
                markWideWord(group, 2, first: 1, 0, 8, 7, step: 9)
                markWideWord(group, 3, first: 6, 5, 4, 3, step: 9)
                markWideWord(group, 4, first: 2, 1, 0, 8, step: 9)
                markWideWord(group, 5, first: 7, 6, 5, 4, step: 9)
                markWideWord(group, 6, first: 3, 2, 1, 0, step: 9)
                markWideWord(group, 7, first: 8, 7, 6, 5, step: 9)
                markWideWord(group, 8, first: 4, 3, 2, 1, step: 9)
                offset &+= sweep.stride
            }
        case 11:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 2, 4, 6, step: 11)
                markWideWord(group, 1, first: 8, 10, 1, 3, step: 11)
                markWideWord(group, 2, first: 5, 7, 9, 0, step: 11)
                markWideWord(group, 3, first: 2, 4, 6, 8, step: 11)
                markWideWord(group, 4, first: 10, 1, 3, 5, step: 11)
                markWideWord(group, 5, first: 7, 9, 0, 2, step: 11)
                markWideWord(group, 6, first: 4, 6, 8, 10, step: 11)
                markWideWord(group, 7, first: 1, 3, 5, 7, step: 11)
                markWideWord(group, 8, first: 9, 0, 2, 4, step: 11)
                markWideWord(group, 9, first: 6, 8, 10, 1, step: 11)
                markWideWord(group, 10, first: 3, 5, 7, 9, step: 11)
                offset &+= sweep.stride
            }
        case 13:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 1, 2, 3, step: 13)
                markWideWord(group, 1, first: 4, 5, 6, 7, step: 13)
                markWideWord(group, 2, first: 8, 9, 10, 11, step: 13)
                markWideWord(group, 3, first: 12, 0, 1, 2, step: 13)
                markWideWord(group, 4, first: 3, 4, 5, 6, step: 13)
                markWideWord(group, 5, first: 7, 8, 9, 10, step: 13)
                markWideWord(group, 6, first: 11, 12, 0, 1, step: 13)
                markWideWord(group, 7, first: 2, 3, 4, 5, step: 13)
                markWideWord(group, 8, first: 6, 7, 8, 9, step: 13)
                markWideWord(group, 9, first: 10, 11, 12, 0, step: 13)
                markWideWord(group, 10, first: 1, 2, 3, 4, step: 13)
                markWideWord(group, 11, first: 5, 6, 7, 8, step: 13)
                markWideWord(group, 12, first: 9, 10, 11, 12, step: 13)
                offset &+= sweep.stride
            }
        case 15:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 11, 7, 3, step: 15)
                markWideWord(group, 1, first: 14, 10, 6, 2, step: 15)
                markWideWord(group, 2, first: 13, 9, 5, 1, step: 15)
                markWideWord(group, 3, first: 12, 8, 4, 0, step: 15)
                markWideWord(group, 4, first: 11, 7, 3, 14, step: 15)
                markWideWord(group, 5, first: 10, 6, 2, 13, step: 15)
                markWideWord(group, 6, first: 9, 5, 1, 12, step: 15)
                markWideWord(group, 7, first: 8, 4, 0, 11, step: 15)
                markWideWord(group, 8, first: 7, 3, 14, 10, step: 15)
                markWideWord(group, 9, first: 6, 2, 13, 9, step: 15)
                markWideWord(group, 10, first: 5, 1, 12, 8, step: 15)
                markWideWord(group, 11, first: 4, 0, 11, 7, step: 15)
                markWideWord(group, 12, first: 3, 14, 10, 6, step: 15)
                markWideWord(group, 13, first: 2, 13, 9, 5, step: 15)
                markWideWord(group, 14, first: 1, 12, 8, 4, step: 15)
                offset &+= sweep.stride
            }
        case 17:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 4, 8, 12, step: 17)
                markWideWord(group, 1, first: 16, 3, 7, 11, step: 17)
                markWideWord(group, 2, first: 15, 2, 6, 10, step: 17)
                markWideWord(group, 3, first: 14, 1, 5, 9, step: 17)
                markWideWord(group, 4, first: 13, 0, 4, 8, step: 17)
                markWideWord(group, 5, first: 12, 16, 3, 7, step: 17)
                markWideWord(group, 6, first: 11, 15, 2, 6, step: 17)
                markWideWord(group, 7, first: 10, 14, 1, 5, step: 17)
                markWideWord(group, 8, first: 9, 13, 0, 4, step: 17)
                markWideWord(group, 9, first: 8, 12, 16, 3, step: 17)
                markWideWord(group, 10, first: 7, 11, 15, 2, step: 17)
                markWideWord(group, 11, first: 6, 10, 14, 1, step: 17)
                markWideWord(group, 12, first: 5, 9, 13, 0, step: 17)
                markWideWord(group, 13, first: 4, 8, 12, 16, step: 17)
                markWideWord(group, 14, first: 3, 7, 11, 15, step: 17)
                markWideWord(group, 15, first: 2, 6, 10, 14, step: 17)
                markWideWord(group, 16, first: 1, 5, 9, 13, step: 17)
                offset &+= sweep.stride
            }
        case 19:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 12, 5, 17, step: 19)
                markWideWord(group, 1, first: 10, 3, 15, 8, step: 19)
                markWideWord(group, 2, first: 1, 13, 6, 18, step: 19)
                markWideWord(group, 3, first: 11, 4, 16, 9, step: 19)
                markWideWord(group, 4, first: 2, 14, 7, 0, step: 19)
                markWideWord(group, 5, first: 12, 5, 17, 10, step: 19)
                markWideWord(group, 6, first: 3, 15, 8, 1, step: 19)
                markWideWord(group, 7, first: 13, 6, 18, 11, step: 19)
                markWideWord(group, 8, first: 4, 16, 9, 2, step: 19)
                markWideWord(group, 9, first: 14, 7, 0, 12, step: 19)
                markWideWord(group, 10, first: 5, 17, 10, 3, step: 19)
                markWideWord(group, 11, first: 15, 8, 1, 13, step: 19)
                markWideWord(group, 12, first: 6, 18, 11, 4, step: 19)
                markWideWord(group, 13, first: 16, 9, 2, 14, step: 19)
                markWideWord(group, 14, first: 7, 0, 12, 5, step: 19)
                markWideWord(group, 15, first: 17, 10, 3, 15, step: 19)
                markWideWord(group, 16, first: 8, 1, 13, 6, step: 19)
                markWideWord(group, 17, first: 18, 11, 4, 16, step: 19)
                markWideWord(group, 18, first: 9, 2, 14, 7, step: 19)
                offset &+= sweep.stride
            }
        case 21:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 20, 19, 18, step: 21)
                markWideWord(group, 1, first: 17, 16, 15, 14, step: 21)
                markWideWord(group, 2, first: 13, 12, 11, 10, step: 21)
                markWideWord(group, 3, first: 9, 8, 7, 6, step: 21)
                markWideWord(group, 4, first: 5, 4, 3, 2, step: 21)
                markWideWord(group, 5, first: 1, 0, 20, 19, step: 21)
                markWideWord(group, 6, first: 18, 17, 16, 15, step: 21)
                markWideWord(group, 7, first: 14, 13, 12, 11, step: 21)
                markWideWord(group, 8, first: 10, 9, 8, 7, step: 21)
                markWideWord(group, 9, first: 6, 5, 4, 3, step: 21)
                markWideWord(group, 10, first: 2, 1, 0, 20, step: 21)
                markWideWord(group, 11, first: 19, 18, 17, 16, step: 21)
                markWideWord(group, 12, first: 15, 14, 13, 12, step: 21)
                markWideWord(group, 13, first: 11, 10, 9, 8, step: 21)
                markWideWord(group, 14, first: 7, 6, 5, 4, step: 21)
                markWideWord(group, 15, first: 3, 2, 1, 0, step: 21)
                markWideWord(group, 16, first: 20, 19, 18, 17, step: 21)
                markWideWord(group, 17, first: 16, 15, 14, 13, step: 21)
                markWideWord(group, 18, first: 12, 11, 10, 9, step: 21)
                markWideWord(group, 19, first: 8, 7, 6, 5, step: 21)
                markWideWord(group, 20, first: 4, 3, 2, 1, step: 21)
                offset &+= sweep.stride
            }
        case 23:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 5, 10, 15, step: 23)
                markWideWord(group, 1, first: 20, 2, 7, 12, step: 23)
                markWideWord(group, 2, first: 17, 22, 4, 9, step: 23)
                markWideWord(group, 3, first: 14, 19, 1, 6, step: 23)
                markWideWord(group, 4, first: 11, 16, 21, 3, step: 23)
                markWideWord(group, 5, first: 8, 13, 18, 0, step: 23)
                markWideWord(group, 6, first: 5, 10, 15, 20, step: 23)
                markWideWord(group, 7, first: 2, 7, 12, 17, step: 23)
                markWideWord(group, 8, first: 22, 4, 9, 14, step: 23)
                markWideWord(group, 9, first: 19, 1, 6, 11, step: 23)
                markWideWord(group, 10, first: 16, 21, 3, 8, step: 23)
                markWideWord(group, 11, first: 13, 18, 0, 5, step: 23)
                markWideWord(group, 12, first: 10, 15, 20, 2, step: 23)
                markWideWord(group, 13, first: 7, 12, 17, 22, step: 23)
                markWideWord(group, 14, first: 4, 9, 14, 19, step: 23)
                markWideWord(group, 15, first: 1, 6, 11, 16, step: 23)
                markWideWord(group, 16, first: 21, 3, 8, 13, step: 23)
                markWideWord(group, 17, first: 18, 0, 5, 10, step: 23)
                markWideWord(group, 18, first: 15, 20, 2, 7, step: 23)
                markWideWord(group, 19, first: 12, 17, 22, 4, step: 23)
                markWideWord(group, 20, first: 9, 14, 19, 1, step: 23)
                markWideWord(group, 21, first: 6, 11, 16, 21, step: 23)
                markWideWord(group, 22, first: 3, 8, 13, 18, step: 23)
                offset &+= sweep.stride
            }
        case 25:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 11, 22, 8, step: 25)
                markWideWord(group, 1, first: 19, 5, 16, 2, step: 25)
                markWideWord(group, 2, first: 13, 24, 10, 21, step: 25)
                markWideWord(group, 3, first: 7, 18, 4, 15, step: 25)
                markWideWord(group, 4, first: 1, 12, 23, 9, step: 25)
                markWideWord(group, 5, first: 20, 6, 17, 3, step: 25)
                markWideWord(group, 6, first: 14, 0, 11, 22, step: 25)
                markWideWord(group, 7, first: 8, 19, 5, 16, step: 25)
                markWideWord(group, 8, first: 2, 13, 24, 10, step: 25)
                markWideWord(group, 9, first: 21, 7, 18, 4, step: 25)
                markWideWord(group, 10, first: 15, 1, 12, 23, step: 25)
                markWideWord(group, 11, first: 9, 20, 6, 17, step: 25)
                markWideWord(group, 12, first: 3, 14, 0, 11, step: 25)
                markWideWord(group, 13, first: 22, 8, 19, 5, step: 25)
                markWideWord(group, 14, first: 16, 2, 13, 24, step: 25)
                markWideWord(group, 15, first: 10, 21, 7, 18, step: 25)
                markWideWord(group, 16, first: 4, 15, 1, 12, step: 25)
                markWideWord(group, 17, first: 23, 9, 20, 6, step: 25)
                markWideWord(group, 18, first: 17, 3, 14, 0, step: 25)
                markWideWord(group, 19, first: 11, 22, 8, 19, step: 25)
                markWideWord(group, 20, first: 5, 16, 2, 13, step: 25)
                markWideWord(group, 21, first: 24, 10, 21, 7, step: 25)
                markWideWord(group, 22, first: 18, 4, 15, 1, step: 25)
                markWideWord(group, 23, first: 12, 23, 9, 20, step: 25)
                markWideWord(group, 24, first: 6, 17, 3, 14, step: 25)
                offset &+= sweep.stride
            }
        case 27:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 17, 7, 24, step: 27)
                markWideWord(group, 1, first: 14, 4, 21, 11, step: 27)
                markWideWord(group, 2, first: 1, 18, 8, 25, step: 27)
                markWideWord(group, 3, first: 15, 5, 22, 12, step: 27)
                markWideWord(group, 4, first: 2, 19, 9, 26, step: 27)
                markWideWord(group, 5, first: 16, 6, 23, 13, step: 27)
                markWideWord(group, 6, first: 3, 20, 10, 0, step: 27)
                markWideWord(group, 7, first: 17, 7, 24, 14, step: 27)
                markWideWord(group, 8, first: 4, 21, 11, 1, step: 27)
                markWideWord(group, 9, first: 18, 8, 25, 15, step: 27)
                markWideWord(group, 10, first: 5, 22, 12, 2, step: 27)
                markWideWord(group, 11, first: 19, 9, 26, 16, step: 27)
                markWideWord(group, 12, first: 6, 23, 13, 3, step: 27)
                markWideWord(group, 13, first: 20, 10, 0, 17, step: 27)
                markWideWord(group, 14, first: 7, 24, 14, 4, step: 27)
                markWideWord(group, 15, first: 21, 11, 1, 18, step: 27)
                markWideWord(group, 16, first: 8, 25, 15, 5, step: 27)
                markWideWord(group, 17, first: 22, 12, 2, 19, step: 27)
                markWideWord(group, 18, first: 9, 26, 16, 6, step: 27)
                markWideWord(group, 19, first: 23, 13, 3, 20, step: 27)
                markWideWord(group, 20, first: 10, 0, 17, 7, step: 27)
                markWideWord(group, 21, first: 24, 14, 4, 21, step: 27)
                markWideWord(group, 22, first: 11, 1, 18, 8, step: 27)
                markWideWord(group, 23, first: 25, 15, 5, 22, step: 27)
                markWideWord(group, 24, first: 12, 2, 19, 9, step: 27)
                markWideWord(group, 25, first: 26, 16, 6, 23, step: 27)
                markWideWord(group, 26, first: 13, 3, 20, 10, step: 27)
                offset &+= sweep.stride
            }
        case 29:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 23, 17, 11, step: 29)
                markWideWord(group, 1, first: 5, 28, 22, 16, step: 29)
                markWideWord(group, 2, first: 10, 4, 27, 21, step: 29)
                markWideWord(group, 3, first: 15, 9, 3, 26, step: 29)
                markWideWord(group, 4, first: 20, 14, 8, 2, step: 29)
                markWideWord(group, 5, first: 25, 19, 13, 7, step: 29)
                markWideWord(group, 6, first: 1, 24, 18, 12, step: 29)
                markWideWord(group, 7, first: 6, 0, 23, 17, step: 29)
                markWideWord(group, 8, first: 11, 5, 28, 22, step: 29)
                markWideWord(group, 9, first: 16, 10, 4, 27, step: 29)
                markWideWord(group, 10, first: 21, 15, 9, 3, step: 29)
                markWideWord(group, 11, first: 26, 20, 14, 8, step: 29)
                markWideWord(group, 12, first: 2, 25, 19, 13, step: 29)
                markWideWord(group, 13, first: 7, 1, 24, 18, step: 29)
                markWideWord(group, 14, first: 12, 6, 0, 23, step: 29)
                markWideWord(group, 15, first: 17, 11, 5, 28, step: 29)
                markWideWord(group, 16, first: 22, 16, 10, 4, step: 29)
                markWideWord(group, 17, first: 27, 21, 15, 9, step: 29)
                markWideWord(group, 18, first: 3, 26, 20, 14, step: 29)
                markWideWord(group, 19, first: 8, 2, 25, 19, step: 29)
                markWideWord(group, 20, first: 13, 7, 1, 24, step: 29)
                markWideWord(group, 21, first: 18, 12, 6, 0, step: 29)
                markWideWord(group, 22, first: 23, 17, 11, 5, step: 29)
                markWideWord(group, 23, first: 28, 22, 16, 10, step: 29)
                markWideWord(group, 24, first: 4, 27, 21, 15, step: 29)
                markWideWord(group, 25, first: 9, 3, 26, 20, step: 29)
                markWideWord(group, 26, first: 14, 8, 2, 25, step: 29)
                markWideWord(group, 27, first: 19, 13, 7, 1, step: 29)
                markWideWord(group, 28, first: 24, 18, 12, 6, step: 29)
                offset &+= sweep.stride
            }
        case 31:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 29, 27, 25, step: 31)
                markWideWord(group, 1, first: 23, 21, 19, 17, step: 31)
                markWideWord(group, 2, first: 15, 13, 11, 9, step: 31)
                markWideWord(group, 3, first: 7, 5, 3, 1, step: 31)
                markWideWord(group, 4, first: 30, 28, 26, 24, step: 31)
                markWideWord(group, 5, first: 22, 20, 18, 16, step: 31)
                markWideWord(group, 6, first: 14, 12, 10, 8, step: 31)
                markWideWord(group, 7, first: 6, 4, 2, 0, step: 31)
                markWideWord(group, 8, first: 29, 27, 25, 23, step: 31)
                markWideWord(group, 9, first: 21, 19, 17, 15, step: 31)
                markWideWord(group, 10, first: 13, 11, 9, 7, step: 31)
                markWideWord(group, 11, first: 5, 3, 1, 30, step: 31)
                markWideWord(group, 12, first: 28, 26, 24, 22, step: 31)
                markWideWord(group, 13, first: 20, 18, 16, 14, step: 31)
                markWideWord(group, 14, first: 12, 10, 8, 6, step: 31)
                markWideWord(group, 15, first: 4, 2, 0, 29, step: 31)
                markWideWord(group, 16, first: 27, 25, 23, 21, step: 31)
                markWideWord(group, 17, first: 19, 17, 15, 13, step: 31)
                markWideWord(group, 18, first: 11, 9, 7, 5, step: 31)
                markWideWord(group, 19, first: 3, 1, 30, 28, step: 31)
                markWideWord(group, 20, first: 26, 24, 22, 20, step: 31)
                markWideWord(group, 21, first: 18, 16, 14, 12, step: 31)
                markWideWord(group, 22, first: 10, 8, 6, 4, step: 31)
                markWideWord(group, 23, first: 2, 0, 29, 27, step: 31)
                markWideWord(group, 24, first: 25, 23, 21, 19, step: 31)
                markWideWord(group, 25, first: 17, 15, 13, 11, step: 31)
                markWideWord(group, 26, first: 9, 7, 5, 3, step: 31)
                markWideWord(group, 27, first: 1, 30, 28, 26, step: 31)
                markWideWord(group, 28, first: 24, 22, 20, 18, step: 31)
                markWideWord(group, 29, first: 16, 14, 12, 10, step: 31)
                markWideWord(group, 30, first: 8, 6, 4, 2, step: 31)
                offset &+= sweep.stride
            }
        case 33:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 2, 4, 6, step: 33)
                markWideWord(group, 1, first: 8, 10, 12, 14, step: 33)
                markWideWord(group, 2, first: 16, 18, 20, 22, step: 33)
                markWideWord(group, 3, first: 24, 26, 28, 30, step: 33)
                markWideWord(group, 4, first: 32, 1, 3, 5, step: 33)
                markWideWord(group, 5, first: 7, 9, 11, 13, step: 33)
                markWideWord(group, 6, first: 15, 17, 19, 21, step: 33)
                markWideWord(group, 7, first: 23, 25, 27, 29, step: 33)
                markWideWord(group, 8, first: 31, 0, 2, 4, step: 33)
                markWideWord(group, 9, first: 6, 8, 10, 12, step: 33)
                markWideWord(group, 10, first: 14, 16, 18, 20, step: 33)
                markWideWord(group, 11, first: 22, 24, 26, 28, step: 33)
                markWideWord(group, 12, first: 30, 32, 1, 3, step: 33)
                markWideWord(group, 13, first: 5, 7, 9, 11, step: 33)
                markWideWord(group, 14, first: 13, 15, 17, 19, step: 33)
                markWideWord(group, 15, first: 21, 23, 25, 27, step: 33)
                markWideWord(group, 16, first: 29, 31, 0, 2, step: 33)
                markWideWord(group, 17, first: 4, 6, 8, 10, step: 33)
                markWideWord(group, 18, first: 12, 14, 16, 18, step: 33)
                markWideWord(group, 19, first: 20, 22, 24, 26, step: 33)
                markWideWord(group, 20, first: 28, 30, 32, 1, step: 33)
                markWideWord(group, 21, first: 3, 5, 7, 9, step: 33)
                markWideWord(group, 22, first: 11, 13, 15, 17, step: 33)
                markWideWord(group, 23, first: 19, 21, 23, 25, step: 33)
                markWideWord(group, 24, first: 27, 29, 31, 0, step: 33)
                markWideWord(group, 25, first: 2, 4, 6, 8, step: 33)
                markWideWord(group, 26, first: 10, 12, 14, 16, step: 33)
                markWideWord(group, 27, first: 18, 20, 22, 24, step: 33)
                markWideWord(group, 28, first: 26, 28, 30, 32, step: 33)
                markWideWord(group, 29, first: 1, 3, 5, 7, step: 33)
                markWideWord(group, 30, first: 9, 11, 13, 15, step: 33)
                markWideWord(group, 31, first: 17, 19, 21, 23, step: 33)
                markWideWord(group, 32, first: 25, 27, 29, 31, step: 33)
                offset &+= sweep.stride
            }
        case 35:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 6, 12, 18, step: 35)
                markWideWord(group, 1, first: 24, 30, 1, 7, step: 35)
                markWideWord(group, 2, first: 13, 19, 25, 31, step: 35)
                markWideWord(group, 3, first: 2, 8, 14, 20, step: 35)
                markWideWord(group, 4, first: 26, 32, 3, 9, step: 35)
                markWideWord(group, 5, first: 15, 21, 27, 33, step: 35)
                markWideWord(group, 6, first: 4, 10, 16, 22, step: 35)
                markWideWord(group, 7, first: 28, 34, 5, 11, step: 35)
                markWideWord(group, 8, first: 17, 23, 29, 0, step: 35)
                markWideWord(group, 9, first: 6, 12, 18, 24, step: 35)
                markWideWord(group, 10, first: 30, 1, 7, 13, step: 35)
                markWideWord(group, 11, first: 19, 25, 31, 2, step: 35)
                markWideWord(group, 12, first: 8, 14, 20, 26, step: 35)
                markWideWord(group, 13, first: 32, 3, 9, 15, step: 35)
                markWideWord(group, 14, first: 21, 27, 33, 4, step: 35)
                markWideWord(group, 15, first: 10, 16, 22, 28, step: 35)
                markWideWord(group, 16, first: 34, 5, 11, 17, step: 35)
                markWideWord(group, 17, first: 23, 29, 0, 6, step: 35)
                markWideWord(group, 18, first: 12, 18, 24, 30, step: 35)
                markWideWord(group, 19, first: 1, 7, 13, 19, step: 35)
                markWideWord(group, 20, first: 25, 31, 2, 8, step: 35)
                markWideWord(group, 21, first: 14, 20, 26, 32, step: 35)
                markWideWord(group, 22, first: 3, 9, 15, 21, step: 35)
                markWideWord(group, 23, first: 27, 33, 4, 10, step: 35)
                markWideWord(group, 24, first: 16, 22, 28, 34, step: 35)
                markWideWord(group, 25, first: 5, 11, 17, 23, step: 35)
                markWideWord(group, 26, first: 29, 0, 6, 12, step: 35)
                markWideWord(group, 27, first: 18, 24, 30, 1, step: 35)
                markWideWord(group, 28, first: 7, 13, 19, 25, step: 35)
                markWideWord(group, 29, first: 31, 2, 8, 14, step: 35)
                markWideWord(group, 30, first: 20, 26, 32, 3, step: 35)
                markWideWord(group, 31, first: 9, 15, 21, 27, step: 35)
                markWideWord(group, 32, first: 33, 4, 10, 16, step: 35)
                markWideWord(group, 33, first: 22, 28, 34, 5, step: 35)
                markWideWord(group, 34, first: 11, 17, 23, 29, step: 35)
                offset &+= sweep.stride
            }
        case 37:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 10, 20, 30, step: 37)
                markWideWord(group, 1, first: 3, 13, 23, 33, step: 37)
                markWideWord(group, 2, first: 6, 16, 26, 36, step: 37)
                markWideWord(group, 3, first: 9, 19, 29, 2, step: 37)
                markWideWord(group, 4, first: 12, 22, 32, 5, step: 37)
                markWideWord(group, 5, first: 15, 25, 35, 8, step: 37)
                markWideWord(group, 6, first: 18, 28, 1, 11, step: 37)
                markWideWord(group, 7, first: 21, 31, 4, 14, step: 37)
                markWideWord(group, 8, first: 24, 34, 7, 17, step: 37)
                markWideWord(group, 9, first: 27, 0, 10, 20, step: 37)
                markWideWord(group, 10, first: 30, 3, 13, 23, step: 37)
                markWideWord(group, 11, first: 33, 6, 16, 26, step: 37)
                markWideWord(group, 12, first: 36, 9, 19, 29, step: 37)
                markWideWord(group, 13, first: 2, 12, 22, 32, step: 37)
                markWideWord(group, 14, first: 5, 15, 25, 35, step: 37)
                markWideWord(group, 15, first: 8, 18, 28, 1, step: 37)
                markWideWord(group, 16, first: 11, 21, 31, 4, step: 37)
                markWideWord(group, 17, first: 14, 24, 34, 7, step: 37)
                markWideWord(group, 18, first: 17, 27, 0, 10, step: 37)
                markWideWord(group, 19, first: 20, 30, 3, 13, step: 37)
                markWideWord(group, 20, first: 23, 33, 6, 16, step: 37)
                markWideWord(group, 21, first: 26, 36, 9, 19, step: 37)
                markWideWord(group, 22, first: 29, 2, 12, 22, step: 37)
                markWideWord(group, 23, first: 32, 5, 15, 25, step: 37)
                markWideWord(group, 24, first: 35, 8, 18, 28, step: 37)
                markWideWord(group, 25, first: 1, 11, 21, 31, step: 37)
                markWideWord(group, 26, first: 4, 14, 24, 34, step: 37)
                markWideWord(group, 27, first: 7, 17, 27, 0, step: 37)
                markWideWord(group, 28, first: 10, 20, 30, 3, step: 37)
                markWideWord(group, 29, first: 13, 23, 33, 6, step: 37)
                markWideWord(group, 30, first: 16, 26, 36, 9, step: 37)
                markWideWord(group, 31, first: 19, 29, 2, 12, step: 37)
                markWideWord(group, 32, first: 22, 32, 5, 15, step: 37)
                markWideWord(group, 33, first: 25, 35, 8, 18, step: 37)
                markWideWord(group, 34, first: 28, 1, 11, 21, step: 37)
                markWideWord(group, 35, first: 31, 4, 14, 24, step: 37)
                markWideWord(group, 36, first: 34, 7, 17, 27, step: 37)
                offset &+= sweep.stride
            }
        case 39:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 14, 28, 3, step: 39)
                markWideWord(group, 1, first: 17, 31, 6, 20, step: 39)
                markWideWord(group, 2, first: 34, 9, 23, 37, step: 39)
                markWideWord(group, 3, first: 12, 26, 1, 15, step: 39)
                markWideWord(group, 4, first: 29, 4, 18, 32, step: 39)
                markWideWord(group, 5, first: 7, 21, 35, 10, step: 39)
                markWideWord(group, 6, first: 24, 38, 13, 27, step: 39)
                markWideWord(group, 7, first: 2, 16, 30, 5, step: 39)
                markWideWord(group, 8, first: 19, 33, 8, 22, step: 39)
                markWideWord(group, 9, first: 36, 11, 25, 0, step: 39)
                markWideWord(group, 10, first: 14, 28, 3, 17, step: 39)
                markWideWord(group, 11, first: 31, 6, 20, 34, step: 39)
                markWideWord(group, 12, first: 9, 23, 37, 12, step: 39)
                markWideWord(group, 13, first: 26, 1, 15, 29, step: 39)
                markWideWord(group, 14, first: 4, 18, 32, 7, step: 39)
                markWideWord(group, 15, first: 21, 35, 10, 24, step: 39)
                markWideWord(group, 16, first: 38, 13, 27, 2, step: 39)
                markWideWord(group, 17, first: 16, 30, 5, 19, step: 39)
                markWideWord(group, 18, first: 33, 8, 22, 36, step: 39)
                markWideWord(group, 19, first: 11, 25, 0, 14, step: 39)
                markWideWord(group, 20, first: 28, 3, 17, 31, step: 39)
                markWideWord(group, 21, first: 6, 20, 34, 9, step: 39)
                markWideWord(group, 22, first: 23, 37, 12, 26, step: 39)
                markWideWord(group, 23, first: 1, 15, 29, 4, step: 39)
                markWideWord(group, 24, first: 18, 32, 7, 21, step: 39)
                markWideWord(group, 25, first: 35, 10, 24, 38, step: 39)
                markWideWord(group, 26, first: 13, 27, 2, 16, step: 39)
                markWideWord(group, 27, first: 30, 5, 19, 33, step: 39)
                markWideWord(group, 28, first: 8, 22, 36, 11, step: 39)
                markWideWord(group, 29, first: 25, 0, 14, 28, step: 39)
                markWideWord(group, 30, first: 3, 17, 31, 6, step: 39)
                markWideWord(group, 31, first: 20, 34, 9, 23, step: 39)
                markWideWord(group, 32, first: 37, 12, 26, 1, step: 39)
                markWideWord(group, 33, first: 15, 29, 4, 18, step: 39)
                markWideWord(group, 34, first: 32, 7, 21, 35, step: 39)
                markWideWord(group, 35, first: 10, 24, 38, 13, step: 39)
                markWideWord(group, 36, first: 27, 2, 16, 30, step: 39)
                markWideWord(group, 37, first: 5, 19, 33, 8, step: 39)
                markWideWord(group, 38, first: 22, 36, 11, 25, step: 39)
                offset &+= sweep.stride
            }
        case 41:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 18, 36, 13, step: 41)
                markWideWord(group, 1, first: 31, 8, 26, 3, step: 41)
                markWideWord(group, 2, first: 21, 39, 16, 34, step: 41)
                markWideWord(group, 3, first: 11, 29, 6, 24, step: 41)
                markWideWord(group, 4, first: 1, 19, 37, 14, step: 41)
                markWideWord(group, 5, first: 32, 9, 27, 4, step: 41)
                markWideWord(group, 6, first: 22, 40, 17, 35, step: 41)
                markWideWord(group, 7, first: 12, 30, 7, 25, step: 41)
                markWideWord(group, 8, first: 2, 20, 38, 15, step: 41)
                markWideWord(group, 9, first: 33, 10, 28, 5, step: 41)
                markWideWord(group, 10, first: 23, 0, 18, 36, step: 41)
                markWideWord(group, 11, first: 13, 31, 8, 26, step: 41)
                markWideWord(group, 12, first: 3, 21, 39, 16, step: 41)
                markWideWord(group, 13, first: 34, 11, 29, 6, step: 41)
                markWideWord(group, 14, first: 24, 1, 19, 37, step: 41)
                markWideWord(group, 15, first: 14, 32, 9, 27, step: 41)
                markWideWord(group, 16, first: 4, 22, 40, 17, step: 41)
                markWideWord(group, 17, first: 35, 12, 30, 7, step: 41)
                markWideWord(group, 18, first: 25, 2, 20, 38, step: 41)
                markWideWord(group, 19, first: 15, 33, 10, 28, step: 41)
                markWideWord(group, 20, first: 5, 23, 0, 18, step: 41)
                markWideWord(group, 21, first: 36, 13, 31, 8, step: 41)
                markWideWord(group, 22, first: 26, 3, 21, 39, step: 41)
                markWideWord(group, 23, first: 16, 34, 11, 29, step: 41)
                markWideWord(group, 24, first: 6, 24, 1, 19, step: 41)
                markWideWord(group, 25, first: 37, 14, 32, 9, step: 41)
                markWideWord(group, 26, first: 27, 4, 22, 40, step: 41)
                markWideWord(group, 27, first: 17, 35, 12, 30, step: 41)
                markWideWord(group, 28, first: 7, 25, 2, 20, step: 41)
                markWideWord(group, 29, first: 38, 15, 33, 10, step: 41)
                markWideWord(group, 30, first: 28, 5, 23, 0, step: 41)
                markWideWord(group, 31, first: 18, 36, 13, 31, step: 41)
                markWideWord(group, 32, first: 8, 26, 3, 21, step: 41)
                markWideWord(group, 33, first: 39, 16, 34, 11, step: 41)
                markWideWord(group, 34, first: 29, 6, 24, 1, step: 41)
                markWideWord(group, 35, first: 19, 37, 14, 32, step: 41)
                markWideWord(group, 36, first: 9, 27, 4, 22, step: 41)
                markWideWord(group, 37, first: 40, 17, 35, 12, step: 41)
                markWideWord(group, 38, first: 30, 7, 25, 2, step: 41)
                markWideWord(group, 39, first: 20, 38, 15, 33, step: 41)
                markWideWord(group, 40, first: 10, 28, 5, 23, step: 41)
                offset &+= sweep.stride
            }
        case 43:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 22, 1, 23, step: 43)
                markWideWord(group, 1, first: 2, 24, 3, 25, step: 43)
                markWideWord(group, 2, first: 4, 26, 5, 27, step: 43)
                markWideWord(group, 3, first: 6, 28, 7, 29, step: 43)
                markWideWord(group, 4, first: 8, 30, 9, 31, step: 43)
                markWideWord(group, 5, first: 10, 32, 11, 33, step: 43)
                markWideWord(group, 6, first: 12, 34, 13, 35, step: 43)
                markWideWord(group, 7, first: 14, 36, 15, 37, step: 43)
                markWideWord(group, 8, first: 16, 38, 17, 39, step: 43)
                markWideWord(group, 9, first: 18, 40, 19, 41, step: 43)
                markWideWord(group, 10, first: 20, 42, 21, 0, step: 43)
                markWideWord(group, 11, first: 22, 1, 23, 2, step: 43)
                markWideWord(group, 12, first: 24, 3, 25, 4, step: 43)
                markWideWord(group, 13, first: 26, 5, 27, 6, step: 43)
                markWideWord(group, 14, first: 28, 7, 29, 8, step: 43)
                markWideWord(group, 15, first: 30, 9, 31, 10, step: 43)
                markWideWord(group, 16, first: 32, 11, 33, 12, step: 43)
                markWideWord(group, 17, first: 34, 13, 35, 14, step: 43)
                markWideWord(group, 18, first: 36, 15, 37, 16, step: 43)
                markWideWord(group, 19, first: 38, 17, 39, 18, step: 43)
                markWideWord(group, 20, first: 40, 19, 41, 20, step: 43)
                markWideWord(group, 21, first: 42, 21, 0, 22, step: 43)
                markWideWord(group, 22, first: 1, 23, 2, 24, step: 43)
                markWideWord(group, 23, first: 3, 25, 4, 26, step: 43)
                markWideWord(group, 24, first: 5, 27, 6, 28, step: 43)
                markWideWord(group, 25, first: 7, 29, 8, 30, step: 43)
                markWideWord(group, 26, first: 9, 31, 10, 32, step: 43)
                markWideWord(group, 27, first: 11, 33, 12, 34, step: 43)
                markWideWord(group, 28, first: 13, 35, 14, 36, step: 43)
                markWideWord(group, 29, first: 15, 37, 16, 38, step: 43)
                markWideWord(group, 30, first: 17, 39, 18, 40, step: 43)
                markWideWord(group, 31, first: 19, 41, 20, 42, step: 43)
                markWideWord(group, 32, first: 21, 0, 22, 1, step: 43)
                markWideWord(group, 33, first: 23, 2, 24, 3, step: 43)
                markWideWord(group, 34, first: 25, 4, 26, 5, step: 43)
                markWideWord(group, 35, first: 27, 6, 28, 7, step: 43)
                markWideWord(group, 36, first: 29, 8, 30, 9, step: 43)
                markWideWord(group, 37, first: 31, 10, 32, 11, step: 43)
                markWideWord(group, 38, first: 33, 12, 34, 13, step: 43)
                markWideWord(group, 39, first: 35, 14, 36, 15, step: 43)
                markWideWord(group, 40, first: 37, 16, 38, 17, step: 43)
                markWideWord(group, 41, first: 39, 18, 40, 19, step: 43)
                markWideWord(group, 42, first: 41, 20, 42, 21, step: 43)
                offset &+= sweep.stride
            }
        case 45:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 26, 7, 33, step: 45)
                markWideWord(group, 1, first: 14, 40, 21, 2, step: 45)
                markWideWord(group, 2, first: 28, 9, 35, 16, step: 45)
                markWideWord(group, 3, first: 42, 23, 4, 30, step: 45)
                markWideWord(group, 4, first: 11, 37, 18, 44, step: 45)
                markWideWord(group, 5, first: 25, 6, 32, 13, step: 45)
                markWideWord(group, 6, first: 39, 20, 1, 27, step: 45)
                markWideWord(group, 7, first: 8, 34, 15, 41, step: 45)
                markWideWord(group, 8, first: 22, 3, 29, 10, step: 45)
                markWideWord(group, 9, first: 36, 17, 43, 24, step: 45)
                markWideWord(group, 10, first: 5, 31, 12, 38, step: 45)
                markWideWord(group, 11, first: 19, 0, 26, 7, step: 45)
                markWideWord(group, 12, first: 33, 14, 40, 21, step: 45)
                markWideWord(group, 13, first: 2, 28, 9, 35, step: 45)
                markWideWord(group, 14, first: 16, 42, 23, 4, step: 45)
                markWideWord(group, 15, first: 30, 11, 37, 18, step: 45)
                markWideWord(group, 16, first: 44, 25, 6, 32, step: 45)
                markWideWord(group, 17, first: 13, 39, 20, 1, step: 45)
                markWideWord(group, 18, first: 27, 8, 34, 15, step: 45)
                markWideWord(group, 19, first: 41, 22, 3, 29, step: 45)
                markWideWord(group, 20, first: 10, 36, 17, 43, step: 45)
                markWideWord(group, 21, first: 24, 5, 31, 12, step: 45)
                markWideWord(group, 22, first: 38, 19, 0, 26, step: 45)
                markWideWord(group, 23, first: 7, 33, 14, 40, step: 45)
                markWideWord(group, 24, first: 21, 2, 28, 9, step: 45)
                markWideWord(group, 25, first: 35, 16, 42, 23, step: 45)
                markWideWord(group, 26, first: 4, 30, 11, 37, step: 45)
                markWideWord(group, 27, first: 18, 44, 25, 6, step: 45)
                markWideWord(group, 28, first: 32, 13, 39, 20, step: 45)
                markWideWord(group, 29, first: 1, 27, 8, 34, step: 45)
                markWideWord(group, 30, first: 15, 41, 22, 3, step: 45)
                markWideWord(group, 31, first: 29, 10, 36, 17, step: 45)
                markWideWord(group, 32, first: 43, 24, 5, 31, step: 45)
                markWideWord(group, 33, first: 12, 38, 19, 0, step: 45)
                markWideWord(group, 34, first: 26, 7, 33, 14, step: 45)
                markWideWord(group, 35, first: 40, 21, 2, 28, step: 45)
                markWideWord(group, 36, first: 9, 35, 16, 42, step: 45)
                markWideWord(group, 37, first: 23, 4, 30, 11, step: 45)
                markWideWord(group, 38, first: 37, 18, 44, 25, step: 45)
                markWideWord(group, 39, first: 6, 32, 13, 39, step: 45)
                markWideWord(group, 40, first: 20, 1, 27, 8, step: 45)
                markWideWord(group, 41, first: 34, 15, 41, 22, step: 45)
                markWideWord(group, 42, first: 3, 29, 10, 36, step: 45)
                markWideWord(group, 43, first: 17, 43, 24, 5, step: 45)
                markWideWord(group, 44, first: 31, 12, 38, 19, step: 45)
                offset &+= sweep.stride
            }
        case 47:
            while offset != sweep.stop {
                let group = bytes + offset
                markWideWord(group, 0, first: 0, 30, 13, 43, step: 47)
                markWideWord(group, 1, first: 26, 9, 39, 22, step: 47)
                markWideWord(group, 2, first: 5, 35, 18, 1, step: 47)
                markWideWord(group, 3, first: 31, 14, 44, 27, step: 47)
                markWideWord(group, 4, first: 10, 40, 23, 6, step: 47)
                markWideWord(group, 5, first: 36, 19, 2, 32, step: 47)
                markWideWord(group, 6, first: 15, 45, 28, 11, step: 47)
                markWideWord(group, 7, first: 41, 24, 7, 37, step: 47)
                markWideWord(group, 8, first: 20, 3, 33, 16, step: 47)
                markWideWord(group, 9, first: 46, 29, 12, 42, step: 47)
                markWideWord(group, 10, first: 25, 8, 38, 21, step: 47)
                markWideWord(group, 11, first: 4, 34, 17, 0, step: 47)
                markWideWord(group, 12, first: 30, 13, 43, 26, step: 47)
                markWideWord(group, 13, first: 9, 39, 22, 5, step: 47)
                markWideWord(group, 14, first: 35, 18, 1, 31, step: 47)
                markWideWord(group, 15, first: 14, 44, 27, 10, step: 47)
                markWideWord(group, 16, first: 40, 23, 6, 36, step: 47)
                markWideWord(group, 17, first: 19, 2, 32, 15, step: 47)
                markWideWord(group, 18, first: 45, 28, 11, 41, step: 47)
                markWideWord(group, 19, first: 24, 7, 37, 20, step: 47)
                markWideWord(group, 20, first: 3, 33, 16, 46, step: 47)
                markWideWord(group, 21, first: 29, 12, 42, 25, step: 47)
                markWideWord(group, 22, first: 8, 38, 21, 4, step: 47)
                markWideWord(group, 23, first: 34, 17, 0, 30, step: 47)
                markWideWord(group, 24, first: 13, 43, 26, 9, step: 47)
                markWideWord(group, 25, first: 39, 22, 5, 35, step: 47)
                markWideWord(group, 26, first: 18, 1, 31, 14, step: 47)
                markWideWord(group, 27, first: 44, 27, 10, 40, step: 47)
                markWideWord(group, 28, first: 23, 6, 36, 19, step: 47)
                markWideWord(group, 29, first: 2, 32, 15, 45, step: 47)
                markWideWord(group, 30, first: 28, 11, 41, 24, step: 47)
                markWideWord(group, 31, first: 7, 37, 20, 3, step: 47)
                markWideWord(group, 32, first: 33, 16, 46, 29, step: 47)
                markWideWord(group, 33, first: 12, 42, 25, 8, step: 47)
                markWideWord(group, 34, first: 38, 21, 4, 34, step: 47)
                markWideWord(group, 35, first: 17, 0, 30, 13, step: 47)
                markWideWord(group, 36, first: 43, 26, 9, 39, step: 47)
                markWideWord(group, 37, first: 22, 5, 35, 18, step: 47)
                markWideWord(group, 38, first: 1, 31, 14, 44, step: 47)
                markWideWord(group, 39, first: 27, 10, 40, 23, step: 47)
                markWideWord(group, 40, first: 6, 36, 19, 2, step: 47)
                markWideWord(group, 41, first: 32, 15, 45, 28, step: 47)
                markWideWord(group, 42, first: 11, 41, 24, 7, step: 47)
                markWideWord(group, 43, first: 37, 20, 3, 33, step: 47)
                markWideWord(group, 44, first: 16, 46, 29, 12, step: 47)
                markWideWord(group, 45, first: 42, 25, 8, 38, step: 47)
                markWideWord(group, 46, first: 21, 4, 34, 17, step: 47)
                offset &+= sweep.stride
            }
        default:
            preconditionFailure("Wide-dense marking requires an odd factor from 3 to 47")
        }
        // END GENERATED DENSE 256
    }

    /// Each markWord call marks the multiples in one 64-bit word of the group
    /// individually and stores that word once. `first` is the bit offset of that
    /// word's first multiple.
    private func markWordGroups(of p: Int, _ sweep: Sweep) {
        let bytes = UnsafeMutableRawPointer(storage)
        var offset = sweep.start
        // BEGIN GENERATED DENSE 64
        switch p {
        case 49:
            while offset != sweep.stop {
                let group = bytes + offset
                markWord(group, 0, first: 0, step: 49)
                markWord(group, 1, first: 34, step: 49)
                markWord(group, 2, first: 19, step: 49)
                markWord(group, 3, first: 4, step: 49)
                markWord(group, 4, first: 38, step: 49)
                markWord(group, 5, first: 23, step: 49)
                markWord(group, 6, first: 8, step: 49)
                markWord(group, 7, first: 42, step: 49)
                markWord(group, 8, first: 27, step: 49)
                markWord(group, 9, first: 12, step: 49)
                markWord(group, 10, first: 46, step: 49)
                markWord(group, 11, first: 31, step: 49)
                markWord(group, 12, first: 16, step: 49)
                markWord(group, 13, first: 1, step: 49)
                markWord(group, 14, first: 35, step: 49)
                markWord(group, 15, first: 20, step: 49)
                markWord(group, 16, first: 5, step: 49)
                markWord(group, 17, first: 39, step: 49)
                markWord(group, 18, first: 24, step: 49)
                markWord(group, 19, first: 9, step: 49)
                markWord(group, 20, first: 43, step: 49)
                markWord(group, 21, first: 28, step: 49)
                markWord(group, 22, first: 13, step: 49)
                markWord(group, 23, first: 47, step: 49)
                markWord(group, 24, first: 32, step: 49)
                markWord(group, 25, first: 17, step: 49)
                markWord(group, 26, first: 2, step: 49)
                markWord(group, 27, first: 36, step: 49)
                markWord(group, 28, first: 21, step: 49)
                markWord(group, 29, first: 6, step: 49)
                markWord(group, 30, first: 40, step: 49)
                markWord(group, 31, first: 25, step: 49)
                markWord(group, 32, first: 10, step: 49)
                markWord(group, 33, first: 44, step: 49)
                markWord(group, 34, first: 29, step: 49)
                markWord(group, 35, first: 14, step: 49)
                markWord(group, 36, first: 48, step: 49)
                markWord(group, 37, first: 33, step: 49)
                markWord(group, 38, first: 18, step: 49)
                markWord(group, 39, first: 3, step: 49)
                markWord(group, 40, first: 37, step: 49)
                markWord(group, 41, first: 22, step: 49)
                markWord(group, 42, first: 7, step: 49)
                markWord(group, 43, first: 41, step: 49)
                markWord(group, 44, first: 26, step: 49)
                markWord(group, 45, first: 11, step: 49)
                markWord(group, 46, first: 45, step: 49)
                markWord(group, 47, first: 30, step: 49)
                markWord(group, 48, first: 15, step: 49)
                offset &+= sweep.stride
            }
        case 51:
            while offset != sweep.stop {
                let group = bytes + offset
                markWord(group, 0, first: 0, step: 51)
                markWord(group, 1, first: 38, step: 51)
                markWord(group, 2, first: 25, step: 51)
                markWord(group, 3, first: 12, step: 51)
                markWord(group, 4, first: 50, step: 51)
                markWord(group, 5, first: 37, step: 51)
                markWord(group, 6, first: 24, step: 51)
                markWord(group, 7, first: 11, step: 51)
                markWord(group, 8, first: 49, step: 51)
                markWord(group, 9, first: 36, step: 51)
                markWord(group, 10, first: 23, step: 51)
                markWord(group, 11, first: 10, step: 51)
                markWord(group, 12, first: 48, step: 51)
                markWord(group, 13, first: 35, step: 51)
                markWord(group, 14, first: 22, step: 51)
                markWord(group, 15, first: 9, step: 51)
                markWord(group, 16, first: 47, step: 51)
                markWord(group, 17, first: 34, step: 51)
                markWord(group, 18, first: 21, step: 51)
                markWord(group, 19, first: 8, step: 51)
                markWord(group, 20, first: 46, step: 51)
                markWord(group, 21, first: 33, step: 51)
                markWord(group, 22, first: 20, step: 51)
                markWord(group, 23, first: 7, step: 51)
                markWord(group, 24, first: 45, step: 51)
                markWord(group, 25, first: 32, step: 51)
                markWord(group, 26, first: 19, step: 51)
                markWord(group, 27, first: 6, step: 51)
                markWord(group, 28, first: 44, step: 51)
                markWord(group, 29, first: 31, step: 51)
                markWord(group, 30, first: 18, step: 51)
                markWord(group, 31, first: 5, step: 51)
                markWord(group, 32, first: 43, step: 51)
                markWord(group, 33, first: 30, step: 51)
                markWord(group, 34, first: 17, step: 51)
                markWord(group, 35, first: 4, step: 51)
                markWord(group, 36, first: 42, step: 51)
                markWord(group, 37, first: 29, step: 51)
                markWord(group, 38, first: 16, step: 51)
                markWord(group, 39, first: 3, step: 51)
                markWord(group, 40, first: 41, step: 51)
                markWord(group, 41, first: 28, step: 51)
                markWord(group, 42, first: 15, step: 51)
                markWord(group, 43, first: 2, step: 51)
                markWord(group, 44, first: 40, step: 51)
                markWord(group, 45, first: 27, step: 51)
                markWord(group, 46, first: 14, step: 51)
                markWord(group, 47, first: 1, step: 51)
                markWord(group, 48, first: 39, step: 51)
                markWord(group, 49, first: 26, step: 51)
                markWord(group, 50, first: 13, step: 51)
                offset &+= sweep.stride
            }
        case 53:
            while offset != sweep.stop {
                let group = bytes + offset
                markWord(group, 0, first: 0, step: 53)
                markWord(group, 1, first: 42, step: 53)
                markWord(group, 2, first: 31, step: 53)
                markWord(group, 3, first: 20, step: 53)
                markWord(group, 4, first: 9, step: 53)
                markWord(group, 5, first: 51, step: 53)
                markWord(group, 6, first: 40, step: 53)
                markWord(group, 7, first: 29, step: 53)
                markWord(group, 8, first: 18, step: 53)
                markWord(group, 9, first: 7, step: 53)
                markWord(group, 10, first: 49, step: 53)
                markWord(group, 11, first: 38, step: 53)
                markWord(group, 12, first: 27, step: 53)
                markWord(group, 13, first: 16, step: 53)
                markWord(group, 14, first: 5, step: 53)
                markWord(group, 15, first: 47, step: 53)
                markWord(group, 16, first: 36, step: 53)
                markWord(group, 17, first: 25, step: 53)
                markWord(group, 18, first: 14, step: 53)
                markWord(group, 19, first: 3, step: 53)
                markWord(group, 20, first: 45, step: 53)
                markWord(group, 21, first: 34, step: 53)
                markWord(group, 22, first: 23, step: 53)
                markWord(group, 23, first: 12, step: 53)
                markWord(group, 24, first: 1, step: 53)
                markWord(group, 25, first: 43, step: 53)
                markWord(group, 26, first: 32, step: 53)
                markWord(group, 27, first: 21, step: 53)
                markWord(group, 28, first: 10, step: 53)
                markWord(group, 29, first: 52, step: 53)
                markWord(group, 30, first: 41, step: 53)
                markWord(group, 31, first: 30, step: 53)
                markWord(group, 32, first: 19, step: 53)
                markWord(group, 33, first: 8, step: 53)
                markWord(group, 34, first: 50, step: 53)
                markWord(group, 35, first: 39, step: 53)
                markWord(group, 36, first: 28, step: 53)
                markWord(group, 37, first: 17, step: 53)
                markWord(group, 38, first: 6, step: 53)
                markWord(group, 39, first: 48, step: 53)
                markWord(group, 40, first: 37, step: 53)
                markWord(group, 41, first: 26, step: 53)
                markWord(group, 42, first: 15, step: 53)
                markWord(group, 43, first: 4, step: 53)
                markWord(group, 44, first: 46, step: 53)
                markWord(group, 45, first: 35, step: 53)
                markWord(group, 46, first: 24, step: 53)
                markWord(group, 47, first: 13, step: 53)
                markWord(group, 48, first: 2, step: 53)
                markWord(group, 49, first: 44, step: 53)
                markWord(group, 50, first: 33, step: 53)
                markWord(group, 51, first: 22, step: 53)
                markWord(group, 52, first: 11, step: 53)
                offset &+= sweep.stride
            }
        case 55:
            while offset != sweep.stop {
                let group = bytes + offset
                markWord(group, 0, first: 0, step: 55)
                markWord(group, 1, first: 46, step: 55)
                markWord(group, 2, first: 37, step: 55)
                markWord(group, 3, first: 28, step: 55)
                markWord(group, 4, first: 19, step: 55)
                markWord(group, 5, first: 10, step: 55)
                markWord(group, 6, first: 1, step: 55)
                markWord(group, 7, first: 47, step: 55)
                markWord(group, 8, first: 38, step: 55)
                markWord(group, 9, first: 29, step: 55)
                markWord(group, 10, first: 20, step: 55)
                markWord(group, 11, first: 11, step: 55)
                markWord(group, 12, first: 2, step: 55)
                markWord(group, 13, first: 48, step: 55)
                markWord(group, 14, first: 39, step: 55)
                markWord(group, 15, first: 30, step: 55)
                markWord(group, 16, first: 21, step: 55)
                markWord(group, 17, first: 12, step: 55)
                markWord(group, 18, first: 3, step: 55)
                markWord(group, 19, first: 49, step: 55)
                markWord(group, 20, first: 40, step: 55)
                markWord(group, 21, first: 31, step: 55)
                markWord(group, 22, first: 22, step: 55)
                markWord(group, 23, first: 13, step: 55)
                markWord(group, 24, first: 4, step: 55)
                markWord(group, 25, first: 50, step: 55)
                markWord(group, 26, first: 41, step: 55)
                markWord(group, 27, first: 32, step: 55)
                markWord(group, 28, first: 23, step: 55)
                markWord(group, 29, first: 14, step: 55)
                markWord(group, 30, first: 5, step: 55)
                markWord(group, 31, first: 51, step: 55)
                markWord(group, 32, first: 42, step: 55)
                markWord(group, 33, first: 33, step: 55)
                markWord(group, 34, first: 24, step: 55)
                markWord(group, 35, first: 15, step: 55)
                markWord(group, 36, first: 6, step: 55)
                markWord(group, 37, first: 52, step: 55)
                markWord(group, 38, first: 43, step: 55)
                markWord(group, 39, first: 34, step: 55)
                markWord(group, 40, first: 25, step: 55)
                markWord(group, 41, first: 16, step: 55)
                markWord(group, 42, first: 7, step: 55)
                markWord(group, 43, first: 53, step: 55)
                markWord(group, 44, first: 44, step: 55)
                markWord(group, 45, first: 35, step: 55)
                markWord(group, 46, first: 26, step: 55)
                markWord(group, 47, first: 17, step: 55)
                markWord(group, 48, first: 8, step: 55)
                markWord(group, 49, first: 54, step: 55)
                markWord(group, 50, first: 45, step: 55)
                markWord(group, 51, first: 36, step: 55)
                markWord(group, 52, first: 27, step: 55)
                markWord(group, 53, first: 18, step: 55)
                markWord(group, 54, first: 9, step: 55)
                offset &+= sweep.stride
            }
        case 57:
            while offset != sweep.stop {
                let group = bytes + offset
                markWord(group, 0, first: 0, step: 57)
                markWord(group, 1, first: 50, step: 57)
                markWord(group, 2, first: 43, step: 57)
                markWord(group, 3, first: 36, step: 57)
                markWord(group, 4, first: 29, step: 57)
                markWord(group, 5, first: 22, step: 57)
                markWord(group, 6, first: 15, step: 57)
                markWord(group, 7, first: 8, step: 57)
                markWord(group, 8, first: 1, step: 57)
                markWord(group, 9, first: 51, step: 57)
                markWord(group, 10, first: 44, step: 57)
                markWord(group, 11, first: 37, step: 57)
                markWord(group, 12, first: 30, step: 57)
                markWord(group, 13, first: 23, step: 57)
                markWord(group, 14, first: 16, step: 57)
                markWord(group, 15, first: 9, step: 57)
                markWord(group, 16, first: 2, step: 57)
                markWord(group, 17, first: 52, step: 57)
                markWord(group, 18, first: 45, step: 57)
                markWord(group, 19, first: 38, step: 57)
                markWord(group, 20, first: 31, step: 57)
                markWord(group, 21, first: 24, step: 57)
                markWord(group, 22, first: 17, step: 57)
                markWord(group, 23, first: 10, step: 57)
                markWord(group, 24, first: 3, step: 57)
                markWord(group, 25, first: 53, step: 57)
                markWord(group, 26, first: 46, step: 57)
                markWord(group, 27, first: 39, step: 57)
                markWord(group, 28, first: 32, step: 57)
                markWord(group, 29, first: 25, step: 57)
                markWord(group, 30, first: 18, step: 57)
                markWord(group, 31, first: 11, step: 57)
                markWord(group, 32, first: 4, step: 57)
                markWord(group, 33, first: 54, step: 57)
                markWord(group, 34, first: 47, step: 57)
                markWord(group, 35, first: 40, step: 57)
                markWord(group, 36, first: 33, step: 57)
                markWord(group, 37, first: 26, step: 57)
                markWord(group, 38, first: 19, step: 57)
                markWord(group, 39, first: 12, step: 57)
                markWord(group, 40, first: 5, step: 57)
                markWord(group, 41, first: 55, step: 57)
                markWord(group, 42, first: 48, step: 57)
                markWord(group, 43, first: 41, step: 57)
                markWord(group, 44, first: 34, step: 57)
                markWord(group, 45, first: 27, step: 57)
                markWord(group, 46, first: 20, step: 57)
                markWord(group, 47, first: 13, step: 57)
                markWord(group, 48, first: 6, step: 57)
                markWord(group, 49, first: 56, step: 57)
                markWord(group, 50, first: 49, step: 57)
                markWord(group, 51, first: 42, step: 57)
                markWord(group, 52, first: 35, step: 57)
                markWord(group, 53, first: 28, step: 57)
                markWord(group, 54, first: 21, step: 57)
                markWord(group, 55, first: 14, step: 57)
                markWord(group, 56, first: 7, step: 57)
                offset &+= sweep.stride
            }
        case 59:
            while offset != sweep.stop {
                let group = bytes + offset
                markWord(group, 0, first: 0, step: 59)
                markWord(group, 1, first: 54, step: 59)
                markWord(group, 2, first: 49, step: 59)
                markWord(group, 3, first: 44, step: 59)
                markWord(group, 4, first: 39, step: 59)
                markWord(group, 5, first: 34, step: 59)
                markWord(group, 6, first: 29, step: 59)
                markWord(group, 7, first: 24, step: 59)
                markWord(group, 8, first: 19, step: 59)
                markWord(group, 9, first: 14, step: 59)
                markWord(group, 10, first: 9, step: 59)
                markWord(group, 11, first: 4, step: 59)
                markWord(group, 12, first: 58, step: 59)
                markWord(group, 13, first: 53, step: 59)
                markWord(group, 14, first: 48, step: 59)
                markWord(group, 15, first: 43, step: 59)
                markWord(group, 16, first: 38, step: 59)
                markWord(group, 17, first: 33, step: 59)
                markWord(group, 18, first: 28, step: 59)
                markWord(group, 19, first: 23, step: 59)
                markWord(group, 20, first: 18, step: 59)
                markWord(group, 21, first: 13, step: 59)
                markWord(group, 22, first: 8, step: 59)
                markWord(group, 23, first: 3, step: 59)
                markWord(group, 24, first: 57, step: 59)
                markWord(group, 25, first: 52, step: 59)
                markWord(group, 26, first: 47, step: 59)
                markWord(group, 27, first: 42, step: 59)
                markWord(group, 28, first: 37, step: 59)
                markWord(group, 29, first: 32, step: 59)
                markWord(group, 30, first: 27, step: 59)
                markWord(group, 31, first: 22, step: 59)
                markWord(group, 32, first: 17, step: 59)
                markWord(group, 33, first: 12, step: 59)
                markWord(group, 34, first: 7, step: 59)
                markWord(group, 35, first: 2, step: 59)
                markWord(group, 36, first: 56, step: 59)
                markWord(group, 37, first: 51, step: 59)
                markWord(group, 38, first: 46, step: 59)
                markWord(group, 39, first: 41, step: 59)
                markWord(group, 40, first: 36, step: 59)
                markWord(group, 41, first: 31, step: 59)
                markWord(group, 42, first: 26, step: 59)
                markWord(group, 43, first: 21, step: 59)
                markWord(group, 44, first: 16, step: 59)
                markWord(group, 45, first: 11, step: 59)
                markWord(group, 46, first: 6, step: 59)
                markWord(group, 47, first: 1, step: 59)
                markWord(group, 48, first: 55, step: 59)
                markWord(group, 49, first: 50, step: 59)
                markWord(group, 50, first: 45, step: 59)
                markWord(group, 51, first: 40, step: 59)
                markWord(group, 52, first: 35, step: 59)
                markWord(group, 53, first: 30, step: 59)
                markWord(group, 54, first: 25, step: 59)
                markWord(group, 55, first: 20, step: 59)
                markWord(group, 56, first: 15, step: 59)
                markWord(group, 57, first: 10, step: 59)
                markWord(group, 58, first: 5, step: 59)
                offset &+= sweep.stride
            }
        case 61:
            while offset != sweep.stop {
                let group = bytes + offset
                markWord(group, 0, first: 0, step: 61)
                markWord(group, 1, first: 58, step: 61)
                markWord(group, 2, first: 55, step: 61)
                markWord(group, 3, first: 52, step: 61)
                markWord(group, 4, first: 49, step: 61)
                markWord(group, 5, first: 46, step: 61)
                markWord(group, 6, first: 43, step: 61)
                markWord(group, 7, first: 40, step: 61)
                markWord(group, 8, first: 37, step: 61)
                markWord(group, 9, first: 34, step: 61)
                markWord(group, 10, first: 31, step: 61)
                markWord(group, 11, first: 28, step: 61)
                markWord(group, 12, first: 25, step: 61)
                markWord(group, 13, first: 22, step: 61)
                markWord(group, 14, first: 19, step: 61)
                markWord(group, 15, first: 16, step: 61)
                markWord(group, 16, first: 13, step: 61)
                markWord(group, 17, first: 10, step: 61)
                markWord(group, 18, first: 7, step: 61)
                markWord(group, 19, first: 4, step: 61)
                markWord(group, 20, first: 1, step: 61)
                markWord(group, 21, first: 59, step: 61)
                markWord(group, 22, first: 56, step: 61)
                markWord(group, 23, first: 53, step: 61)
                markWord(group, 24, first: 50, step: 61)
                markWord(group, 25, first: 47, step: 61)
                markWord(group, 26, first: 44, step: 61)
                markWord(group, 27, first: 41, step: 61)
                markWord(group, 28, first: 38, step: 61)
                markWord(group, 29, first: 35, step: 61)
                markWord(group, 30, first: 32, step: 61)
                markWord(group, 31, first: 29, step: 61)
                markWord(group, 32, first: 26, step: 61)
                markWord(group, 33, first: 23, step: 61)
                markWord(group, 34, first: 20, step: 61)
                markWord(group, 35, first: 17, step: 61)
                markWord(group, 36, first: 14, step: 61)
                markWord(group, 37, first: 11, step: 61)
                markWord(group, 38, first: 8, step: 61)
                markWord(group, 39, first: 5, step: 61)
                markWord(group, 40, first: 2, step: 61)
                markWord(group, 41, first: 60, step: 61)
                markWord(group, 42, first: 57, step: 61)
                markWord(group, 43, first: 54, step: 61)
                markWord(group, 44, first: 51, step: 61)
                markWord(group, 45, first: 48, step: 61)
                markWord(group, 46, first: 45, step: 61)
                markWord(group, 47, first: 42, step: 61)
                markWord(group, 48, first: 39, step: 61)
                markWord(group, 49, first: 36, step: 61)
                markWord(group, 50, first: 33, step: 61)
                markWord(group, 51, first: 30, step: 61)
                markWord(group, 52, first: 27, step: 61)
                markWord(group, 53, first: 24, step: 61)
                markWord(group, 54, first: 21, step: 61)
                markWord(group, 55, first: 18, step: 61)
                markWord(group, 56, first: 15, step: 61)
                markWord(group, 57, first: 12, step: 61)
                markWord(group, 58, first: 9, step: 61)
                markWord(group, 59, first: 6, step: 61)
                markWord(group, 60, first: 3, step: 61)
                offset &+= sweep.stride
            }
        case 63:
            while offset != sweep.stop {
                let group = bytes + offset
                markWord(group, 0, first: 0, step: 63)
                markWord(group, 1, first: 62, step: 63)
                markWord(group, 2, first: 61, step: 63)
                markWord(group, 3, first: 60, step: 63)
                markWord(group, 4, first: 59, step: 63)
                markWord(group, 5, first: 58, step: 63)
                markWord(group, 6, first: 57, step: 63)
                markWord(group, 7, first: 56, step: 63)
                markWord(group, 8, first: 55, step: 63)
                markWord(group, 9, first: 54, step: 63)
                markWord(group, 10, first: 53, step: 63)
                markWord(group, 11, first: 52, step: 63)
                markWord(group, 12, first: 51, step: 63)
                markWord(group, 13, first: 50, step: 63)
                markWord(group, 14, first: 49, step: 63)
                markWord(group, 15, first: 48, step: 63)
                markWord(group, 16, first: 47, step: 63)
                markWord(group, 17, first: 46, step: 63)
                markWord(group, 18, first: 45, step: 63)
                markWord(group, 19, first: 44, step: 63)
                markWord(group, 20, first: 43, step: 63)
                markWord(group, 21, first: 42, step: 63)
                markWord(group, 22, first: 41, step: 63)
                markWord(group, 23, first: 40, step: 63)
                markWord(group, 24, first: 39, step: 63)
                markWord(group, 25, first: 38, step: 63)
                markWord(group, 26, first: 37, step: 63)
                markWord(group, 27, first: 36, step: 63)
                markWord(group, 28, first: 35, step: 63)
                markWord(group, 29, first: 34, step: 63)
                markWord(group, 30, first: 33, step: 63)
                markWord(group, 31, first: 32, step: 63)
                markWord(group, 32, first: 31, step: 63)
                markWord(group, 33, first: 30, step: 63)
                markWord(group, 34, first: 29, step: 63)
                markWord(group, 35, first: 28, step: 63)
                markWord(group, 36, first: 27, step: 63)
                markWord(group, 37, first: 26, step: 63)
                markWord(group, 38, first: 25, step: 63)
                markWord(group, 39, first: 24, step: 63)
                markWord(group, 40, first: 23, step: 63)
                markWord(group, 41, first: 22, step: 63)
                markWord(group, 42, first: 21, step: 63)
                markWord(group, 43, first: 20, step: 63)
                markWord(group, 44, first: 19, step: 63)
                markWord(group, 45, first: 18, step: 63)
                markWord(group, 46, first: 17, step: 63)
                markWord(group, 47, first: 16, step: 63)
                markWord(group, 48, first: 15, step: 63)
                markWord(group, 49, first: 14, step: 63)
                markWord(group, 50, first: 13, step: 63)
                markWord(group, 51, first: 12, step: 63)
                markWord(group, 52, first: 11, step: 63)
                markWord(group, 53, first: 10, step: 63)
                markWord(group, 54, first: 9, step: 63)
                markWord(group, 55, first: 8, step: 63)
                markWord(group, 56, first: 7, step: 63)
                markWord(group, 57, first: 6, step: 63)
                markWord(group, 58, first: 5, step: 63)
                markWord(group, 59, first: 4, step: 63)
                markWord(group, 60, first: 3, step: 63)
                markWord(group, 61, first: 2, step: 63)
                markWord(group, 62, first: 1, step: 63)
                offset &+= sweep.stride
            }
        default:
            preconditionFailure("Word-dense marking requires an odd factor from 49 to 63")
        }
        // END GENERATED DENSE 64
    }

    /// As markWordGroups, in 128-bit chunks.
    private func markVectorGroups(of p: Int, _ sweep: Sweep) {
        let bytes = UnsafeMutableRawPointer(storage)
        var offset = sweep.start
        // BEGIN GENERATED DENSE 128
        switch p {
        case 65:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 65)
                markVectorWord(group, 1, first: 2, step: 65)
                markVectorWord(group, 2, first: 4, step: 65)
                markVectorWord(group, 3, first: 6, step: 65)
                markVectorWord(group, 4, first: 8, step: 65)
                markVectorWord(group, 5, first: 10, step: 65)
                markVectorWord(group, 6, first: 12, step: 65)
                markVectorWord(group, 7, first: 14, step: 65)
                markVectorWord(group, 8, first: 16, step: 65)
                markVectorWord(group, 9, first: 18, step: 65)
                markVectorWord(group, 10, first: 20, step: 65)
                markVectorWord(group, 11, first: 22, step: 65)
                markVectorWord(group, 12, first: 24, step: 65)
                markVectorWord(group, 13, first: 26, step: 65)
                markVectorWord(group, 14, first: 28, step: 65)
                markVectorWord(group, 15, first: 30, step: 65)
                markVectorWord(group, 16, first: 32, step: 65)
                markVectorWord(group, 17, first: 34, step: 65)
                markVectorWord(group, 18, first: 36, step: 65)
                markVectorWord(group, 19, first: 38, step: 65)
                markVectorWord(group, 20, first: 40, step: 65)
                markVectorWord(group, 21, first: 42, step: 65)
                markVectorWord(group, 22, first: 44, step: 65)
                markVectorWord(group, 23, first: 46, step: 65)
                markVectorWord(group, 24, first: 48, step: 65)
                markVectorWord(group, 25, first: 50, step: 65)
                markVectorWord(group, 26, first: 52, step: 65)
                markVectorWord(group, 27, first: 54, step: 65)
                markVectorWord(group, 28, first: 56, step: 65)
                markVectorWord(group, 29, first: 58, step: 65)
                markVectorWord(group, 30, first: 60, step: 65)
                markVectorWord(group, 31, first: 62, step: 65)
                markVectorWord(group, 32, first: 64, step: 65)
                markVectorWord(group, 33, first: 1, step: 65)
                markVectorWord(group, 34, first: 3, step: 65)
                markVectorWord(group, 35, first: 5, step: 65)
                markVectorWord(group, 36, first: 7, step: 65)
                markVectorWord(group, 37, first: 9, step: 65)
                markVectorWord(group, 38, first: 11, step: 65)
                markVectorWord(group, 39, first: 13, step: 65)
                markVectorWord(group, 40, first: 15, step: 65)
                markVectorWord(group, 41, first: 17, step: 65)
                markVectorWord(group, 42, first: 19, step: 65)
                markVectorWord(group, 43, first: 21, step: 65)
                markVectorWord(group, 44, first: 23, step: 65)
                markVectorWord(group, 45, first: 25, step: 65)
                markVectorWord(group, 46, first: 27, step: 65)
                markVectorWord(group, 47, first: 29, step: 65)
                markVectorWord(group, 48, first: 31, step: 65)
                markVectorWord(group, 49, first: 33, step: 65)
                markVectorWord(group, 50, first: 35, step: 65)
                markVectorWord(group, 51, first: 37, step: 65)
                markVectorWord(group, 52, first: 39, step: 65)
                markVectorWord(group, 53, first: 41, step: 65)
                markVectorWord(group, 54, first: 43, step: 65)
                markVectorWord(group, 55, first: 45, step: 65)
                markVectorWord(group, 56, first: 47, step: 65)
                markVectorWord(group, 57, first: 49, step: 65)
                markVectorWord(group, 58, first: 51, step: 65)
                markVectorWord(group, 59, first: 53, step: 65)
                markVectorWord(group, 60, first: 55, step: 65)
                markVectorWord(group, 61, first: 57, step: 65)
                markVectorWord(group, 62, first: 59, step: 65)
                markVectorWord(group, 63, first: 61, step: 65)
                markVectorWord(group, 64, first: 63, step: 65)
                offset &+= sweep.stride
            }
        case 67:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 67)
                markVectorWord(group, 1, first: 6, step: 67)
                markVectorWord(group, 2, first: 12, step: 67)
                markVectorWord(group, 3, first: 18, step: 67)
                markVectorWord(group, 4, first: 24, step: 67)
                markVectorWord(group, 5, first: 30, step: 67)
                markVectorWord(group, 6, first: 36, step: 67)
                markVectorWord(group, 7, first: 42, step: 67)
                markVectorWord(group, 8, first: 48, step: 67)
                markVectorWord(group, 9, first: 54, step: 67)
                markVectorWord(group, 10, first: 60, step: 67)
                markVectorWord(group, 11, first: 66, step: 67)
                markVectorWord(group, 12, first: 5, step: 67)
                markVectorWord(group, 13, first: 11, step: 67)
                markVectorWord(group, 14, first: 17, step: 67)
                markVectorWord(group, 15, first: 23, step: 67)
                markVectorWord(group, 16, first: 29, step: 67)
                markVectorWord(group, 17, first: 35, step: 67)
                markVectorWord(group, 18, first: 41, step: 67)
                markVectorWord(group, 19, first: 47, step: 67)
                markVectorWord(group, 20, first: 53, step: 67)
                markVectorWord(group, 21, first: 59, step: 67)
                markVectorWord(group, 22, first: 65, step: 67)
                markVectorWord(group, 23, first: 4, step: 67)
                markVectorWord(group, 24, first: 10, step: 67)
                markVectorWord(group, 25, first: 16, step: 67)
                markVectorWord(group, 26, first: 22, step: 67)
                markVectorWord(group, 27, first: 28, step: 67)
                markVectorWord(group, 28, first: 34, step: 67)
                markVectorWord(group, 29, first: 40, step: 67)
                markVectorWord(group, 30, first: 46, step: 67)
                markVectorWord(group, 31, first: 52, step: 67)
                markVectorWord(group, 32, first: 58, step: 67)
                markVectorWord(group, 33, first: 64, step: 67)
                markVectorWord(group, 34, first: 3, step: 67)
                markVectorWord(group, 35, first: 9, step: 67)
                markVectorWord(group, 36, first: 15, step: 67)
                markVectorWord(group, 37, first: 21, step: 67)
                markVectorWord(group, 38, first: 27, step: 67)
                markVectorWord(group, 39, first: 33, step: 67)
                markVectorWord(group, 40, first: 39, step: 67)
                markVectorWord(group, 41, first: 45, step: 67)
                markVectorWord(group, 42, first: 51, step: 67)
                markVectorWord(group, 43, first: 57, step: 67)
                markVectorWord(group, 44, first: 63, step: 67)
                markVectorWord(group, 45, first: 2, step: 67)
                markVectorWord(group, 46, first: 8, step: 67)
                markVectorWord(group, 47, first: 14, step: 67)
                markVectorWord(group, 48, first: 20, step: 67)
                markVectorWord(group, 49, first: 26, step: 67)
                markVectorWord(group, 50, first: 32, step: 67)
                markVectorWord(group, 51, first: 38, step: 67)
                markVectorWord(group, 52, first: 44, step: 67)
                markVectorWord(group, 53, first: 50, step: 67)
                markVectorWord(group, 54, first: 56, step: 67)
                markVectorWord(group, 55, first: 62, step: 67)
                markVectorWord(group, 56, first: 1, step: 67)
                markVectorWord(group, 57, first: 7, step: 67)
                markVectorWord(group, 58, first: 13, step: 67)
                markVectorWord(group, 59, first: 19, step: 67)
                markVectorWord(group, 60, first: 25, step: 67)
                markVectorWord(group, 61, first: 31, step: 67)
                markVectorWord(group, 62, first: 37, step: 67)
                markVectorWord(group, 63, first: 43, step: 67)
                markVectorWord(group, 64, first: 49, step: 67)
                markVectorWord(group, 65, first: 55, step: 67)
                markVectorWord(group, 66, first: 61, step: 67)
                offset &+= sweep.stride
            }
        case 69:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 69)
                markVectorWord(group, 1, first: 10, step: 69)
                markVectorWord(group, 2, first: 20, step: 69)
                markVectorWord(group, 3, first: 30, step: 69)
                markVectorWord(group, 4, first: 40, step: 69)
                markVectorWord(group, 5, first: 50, step: 69)
                markVectorWord(group, 6, first: 60, step: 69)
                markVectorWord(group, 7, first: 1, step: 69)
                markVectorWord(group, 8, first: 11, step: 69)
                markVectorWord(group, 9, first: 21, step: 69)
                markVectorWord(group, 10, first: 31, step: 69)
                markVectorWord(group, 11, first: 41, step: 69)
                markVectorWord(group, 12, first: 51, step: 69)
                markVectorWord(group, 13, first: 61, step: 69)
                markVectorWord(group, 14, first: 2, step: 69)
                markVectorWord(group, 15, first: 12, step: 69)
                markVectorWord(group, 16, first: 22, step: 69)
                markVectorWord(group, 17, first: 32, step: 69)
                markVectorWord(group, 18, first: 42, step: 69)
                markVectorWord(group, 19, first: 52, step: 69)
                markVectorWord(group, 20, first: 62, step: 69)
                markVectorWord(group, 21, first: 3, step: 69)
                markVectorWord(group, 22, first: 13, step: 69)
                markVectorWord(group, 23, first: 23, step: 69)
                markVectorWord(group, 24, first: 33, step: 69)
                markVectorWord(group, 25, first: 43, step: 69)
                markVectorWord(group, 26, first: 53, step: 69)
                markVectorWord(group, 27, first: 63, step: 69)
                markVectorWord(group, 28, first: 4, step: 69)
                markVectorWord(group, 29, first: 14, step: 69)
                markVectorWord(group, 30, first: 24, step: 69)
                markVectorWord(group, 31, first: 34, step: 69)
                markVectorWord(group, 32, first: 44, step: 69)
                markVectorWord(group, 33, first: 54, step: 69)
                markVectorWord(group, 34, first: 64, step: 69)
                markVectorWord(group, 35, first: 5, step: 69)
                markVectorWord(group, 36, first: 15, step: 69)
                markVectorWord(group, 37, first: 25, step: 69)
                markVectorWord(group, 38, first: 35, step: 69)
                markVectorWord(group, 39, first: 45, step: 69)
                markVectorWord(group, 40, first: 55, step: 69)
                markVectorWord(group, 41, first: 65, step: 69)
                markVectorWord(group, 42, first: 6, step: 69)
                markVectorWord(group, 43, first: 16, step: 69)
                markVectorWord(group, 44, first: 26, step: 69)
                markVectorWord(group, 45, first: 36, step: 69)
                markVectorWord(group, 46, first: 46, step: 69)
                markVectorWord(group, 47, first: 56, step: 69)
                markVectorWord(group, 48, first: 66, step: 69)
                markVectorWord(group, 49, first: 7, step: 69)
                markVectorWord(group, 50, first: 17, step: 69)
                markVectorWord(group, 51, first: 27, step: 69)
                markVectorWord(group, 52, first: 37, step: 69)
                markVectorWord(group, 53, first: 47, step: 69)
                markVectorWord(group, 54, first: 57, step: 69)
                markVectorWord(group, 55, first: 67, step: 69)
                markVectorWord(group, 56, first: 8, step: 69)
                markVectorWord(group, 57, first: 18, step: 69)
                markVectorWord(group, 58, first: 28, step: 69)
                markVectorWord(group, 59, first: 38, step: 69)
                markVectorWord(group, 60, first: 48, step: 69)
                markVectorWord(group, 61, first: 58, step: 69)
                markVectorWord(group, 62, first: 68, step: 69)
                markVectorWord(group, 63, first: 9, step: 69)
                markVectorWord(group, 64, first: 19, step: 69)
                markVectorWord(group, 65, first: 29, step: 69)
                markVectorWord(group, 66, first: 39, step: 69)
                markVectorWord(group, 67, first: 49, step: 69)
                markVectorWord(group, 68, first: 59, step: 69)
                offset &+= sweep.stride
            }
        case 71:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 71)
                markVectorWord(group, 1, first: 14, step: 71)
                markVectorWord(group, 2, first: 28, step: 71)
                markVectorWord(group, 3, first: 42, step: 71)
                markVectorWord(group, 4, first: 56, step: 71)
                markVectorWord(group, 5, first: 70, step: 71)
                markVectorWord(group, 6, first: 13, step: 71)
                markVectorWord(group, 7, first: 27, step: 71)
                markVectorWord(group, 8, first: 41, step: 71)
                markVectorWord(group, 9, first: 55, step: 71)
                markVectorWord(group, 10, first: 69, step: 71)
                markVectorWord(group, 11, first: 12, step: 71)
                markVectorWord(group, 12, first: 26, step: 71)
                markVectorWord(group, 13, first: 40, step: 71)
                markVectorWord(group, 14, first: 54, step: 71)
                markVectorWord(group, 15, first: 68, step: 71)
                markVectorWord(group, 16, first: 11, step: 71)
                markVectorWord(group, 17, first: 25, step: 71)
                markVectorWord(group, 18, first: 39, step: 71)
                markVectorWord(group, 19, first: 53, step: 71)
                markVectorWord(group, 20, first: 67, step: 71)
                markVectorWord(group, 21, first: 10, step: 71)
                markVectorWord(group, 22, first: 24, step: 71)
                markVectorWord(group, 23, first: 38, step: 71)
                markVectorWord(group, 24, first: 52, step: 71)
                markVectorWord(group, 25, first: 66, step: 71)
                markVectorWord(group, 26, first: 9, step: 71)
                markVectorWord(group, 27, first: 23, step: 71)
                markVectorWord(group, 28, first: 37, step: 71)
                markVectorWord(group, 29, first: 51, step: 71)
                markVectorWord(group, 30, first: 65, step: 71)
                markVectorWord(group, 31, first: 8, step: 71)
                markVectorWord(group, 32, first: 22, step: 71)
                markVectorWord(group, 33, first: 36, step: 71)
                markVectorWord(group, 34, first: 50, step: 71)
                markVectorWord(group, 35, first: 64, step: 71)
                markVectorWord(group, 36, first: 7, step: 71)
                markVectorWord(group, 37, first: 21, step: 71)
                markVectorWord(group, 38, first: 35, step: 71)
                markVectorWord(group, 39, first: 49, step: 71)
                markVectorWord(group, 40, first: 63, step: 71)
                markVectorWord(group, 41, first: 6, step: 71)
                markVectorWord(group, 42, first: 20, step: 71)
                markVectorWord(group, 43, first: 34, step: 71)
                markVectorWord(group, 44, first: 48, step: 71)
                markVectorWord(group, 45, first: 62, step: 71)
                markVectorWord(group, 46, first: 5, step: 71)
                markVectorWord(group, 47, first: 19, step: 71)
                markVectorWord(group, 48, first: 33, step: 71)
                markVectorWord(group, 49, first: 47, step: 71)
                markVectorWord(group, 50, first: 61, step: 71)
                markVectorWord(group, 51, first: 4, step: 71)
                markVectorWord(group, 52, first: 18, step: 71)
                markVectorWord(group, 53, first: 32, step: 71)
                markVectorWord(group, 54, first: 46, step: 71)
                markVectorWord(group, 55, first: 60, step: 71)
                markVectorWord(group, 56, first: 3, step: 71)
                markVectorWord(group, 57, first: 17, step: 71)
                markVectorWord(group, 58, first: 31, step: 71)
                markVectorWord(group, 59, first: 45, step: 71)
                markVectorWord(group, 60, first: 59, step: 71)
                markVectorWord(group, 61, first: 2, step: 71)
                markVectorWord(group, 62, first: 16, step: 71)
                markVectorWord(group, 63, first: 30, step: 71)
                markVectorWord(group, 64, first: 44, step: 71)
                markVectorWord(group, 65, first: 58, step: 71)
                markVectorWord(group, 66, first: 1, step: 71)
                markVectorWord(group, 67, first: 15, step: 71)
                markVectorWord(group, 68, first: 29, step: 71)
                markVectorWord(group, 69, first: 43, step: 71)
                markVectorWord(group, 70, first: 57, step: 71)
                offset &+= sweep.stride
            }
        case 73:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 73)
                markVectorWord(group, 1, first: 18, step: 73)
                markVectorWord(group, 2, first: 36, step: 73)
                markVectorWord(group, 3, first: 54, step: 73)
                markVectorWord(group, 4, first: 72, step: 73)
                markVectorWord(group, 5, first: 17, step: 73)
                markVectorWord(group, 6, first: 35, step: 73)
                markVectorWord(group, 7, first: 53, step: 73)
                markVectorWord(group, 8, first: 71, step: 73)
                markVectorWord(group, 9, first: 16, step: 73)
                markVectorWord(group, 10, first: 34, step: 73)
                markVectorWord(group, 11, first: 52, step: 73)
                markVectorWord(group, 12, first: 70, step: 73)
                markVectorWord(group, 13, first: 15, step: 73)
                markVectorWord(group, 14, first: 33, step: 73)
                markVectorWord(group, 15, first: 51, step: 73)
                markVectorWord(group, 16, first: 69, step: 73)
                markVectorWord(group, 17, first: 14, step: 73)
                markVectorWord(group, 18, first: 32, step: 73)
                markVectorWord(group, 19, first: 50, step: 73)
                markVectorWord(group, 20, first: 68, step: 73)
                markVectorWord(group, 21, first: 13, step: 73)
                markVectorWord(group, 22, first: 31, step: 73)
                markVectorWord(group, 23, first: 49, step: 73)
                markVectorWord(group, 24, first: 67, step: 73)
                markVectorWord(group, 25, first: 12, step: 73)
                markVectorWord(group, 26, first: 30, step: 73)
                markVectorWord(group, 27, first: 48, step: 73)
                markVectorWord(group, 28, first: 66, step: 73)
                markVectorWord(group, 29, first: 11, step: 73)
                markVectorWord(group, 30, first: 29, step: 73)
                markVectorWord(group, 31, first: 47, step: 73)
                markVectorWord(group, 32, first: 65, step: 73)
                markVectorWord(group, 33, first: 10, step: 73)
                markVectorWord(group, 34, first: 28, step: 73)
                markVectorWord(group, 35, first: 46, step: 73)
                markVectorWord(group, 36, first: 64, step: 73)
                markVectorWord(group, 37, first: 9, step: 73)
                markVectorWord(group, 38, first: 27, step: 73)
                markVectorWord(group, 39, first: 45, step: 73)
                markVectorWord(group, 40, first: 63, step: 73)
                markVectorWord(group, 41, first: 8, step: 73)
                markVectorWord(group, 42, first: 26, step: 73)
                markVectorWord(group, 43, first: 44, step: 73)
                markVectorWord(group, 44, first: 62, step: 73)
                markVectorWord(group, 45, first: 7, step: 73)
                markVectorWord(group, 46, first: 25, step: 73)
                markVectorWord(group, 47, first: 43, step: 73)
                markVectorWord(group, 48, first: 61, step: 73)
                markVectorWord(group, 49, first: 6, step: 73)
                markVectorWord(group, 50, first: 24, step: 73)
                markVectorWord(group, 51, first: 42, step: 73)
                markVectorWord(group, 52, first: 60, step: 73)
                markVectorWord(group, 53, first: 5, step: 73)
                markVectorWord(group, 54, first: 23, step: 73)
                markVectorWord(group, 55, first: 41, step: 73)
                markVectorWord(group, 56, first: 59, step: 73)
                markVectorWord(group, 57, first: 4, step: 73)
                markVectorWord(group, 58, first: 22, step: 73)
                markVectorWord(group, 59, first: 40, step: 73)
                markVectorWord(group, 60, first: 58, step: 73)
                markVectorWord(group, 61, first: 3, step: 73)
                markVectorWord(group, 62, first: 21, step: 73)
                markVectorWord(group, 63, first: 39, step: 73)
                markVectorWord(group, 64, first: 57, step: 73)
                markVectorWord(group, 65, first: 2, step: 73)
                markVectorWord(group, 66, first: 20, step: 73)
                markVectorWord(group, 67, first: 38, step: 73)
                markVectorWord(group, 68, first: 56, step: 73)
                markVectorWord(group, 69, first: 1, step: 73)
                markVectorWord(group, 70, first: 19, step: 73)
                markVectorWord(group, 71, first: 37, step: 73)
                markVectorWord(group, 72, first: 55, step: 73)
                offset &+= sweep.stride
            }
        case 75:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 75)
                markVectorWord(group, 1, first: 22, step: 75)
                markVectorWord(group, 2, first: 44, step: 75)
                markVectorWord(group, 3, first: 66, step: 75)
                markVectorWord(group, 4, first: 13, step: 75)
                markVectorWord(group, 5, first: 35, step: 75)
                markVectorWord(group, 6, first: 57, step: 75)
                markVectorWord(group, 7, first: 4, step: 75)
                markVectorWord(group, 8, first: 26, step: 75)
                markVectorWord(group, 9, first: 48, step: 75)
                markVectorWord(group, 10, first: 70, step: 75)
                markVectorWord(group, 11, first: 17, step: 75)
                markVectorWord(group, 12, first: 39, step: 75)
                markVectorWord(group, 13, first: 61, step: 75)
                markVectorWord(group, 14, first: 8, step: 75)
                markVectorWord(group, 15, first: 30, step: 75)
                markVectorWord(group, 16, first: 52, step: 75)
                markVectorWord(group, 17, first: 74, step: 75)
                markVectorWord(group, 18, first: 21, step: 75)
                markVectorWord(group, 19, first: 43, step: 75)
                markVectorWord(group, 20, first: 65, step: 75)
                markVectorWord(group, 21, first: 12, step: 75)
                markVectorWord(group, 22, first: 34, step: 75)
                markVectorWord(group, 23, first: 56, step: 75)
                markVectorWord(group, 24, first: 3, step: 75)
                markVectorWord(group, 25, first: 25, step: 75)
                markVectorWord(group, 26, first: 47, step: 75)
                markVectorWord(group, 27, first: 69, step: 75)
                markVectorWord(group, 28, first: 16, step: 75)
                markVectorWord(group, 29, first: 38, step: 75)
                markVectorWord(group, 30, first: 60, step: 75)
                markVectorWord(group, 31, first: 7, step: 75)
                markVectorWord(group, 32, first: 29, step: 75)
                markVectorWord(group, 33, first: 51, step: 75)
                markVectorWord(group, 34, first: 73, step: 75)
                markVectorWord(group, 35, first: 20, step: 75)
                markVectorWord(group, 36, first: 42, step: 75)
                markVectorWord(group, 37, first: 64, step: 75)
                markVectorWord(group, 38, first: 11, step: 75)
                markVectorWord(group, 39, first: 33, step: 75)
                markVectorWord(group, 40, first: 55, step: 75)
                markVectorWord(group, 41, first: 2, step: 75)
                markVectorWord(group, 42, first: 24, step: 75)
                markVectorWord(group, 43, first: 46, step: 75)
                markVectorWord(group, 44, first: 68, step: 75)
                markVectorWord(group, 45, first: 15, step: 75)
                markVectorWord(group, 46, first: 37, step: 75)
                markVectorWord(group, 47, first: 59, step: 75)
                markVectorWord(group, 48, first: 6, step: 75)
                markVectorWord(group, 49, first: 28, step: 75)
                markVectorWord(group, 50, first: 50, step: 75)
                markVectorWord(group, 51, first: 72, step: 75)
                markVectorWord(group, 52, first: 19, step: 75)
                markVectorWord(group, 53, first: 41, step: 75)
                markVectorWord(group, 54, first: 63, step: 75)
                markVectorWord(group, 55, first: 10, step: 75)
                markVectorWord(group, 56, first: 32, step: 75)
                markVectorWord(group, 57, first: 54, step: 75)
                markVectorWord(group, 58, first: 1, step: 75)
                markVectorWord(group, 59, first: 23, step: 75)
                markVectorWord(group, 60, first: 45, step: 75)
                markVectorWord(group, 61, first: 67, step: 75)
                markVectorWord(group, 62, first: 14, step: 75)
                markVectorWord(group, 63, first: 36, step: 75)
                markVectorWord(group, 64, first: 58, step: 75)
                markVectorWord(group, 65, first: 5, step: 75)
                markVectorWord(group, 66, first: 27, step: 75)
                markVectorWord(group, 67, first: 49, step: 75)
                markVectorWord(group, 68, first: 71, step: 75)
                markVectorWord(group, 69, first: 18, step: 75)
                markVectorWord(group, 70, first: 40, step: 75)
                markVectorWord(group, 71, first: 62, step: 75)
                markVectorWord(group, 72, first: 9, step: 75)
                markVectorWord(group, 73, first: 31, step: 75)
                markVectorWord(group, 74, first: 53, step: 75)
                offset &+= sweep.stride
            }
        case 77:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 77)
                markVectorWord(group, 1, first: 26, step: 77)
                markVectorWord(group, 2, first: 52, step: 77)
                markVectorWord(group, 3, first: 1, step: 77)
                markVectorWord(group, 4, first: 27, step: 77)
                markVectorWord(group, 5, first: 53, step: 77)
                markVectorWord(group, 6, first: 2, step: 77)
                markVectorWord(group, 7, first: 28, step: 77)
                markVectorWord(group, 8, first: 54, step: 77)
                markVectorWord(group, 9, first: 3, step: 77)
                markVectorWord(group, 10, first: 29, step: 77)
                markVectorWord(group, 11, first: 55, step: 77)
                markVectorWord(group, 12, first: 4, step: 77)
                markVectorWord(group, 13, first: 30, step: 77)
                markVectorWord(group, 14, first: 56, step: 77)
                markVectorWord(group, 15, first: 5, step: 77)
                markVectorWord(group, 16, first: 31, step: 77)
                markVectorWord(group, 17, first: 57, step: 77)
                markVectorWord(group, 18, first: 6, step: 77)
                markVectorWord(group, 19, first: 32, step: 77)
                markVectorWord(group, 20, first: 58, step: 77)
                markVectorWord(group, 21, first: 7, step: 77)
                markVectorWord(group, 22, first: 33, step: 77)
                markVectorWord(group, 23, first: 59, step: 77)
                markVectorWord(group, 24, first: 8, step: 77)
                markVectorWord(group, 25, first: 34, step: 77)
                markVectorWord(group, 26, first: 60, step: 77)
                markVectorWord(group, 27, first: 9, step: 77)
                markVectorWord(group, 28, first: 35, step: 77)
                markVectorWord(group, 29, first: 61, step: 77)
                markVectorWord(group, 30, first: 10, step: 77)
                markVectorWord(group, 31, first: 36, step: 77)
                markVectorWord(group, 32, first: 62, step: 77)
                markVectorWord(group, 33, first: 11, step: 77)
                markVectorWord(group, 34, first: 37, step: 77)
                markVectorWord(group, 35, first: 63, step: 77)
                markVectorWord(group, 36, first: 12, step: 77)
                markVectorWord(group, 37, first: 38, step: 77)
                markVectorWord(group, 38, first: 64, step: 77)
                markVectorWord(group, 39, first: 13, step: 77)
                markVectorWord(group, 40, first: 39, step: 77)
                markVectorWord(group, 41, first: 65, step: 77)
                markVectorWord(group, 42, first: 14, step: 77)
                markVectorWord(group, 43, first: 40, step: 77)
                markVectorWord(group, 44, first: 66, step: 77)
                markVectorWord(group, 45, first: 15, step: 77)
                markVectorWord(group, 46, first: 41, step: 77)
                markVectorWord(group, 47, first: 67, step: 77)
                markVectorWord(group, 48, first: 16, step: 77)
                markVectorWord(group, 49, first: 42, step: 77)
                markVectorWord(group, 50, first: 68, step: 77)
                markVectorWord(group, 51, first: 17, step: 77)
                markVectorWord(group, 52, first: 43, step: 77)
                markVectorWord(group, 53, first: 69, step: 77)
                markVectorWord(group, 54, first: 18, step: 77)
                markVectorWord(group, 55, first: 44, step: 77)
                markVectorWord(group, 56, first: 70, step: 77)
                markVectorWord(group, 57, first: 19, step: 77)
                markVectorWord(group, 58, first: 45, step: 77)
                markVectorWord(group, 59, first: 71, step: 77)
                markVectorWord(group, 60, first: 20, step: 77)
                markVectorWord(group, 61, first: 46, step: 77)
                markVectorWord(group, 62, first: 72, step: 77)
                markVectorWord(group, 63, first: 21, step: 77)
                markVectorWord(group, 64, first: 47, step: 77)
                markVectorWord(group, 65, first: 73, step: 77)
                markVectorWord(group, 66, first: 22, step: 77)
                markVectorWord(group, 67, first: 48, step: 77)
                markVectorWord(group, 68, first: 74, step: 77)
                markVectorWord(group, 69, first: 23, step: 77)
                markVectorWord(group, 70, first: 49, step: 77)
                markVectorWord(group, 71, first: 75, step: 77)
                markVectorWord(group, 72, first: 24, step: 77)
                markVectorWord(group, 73, first: 50, step: 77)
                markVectorWord(group, 74, first: 76, step: 77)
                markVectorWord(group, 75, first: 25, step: 77)
                markVectorWord(group, 76, first: 51, step: 77)
                offset &+= sweep.stride
            }
        case 79:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 79)
                markVectorWord(group, 1, first: 30, step: 79)
                markVectorWord(group, 2, first: 60, step: 79)
                markVectorWord(group, 3, first: 11, step: 79)
                markVectorWord(group, 4, first: 41, step: 79)
                markVectorWord(group, 5, first: 71, step: 79)
                markVectorWord(group, 6, first: 22, step: 79)
                markVectorWord(group, 7, first: 52, step: 79)
                markVectorWord(group, 8, first: 3, step: 79)
                markVectorWord(group, 9, first: 33, step: 79)
                markVectorWord(group, 10, first: 63, step: 79)
                markVectorWord(group, 11, first: 14, step: 79)
                markVectorWord(group, 12, first: 44, step: 79)
                markVectorWord(group, 13, first: 74, step: 79)
                markVectorWord(group, 14, first: 25, step: 79)
                markVectorWord(group, 15, first: 55, step: 79)
                markVectorWord(group, 16, first: 6, step: 79)
                markVectorWord(group, 17, first: 36, step: 79)
                markVectorWord(group, 18, first: 66, step: 79)
                markVectorWord(group, 19, first: 17, step: 79)
                markVectorWord(group, 20, first: 47, step: 79)
                markVectorWord(group, 21, first: 77, step: 79)
                markVectorWord(group, 22, first: 28, step: 79)
                markVectorWord(group, 23, first: 58, step: 79)
                markVectorWord(group, 24, first: 9, step: 79)
                markVectorWord(group, 25, first: 39, step: 79)
                markVectorWord(group, 26, first: 69, step: 79)
                markVectorWord(group, 27, first: 20, step: 79)
                markVectorWord(group, 28, first: 50, step: 79)
                markVectorWord(group, 29, first: 1, step: 79)
                markVectorWord(group, 30, first: 31, step: 79)
                markVectorWord(group, 31, first: 61, step: 79)
                markVectorWord(group, 32, first: 12, step: 79)
                markVectorWord(group, 33, first: 42, step: 79)
                markVectorWord(group, 34, first: 72, step: 79)
                markVectorWord(group, 35, first: 23, step: 79)
                markVectorWord(group, 36, first: 53, step: 79)
                markVectorWord(group, 37, first: 4, step: 79)
                markVectorWord(group, 38, first: 34, step: 79)
                markVectorWord(group, 39, first: 64, step: 79)
                markVectorWord(group, 40, first: 15, step: 79)
                markVectorWord(group, 41, first: 45, step: 79)
                markVectorWord(group, 42, first: 75, step: 79)
                markVectorWord(group, 43, first: 26, step: 79)
                markVectorWord(group, 44, first: 56, step: 79)
                markVectorWord(group, 45, first: 7, step: 79)
                markVectorWord(group, 46, first: 37, step: 79)
                markVectorWord(group, 47, first: 67, step: 79)
                markVectorWord(group, 48, first: 18, step: 79)
                markVectorWord(group, 49, first: 48, step: 79)
                markVectorWord(group, 50, first: 78, step: 79)
                markVectorWord(group, 51, first: 29, step: 79)
                markVectorWord(group, 52, first: 59, step: 79)
                markVectorWord(group, 53, first: 10, step: 79)
                markVectorWord(group, 54, first: 40, step: 79)
                markVectorWord(group, 55, first: 70, step: 79)
                markVectorWord(group, 56, first: 21, step: 79)
                markVectorWord(group, 57, first: 51, step: 79)
                markVectorWord(group, 58, first: 2, step: 79)
                markVectorWord(group, 59, first: 32, step: 79)
                markVectorWord(group, 60, first: 62, step: 79)
                markVectorWord(group, 61, first: 13, step: 79)
                markVectorWord(group, 62, first: 43, step: 79)
                markVectorWord(group, 63, first: 73, step: 79)
                markVectorWord(group, 64, first: 24, step: 79)
                markVectorWord(group, 65, first: 54, step: 79)
                markVectorWord(group, 66, first: 5, step: 79)
                markVectorWord(group, 67, first: 35, step: 79)
                markVectorWord(group, 68, first: 65, step: 79)
                markVectorWord(group, 69, first: 16, step: 79)
                markVectorWord(group, 70, first: 46, step: 79)
                markVectorWord(group, 71, first: 76, step: 79)
                markVectorWord(group, 72, first: 27, step: 79)
                markVectorWord(group, 73, first: 57, step: 79)
                markVectorWord(group, 74, first: 8, step: 79)
                markVectorWord(group, 75, first: 38, step: 79)
                markVectorWord(group, 76, first: 68, step: 79)
                markVectorWord(group, 77, first: 19, step: 79)
                markVectorWord(group, 78, first: 49, step: 79)
                offset &+= sweep.stride
            }
        case 81:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 81)
                markVectorWord(group, 1, first: 34, step: 81)
                markVectorWord(group, 2, first: 68, step: 81)
                markVectorWord(group, 3, first: 21, step: 81)
                markVectorWord(group, 4, first: 55, step: 81)
                markVectorWord(group, 5, first: 8, step: 81)
                markVectorWord(group, 6, first: 42, step: 81)
                markVectorWord(group, 7, first: 76, step: 81)
                markVectorWord(group, 8, first: 29, step: 81)
                markVectorWord(group, 9, first: 63, step: 81)
                markVectorWord(group, 10, first: 16, step: 81)
                markVectorWord(group, 11, first: 50, step: 81)
                markVectorWord(group, 12, first: 3, step: 81)
                markVectorWord(group, 13, first: 37, step: 81)
                markVectorWord(group, 14, first: 71, step: 81)
                markVectorWord(group, 15, first: 24, step: 81)
                markVectorWord(group, 16, first: 58, step: 81)
                markVectorWord(group, 17, first: 11, step: 81)
                markVectorWord(group, 18, first: 45, step: 81)
                markVectorWord(group, 19, first: 79, step: 81)
                markVectorWord(group, 20, first: 32, step: 81)
                markVectorWord(group, 21, first: 66, step: 81)
                markVectorWord(group, 22, first: 19, step: 81)
                markVectorWord(group, 23, first: 53, step: 81)
                markVectorWord(group, 24, first: 6, step: 81)
                markVectorWord(group, 25, first: 40, step: 81)
                markVectorWord(group, 26, first: 74, step: 81)
                markVectorWord(group, 27, first: 27, step: 81)
                markVectorWord(group, 28, first: 61, step: 81)
                markVectorWord(group, 29, first: 14, step: 81)
                markVectorWord(group, 30, first: 48, step: 81)
                markVectorWord(group, 31, first: 1, step: 81)
                markVectorWord(group, 32, first: 35, step: 81)
                markVectorWord(group, 33, first: 69, step: 81)
                markVectorWord(group, 34, first: 22, step: 81)
                markVectorWord(group, 35, first: 56, step: 81)
                markVectorWord(group, 36, first: 9, step: 81)
                markVectorWord(group, 37, first: 43, step: 81)
                markVectorWord(group, 38, first: 77, step: 81)
                markVectorWord(group, 39, first: 30, step: 81)
                markVectorWord(group, 40, first: 64, step: 81)
                markVectorWord(group, 41, first: 17, step: 81)
                markVectorWord(group, 42, first: 51, step: 81)
                markVectorWord(group, 43, first: 4, step: 81)
                markVectorWord(group, 44, first: 38, step: 81)
                markVectorWord(group, 45, first: 72, step: 81)
                markVectorWord(group, 46, first: 25, step: 81)
                markVectorWord(group, 47, first: 59, step: 81)
                markVectorWord(group, 48, first: 12, step: 81)
                markVectorWord(group, 49, first: 46, step: 81)
                markVectorWord(group, 50, first: 80, step: 81)
                markVectorWord(group, 51, first: 33, step: 81)
                markVectorWord(group, 52, first: 67, step: 81)
                markVectorWord(group, 53, first: 20, step: 81)
                markVectorWord(group, 54, first: 54, step: 81)
                markVectorWord(group, 55, first: 7, step: 81)
                markVectorWord(group, 56, first: 41, step: 81)
                markVectorWord(group, 57, first: 75, step: 81)
                markVectorWord(group, 58, first: 28, step: 81)
                markVectorWord(group, 59, first: 62, step: 81)
                markVectorWord(group, 60, first: 15, step: 81)
                markVectorWord(group, 61, first: 49, step: 81)
                markVectorWord(group, 62, first: 2, step: 81)
                markVectorWord(group, 63, first: 36, step: 81)
                markVectorWord(group, 64, first: 70, step: 81)
                markVectorWord(group, 65, first: 23, step: 81)
                markVectorWord(group, 66, first: 57, step: 81)
                markVectorWord(group, 67, first: 10, step: 81)
                markVectorWord(group, 68, first: 44, step: 81)
                markVectorWord(group, 69, first: 78, step: 81)
                markVectorWord(group, 70, first: 31, step: 81)
                markVectorWord(group, 71, first: 65, step: 81)
                markVectorWord(group, 72, first: 18, step: 81)
                markVectorWord(group, 73, first: 52, step: 81)
                markVectorWord(group, 74, first: 5, step: 81)
                markVectorWord(group, 75, first: 39, step: 81)
                markVectorWord(group, 76, first: 73, step: 81)
                markVectorWord(group, 77, first: 26, step: 81)
                markVectorWord(group, 78, first: 60, step: 81)
                markVectorWord(group, 79, first: 13, step: 81)
                markVectorWord(group, 80, first: 47, step: 81)
                offset &+= sweep.stride
            }
        case 83:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 83)
                markVectorWord(group, 1, first: 38, step: 83)
                markVectorWord(group, 2, first: 76, step: 83)
                markVectorWord(group, 3, first: 31, step: 83)
                markVectorWord(group, 4, first: 69, step: 83)
                markVectorWord(group, 5, first: 24, step: 83)
                markVectorWord(group, 6, first: 62, step: 83)
                markVectorWord(group, 7, first: 17, step: 83)
                markVectorWord(group, 8, first: 55, step: 83)
                markVectorWord(group, 9, first: 10, step: 83)
                markVectorWord(group, 10, first: 48, step: 83)
                markVectorWord(group, 11, first: 3, step: 83)
                markVectorWord(group, 12, first: 41, step: 83)
                markVectorWord(group, 13, first: 79, step: 83)
                markVectorWord(group, 14, first: 34, step: 83)
                markVectorWord(group, 15, first: 72, step: 83)
                markVectorWord(group, 16, first: 27, step: 83)
                markVectorWord(group, 17, first: 65, step: 83)
                markVectorWord(group, 18, first: 20, step: 83)
                markVectorWord(group, 19, first: 58, step: 83)
                markVectorWord(group, 20, first: 13, step: 83)
                markVectorWord(group, 21, first: 51, step: 83)
                markVectorWord(group, 22, first: 6, step: 83)
                markVectorWord(group, 23, first: 44, step: 83)
                markVectorWord(group, 24, first: 82, step: 83)
                markVectorWord(group, 25, first: 37, step: 83)
                markVectorWord(group, 26, first: 75, step: 83)
                markVectorWord(group, 27, first: 30, step: 83)
                markVectorWord(group, 28, first: 68, step: 83)
                markVectorWord(group, 29, first: 23, step: 83)
                markVectorWord(group, 30, first: 61, step: 83)
                markVectorWord(group, 31, first: 16, step: 83)
                markVectorWord(group, 32, first: 54, step: 83)
                markVectorWord(group, 33, first: 9, step: 83)
                markVectorWord(group, 34, first: 47, step: 83)
                markVectorWord(group, 35, first: 2, step: 83)
                markVectorWord(group, 36, first: 40, step: 83)
                markVectorWord(group, 37, first: 78, step: 83)
                markVectorWord(group, 38, first: 33, step: 83)
                markVectorWord(group, 39, first: 71, step: 83)
                markVectorWord(group, 40, first: 26, step: 83)
                markVectorWord(group, 41, first: 64, step: 83)
                markVectorWord(group, 42, first: 19, step: 83)
                markVectorWord(group, 43, first: 57, step: 83)
                markVectorWord(group, 44, first: 12, step: 83)
                markVectorWord(group, 45, first: 50, step: 83)
                markVectorWord(group, 46, first: 5, step: 83)
                markVectorWord(group, 47, first: 43, step: 83)
                markVectorWord(group, 48, first: 81, step: 83)
                markVectorWord(group, 49, first: 36, step: 83)
                markVectorWord(group, 50, first: 74, step: 83)
                markVectorWord(group, 51, first: 29, step: 83)
                markVectorWord(group, 52, first: 67, step: 83)
                markVectorWord(group, 53, first: 22, step: 83)
                markVectorWord(group, 54, first: 60, step: 83)
                markVectorWord(group, 55, first: 15, step: 83)
                markVectorWord(group, 56, first: 53, step: 83)
                markVectorWord(group, 57, first: 8, step: 83)
                markVectorWord(group, 58, first: 46, step: 83)
                markVectorWord(group, 59, first: 1, step: 83)
                markVectorWord(group, 60, first: 39, step: 83)
                markVectorWord(group, 61, first: 77, step: 83)
                markVectorWord(group, 62, first: 32, step: 83)
                markVectorWord(group, 63, first: 70, step: 83)
                markVectorWord(group, 64, first: 25, step: 83)
                markVectorWord(group, 65, first: 63, step: 83)
                markVectorWord(group, 66, first: 18, step: 83)
                markVectorWord(group, 67, first: 56, step: 83)
                markVectorWord(group, 68, first: 11, step: 83)
                markVectorWord(group, 69, first: 49, step: 83)
                markVectorWord(group, 70, first: 4, step: 83)
                markVectorWord(group, 71, first: 42, step: 83)
                markVectorWord(group, 72, first: 80, step: 83)
                markVectorWord(group, 73, first: 35, step: 83)
                markVectorWord(group, 74, first: 73, step: 83)
                markVectorWord(group, 75, first: 28, step: 83)
                markVectorWord(group, 76, first: 66, step: 83)
                markVectorWord(group, 77, first: 21, step: 83)
                markVectorWord(group, 78, first: 59, step: 83)
                markVectorWord(group, 79, first: 14, step: 83)
                markVectorWord(group, 80, first: 52, step: 83)
                markVectorWord(group, 81, first: 7, step: 83)
                markVectorWord(group, 82, first: 45, step: 83)
                offset &+= sweep.stride
            }
        case 85:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 85)
                markVectorWord(group, 1, first: 42, step: 85)
                markVectorWord(group, 2, first: 84, step: 85)
                markVectorWord(group, 3, first: 41, step: 85)
                markVectorWord(group, 4, first: 83, step: 85)
                markVectorWord(group, 5, first: 40, step: 85)
                markVectorWord(group, 6, first: 82, step: 85)
                markVectorWord(group, 7, first: 39, step: 85)
                markVectorWord(group, 8, first: 81, step: 85)
                markVectorWord(group, 9, first: 38, step: 85)
                markVectorWord(group, 10, first: 80, step: 85)
                markVectorWord(group, 11, first: 37, step: 85)
                markVectorWord(group, 12, first: 79, step: 85)
                markVectorWord(group, 13, first: 36, step: 85)
                markVectorWord(group, 14, first: 78, step: 85)
                markVectorWord(group, 15, first: 35, step: 85)
                markVectorWord(group, 16, first: 77, step: 85)
                markVectorWord(group, 17, first: 34, step: 85)
                markVectorWord(group, 18, first: 76, step: 85)
                markVectorWord(group, 19, first: 33, step: 85)
                markVectorWord(group, 20, first: 75, step: 85)
                markVectorWord(group, 21, first: 32, step: 85)
                markVectorWord(group, 22, first: 74, step: 85)
                markVectorWord(group, 23, first: 31, step: 85)
                markVectorWord(group, 24, first: 73, step: 85)
                markVectorWord(group, 25, first: 30, step: 85)
                markVectorWord(group, 26, first: 72, step: 85)
                markVectorWord(group, 27, first: 29, step: 85)
                markVectorWord(group, 28, first: 71, step: 85)
                markVectorWord(group, 29, first: 28, step: 85)
                markVectorWord(group, 30, first: 70, step: 85)
                markVectorWord(group, 31, first: 27, step: 85)
                markVectorWord(group, 32, first: 69, step: 85)
                markVectorWord(group, 33, first: 26, step: 85)
                markVectorWord(group, 34, first: 68, step: 85)
                markVectorWord(group, 35, first: 25, step: 85)
                markVectorWord(group, 36, first: 67, step: 85)
                markVectorWord(group, 37, first: 24, step: 85)
                markVectorWord(group, 38, first: 66, step: 85)
                markVectorWord(group, 39, first: 23, step: 85)
                markVectorWord(group, 40, first: 65, step: 85)
                markVectorWord(group, 41, first: 22, step: 85)
                markVectorWord(group, 42, first: 64, step: 85)
                markVectorWord(group, 43, first: 21, step: 85)
                markVectorWord(group, 44, first: 63, step: 85)
                markVectorWord(group, 45, first: 20, step: 85)
                markVectorWord(group, 46, first: 62, step: 85)
                markVectorWord(group, 47, first: 19, step: 85)
                markVectorWord(group, 48, first: 61, step: 85)
                markVectorWord(group, 49, first: 18, step: 85)
                markVectorWord(group, 50, first: 60, step: 85)
                markVectorWord(group, 51, first: 17, step: 85)
                markVectorWord(group, 52, first: 59, step: 85)
                markVectorWord(group, 53, first: 16, step: 85)
                markVectorWord(group, 54, first: 58, step: 85)
                markVectorWord(group, 55, first: 15, step: 85)
                markVectorWord(group, 56, first: 57, step: 85)
                markVectorWord(group, 57, first: 14, step: 85)
                markVectorWord(group, 58, first: 56, step: 85)
                markVectorWord(group, 59, first: 13, step: 85)
                markVectorWord(group, 60, first: 55, step: 85)
                markVectorWord(group, 61, first: 12, step: 85)
                markVectorWord(group, 62, first: 54, step: 85)
                markVectorWord(group, 63, first: 11, step: 85)
                markVectorWord(group, 64, first: 53, step: 85)
                markVectorWord(group, 65, first: 10, step: 85)
                markVectorWord(group, 66, first: 52, step: 85)
                markVectorWord(group, 67, first: 9, step: 85)
                markVectorWord(group, 68, first: 51, step: 85)
                markVectorWord(group, 69, first: 8, step: 85)
                markVectorWord(group, 70, first: 50, step: 85)
                markVectorWord(group, 71, first: 7, step: 85)
                markVectorWord(group, 72, first: 49, step: 85)
                markVectorWord(group, 73, first: 6, step: 85)
                markVectorWord(group, 74, first: 48, step: 85)
                markVectorWord(group, 75, first: 5, step: 85)
                markVectorWord(group, 76, first: 47, step: 85)
                markVectorWord(group, 77, first: 4, step: 85)
                markVectorWord(group, 78, first: 46, step: 85)
                markVectorWord(group, 79, first: 3, step: 85)
                markVectorWord(group, 80, first: 45, step: 85)
                markVectorWord(group, 81, first: 2, step: 85)
                markVectorWord(group, 82, first: 44, step: 85)
                markVectorWord(group, 83, first: 1, step: 85)
                markVectorWord(group, 84, first: 43, step: 85)
                offset &+= sweep.stride
            }
        case 87:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 87)
                markVectorWord(group, 1, first: 46, step: 87)
                markVectorWord(group, 2, first: 5, step: 87)
                markVectorWord(group, 3, first: 51, step: 87)
                markVectorWord(group, 4, first: 10, step: 87)
                markVectorWord(group, 5, first: 56, step: 87)
                markVectorWord(group, 6, first: 15, step: 87)
                markVectorWord(group, 7, first: 61, step: 87)
                markVectorWord(group, 8, first: 20, step: 87)
                markVectorWord(group, 9, first: 66, step: 87)
                markVectorWord(group, 10, first: 25, step: 87)
                markVectorWord(group, 11, first: 71, step: 87)
                markVectorWord(group, 12, first: 30, step: 87)
                markVectorWord(group, 13, first: 76, step: 87)
                markVectorWord(group, 14, first: 35, step: 87)
                markVectorWord(group, 15, first: 81, step: 87)
                markVectorWord(group, 16, first: 40, step: 87)
                markVectorWord(group, 17, first: 86, step: 87)
                markVectorWord(group, 18, first: 45, step: 87)
                markVectorWord(group, 19, first: 4, step: 87)
                markVectorWord(group, 20, first: 50, step: 87)
                markVectorWord(group, 21, first: 9, step: 87)
                markVectorWord(group, 22, first: 55, step: 87)
                markVectorWord(group, 23, first: 14, step: 87)
                markVectorWord(group, 24, first: 60, step: 87)
                markVectorWord(group, 25, first: 19, step: 87)
                markVectorWord(group, 26, first: 65, step: 87)
                markVectorWord(group, 27, first: 24, step: 87)
                markVectorWord(group, 28, first: 70, step: 87)
                markVectorWord(group, 29, first: 29, step: 87)
                markVectorWord(group, 30, first: 75, step: 87)
                markVectorWord(group, 31, first: 34, step: 87)
                markVectorWord(group, 32, first: 80, step: 87)
                markVectorWord(group, 33, first: 39, step: 87)
                markVectorWord(group, 34, first: 85, step: 87)
                markVectorWord(group, 35, first: 44, step: 87)
                markVectorWord(group, 36, first: 3, step: 87)
                markVectorWord(group, 37, first: 49, step: 87)
                markVectorWord(group, 38, first: 8, step: 87)
                markVectorWord(group, 39, first: 54, step: 87)
                markVectorWord(group, 40, first: 13, step: 87)
                markVectorWord(group, 41, first: 59, step: 87)
                markVectorWord(group, 42, first: 18, step: 87)
                markVectorWord(group, 43, first: 64, step: 87)
                markVectorWord(group, 44, first: 23, step: 87)
                markVectorWord(group, 45, first: 69, step: 87)
                markVectorWord(group, 46, first: 28, step: 87)
                markVectorWord(group, 47, first: 74, step: 87)
                markVectorWord(group, 48, first: 33, step: 87)
                markVectorWord(group, 49, first: 79, step: 87)
                markVectorWord(group, 50, first: 38, step: 87)
                markVectorWord(group, 51, first: 84, step: 87)
                markVectorWord(group, 52, first: 43, step: 87)
                markVectorWord(group, 53, first: 2, step: 87)
                markVectorWord(group, 54, first: 48, step: 87)
                markVectorWord(group, 55, first: 7, step: 87)
                markVectorWord(group, 56, first: 53, step: 87)
                markVectorWord(group, 57, first: 12, step: 87)
                markVectorWord(group, 58, first: 58, step: 87)
                markVectorWord(group, 59, first: 17, step: 87)
                markVectorWord(group, 60, first: 63, step: 87)
                markVectorWord(group, 61, first: 22, step: 87)
                markVectorWord(group, 62, first: 68, step: 87)
                markVectorWord(group, 63, first: 27, step: 87)
                markVectorWord(group, 64, first: 73, step: 87)
                markVectorWord(group, 65, first: 32, step: 87)
                markVectorWord(group, 66, first: 78, step: 87)
                markVectorWord(group, 67, first: 37, step: 87)
                markVectorWord(group, 68, first: 83, step: 87)
                markVectorWord(group, 69, first: 42, step: 87)
                markVectorWord(group, 70, first: 1, step: 87)
                markVectorWord(group, 71, first: 47, step: 87)
                markVectorWord(group, 72, first: 6, step: 87)
                markVectorWord(group, 73, first: 52, step: 87)
                markVectorWord(group, 74, first: 11, step: 87)
                markVectorWord(group, 75, first: 57, step: 87)
                markVectorWord(group, 76, first: 16, step: 87)
                markVectorWord(group, 77, first: 62, step: 87)
                markVectorWord(group, 78, first: 21, step: 87)
                markVectorWord(group, 79, first: 67, step: 87)
                markVectorWord(group, 80, first: 26, step: 87)
                markVectorWord(group, 81, first: 72, step: 87)
                markVectorWord(group, 82, first: 31, step: 87)
                markVectorWord(group, 83, first: 77, step: 87)
                markVectorWord(group, 84, first: 36, step: 87)
                markVectorWord(group, 85, first: 82, step: 87)
                markVectorWord(group, 86, first: 41, step: 87)
                offset &+= sweep.stride
            }
        case 89:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 89)
                markVectorWord(group, 1, first: 50, step: 89)
                markVectorWord(group, 2, first: 11, step: 89)
                markVectorWord(group, 3, first: 61, step: 89)
                markVectorWord(group, 4, first: 22, step: 89)
                markVectorWord(group, 5, first: 72, step: 89)
                markVectorWord(group, 6, first: 33, step: 89)
                markVectorWord(group, 7, first: 83, step: 89)
                markVectorWord(group, 8, first: 44, step: 89)
                markVectorWord(group, 9, first: 5, step: 89)
                markVectorWord(group, 10, first: 55, step: 89)
                markVectorWord(group, 11, first: 16, step: 89)
                markVectorWord(group, 12, first: 66, step: 89)
                markVectorWord(group, 13, first: 27, step: 89)
                markVectorWord(group, 14, first: 77, step: 89)
                markVectorWord(group, 15, first: 38, step: 89)
                markVectorWord(group, 16, first: 88, step: 89)
                markVectorWord(group, 17, first: 49, step: 89)
                markVectorWord(group, 18, first: 10, step: 89)
                markVectorWord(group, 19, first: 60, step: 89)
                markVectorWord(group, 20, first: 21, step: 89)
                markVectorWord(group, 21, first: 71, step: 89)
                markVectorWord(group, 22, first: 32, step: 89)
                markVectorWord(group, 23, first: 82, step: 89)
                markVectorWord(group, 24, first: 43, step: 89)
                markVectorWord(group, 25, first: 4, step: 89)
                markVectorWord(group, 26, first: 54, step: 89)
                markVectorWord(group, 27, first: 15, step: 89)
                markVectorWord(group, 28, first: 65, step: 89)
                markVectorWord(group, 29, first: 26, step: 89)
                markVectorWord(group, 30, first: 76, step: 89)
                markVectorWord(group, 31, first: 37, step: 89)
                markVectorWord(group, 32, first: 87, step: 89)
                markVectorWord(group, 33, first: 48, step: 89)
                markVectorWord(group, 34, first: 9, step: 89)
                markVectorWord(group, 35, first: 59, step: 89)
                markVectorWord(group, 36, first: 20, step: 89)
                markVectorWord(group, 37, first: 70, step: 89)
                markVectorWord(group, 38, first: 31, step: 89)
                markVectorWord(group, 39, first: 81, step: 89)
                markVectorWord(group, 40, first: 42, step: 89)
                markVectorWord(group, 41, first: 3, step: 89)
                markVectorWord(group, 42, first: 53, step: 89)
                markVectorWord(group, 43, first: 14, step: 89)
                markVectorWord(group, 44, first: 64, step: 89)
                markVectorWord(group, 45, first: 25, step: 89)
                markVectorWord(group, 46, first: 75, step: 89)
                markVectorWord(group, 47, first: 36, step: 89)
                markVectorWord(group, 48, first: 86, step: 89)
                markVectorWord(group, 49, first: 47, step: 89)
                markVectorWord(group, 50, first: 8, step: 89)
                markVectorWord(group, 51, first: 58, step: 89)
                markVectorWord(group, 52, first: 19, step: 89)
                markVectorWord(group, 53, first: 69, step: 89)
                markVectorWord(group, 54, first: 30, step: 89)
                markVectorWord(group, 55, first: 80, step: 89)
                markVectorWord(group, 56, first: 41, step: 89)
                markVectorWord(group, 57, first: 2, step: 89)
                markVectorWord(group, 58, first: 52, step: 89)
                markVectorWord(group, 59, first: 13, step: 89)
                markVectorWord(group, 60, first: 63, step: 89)
                markVectorWord(group, 61, first: 24, step: 89)
                markVectorWord(group, 62, first: 74, step: 89)
                markVectorWord(group, 63, first: 35, step: 89)
                markVectorWord(group, 64, first: 85, step: 89)
                markVectorWord(group, 65, first: 46, step: 89)
                markVectorWord(group, 66, first: 7, step: 89)
                markVectorWord(group, 67, first: 57, step: 89)
                markVectorWord(group, 68, first: 18, step: 89)
                markVectorWord(group, 69, first: 68, step: 89)
                markVectorWord(group, 70, first: 29, step: 89)
                markVectorWord(group, 71, first: 79, step: 89)
                markVectorWord(group, 72, first: 40, step: 89)
                markVectorWord(group, 73, first: 1, step: 89)
                markVectorWord(group, 74, first: 51, step: 89)
                markVectorWord(group, 75, first: 12, step: 89)
                markVectorWord(group, 76, first: 62, step: 89)
                markVectorWord(group, 77, first: 23, step: 89)
                markVectorWord(group, 78, first: 73, step: 89)
                markVectorWord(group, 79, first: 34, step: 89)
                markVectorWord(group, 80, first: 84, step: 89)
                markVectorWord(group, 81, first: 45, step: 89)
                markVectorWord(group, 82, first: 6, step: 89)
                markVectorWord(group, 83, first: 56, step: 89)
                markVectorWord(group, 84, first: 17, step: 89)
                markVectorWord(group, 85, first: 67, step: 89)
                markVectorWord(group, 86, first: 28, step: 89)
                markVectorWord(group, 87, first: 78, step: 89)
                markVectorWord(group, 88, first: 39, step: 89)
                offset &+= sweep.stride
            }
        case 91:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 91)
                markVectorWord(group, 1, first: 54, step: 91)
                markVectorWord(group, 2, first: 17, step: 91)
                markVectorWord(group, 3, first: 71, step: 91)
                markVectorWord(group, 4, first: 34, step: 91)
                markVectorWord(group, 5, first: 88, step: 91)
                markVectorWord(group, 6, first: 51, step: 91)
                markVectorWord(group, 7, first: 14, step: 91)
                markVectorWord(group, 8, first: 68, step: 91)
                markVectorWord(group, 9, first: 31, step: 91)
                markVectorWord(group, 10, first: 85, step: 91)
                markVectorWord(group, 11, first: 48, step: 91)
                markVectorWord(group, 12, first: 11, step: 91)
                markVectorWord(group, 13, first: 65, step: 91)
                markVectorWord(group, 14, first: 28, step: 91)
                markVectorWord(group, 15, first: 82, step: 91)
                markVectorWord(group, 16, first: 45, step: 91)
                markVectorWord(group, 17, first: 8, step: 91)
                markVectorWord(group, 18, first: 62, step: 91)
                markVectorWord(group, 19, first: 25, step: 91)
                markVectorWord(group, 20, first: 79, step: 91)
                markVectorWord(group, 21, first: 42, step: 91)
                markVectorWord(group, 22, first: 5, step: 91)
                markVectorWord(group, 23, first: 59, step: 91)
                markVectorWord(group, 24, first: 22, step: 91)
                markVectorWord(group, 25, first: 76, step: 91)
                markVectorWord(group, 26, first: 39, step: 91)
                markVectorWord(group, 27, first: 2, step: 91)
                markVectorWord(group, 28, first: 56, step: 91)
                markVectorWord(group, 29, first: 19, step: 91)
                markVectorWord(group, 30, first: 73, step: 91)
                markVectorWord(group, 31, first: 36, step: 91)
                markVectorWord(group, 32, first: 90, step: 91)
                markVectorWord(group, 33, first: 53, step: 91)
                markVectorWord(group, 34, first: 16, step: 91)
                markVectorWord(group, 35, first: 70, step: 91)
                markVectorWord(group, 36, first: 33, step: 91)
                markVectorWord(group, 37, first: 87, step: 91)
                markVectorWord(group, 38, first: 50, step: 91)
                markVectorWord(group, 39, first: 13, step: 91)
                markVectorWord(group, 40, first: 67, step: 91)
                markVectorWord(group, 41, first: 30, step: 91)
                markVectorWord(group, 42, first: 84, step: 91)
                markVectorWord(group, 43, first: 47, step: 91)
                markVectorWord(group, 44, first: 10, step: 91)
                markVectorWord(group, 45, first: 64, step: 91)
                markVectorWord(group, 46, first: 27, step: 91)
                markVectorWord(group, 47, first: 81, step: 91)
                markVectorWord(group, 48, first: 44, step: 91)
                markVectorWord(group, 49, first: 7, step: 91)
                markVectorWord(group, 50, first: 61, step: 91)
                markVectorWord(group, 51, first: 24, step: 91)
                markVectorWord(group, 52, first: 78, step: 91)
                markVectorWord(group, 53, first: 41, step: 91)
                markVectorWord(group, 54, first: 4, step: 91)
                markVectorWord(group, 55, first: 58, step: 91)
                markVectorWord(group, 56, first: 21, step: 91)
                markVectorWord(group, 57, first: 75, step: 91)
                markVectorWord(group, 58, first: 38, step: 91)
                markVectorWord(group, 59, first: 1, step: 91)
                markVectorWord(group, 60, first: 55, step: 91)
                markVectorWord(group, 61, first: 18, step: 91)
                markVectorWord(group, 62, first: 72, step: 91)
                markVectorWord(group, 63, first: 35, step: 91)
                markVectorWord(group, 64, first: 89, step: 91)
                markVectorWord(group, 65, first: 52, step: 91)
                markVectorWord(group, 66, first: 15, step: 91)
                markVectorWord(group, 67, first: 69, step: 91)
                markVectorWord(group, 68, first: 32, step: 91)
                markVectorWord(group, 69, first: 86, step: 91)
                markVectorWord(group, 70, first: 49, step: 91)
                markVectorWord(group, 71, first: 12, step: 91)
                markVectorWord(group, 72, first: 66, step: 91)
                markVectorWord(group, 73, first: 29, step: 91)
                markVectorWord(group, 74, first: 83, step: 91)
                markVectorWord(group, 75, first: 46, step: 91)
                markVectorWord(group, 76, first: 9, step: 91)
                markVectorWord(group, 77, first: 63, step: 91)
                markVectorWord(group, 78, first: 26, step: 91)
                markVectorWord(group, 79, first: 80, step: 91)
                markVectorWord(group, 80, first: 43, step: 91)
                markVectorWord(group, 81, first: 6, step: 91)
                markVectorWord(group, 82, first: 60, step: 91)
                markVectorWord(group, 83, first: 23, step: 91)
                markVectorWord(group, 84, first: 77, step: 91)
                markVectorWord(group, 85, first: 40, step: 91)
                markVectorWord(group, 86, first: 3, step: 91)
                markVectorWord(group, 87, first: 57, step: 91)
                markVectorWord(group, 88, first: 20, step: 91)
                markVectorWord(group, 89, first: 74, step: 91)
                markVectorWord(group, 90, first: 37, step: 91)
                offset &+= sweep.stride
            }
        case 93:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 93)
                markVectorWord(group, 1, first: 58, step: 93)
                markVectorWord(group, 2, first: 23, step: 93)
                markVectorWord(group, 3, first: 81, step: 93)
                markVectorWord(group, 4, first: 46, step: 93)
                markVectorWord(group, 5, first: 11, step: 93)
                markVectorWord(group, 6, first: 69, step: 93)
                markVectorWord(group, 7, first: 34, step: 93)
                markVectorWord(group, 8, first: 92, step: 93)
                markVectorWord(group, 9, first: 57, step: 93)
                markVectorWord(group, 10, first: 22, step: 93)
                markVectorWord(group, 11, first: 80, step: 93)
                markVectorWord(group, 12, first: 45, step: 93)
                markVectorWord(group, 13, first: 10, step: 93)
                markVectorWord(group, 14, first: 68, step: 93)
                markVectorWord(group, 15, first: 33, step: 93)
                markVectorWord(group, 16, first: 91, step: 93)
                markVectorWord(group, 17, first: 56, step: 93)
                markVectorWord(group, 18, first: 21, step: 93)
                markVectorWord(group, 19, first: 79, step: 93)
                markVectorWord(group, 20, first: 44, step: 93)
                markVectorWord(group, 21, first: 9, step: 93)
                markVectorWord(group, 22, first: 67, step: 93)
                markVectorWord(group, 23, first: 32, step: 93)
                markVectorWord(group, 24, first: 90, step: 93)
                markVectorWord(group, 25, first: 55, step: 93)
                markVectorWord(group, 26, first: 20, step: 93)
                markVectorWord(group, 27, first: 78, step: 93)
                markVectorWord(group, 28, first: 43, step: 93)
                markVectorWord(group, 29, first: 8, step: 93)
                markVectorWord(group, 30, first: 66, step: 93)
                markVectorWord(group, 31, first: 31, step: 93)
                markVectorWord(group, 32, first: 89, step: 93)
                markVectorWord(group, 33, first: 54, step: 93)
                markVectorWord(group, 34, first: 19, step: 93)
                markVectorWord(group, 35, first: 77, step: 93)
                markVectorWord(group, 36, first: 42, step: 93)
                markVectorWord(group, 37, first: 7, step: 93)
                markVectorWord(group, 38, first: 65, step: 93)
                markVectorWord(group, 39, first: 30, step: 93)
                markVectorWord(group, 40, first: 88, step: 93)
                markVectorWord(group, 41, first: 53, step: 93)
                markVectorWord(group, 42, first: 18, step: 93)
                markVectorWord(group, 43, first: 76, step: 93)
                markVectorWord(group, 44, first: 41, step: 93)
                markVectorWord(group, 45, first: 6, step: 93)
                markVectorWord(group, 46, first: 64, step: 93)
                markVectorWord(group, 47, first: 29, step: 93)
                markVectorWord(group, 48, first: 87, step: 93)
                markVectorWord(group, 49, first: 52, step: 93)
                markVectorWord(group, 50, first: 17, step: 93)
                markVectorWord(group, 51, first: 75, step: 93)
                markVectorWord(group, 52, first: 40, step: 93)
                markVectorWord(group, 53, first: 5, step: 93)
                markVectorWord(group, 54, first: 63, step: 93)
                markVectorWord(group, 55, first: 28, step: 93)
                markVectorWord(group, 56, first: 86, step: 93)
                markVectorWord(group, 57, first: 51, step: 93)
                markVectorWord(group, 58, first: 16, step: 93)
                markVectorWord(group, 59, first: 74, step: 93)
                markVectorWord(group, 60, first: 39, step: 93)
                markVectorWord(group, 61, first: 4, step: 93)
                markVectorWord(group, 62, first: 62, step: 93)
                markVectorWord(group, 63, first: 27, step: 93)
                markVectorWord(group, 64, first: 85, step: 93)
                markVectorWord(group, 65, first: 50, step: 93)
                markVectorWord(group, 66, first: 15, step: 93)
                markVectorWord(group, 67, first: 73, step: 93)
                markVectorWord(group, 68, first: 38, step: 93)
                markVectorWord(group, 69, first: 3, step: 93)
                markVectorWord(group, 70, first: 61, step: 93)
                markVectorWord(group, 71, first: 26, step: 93)
                markVectorWord(group, 72, first: 84, step: 93)
                markVectorWord(group, 73, first: 49, step: 93)
                markVectorWord(group, 74, first: 14, step: 93)
                markVectorWord(group, 75, first: 72, step: 93)
                markVectorWord(group, 76, first: 37, step: 93)
                markVectorWord(group, 77, first: 2, step: 93)
                markVectorWord(group, 78, first: 60, step: 93)
                markVectorWord(group, 79, first: 25, step: 93)
                markVectorWord(group, 80, first: 83, step: 93)
                markVectorWord(group, 81, first: 48, step: 93)
                markVectorWord(group, 82, first: 13, step: 93)
                markVectorWord(group, 83, first: 71, step: 93)
                markVectorWord(group, 84, first: 36, step: 93)
                markVectorWord(group, 85, first: 1, step: 93)
                markVectorWord(group, 86, first: 59, step: 93)
                markVectorWord(group, 87, first: 24, step: 93)
                markVectorWord(group, 88, first: 82, step: 93)
                markVectorWord(group, 89, first: 47, step: 93)
                markVectorWord(group, 90, first: 12, step: 93)
                markVectorWord(group, 91, first: 70, step: 93)
                markVectorWord(group, 92, first: 35, step: 93)
                offset &+= sweep.stride
            }
        case 95:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 95)
                markVectorWord(group, 1, first: 62, step: 95)
                markVectorWord(group, 2, first: 29, step: 95)
                markVectorWord(group, 3, first: 91, step: 95)
                markVectorWord(group, 4, first: 58, step: 95)
                markVectorWord(group, 5, first: 25, step: 95)
                markVectorWord(group, 6, first: 87, step: 95)
                markVectorWord(group, 7, first: 54, step: 95)
                markVectorWord(group, 8, first: 21, step: 95)
                markVectorWord(group, 9, first: 83, step: 95)
                markVectorWord(group, 10, first: 50, step: 95)
                markVectorWord(group, 11, first: 17, step: 95)
                markVectorWord(group, 12, first: 79, step: 95)
                markVectorWord(group, 13, first: 46, step: 95)
                markVectorWord(group, 14, first: 13, step: 95)
                markVectorWord(group, 15, first: 75, step: 95)
                markVectorWord(group, 16, first: 42, step: 95)
                markVectorWord(group, 17, first: 9, step: 95)
                markVectorWord(group, 18, first: 71, step: 95)
                markVectorWord(group, 19, first: 38, step: 95)
                markVectorWord(group, 20, first: 5, step: 95)
                markVectorWord(group, 21, first: 67, step: 95)
                markVectorWord(group, 22, first: 34, step: 95)
                markVectorWord(group, 23, first: 1, step: 95)
                markVectorWord(group, 24, first: 63, step: 95)
                markVectorWord(group, 25, first: 30, step: 95)
                markVectorWord(group, 26, first: 92, step: 95)
                markVectorWord(group, 27, first: 59, step: 95)
                markVectorWord(group, 28, first: 26, step: 95)
                markVectorWord(group, 29, first: 88, step: 95)
                markVectorWord(group, 30, first: 55, step: 95)
                markVectorWord(group, 31, first: 22, step: 95)
                markVectorWord(group, 32, first: 84, step: 95)
                markVectorWord(group, 33, first: 51, step: 95)
                markVectorWord(group, 34, first: 18, step: 95)
                markVectorWord(group, 35, first: 80, step: 95)
                markVectorWord(group, 36, first: 47, step: 95)
                markVectorWord(group, 37, first: 14, step: 95)
                markVectorWord(group, 38, first: 76, step: 95)
                markVectorWord(group, 39, first: 43, step: 95)
                markVectorWord(group, 40, first: 10, step: 95)
                markVectorWord(group, 41, first: 72, step: 95)
                markVectorWord(group, 42, first: 39, step: 95)
                markVectorWord(group, 43, first: 6, step: 95)
                markVectorWord(group, 44, first: 68, step: 95)
                markVectorWord(group, 45, first: 35, step: 95)
                markVectorWord(group, 46, first: 2, step: 95)
                markVectorWord(group, 47, first: 64, step: 95)
                markVectorWord(group, 48, first: 31, step: 95)
                markVectorWord(group, 49, first: 93, step: 95)
                markVectorWord(group, 50, first: 60, step: 95)
                markVectorWord(group, 51, first: 27, step: 95)
                markVectorWord(group, 52, first: 89, step: 95)
                markVectorWord(group, 53, first: 56, step: 95)
                markVectorWord(group, 54, first: 23, step: 95)
                markVectorWord(group, 55, first: 85, step: 95)
                markVectorWord(group, 56, first: 52, step: 95)
                markVectorWord(group, 57, first: 19, step: 95)
                markVectorWord(group, 58, first: 81, step: 95)
                markVectorWord(group, 59, first: 48, step: 95)
                markVectorWord(group, 60, first: 15, step: 95)
                markVectorWord(group, 61, first: 77, step: 95)
                markVectorWord(group, 62, first: 44, step: 95)
                markVectorWord(group, 63, first: 11, step: 95)
                markVectorWord(group, 64, first: 73, step: 95)
                markVectorWord(group, 65, first: 40, step: 95)
                markVectorWord(group, 66, first: 7, step: 95)
                markVectorWord(group, 67, first: 69, step: 95)
                markVectorWord(group, 68, first: 36, step: 95)
                markVectorWord(group, 69, first: 3, step: 95)
                markVectorWord(group, 70, first: 65, step: 95)
                markVectorWord(group, 71, first: 32, step: 95)
                markVectorWord(group, 72, first: 94, step: 95)
                markVectorWord(group, 73, first: 61, step: 95)
                markVectorWord(group, 74, first: 28, step: 95)
                markVectorWord(group, 75, first: 90, step: 95)
                markVectorWord(group, 76, first: 57, step: 95)
                markVectorWord(group, 77, first: 24, step: 95)
                markVectorWord(group, 78, first: 86, step: 95)
                markVectorWord(group, 79, first: 53, step: 95)
                markVectorWord(group, 80, first: 20, step: 95)
                markVectorWord(group, 81, first: 82, step: 95)
                markVectorWord(group, 82, first: 49, step: 95)
                markVectorWord(group, 83, first: 16, step: 95)
                markVectorWord(group, 84, first: 78, step: 95)
                markVectorWord(group, 85, first: 45, step: 95)
                markVectorWord(group, 86, first: 12, step: 95)
                markVectorWord(group, 87, first: 74, step: 95)
                markVectorWord(group, 88, first: 41, step: 95)
                markVectorWord(group, 89, first: 8, step: 95)
                markVectorWord(group, 90, first: 70, step: 95)
                markVectorWord(group, 91, first: 37, step: 95)
                markVectorWord(group, 92, first: 4, step: 95)
                markVectorWord(group, 93, first: 66, step: 95)
                markVectorWord(group, 94, first: 33, step: 95)
                offset &+= sweep.stride
            }
        case 97:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 97)
                markVectorWord(group, 1, first: 66, step: 97)
                markVectorWord(group, 2, first: 35, step: 97)
                markVectorWord(group, 3, first: 4, step: 97)
                markVectorWord(group, 4, first: 70, step: 97)
                markVectorWord(group, 5, first: 39, step: 97)
                markVectorWord(group, 6, first: 8, step: 97)
                markVectorWord(group, 7, first: 74, step: 97)
                markVectorWord(group, 8, first: 43, step: 97)
                markVectorWord(group, 9, first: 12, step: 97)
                markVectorWord(group, 10, first: 78, step: 97)
                markVectorWord(group, 11, first: 47, step: 97)
                markVectorWord(group, 12, first: 16, step: 97)
                markVectorWord(group, 13, first: 82, step: 97)
                markVectorWord(group, 14, first: 51, step: 97)
                markVectorWord(group, 15, first: 20, step: 97)
                markVectorWord(group, 16, first: 86, step: 97)
                markVectorWord(group, 17, first: 55, step: 97)
                markVectorWord(group, 18, first: 24, step: 97)
                markVectorWord(group, 19, first: 90, step: 97)
                markVectorWord(group, 20, first: 59, step: 97)
                markVectorWord(group, 21, first: 28, step: 97)
                markVectorWord(group, 22, first: 94, step: 97)
                markVectorWord(group, 23, first: 63, step: 97)
                markVectorWord(group, 24, first: 32, step: 97)
                markVectorWord(group, 25, first: 1, step: 97)
                markVectorWord(group, 26, first: 67, step: 97)
                markVectorWord(group, 27, first: 36, step: 97)
                markVectorWord(group, 28, first: 5, step: 97)
                markVectorWord(group, 29, first: 71, step: 97)
                markVectorWord(group, 30, first: 40, step: 97)
                markVectorWord(group, 31, first: 9, step: 97)
                markVectorWord(group, 32, first: 75, step: 97)
                markVectorWord(group, 33, first: 44, step: 97)
                markVectorWord(group, 34, first: 13, step: 97)
                markVectorWord(group, 35, first: 79, step: 97)
                markVectorWord(group, 36, first: 48, step: 97)
                markVectorWord(group, 37, first: 17, step: 97)
                markVectorWord(group, 38, first: 83, step: 97)
                markVectorWord(group, 39, first: 52, step: 97)
                markVectorWord(group, 40, first: 21, step: 97)
                markVectorWord(group, 41, first: 87, step: 97)
                markVectorWord(group, 42, first: 56, step: 97)
                markVectorWord(group, 43, first: 25, step: 97)
                markVectorWord(group, 44, first: 91, step: 97)
                markVectorWord(group, 45, first: 60, step: 97)
                markVectorWord(group, 46, first: 29, step: 97)
                markVectorWord(group, 47, first: 95, step: 97)
                markVectorWord(group, 48, first: 64, step: 97)
                markVectorWord(group, 49, first: 33, step: 97)
                markVectorWord(group, 50, first: 2, step: 97)
                markVectorWord(group, 51, first: 68, step: 97)
                markVectorWord(group, 52, first: 37, step: 97)
                markVectorWord(group, 53, first: 6, step: 97)
                markVectorWord(group, 54, first: 72, step: 97)
                markVectorWord(group, 55, first: 41, step: 97)
                markVectorWord(group, 56, first: 10, step: 97)
                markVectorWord(group, 57, first: 76, step: 97)
                markVectorWord(group, 58, first: 45, step: 97)
                markVectorWord(group, 59, first: 14, step: 97)
                markVectorWord(group, 60, first: 80, step: 97)
                markVectorWord(group, 61, first: 49, step: 97)
                markVectorWord(group, 62, first: 18, step: 97)
                markVectorWord(group, 63, first: 84, step: 97)
                markVectorWord(group, 64, first: 53, step: 97)
                markVectorWord(group, 65, first: 22, step: 97)
                markVectorWord(group, 66, first: 88, step: 97)
                markVectorWord(group, 67, first: 57, step: 97)
                markVectorWord(group, 68, first: 26, step: 97)
                markVectorWord(group, 69, first: 92, step: 97)
                markVectorWord(group, 70, first: 61, step: 97)
                markVectorWord(group, 71, first: 30, step: 97)
                markVectorWord(group, 72, first: 96, step: 97)
                markVectorWord(group, 73, first: 65, step: 97)
                markVectorWord(group, 74, first: 34, step: 97)
                markVectorWord(group, 75, first: 3, step: 97)
                markVectorWord(group, 76, first: 69, step: 97)
                markVectorWord(group, 77, first: 38, step: 97)
                markVectorWord(group, 78, first: 7, step: 97)
                markVectorWord(group, 79, first: 73, step: 97)
                markVectorWord(group, 80, first: 42, step: 97)
                markVectorWord(group, 81, first: 11, step: 97)
                markVectorWord(group, 82, first: 77, step: 97)
                markVectorWord(group, 83, first: 46, step: 97)
                markVectorWord(group, 84, first: 15, step: 97)
                markVectorWord(group, 85, first: 81, step: 97)
                markVectorWord(group, 86, first: 50, step: 97)
                markVectorWord(group, 87, first: 19, step: 97)
                markVectorWord(group, 88, first: 85, step: 97)
                markVectorWord(group, 89, first: 54, step: 97)
                markVectorWord(group, 90, first: 23, step: 97)
                markVectorWord(group, 91, first: 89, step: 97)
                markVectorWord(group, 92, first: 58, step: 97)
                markVectorWord(group, 93, first: 27, step: 97)
                markVectorWord(group, 94, first: 93, step: 97)
                markVectorWord(group, 95, first: 62, step: 97)
                markVectorWord(group, 96, first: 31, step: 97)
                offset &+= sweep.stride
            }
        case 99:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 99)
                markVectorWord(group, 1, first: 70, step: 99)
                markVectorWord(group, 2, first: 41, step: 99)
                markVectorWord(group, 3, first: 12, step: 99)
                markVectorWord(group, 4, first: 82, step: 99)
                markVectorWord(group, 5, first: 53, step: 99)
                markVectorWord(group, 6, first: 24, step: 99)
                markVectorWord(group, 7, first: 94, step: 99)
                markVectorWord(group, 8, first: 65, step: 99)
                markVectorWord(group, 9, first: 36, step: 99)
                markVectorWord(group, 10, first: 7, step: 99)
                markVectorWord(group, 11, first: 77, step: 99)
                markVectorWord(group, 12, first: 48, step: 99)
                markVectorWord(group, 13, first: 19, step: 99)
                markVectorWord(group, 14, first: 89, step: 99)
                markVectorWord(group, 15, first: 60, step: 99)
                markVectorWord(group, 16, first: 31, step: 99)
                markVectorWord(group, 17, first: 2, step: 99)
                markVectorWord(group, 18, first: 72, step: 99)
                markVectorWord(group, 19, first: 43, step: 99)
                markVectorWord(group, 20, first: 14, step: 99)
                markVectorWord(group, 21, first: 84, step: 99)
                markVectorWord(group, 22, first: 55, step: 99)
                markVectorWord(group, 23, first: 26, step: 99)
                markVectorWord(group, 24, first: 96, step: 99)
                markVectorWord(group, 25, first: 67, step: 99)
                markVectorWord(group, 26, first: 38, step: 99)
                markVectorWord(group, 27, first: 9, step: 99)
                markVectorWord(group, 28, first: 79, step: 99)
                markVectorWord(group, 29, first: 50, step: 99)
                markVectorWord(group, 30, first: 21, step: 99)
                markVectorWord(group, 31, first: 91, step: 99)
                markVectorWord(group, 32, first: 62, step: 99)
                markVectorWord(group, 33, first: 33, step: 99)
                markVectorWord(group, 34, first: 4, step: 99)
                markVectorWord(group, 35, first: 74, step: 99)
                markVectorWord(group, 36, first: 45, step: 99)
                markVectorWord(group, 37, first: 16, step: 99)
                markVectorWord(group, 38, first: 86, step: 99)
                markVectorWord(group, 39, first: 57, step: 99)
                markVectorWord(group, 40, first: 28, step: 99)
                markVectorWord(group, 41, first: 98, step: 99)
                markVectorWord(group, 42, first: 69, step: 99)
                markVectorWord(group, 43, first: 40, step: 99)
                markVectorWord(group, 44, first: 11, step: 99)
                markVectorWord(group, 45, first: 81, step: 99)
                markVectorWord(group, 46, first: 52, step: 99)
                markVectorWord(group, 47, first: 23, step: 99)
                markVectorWord(group, 48, first: 93, step: 99)
                markVectorWord(group, 49, first: 64, step: 99)
                markVectorWord(group, 50, first: 35, step: 99)
                markVectorWord(group, 51, first: 6, step: 99)
                markVectorWord(group, 52, first: 76, step: 99)
                markVectorWord(group, 53, first: 47, step: 99)
                markVectorWord(group, 54, first: 18, step: 99)
                markVectorWord(group, 55, first: 88, step: 99)
                markVectorWord(group, 56, first: 59, step: 99)
                markVectorWord(group, 57, first: 30, step: 99)
                markVectorWord(group, 58, first: 1, step: 99)
                markVectorWord(group, 59, first: 71, step: 99)
                markVectorWord(group, 60, first: 42, step: 99)
                markVectorWord(group, 61, first: 13, step: 99)
                markVectorWord(group, 62, first: 83, step: 99)
                markVectorWord(group, 63, first: 54, step: 99)
                markVectorWord(group, 64, first: 25, step: 99)
                markVectorWord(group, 65, first: 95, step: 99)
                markVectorWord(group, 66, first: 66, step: 99)
                markVectorWord(group, 67, first: 37, step: 99)
                markVectorWord(group, 68, first: 8, step: 99)
                markVectorWord(group, 69, first: 78, step: 99)
                markVectorWord(group, 70, first: 49, step: 99)
                markVectorWord(group, 71, first: 20, step: 99)
                markVectorWord(group, 72, first: 90, step: 99)
                markVectorWord(group, 73, first: 61, step: 99)
                markVectorWord(group, 74, first: 32, step: 99)
                markVectorWord(group, 75, first: 3, step: 99)
                markVectorWord(group, 76, first: 73, step: 99)
                markVectorWord(group, 77, first: 44, step: 99)
                markVectorWord(group, 78, first: 15, step: 99)
                markVectorWord(group, 79, first: 85, step: 99)
                markVectorWord(group, 80, first: 56, step: 99)
                markVectorWord(group, 81, first: 27, step: 99)
                markVectorWord(group, 82, first: 97, step: 99)
                markVectorWord(group, 83, first: 68, step: 99)
                markVectorWord(group, 84, first: 39, step: 99)
                markVectorWord(group, 85, first: 10, step: 99)
                markVectorWord(group, 86, first: 80, step: 99)
                markVectorWord(group, 87, first: 51, step: 99)
                markVectorWord(group, 88, first: 22, step: 99)
                markVectorWord(group, 89, first: 92, step: 99)
                markVectorWord(group, 90, first: 63, step: 99)
                markVectorWord(group, 91, first: 34, step: 99)
                markVectorWord(group, 92, first: 5, step: 99)
                markVectorWord(group, 93, first: 75, step: 99)
                markVectorWord(group, 94, first: 46, step: 99)
                markVectorWord(group, 95, first: 17, step: 99)
                markVectorWord(group, 96, first: 87, step: 99)
                markVectorWord(group, 97, first: 58, step: 99)
                markVectorWord(group, 98, first: 29, step: 99)
                offset &+= sweep.stride
            }
        case 101:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 101)
                markVectorWord(group, 1, first: 74, step: 101)
                markVectorWord(group, 2, first: 47, step: 101)
                markVectorWord(group, 3, first: 20, step: 101)
                markVectorWord(group, 4, first: 94, step: 101)
                markVectorWord(group, 5, first: 67, step: 101)
                markVectorWord(group, 6, first: 40, step: 101)
                markVectorWord(group, 7, first: 13, step: 101)
                markVectorWord(group, 8, first: 87, step: 101)
                markVectorWord(group, 9, first: 60, step: 101)
                markVectorWord(group, 10, first: 33, step: 101)
                markVectorWord(group, 11, first: 6, step: 101)
                markVectorWord(group, 12, first: 80, step: 101)
                markVectorWord(group, 13, first: 53, step: 101)
                markVectorWord(group, 14, first: 26, step: 101)
                markVectorWord(group, 15, first: 100, step: 101)
                markVectorWord(group, 16, first: 73, step: 101)
                markVectorWord(group, 17, first: 46, step: 101)
                markVectorWord(group, 18, first: 19, step: 101)
                markVectorWord(group, 19, first: 93, step: 101)
                markVectorWord(group, 20, first: 66, step: 101)
                markVectorWord(group, 21, first: 39, step: 101)
                markVectorWord(group, 22, first: 12, step: 101)
                markVectorWord(group, 23, first: 86, step: 101)
                markVectorWord(group, 24, first: 59, step: 101)
                markVectorWord(group, 25, first: 32, step: 101)
                markVectorWord(group, 26, first: 5, step: 101)
                markVectorWord(group, 27, first: 79, step: 101)
                markVectorWord(group, 28, first: 52, step: 101)
                markVectorWord(group, 29, first: 25, step: 101)
                markVectorWord(group, 30, first: 99, step: 101)
                markVectorWord(group, 31, first: 72, step: 101)
                markVectorWord(group, 32, first: 45, step: 101)
                markVectorWord(group, 33, first: 18, step: 101)
                markVectorWord(group, 34, first: 92, step: 101)
                markVectorWord(group, 35, first: 65, step: 101)
                markVectorWord(group, 36, first: 38, step: 101)
                markVectorWord(group, 37, first: 11, step: 101)
                markVectorWord(group, 38, first: 85, step: 101)
                markVectorWord(group, 39, first: 58, step: 101)
                markVectorWord(group, 40, first: 31, step: 101)
                markVectorWord(group, 41, first: 4, step: 101)
                markVectorWord(group, 42, first: 78, step: 101)
                markVectorWord(group, 43, first: 51, step: 101)
                markVectorWord(group, 44, first: 24, step: 101)
                markVectorWord(group, 45, first: 98, step: 101)
                markVectorWord(group, 46, first: 71, step: 101)
                markVectorWord(group, 47, first: 44, step: 101)
                markVectorWord(group, 48, first: 17, step: 101)
                markVectorWord(group, 49, first: 91, step: 101)
                markVectorWord(group, 50, first: 64, step: 101)
                markVectorWord(group, 51, first: 37, step: 101)
                markVectorWord(group, 52, first: 10, step: 101)
                markVectorWord(group, 53, first: 84, step: 101)
                markVectorWord(group, 54, first: 57, step: 101)
                markVectorWord(group, 55, first: 30, step: 101)
                markVectorWord(group, 56, first: 3, step: 101)
                markVectorWord(group, 57, first: 77, step: 101)
                markVectorWord(group, 58, first: 50, step: 101)
                markVectorWord(group, 59, first: 23, step: 101)
                markVectorWord(group, 60, first: 97, step: 101)
                markVectorWord(group, 61, first: 70, step: 101)
                markVectorWord(group, 62, first: 43, step: 101)
                markVectorWord(group, 63, first: 16, step: 101)
                markVectorWord(group, 64, first: 90, step: 101)
                markVectorWord(group, 65, first: 63, step: 101)
                markVectorWord(group, 66, first: 36, step: 101)
                markVectorWord(group, 67, first: 9, step: 101)
                markVectorWord(group, 68, first: 83, step: 101)
                markVectorWord(group, 69, first: 56, step: 101)
                markVectorWord(group, 70, first: 29, step: 101)
                markVectorWord(group, 71, first: 2, step: 101)
                markVectorWord(group, 72, first: 76, step: 101)
                markVectorWord(group, 73, first: 49, step: 101)
                markVectorWord(group, 74, first: 22, step: 101)
                markVectorWord(group, 75, first: 96, step: 101)
                markVectorWord(group, 76, first: 69, step: 101)
                markVectorWord(group, 77, first: 42, step: 101)
                markVectorWord(group, 78, first: 15, step: 101)
                markVectorWord(group, 79, first: 89, step: 101)
                markVectorWord(group, 80, first: 62, step: 101)
                markVectorWord(group, 81, first: 35, step: 101)
                markVectorWord(group, 82, first: 8, step: 101)
                markVectorWord(group, 83, first: 82, step: 101)
                markVectorWord(group, 84, first: 55, step: 101)
                markVectorWord(group, 85, first: 28, step: 101)
                markVectorWord(group, 86, first: 1, step: 101)
                markVectorWord(group, 87, first: 75, step: 101)
                markVectorWord(group, 88, first: 48, step: 101)
                markVectorWord(group, 89, first: 21, step: 101)
                markVectorWord(group, 90, first: 95, step: 101)
                markVectorWord(group, 91, first: 68, step: 101)
                markVectorWord(group, 92, first: 41, step: 101)
                markVectorWord(group, 93, first: 14, step: 101)
                markVectorWord(group, 94, first: 88, step: 101)
                markVectorWord(group, 95, first: 61, step: 101)
                markVectorWord(group, 96, first: 34, step: 101)
                markVectorWord(group, 97, first: 7, step: 101)
                markVectorWord(group, 98, first: 81, step: 101)
                markVectorWord(group, 99, first: 54, step: 101)
                markVectorWord(group, 100, first: 27, step: 101)
                offset &+= sweep.stride
            }
        case 103:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 103)
                markVectorWord(group, 1, first: 78, step: 103)
                markVectorWord(group, 2, first: 53, step: 103)
                markVectorWord(group, 3, first: 28, step: 103)
                markVectorWord(group, 4, first: 3, step: 103)
                markVectorWord(group, 5, first: 81, step: 103)
                markVectorWord(group, 6, first: 56, step: 103)
                markVectorWord(group, 7, first: 31, step: 103)
                markVectorWord(group, 8, first: 6, step: 103)
                markVectorWord(group, 9, first: 84, step: 103)
                markVectorWord(group, 10, first: 59, step: 103)
                markVectorWord(group, 11, first: 34, step: 103)
                markVectorWord(group, 12, first: 9, step: 103)
                markVectorWord(group, 13, first: 87, step: 103)
                markVectorWord(group, 14, first: 62, step: 103)
                markVectorWord(group, 15, first: 37, step: 103)
                markVectorWord(group, 16, first: 12, step: 103)
                markVectorWord(group, 17, first: 90, step: 103)
                markVectorWord(group, 18, first: 65, step: 103)
                markVectorWord(group, 19, first: 40, step: 103)
                markVectorWord(group, 20, first: 15, step: 103)
                markVectorWord(group, 21, first: 93, step: 103)
                markVectorWord(group, 22, first: 68, step: 103)
                markVectorWord(group, 23, first: 43, step: 103)
                markVectorWord(group, 24, first: 18, step: 103)
                markVectorWord(group, 25, first: 96, step: 103)
                markVectorWord(group, 26, first: 71, step: 103)
                markVectorWord(group, 27, first: 46, step: 103)
                markVectorWord(group, 28, first: 21, step: 103)
                markVectorWord(group, 29, first: 99, step: 103)
                markVectorWord(group, 30, first: 74, step: 103)
                markVectorWord(group, 31, first: 49, step: 103)
                markVectorWord(group, 32, first: 24, step: 103)
                markVectorWord(group, 33, first: 102, step: 103)
                markVectorWord(group, 34, first: 77, step: 103)
                markVectorWord(group, 35, first: 52, step: 103)
                markVectorWord(group, 36, first: 27, step: 103)
                markVectorWord(group, 37, first: 2, step: 103)
                markVectorWord(group, 38, first: 80, step: 103)
                markVectorWord(group, 39, first: 55, step: 103)
                markVectorWord(group, 40, first: 30, step: 103)
                markVectorWord(group, 41, first: 5, step: 103)
                markVectorWord(group, 42, first: 83, step: 103)
                markVectorWord(group, 43, first: 58, step: 103)
                markVectorWord(group, 44, first: 33, step: 103)
                markVectorWord(group, 45, first: 8, step: 103)
                markVectorWord(group, 46, first: 86, step: 103)
                markVectorWord(group, 47, first: 61, step: 103)
                markVectorWord(group, 48, first: 36, step: 103)
                markVectorWord(group, 49, first: 11, step: 103)
                markVectorWord(group, 50, first: 89, step: 103)
                markVectorWord(group, 51, first: 64, step: 103)
                markVectorWord(group, 52, first: 39, step: 103)
                markVectorWord(group, 53, first: 14, step: 103)
                markVectorWord(group, 54, first: 92, step: 103)
                markVectorWord(group, 55, first: 67, step: 103)
                markVectorWord(group, 56, first: 42, step: 103)
                markVectorWord(group, 57, first: 17, step: 103)
                markVectorWord(group, 58, first: 95, step: 103)
                markVectorWord(group, 59, first: 70, step: 103)
                markVectorWord(group, 60, first: 45, step: 103)
                markVectorWord(group, 61, first: 20, step: 103)
                markVectorWord(group, 62, first: 98, step: 103)
                markVectorWord(group, 63, first: 73, step: 103)
                markVectorWord(group, 64, first: 48, step: 103)
                markVectorWord(group, 65, first: 23, step: 103)
                markVectorWord(group, 66, first: 101, step: 103)
                markVectorWord(group, 67, first: 76, step: 103)
                markVectorWord(group, 68, first: 51, step: 103)
                markVectorWord(group, 69, first: 26, step: 103)
                markVectorWord(group, 70, first: 1, step: 103)
                markVectorWord(group, 71, first: 79, step: 103)
                markVectorWord(group, 72, first: 54, step: 103)
                markVectorWord(group, 73, first: 29, step: 103)
                markVectorWord(group, 74, first: 4, step: 103)
                markVectorWord(group, 75, first: 82, step: 103)
                markVectorWord(group, 76, first: 57, step: 103)
                markVectorWord(group, 77, first: 32, step: 103)
                markVectorWord(group, 78, first: 7, step: 103)
                markVectorWord(group, 79, first: 85, step: 103)
                markVectorWord(group, 80, first: 60, step: 103)
                markVectorWord(group, 81, first: 35, step: 103)
                markVectorWord(group, 82, first: 10, step: 103)
                markVectorWord(group, 83, first: 88, step: 103)
                markVectorWord(group, 84, first: 63, step: 103)
                markVectorWord(group, 85, first: 38, step: 103)
                markVectorWord(group, 86, first: 13, step: 103)
                markVectorWord(group, 87, first: 91, step: 103)
                markVectorWord(group, 88, first: 66, step: 103)
                markVectorWord(group, 89, first: 41, step: 103)
                markVectorWord(group, 90, first: 16, step: 103)
                markVectorWord(group, 91, first: 94, step: 103)
                markVectorWord(group, 92, first: 69, step: 103)
                markVectorWord(group, 93, first: 44, step: 103)
                markVectorWord(group, 94, first: 19, step: 103)
                markVectorWord(group, 95, first: 97, step: 103)
                markVectorWord(group, 96, first: 72, step: 103)
                markVectorWord(group, 97, first: 47, step: 103)
                markVectorWord(group, 98, first: 22, step: 103)
                markVectorWord(group, 99, first: 100, step: 103)
                markVectorWord(group, 100, first: 75, step: 103)
                markVectorWord(group, 101, first: 50, step: 103)
                markVectorWord(group, 102, first: 25, step: 103)
                offset &+= sweep.stride
            }
        case 105:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 105)
                markVectorWord(group, 1, first: 82, step: 105)
                markVectorWord(group, 2, first: 59, step: 105)
                markVectorWord(group, 3, first: 36, step: 105)
                markVectorWord(group, 4, first: 13, step: 105)
                markVectorWord(group, 5, first: 95, step: 105)
                markVectorWord(group, 6, first: 72, step: 105)
                markVectorWord(group, 7, first: 49, step: 105)
                markVectorWord(group, 8, first: 26, step: 105)
                markVectorWord(group, 9, first: 3, step: 105)
                markVectorWord(group, 10, first: 85, step: 105)
                markVectorWord(group, 11, first: 62, step: 105)
                markVectorWord(group, 12, first: 39, step: 105)
                markVectorWord(group, 13, first: 16, step: 105)
                markVectorWord(group, 14, first: 98, step: 105)
                markVectorWord(group, 15, first: 75, step: 105)
                markVectorWord(group, 16, first: 52, step: 105)
                markVectorWord(group, 17, first: 29, step: 105)
                markVectorWord(group, 18, first: 6, step: 105)
                markVectorWord(group, 19, first: 88, step: 105)
                markVectorWord(group, 20, first: 65, step: 105)
                markVectorWord(group, 21, first: 42, step: 105)
                markVectorWord(group, 22, first: 19, step: 105)
                markVectorWord(group, 23, first: 101, step: 105)
                markVectorWord(group, 24, first: 78, step: 105)
                markVectorWord(group, 25, first: 55, step: 105)
                markVectorWord(group, 26, first: 32, step: 105)
                markVectorWord(group, 27, first: 9, step: 105)
                markVectorWord(group, 28, first: 91, step: 105)
                markVectorWord(group, 29, first: 68, step: 105)
                markVectorWord(group, 30, first: 45, step: 105)
                markVectorWord(group, 31, first: 22, step: 105)
                markVectorWord(group, 32, first: 104, step: 105)
                markVectorWord(group, 33, first: 81, step: 105)
                markVectorWord(group, 34, first: 58, step: 105)
                markVectorWord(group, 35, first: 35, step: 105)
                markVectorWord(group, 36, first: 12, step: 105)
                markVectorWord(group, 37, first: 94, step: 105)
                markVectorWord(group, 38, first: 71, step: 105)
                markVectorWord(group, 39, first: 48, step: 105)
                markVectorWord(group, 40, first: 25, step: 105)
                markVectorWord(group, 41, first: 2, step: 105)
                markVectorWord(group, 42, first: 84, step: 105)
                markVectorWord(group, 43, first: 61, step: 105)
                markVectorWord(group, 44, first: 38, step: 105)
                markVectorWord(group, 45, first: 15, step: 105)
                markVectorWord(group, 46, first: 97, step: 105)
                markVectorWord(group, 47, first: 74, step: 105)
                markVectorWord(group, 48, first: 51, step: 105)
                markVectorWord(group, 49, first: 28, step: 105)
                markVectorWord(group, 50, first: 5, step: 105)
                markVectorWord(group, 51, first: 87, step: 105)
                markVectorWord(group, 52, first: 64, step: 105)
                markVectorWord(group, 53, first: 41, step: 105)
                markVectorWord(group, 54, first: 18, step: 105)
                markVectorWord(group, 55, first: 100, step: 105)
                markVectorWord(group, 56, first: 77, step: 105)
                markVectorWord(group, 57, first: 54, step: 105)
                markVectorWord(group, 58, first: 31, step: 105)
                markVectorWord(group, 59, first: 8, step: 105)
                markVectorWord(group, 60, first: 90, step: 105)
                markVectorWord(group, 61, first: 67, step: 105)
                markVectorWord(group, 62, first: 44, step: 105)
                markVectorWord(group, 63, first: 21, step: 105)
                markVectorWord(group, 64, first: 103, step: 105)
                markVectorWord(group, 65, first: 80, step: 105)
                markVectorWord(group, 66, first: 57, step: 105)
                markVectorWord(group, 67, first: 34, step: 105)
                markVectorWord(group, 68, first: 11, step: 105)
                markVectorWord(group, 69, first: 93, step: 105)
                markVectorWord(group, 70, first: 70, step: 105)
                markVectorWord(group, 71, first: 47, step: 105)
                markVectorWord(group, 72, first: 24, step: 105)
                markVectorWord(group, 73, first: 1, step: 105)
                markVectorWord(group, 74, first: 83, step: 105)
                markVectorWord(group, 75, first: 60, step: 105)
                markVectorWord(group, 76, first: 37, step: 105)
                markVectorWord(group, 77, first: 14, step: 105)
                markVectorWord(group, 78, first: 96, step: 105)
                markVectorWord(group, 79, first: 73, step: 105)
                markVectorWord(group, 80, first: 50, step: 105)
                markVectorWord(group, 81, first: 27, step: 105)
                markVectorWord(group, 82, first: 4, step: 105)
                markVectorWord(group, 83, first: 86, step: 105)
                markVectorWord(group, 84, first: 63, step: 105)
                markVectorWord(group, 85, first: 40, step: 105)
                markVectorWord(group, 86, first: 17, step: 105)
                markVectorWord(group, 87, first: 99, step: 105)
                markVectorWord(group, 88, first: 76, step: 105)
                markVectorWord(group, 89, first: 53, step: 105)
                markVectorWord(group, 90, first: 30, step: 105)
                markVectorWord(group, 91, first: 7, step: 105)
                markVectorWord(group, 92, first: 89, step: 105)
                markVectorWord(group, 93, first: 66, step: 105)
                markVectorWord(group, 94, first: 43, step: 105)
                markVectorWord(group, 95, first: 20, step: 105)
                markVectorWord(group, 96, first: 102, step: 105)
                markVectorWord(group, 97, first: 79, step: 105)
                markVectorWord(group, 98, first: 56, step: 105)
                markVectorWord(group, 99, first: 33, step: 105)
                markVectorWord(group, 100, first: 10, step: 105)
                markVectorWord(group, 101, first: 92, step: 105)
                markVectorWord(group, 102, first: 69, step: 105)
                markVectorWord(group, 103, first: 46, step: 105)
                markVectorWord(group, 104, first: 23, step: 105)
                offset &+= sweep.stride
            }
        case 107:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 107)
                markVectorWord(group, 1, first: 86, step: 107)
                markVectorWord(group, 2, first: 65, step: 107)
                markVectorWord(group, 3, first: 44, step: 107)
                markVectorWord(group, 4, first: 23, step: 107)
                markVectorWord(group, 5, first: 2, step: 107)
                markVectorWord(group, 6, first: 88, step: 107)
                markVectorWord(group, 7, first: 67, step: 107)
                markVectorWord(group, 8, first: 46, step: 107)
                markVectorWord(group, 9, first: 25, step: 107)
                markVectorWord(group, 10, first: 4, step: 107)
                markVectorWord(group, 11, first: 90, step: 107)
                markVectorWord(group, 12, first: 69, step: 107)
                markVectorWord(group, 13, first: 48, step: 107)
                markVectorWord(group, 14, first: 27, step: 107)
                markVectorWord(group, 15, first: 6, step: 107)
                markVectorWord(group, 16, first: 92, step: 107)
                markVectorWord(group, 17, first: 71, step: 107)
                markVectorWord(group, 18, first: 50, step: 107)
                markVectorWord(group, 19, first: 29, step: 107)
                markVectorWord(group, 20, first: 8, step: 107)
                markVectorWord(group, 21, first: 94, step: 107)
                markVectorWord(group, 22, first: 73, step: 107)
                markVectorWord(group, 23, first: 52, step: 107)
                markVectorWord(group, 24, first: 31, step: 107)
                markVectorWord(group, 25, first: 10, step: 107)
                markVectorWord(group, 26, first: 96, step: 107)
                markVectorWord(group, 27, first: 75, step: 107)
                markVectorWord(group, 28, first: 54, step: 107)
                markVectorWord(group, 29, first: 33, step: 107)
                markVectorWord(group, 30, first: 12, step: 107)
                markVectorWord(group, 31, first: 98, step: 107)
                markVectorWord(group, 32, first: 77, step: 107)
                markVectorWord(group, 33, first: 56, step: 107)
                markVectorWord(group, 34, first: 35, step: 107)
                markVectorWord(group, 35, first: 14, step: 107)
                markVectorWord(group, 36, first: 100, step: 107)
                markVectorWord(group, 37, first: 79, step: 107)
                markVectorWord(group, 38, first: 58, step: 107)
                markVectorWord(group, 39, first: 37, step: 107)
                markVectorWord(group, 40, first: 16, step: 107)
                markVectorWord(group, 41, first: 102, step: 107)
                markVectorWord(group, 42, first: 81, step: 107)
                markVectorWord(group, 43, first: 60, step: 107)
                markVectorWord(group, 44, first: 39, step: 107)
                markVectorWord(group, 45, first: 18, step: 107)
                markVectorWord(group, 46, first: 104, step: 107)
                markVectorWord(group, 47, first: 83, step: 107)
                markVectorWord(group, 48, first: 62, step: 107)
                markVectorWord(group, 49, first: 41, step: 107)
                markVectorWord(group, 50, first: 20, step: 107)
                markVectorWord(group, 51, first: 106, step: 107)
                markVectorWord(group, 52, first: 85, step: 107)
                markVectorWord(group, 53, first: 64, step: 107)
                markVectorWord(group, 54, first: 43, step: 107)
                markVectorWord(group, 55, first: 22, step: 107)
                markVectorWord(group, 56, first: 1, step: 107)
                markVectorWord(group, 57, first: 87, step: 107)
                markVectorWord(group, 58, first: 66, step: 107)
                markVectorWord(group, 59, first: 45, step: 107)
                markVectorWord(group, 60, first: 24, step: 107)
                markVectorWord(group, 61, first: 3, step: 107)
                markVectorWord(group, 62, first: 89, step: 107)
                markVectorWord(group, 63, first: 68, step: 107)
                markVectorWord(group, 64, first: 47, step: 107)
                markVectorWord(group, 65, first: 26, step: 107)
                markVectorWord(group, 66, first: 5, step: 107)
                markVectorWord(group, 67, first: 91, step: 107)
                markVectorWord(group, 68, first: 70, step: 107)
                markVectorWord(group, 69, first: 49, step: 107)
                markVectorWord(group, 70, first: 28, step: 107)
                markVectorWord(group, 71, first: 7, step: 107)
                markVectorWord(group, 72, first: 93, step: 107)
                markVectorWord(group, 73, first: 72, step: 107)
                markVectorWord(group, 74, first: 51, step: 107)
                markVectorWord(group, 75, first: 30, step: 107)
                markVectorWord(group, 76, first: 9, step: 107)
                markVectorWord(group, 77, first: 95, step: 107)
                markVectorWord(group, 78, first: 74, step: 107)
                markVectorWord(group, 79, first: 53, step: 107)
                markVectorWord(group, 80, first: 32, step: 107)
                markVectorWord(group, 81, first: 11, step: 107)
                markVectorWord(group, 82, first: 97, step: 107)
                markVectorWord(group, 83, first: 76, step: 107)
                markVectorWord(group, 84, first: 55, step: 107)
                markVectorWord(group, 85, first: 34, step: 107)
                markVectorWord(group, 86, first: 13, step: 107)
                markVectorWord(group, 87, first: 99, step: 107)
                markVectorWord(group, 88, first: 78, step: 107)
                markVectorWord(group, 89, first: 57, step: 107)
                markVectorWord(group, 90, first: 36, step: 107)
                markVectorWord(group, 91, first: 15, step: 107)
                markVectorWord(group, 92, first: 101, step: 107)
                markVectorWord(group, 93, first: 80, step: 107)
                markVectorWord(group, 94, first: 59, step: 107)
                markVectorWord(group, 95, first: 38, step: 107)
                markVectorWord(group, 96, first: 17, step: 107)
                markVectorWord(group, 97, first: 103, step: 107)
                markVectorWord(group, 98, first: 82, step: 107)
                markVectorWord(group, 99, first: 61, step: 107)
                markVectorWord(group, 100, first: 40, step: 107)
                markVectorWord(group, 101, first: 19, step: 107)
                markVectorWord(group, 102, first: 105, step: 107)
                markVectorWord(group, 103, first: 84, step: 107)
                markVectorWord(group, 104, first: 63, step: 107)
                markVectorWord(group, 105, first: 42, step: 107)
                markVectorWord(group, 106, first: 21, step: 107)
                offset &+= sweep.stride
            }
        case 109:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 109)
                markVectorWord(group, 1, first: 90, step: 109)
                markVectorWord(group, 2, first: 71, step: 109)
                markVectorWord(group, 3, first: 52, step: 109)
                markVectorWord(group, 4, first: 33, step: 109)
                markVectorWord(group, 5, first: 14, step: 109)
                markVectorWord(group, 6, first: 104, step: 109)
                markVectorWord(group, 7, first: 85, step: 109)
                markVectorWord(group, 8, first: 66, step: 109)
                markVectorWord(group, 9, first: 47, step: 109)
                markVectorWord(group, 10, first: 28, step: 109)
                markVectorWord(group, 11, first: 9, step: 109)
                markVectorWord(group, 12, first: 99, step: 109)
                markVectorWord(group, 13, first: 80, step: 109)
                markVectorWord(group, 14, first: 61, step: 109)
                markVectorWord(group, 15, first: 42, step: 109)
                markVectorWord(group, 16, first: 23, step: 109)
                markVectorWord(group, 17, first: 4, step: 109)
                markVectorWord(group, 18, first: 94, step: 109)
                markVectorWord(group, 19, first: 75, step: 109)
                markVectorWord(group, 20, first: 56, step: 109)
                markVectorWord(group, 21, first: 37, step: 109)
                markVectorWord(group, 22, first: 18, step: 109)
                markVectorWord(group, 23, first: 108, step: 109)
                markVectorWord(group, 24, first: 89, step: 109)
                markVectorWord(group, 25, first: 70, step: 109)
                markVectorWord(group, 26, first: 51, step: 109)
                markVectorWord(group, 27, first: 32, step: 109)
                markVectorWord(group, 28, first: 13, step: 109)
                markVectorWord(group, 29, first: 103, step: 109)
                markVectorWord(group, 30, first: 84, step: 109)
                markVectorWord(group, 31, first: 65, step: 109)
                markVectorWord(group, 32, first: 46, step: 109)
                markVectorWord(group, 33, first: 27, step: 109)
                markVectorWord(group, 34, first: 8, step: 109)
                markVectorWord(group, 35, first: 98, step: 109)
                markVectorWord(group, 36, first: 79, step: 109)
                markVectorWord(group, 37, first: 60, step: 109)
                markVectorWord(group, 38, first: 41, step: 109)
                markVectorWord(group, 39, first: 22, step: 109)
                markVectorWord(group, 40, first: 3, step: 109)
                markVectorWord(group, 41, first: 93, step: 109)
                markVectorWord(group, 42, first: 74, step: 109)
                markVectorWord(group, 43, first: 55, step: 109)
                markVectorWord(group, 44, first: 36, step: 109)
                markVectorWord(group, 45, first: 17, step: 109)
                markVectorWord(group, 46, first: 107, step: 109)
                markVectorWord(group, 47, first: 88, step: 109)
                markVectorWord(group, 48, first: 69, step: 109)
                markVectorWord(group, 49, first: 50, step: 109)
                markVectorWord(group, 50, first: 31, step: 109)
                markVectorWord(group, 51, first: 12, step: 109)
                markVectorWord(group, 52, first: 102, step: 109)
                markVectorWord(group, 53, first: 83, step: 109)
                markVectorWord(group, 54, first: 64, step: 109)
                markVectorWord(group, 55, first: 45, step: 109)
                markVectorWord(group, 56, first: 26, step: 109)
                markVectorWord(group, 57, first: 7, step: 109)
                markVectorWord(group, 58, first: 97, step: 109)
                markVectorWord(group, 59, first: 78, step: 109)
                markVectorWord(group, 60, first: 59, step: 109)
                markVectorWord(group, 61, first: 40, step: 109)
                markVectorWord(group, 62, first: 21, step: 109)
                markVectorWord(group, 63, first: 2, step: 109)
                markVectorWord(group, 64, first: 92, step: 109)
                markVectorWord(group, 65, first: 73, step: 109)
                markVectorWord(group, 66, first: 54, step: 109)
                markVectorWord(group, 67, first: 35, step: 109)
                markVectorWord(group, 68, first: 16, step: 109)
                markVectorWord(group, 69, first: 106, step: 109)
                markVectorWord(group, 70, first: 87, step: 109)
                markVectorWord(group, 71, first: 68, step: 109)
                markVectorWord(group, 72, first: 49, step: 109)
                markVectorWord(group, 73, first: 30, step: 109)
                markVectorWord(group, 74, first: 11, step: 109)
                markVectorWord(group, 75, first: 101, step: 109)
                markVectorWord(group, 76, first: 82, step: 109)
                markVectorWord(group, 77, first: 63, step: 109)
                markVectorWord(group, 78, first: 44, step: 109)
                markVectorWord(group, 79, first: 25, step: 109)
                markVectorWord(group, 80, first: 6, step: 109)
                markVectorWord(group, 81, first: 96, step: 109)
                markVectorWord(group, 82, first: 77, step: 109)
                markVectorWord(group, 83, first: 58, step: 109)
                markVectorWord(group, 84, first: 39, step: 109)
                markVectorWord(group, 85, first: 20, step: 109)
                markVectorWord(group, 86, first: 1, step: 109)
                markVectorWord(group, 87, first: 91, step: 109)
                markVectorWord(group, 88, first: 72, step: 109)
                markVectorWord(group, 89, first: 53, step: 109)
                markVectorWord(group, 90, first: 34, step: 109)
                markVectorWord(group, 91, first: 15, step: 109)
                markVectorWord(group, 92, first: 105, step: 109)
                markVectorWord(group, 93, first: 86, step: 109)
                markVectorWord(group, 94, first: 67, step: 109)
                markVectorWord(group, 95, first: 48, step: 109)
                markVectorWord(group, 96, first: 29, step: 109)
                markVectorWord(group, 97, first: 10, step: 109)
                markVectorWord(group, 98, first: 100, step: 109)
                markVectorWord(group, 99, first: 81, step: 109)
                markVectorWord(group, 100, first: 62, step: 109)
                markVectorWord(group, 101, first: 43, step: 109)
                markVectorWord(group, 102, first: 24, step: 109)
                markVectorWord(group, 103, first: 5, step: 109)
                markVectorWord(group, 104, first: 95, step: 109)
                markVectorWord(group, 105, first: 76, step: 109)
                markVectorWord(group, 106, first: 57, step: 109)
                markVectorWord(group, 107, first: 38, step: 109)
                markVectorWord(group, 108, first: 19, step: 109)
                offset &+= sweep.stride
            }
        case 111:
            while offset != sweep.stop {
                let group = bytes + offset
                markVectorWord(group, 0, first: 0, step: 111)
                markVectorWord(group, 1, first: 94, step: 111)
                markVectorWord(group, 2, first: 77, step: 111)
                markVectorWord(group, 3, first: 60, step: 111)
                markVectorWord(group, 4, first: 43, step: 111)
                markVectorWord(group, 5, first: 26, step: 111)
                markVectorWord(group, 6, first: 9, step: 111)
                markVectorWord(group, 7, first: 103, step: 111)
                markVectorWord(group, 8, first: 86, step: 111)
                markVectorWord(group, 9, first: 69, step: 111)
                markVectorWord(group, 10, first: 52, step: 111)
                markVectorWord(group, 11, first: 35, step: 111)
                markVectorWord(group, 12, first: 18, step: 111)
                markVectorWord(group, 13, first: 1, step: 111)
                markVectorWord(group, 14, first: 95, step: 111)
                markVectorWord(group, 15, first: 78, step: 111)
                markVectorWord(group, 16, first: 61, step: 111)
                markVectorWord(group, 17, first: 44, step: 111)
                markVectorWord(group, 18, first: 27, step: 111)
                markVectorWord(group, 19, first: 10, step: 111)
                markVectorWord(group, 20, first: 104, step: 111)
                markVectorWord(group, 21, first: 87, step: 111)
                markVectorWord(group, 22, first: 70, step: 111)
                markVectorWord(group, 23, first: 53, step: 111)
                markVectorWord(group, 24, first: 36, step: 111)
                markVectorWord(group, 25, first: 19, step: 111)
                markVectorWord(group, 26, first: 2, step: 111)
                markVectorWord(group, 27, first: 96, step: 111)
                markVectorWord(group, 28, first: 79, step: 111)
                markVectorWord(group, 29, first: 62, step: 111)
                markVectorWord(group, 30, first: 45, step: 111)
                markVectorWord(group, 31, first: 28, step: 111)
                markVectorWord(group, 32, first: 11, step: 111)
                markVectorWord(group, 33, first: 105, step: 111)
                markVectorWord(group, 34, first: 88, step: 111)
                markVectorWord(group, 35, first: 71, step: 111)
                markVectorWord(group, 36, first: 54, step: 111)
                markVectorWord(group, 37, first: 37, step: 111)
                markVectorWord(group, 38, first: 20, step: 111)
                markVectorWord(group, 39, first: 3, step: 111)
                markVectorWord(group, 40, first: 97, step: 111)
                markVectorWord(group, 41, first: 80, step: 111)
                markVectorWord(group, 42, first: 63, step: 111)
                markVectorWord(group, 43, first: 46, step: 111)
                markVectorWord(group, 44, first: 29, step: 111)
                markVectorWord(group, 45, first: 12, step: 111)
                markVectorWord(group, 46, first: 106, step: 111)
                markVectorWord(group, 47, first: 89, step: 111)
                markVectorWord(group, 48, first: 72, step: 111)
                markVectorWord(group, 49, first: 55, step: 111)
                markVectorWord(group, 50, first: 38, step: 111)
                markVectorWord(group, 51, first: 21, step: 111)
                markVectorWord(group, 52, first: 4, step: 111)
                markVectorWord(group, 53, first: 98, step: 111)
                markVectorWord(group, 54, first: 81, step: 111)
                markVectorWord(group, 55, first: 64, step: 111)
                markVectorWord(group, 56, first: 47, step: 111)
                markVectorWord(group, 57, first: 30, step: 111)
                markVectorWord(group, 58, first: 13, step: 111)
                markVectorWord(group, 59, first: 107, step: 111)
                markVectorWord(group, 60, first: 90, step: 111)
                markVectorWord(group, 61, first: 73, step: 111)
                markVectorWord(group, 62, first: 56, step: 111)
                markVectorWord(group, 63, first: 39, step: 111)
                markVectorWord(group, 64, first: 22, step: 111)
                markVectorWord(group, 65, first: 5, step: 111)
                markVectorWord(group, 66, first: 99, step: 111)
                markVectorWord(group, 67, first: 82, step: 111)
                markVectorWord(group, 68, first: 65, step: 111)
                markVectorWord(group, 69, first: 48, step: 111)
                markVectorWord(group, 70, first: 31, step: 111)
                markVectorWord(group, 71, first: 14, step: 111)
                markVectorWord(group, 72, first: 108, step: 111)
                markVectorWord(group, 73, first: 91, step: 111)
                markVectorWord(group, 74, first: 74, step: 111)
                markVectorWord(group, 75, first: 57, step: 111)
                markVectorWord(group, 76, first: 40, step: 111)
                markVectorWord(group, 77, first: 23, step: 111)
                markVectorWord(group, 78, first: 6, step: 111)
                markVectorWord(group, 79, first: 100, step: 111)
                markVectorWord(group, 80, first: 83, step: 111)
                markVectorWord(group, 81, first: 66, step: 111)
                markVectorWord(group, 82, first: 49, step: 111)
                markVectorWord(group, 83, first: 32, step: 111)
                markVectorWord(group, 84, first: 15, step: 111)
                markVectorWord(group, 85, first: 109, step: 111)
                markVectorWord(group, 86, first: 92, step: 111)
                markVectorWord(group, 87, first: 75, step: 111)
                markVectorWord(group, 88, first: 58, step: 111)
                markVectorWord(group, 89, first: 41, step: 111)
                markVectorWord(group, 90, first: 24, step: 111)
                markVectorWord(group, 91, first: 7, step: 111)
                markVectorWord(group, 92, first: 101, step: 111)
                markVectorWord(group, 93, first: 84, step: 111)
                markVectorWord(group, 94, first: 67, step: 111)
                markVectorWord(group, 95, first: 50, step: 111)
                markVectorWord(group, 96, first: 33, step: 111)
                markVectorWord(group, 97, first: 16, step: 111)
                markVectorWord(group, 98, first: 110, step: 111)
                markVectorWord(group, 99, first: 93, step: 111)
                markVectorWord(group, 100, first: 76, step: 111)
                markVectorWord(group, 101, first: 59, step: 111)
                markVectorWord(group, 102, first: 42, step: 111)
                markVectorWord(group, 103, first: 25, step: 111)
                markVectorWord(group, 104, first: 8, step: 111)
                markVectorWord(group, 105, first: 102, step: 111)
                markVectorWord(group, 106, first: 85, step: 111)
                markVectorWord(group, 107, first: 68, step: 111)
                markVectorWord(group, 108, first: 51, step: 111)
                markVectorWord(group, 109, first: 34, step: 111)
                markVectorWord(group, 110, first: 17, step: 111)
                offset &+= sweep.stride
            }
        default:
            preconditionFailure("Vector-dense marking requires an odd factor from 65 to 111")
        }
        // END GENERATED DENSE 128
    }

    #if arch(arm64)
    /// The stride exceeds one word. Emit calls for the words containing a
    /// multiple, skipping the gaps.
    private func markSpacedGroups(of p: Int, _ sweep: Sweep) {
        let bytes = UnsafeMutableRawPointer(storage)
        var offset = sweep.start
        // BEGIN GENERATED SPACED 64
        switch p {
        case 113:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 1, 49); markSpacedWord(group, 3, 34); markSpacedWord(group, 5, 19)
                markSpacedWord(group, 7, 4); markSpacedWord(group, 8, 53); markSpacedWord(group, 10, 38); markSpacedWord(group, 12, 23)
                markSpacedWord(group, 14, 8); markSpacedWord(group, 15, 57); markSpacedWord(group, 17, 42); markSpacedWord(group, 19, 27)
                markSpacedWord(group, 21, 12); markSpacedWord(group, 22, 61); markSpacedWord(group, 24, 46); markSpacedWord(group, 26, 31)
                markSpacedWord(group, 28, 16); markSpacedWord(group, 30, 1); markSpacedWord(group, 31, 50); markSpacedWord(group, 33, 35)
                markSpacedWord(group, 35, 20); markSpacedWord(group, 37, 5); markSpacedWord(group, 38, 54); markSpacedWord(group, 40, 39)
                markSpacedWord(group, 42, 24); markSpacedWord(group, 44, 9); markSpacedWord(group, 45, 58); markSpacedWord(group, 47, 43)
                markSpacedWord(group, 49, 28); markSpacedWord(group, 51, 13); markSpacedWord(group, 52, 62); markSpacedWord(group, 54, 47)
                markSpacedWord(group, 56, 32); markSpacedWord(group, 58, 17); markSpacedWord(group, 60, 2); markSpacedWord(group, 61, 51)
                markSpacedWord(group, 63, 36); markSpacedWord(group, 65, 21); markSpacedWord(group, 67, 6); markSpacedWord(group, 68, 55)
                markSpacedWord(group, 70, 40); markSpacedWord(group, 72, 25); markSpacedWord(group, 74, 10); markSpacedWord(group, 75, 59)
                markSpacedWord(group, 77, 44); markSpacedWord(group, 79, 29); markSpacedWord(group, 81, 14); markSpacedWord(group, 82, 63)
                markSpacedWord(group, 84, 48); markSpacedWord(group, 86, 33); markSpacedWord(group, 88, 18); markSpacedWord(group, 90, 3)
                markSpacedWord(group, 91, 52); markSpacedWord(group, 93, 37); markSpacedWord(group, 95, 22); markSpacedWord(group, 97, 7)
                markSpacedWord(group, 98, 56); markSpacedWord(group, 100, 41); markSpacedWord(group, 102, 26); markSpacedWord(group, 104, 11)
                markSpacedWord(group, 105, 60); markSpacedWord(group, 107, 45); markSpacedWord(group, 109, 30); markSpacedWord(group, 111, 15)
                offset &+= sweep.stride
            }
        case 115:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 1, 51); markSpacedWord(group, 3, 38); markSpacedWord(group, 5, 25)
                markSpacedWord(group, 7, 12); markSpacedWord(group, 8, 63); markSpacedWord(group, 10, 50); markSpacedWord(group, 12, 37)
                markSpacedWord(group, 14, 24); markSpacedWord(group, 16, 11); markSpacedWord(group, 17, 62); markSpacedWord(group, 19, 49)
                markSpacedWord(group, 21, 36); markSpacedWord(group, 23, 23); markSpacedWord(group, 25, 10); markSpacedWord(group, 26, 61)
                markSpacedWord(group, 28, 48); markSpacedWord(group, 30, 35); markSpacedWord(group, 32, 22); markSpacedWord(group, 34, 9)
                markSpacedWord(group, 35, 60); markSpacedWord(group, 37, 47); markSpacedWord(group, 39, 34); markSpacedWord(group, 41, 21)
                markSpacedWord(group, 43, 8); markSpacedWord(group, 44, 59); markSpacedWord(group, 46, 46); markSpacedWord(group, 48, 33)
                markSpacedWord(group, 50, 20); markSpacedWord(group, 52, 7); markSpacedWord(group, 53, 58); markSpacedWord(group, 55, 45)
                markSpacedWord(group, 57, 32); markSpacedWord(group, 59, 19); markSpacedWord(group, 61, 6); markSpacedWord(group, 62, 57)
                markSpacedWord(group, 64, 44); markSpacedWord(group, 66, 31); markSpacedWord(group, 68, 18); markSpacedWord(group, 70, 5)
                markSpacedWord(group, 71, 56); markSpacedWord(group, 73, 43); markSpacedWord(group, 75, 30); markSpacedWord(group, 77, 17)
                markSpacedWord(group, 79, 4); markSpacedWord(group, 80, 55); markSpacedWord(group, 82, 42); markSpacedWord(group, 84, 29)
                markSpacedWord(group, 86, 16); markSpacedWord(group, 88, 3); markSpacedWord(group, 89, 54); markSpacedWord(group, 91, 41)
                markSpacedWord(group, 93, 28); markSpacedWord(group, 95, 15); markSpacedWord(group, 97, 2); markSpacedWord(group, 98, 53)
                markSpacedWord(group, 100, 40); markSpacedWord(group, 102, 27); markSpacedWord(group, 104, 14); markSpacedWord(group, 106, 1)
                markSpacedWord(group, 107, 52); markSpacedWord(group, 109, 39); markSpacedWord(group, 111, 26); markSpacedWord(group, 113, 13)
                offset &+= sweep.stride
            }
        case 117:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 1, 53); markSpacedWord(group, 3, 42); markSpacedWord(group, 5, 31)
                markSpacedWord(group, 7, 20); markSpacedWord(group, 9, 9); markSpacedWord(group, 10, 62); markSpacedWord(group, 12, 51)
                markSpacedWord(group, 14, 40); markSpacedWord(group, 16, 29); markSpacedWord(group, 18, 18); markSpacedWord(group, 20, 7)
                markSpacedWord(group, 21, 60); markSpacedWord(group, 23, 49); markSpacedWord(group, 25, 38); markSpacedWord(group, 27, 27)
                markSpacedWord(group, 29, 16); markSpacedWord(group, 31, 5); markSpacedWord(group, 32, 58); markSpacedWord(group, 34, 47)
                markSpacedWord(group, 36, 36); markSpacedWord(group, 38, 25); markSpacedWord(group, 40, 14); markSpacedWord(group, 42, 3)
                markSpacedWord(group, 43, 56); markSpacedWord(group, 45, 45); markSpacedWord(group, 47, 34); markSpacedWord(group, 49, 23)
                markSpacedWord(group, 51, 12); markSpacedWord(group, 53, 1); markSpacedWord(group, 54, 54); markSpacedWord(group, 56, 43)
                markSpacedWord(group, 58, 32); markSpacedWord(group, 60, 21); markSpacedWord(group, 62, 10); markSpacedWord(group, 63, 63)
                markSpacedWord(group, 65, 52); markSpacedWord(group, 67, 41); markSpacedWord(group, 69, 30); markSpacedWord(group, 71, 19)
                markSpacedWord(group, 73, 8); markSpacedWord(group, 74, 61); markSpacedWord(group, 76, 50); markSpacedWord(group, 78, 39)
                markSpacedWord(group, 80, 28); markSpacedWord(group, 82, 17); markSpacedWord(group, 84, 6); markSpacedWord(group, 85, 59)
                markSpacedWord(group, 87, 48); markSpacedWord(group, 89, 37); markSpacedWord(group, 91, 26); markSpacedWord(group, 93, 15)
                markSpacedWord(group, 95, 4); markSpacedWord(group, 96, 57); markSpacedWord(group, 98, 46); markSpacedWord(group, 100, 35)
                markSpacedWord(group, 102, 24); markSpacedWord(group, 104, 13); markSpacedWord(group, 106, 2); markSpacedWord(group, 107, 55)
                markSpacedWord(group, 109, 44); markSpacedWord(group, 111, 33); markSpacedWord(group, 113, 22); markSpacedWord(group, 115, 11)
                offset &+= sweep.stride
            }
        case 119:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 1, 55); markSpacedWord(group, 3, 46); markSpacedWord(group, 5, 37)
                markSpacedWord(group, 7, 28); markSpacedWord(group, 9, 19); markSpacedWord(group, 11, 10); markSpacedWord(group, 13, 1)
                markSpacedWord(group, 14, 56); markSpacedWord(group, 16, 47); markSpacedWord(group, 18, 38); markSpacedWord(group, 20, 29)
                markSpacedWord(group, 22, 20); markSpacedWord(group, 24, 11); markSpacedWord(group, 26, 2); markSpacedWord(group, 27, 57)
                markSpacedWord(group, 29, 48); markSpacedWord(group, 31, 39); markSpacedWord(group, 33, 30); markSpacedWord(group, 35, 21)
                markSpacedWord(group, 37, 12); markSpacedWord(group, 39, 3); markSpacedWord(group, 40, 58); markSpacedWord(group, 42, 49)
                markSpacedWord(group, 44, 40); markSpacedWord(group, 46, 31); markSpacedWord(group, 48, 22); markSpacedWord(group, 50, 13)
                markSpacedWord(group, 52, 4); markSpacedWord(group, 53, 59); markSpacedWord(group, 55, 50); markSpacedWord(group, 57, 41)
                markSpacedWord(group, 59, 32); markSpacedWord(group, 61, 23); markSpacedWord(group, 63, 14); markSpacedWord(group, 65, 5)
                markSpacedWord(group, 66, 60); markSpacedWord(group, 68, 51); markSpacedWord(group, 70, 42); markSpacedWord(group, 72, 33)
                markSpacedWord(group, 74, 24); markSpacedWord(group, 76, 15); markSpacedWord(group, 78, 6); markSpacedWord(group, 79, 61)
                markSpacedWord(group, 81, 52); markSpacedWord(group, 83, 43); markSpacedWord(group, 85, 34); markSpacedWord(group, 87, 25)
                markSpacedWord(group, 89, 16); markSpacedWord(group, 91, 7); markSpacedWord(group, 92, 62); markSpacedWord(group, 94, 53)
                markSpacedWord(group, 96, 44); markSpacedWord(group, 98, 35); markSpacedWord(group, 100, 26); markSpacedWord(group, 102, 17)
                markSpacedWord(group, 104, 8); markSpacedWord(group, 105, 63); markSpacedWord(group, 107, 54); markSpacedWord(group, 109, 45)
                markSpacedWord(group, 111, 36); markSpacedWord(group, 113, 27); markSpacedWord(group, 115, 18); markSpacedWord(group, 117, 9)
                offset &+= sweep.stride
            }
        case 121:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 1, 57); markSpacedWord(group, 3, 50); markSpacedWord(group, 5, 43)
                markSpacedWord(group, 7, 36); markSpacedWord(group, 9, 29); markSpacedWord(group, 11, 22); markSpacedWord(group, 13, 15)
                markSpacedWord(group, 15, 8); markSpacedWord(group, 17, 1); markSpacedWord(group, 18, 58); markSpacedWord(group, 20, 51)
                markSpacedWord(group, 22, 44); markSpacedWord(group, 24, 37); markSpacedWord(group, 26, 30); markSpacedWord(group, 28, 23)
                markSpacedWord(group, 30, 16); markSpacedWord(group, 32, 9); markSpacedWord(group, 34, 2); markSpacedWord(group, 35, 59)
                markSpacedWord(group, 37, 52); markSpacedWord(group, 39, 45); markSpacedWord(group, 41, 38); markSpacedWord(group, 43, 31)
                markSpacedWord(group, 45, 24); markSpacedWord(group, 47, 17); markSpacedWord(group, 49, 10); markSpacedWord(group, 51, 3)
                markSpacedWord(group, 52, 60); markSpacedWord(group, 54, 53); markSpacedWord(group, 56, 46); markSpacedWord(group, 58, 39)
                markSpacedWord(group, 60, 32); markSpacedWord(group, 62, 25); markSpacedWord(group, 64, 18); markSpacedWord(group, 66, 11)
                markSpacedWord(group, 68, 4); markSpacedWord(group, 69, 61); markSpacedWord(group, 71, 54); markSpacedWord(group, 73, 47)
                markSpacedWord(group, 75, 40); markSpacedWord(group, 77, 33); markSpacedWord(group, 79, 26); markSpacedWord(group, 81, 19)
                markSpacedWord(group, 83, 12); markSpacedWord(group, 85, 5); markSpacedWord(group, 86, 62); markSpacedWord(group, 88, 55)
                markSpacedWord(group, 90, 48); markSpacedWord(group, 92, 41); markSpacedWord(group, 94, 34); markSpacedWord(group, 96, 27)
                markSpacedWord(group, 98, 20); markSpacedWord(group, 100, 13); markSpacedWord(group, 102, 6); markSpacedWord(group, 103, 63)
                markSpacedWord(group, 105, 56); markSpacedWord(group, 107, 49); markSpacedWord(group, 109, 42); markSpacedWord(group, 111, 35)
                markSpacedWord(group, 113, 28); markSpacedWord(group, 115, 21); markSpacedWord(group, 117, 14); markSpacedWord(group, 119, 7)
                offset &+= sweep.stride
            }
        case 123:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 1, 59); markSpacedWord(group, 3, 54); markSpacedWord(group, 5, 49)
                markSpacedWord(group, 7, 44); markSpacedWord(group, 9, 39); markSpacedWord(group, 11, 34); markSpacedWord(group, 13, 29)
                markSpacedWord(group, 15, 24); markSpacedWord(group, 17, 19); markSpacedWord(group, 19, 14); markSpacedWord(group, 21, 9)
                markSpacedWord(group, 23, 4); markSpacedWord(group, 24, 63); markSpacedWord(group, 26, 58); markSpacedWord(group, 28, 53)
                markSpacedWord(group, 30, 48); markSpacedWord(group, 32, 43); markSpacedWord(group, 34, 38); markSpacedWord(group, 36, 33)
                markSpacedWord(group, 38, 28); markSpacedWord(group, 40, 23); markSpacedWord(group, 42, 18); markSpacedWord(group, 44, 13)
                markSpacedWord(group, 46, 8); markSpacedWord(group, 48, 3); markSpacedWord(group, 49, 62); markSpacedWord(group, 51, 57)
                markSpacedWord(group, 53, 52); markSpacedWord(group, 55, 47); markSpacedWord(group, 57, 42); markSpacedWord(group, 59, 37)
                markSpacedWord(group, 61, 32); markSpacedWord(group, 63, 27); markSpacedWord(group, 65, 22); markSpacedWord(group, 67, 17)
                markSpacedWord(group, 69, 12); markSpacedWord(group, 71, 7); markSpacedWord(group, 73, 2); markSpacedWord(group, 74, 61)
                markSpacedWord(group, 76, 56); markSpacedWord(group, 78, 51); markSpacedWord(group, 80, 46); markSpacedWord(group, 82, 41)
                markSpacedWord(group, 84, 36); markSpacedWord(group, 86, 31); markSpacedWord(group, 88, 26); markSpacedWord(group, 90, 21)
                markSpacedWord(group, 92, 16); markSpacedWord(group, 94, 11); markSpacedWord(group, 96, 6); markSpacedWord(group, 98, 1)
                markSpacedWord(group, 99, 60); markSpacedWord(group, 101, 55); markSpacedWord(group, 103, 50); markSpacedWord(group, 105, 45)
                markSpacedWord(group, 107, 40); markSpacedWord(group, 109, 35); markSpacedWord(group, 111, 30); markSpacedWord(group, 113, 25)
                markSpacedWord(group, 115, 20); markSpacedWord(group, 117, 15); markSpacedWord(group, 119, 10); markSpacedWord(group, 121, 5)
                offset &+= sweep.stride
            }
        case 125:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 1, 61); markSpacedWord(group, 3, 58); markSpacedWord(group, 5, 55)
                markSpacedWord(group, 7, 52); markSpacedWord(group, 9, 49); markSpacedWord(group, 11, 46); markSpacedWord(group, 13, 43)
                markSpacedWord(group, 15, 40); markSpacedWord(group, 17, 37); markSpacedWord(group, 19, 34); markSpacedWord(group, 21, 31)
                markSpacedWord(group, 23, 28); markSpacedWord(group, 25, 25); markSpacedWord(group, 27, 22); markSpacedWord(group, 29, 19)
                markSpacedWord(group, 31, 16); markSpacedWord(group, 33, 13); markSpacedWord(group, 35, 10); markSpacedWord(group, 37, 7)
                markSpacedWord(group, 39, 4); markSpacedWord(group, 41, 1); markSpacedWord(group, 42, 62); markSpacedWord(group, 44, 59)
                markSpacedWord(group, 46, 56); markSpacedWord(group, 48, 53); markSpacedWord(group, 50, 50); markSpacedWord(group, 52, 47)
                markSpacedWord(group, 54, 44); markSpacedWord(group, 56, 41); markSpacedWord(group, 58, 38); markSpacedWord(group, 60, 35)
                markSpacedWord(group, 62, 32); markSpacedWord(group, 64, 29); markSpacedWord(group, 66, 26); markSpacedWord(group, 68, 23)
                markSpacedWord(group, 70, 20); markSpacedWord(group, 72, 17); markSpacedWord(group, 74, 14); markSpacedWord(group, 76, 11)
                markSpacedWord(group, 78, 8); markSpacedWord(group, 80, 5); markSpacedWord(group, 82, 2); markSpacedWord(group, 83, 63)
                markSpacedWord(group, 85, 60); markSpacedWord(group, 87, 57); markSpacedWord(group, 89, 54); markSpacedWord(group, 91, 51)
                markSpacedWord(group, 93, 48); markSpacedWord(group, 95, 45); markSpacedWord(group, 97, 42); markSpacedWord(group, 99, 39)
                markSpacedWord(group, 101, 36); markSpacedWord(group, 103, 33); markSpacedWord(group, 105, 30); markSpacedWord(group, 107, 27)
                markSpacedWord(group, 109, 24); markSpacedWord(group, 111, 21); markSpacedWord(group, 113, 18); markSpacedWord(group, 115, 15)
                markSpacedWord(group, 117, 12); markSpacedWord(group, 119, 9); markSpacedWord(group, 121, 6); markSpacedWord(group, 123, 3)
                offset &+= sweep.stride
            }
        case 127:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 1, 63); markSpacedWord(group, 3, 62); markSpacedWord(group, 5, 61)
                markSpacedWord(group, 7, 60); markSpacedWord(group, 9, 59); markSpacedWord(group, 11, 58); markSpacedWord(group, 13, 57)
                markSpacedWord(group, 15, 56); markSpacedWord(group, 17, 55); markSpacedWord(group, 19, 54); markSpacedWord(group, 21, 53)
                markSpacedWord(group, 23, 52); markSpacedWord(group, 25, 51); markSpacedWord(group, 27, 50); markSpacedWord(group, 29, 49)
                markSpacedWord(group, 31, 48); markSpacedWord(group, 33, 47); markSpacedWord(group, 35, 46); markSpacedWord(group, 37, 45)
                markSpacedWord(group, 39, 44); markSpacedWord(group, 41, 43); markSpacedWord(group, 43, 42); markSpacedWord(group, 45, 41)
                markSpacedWord(group, 47, 40); markSpacedWord(group, 49, 39); markSpacedWord(group, 51, 38); markSpacedWord(group, 53, 37)
                markSpacedWord(group, 55, 36); markSpacedWord(group, 57, 35); markSpacedWord(group, 59, 34); markSpacedWord(group, 61, 33)
                markSpacedWord(group, 63, 32); markSpacedWord(group, 65, 31); markSpacedWord(group, 67, 30); markSpacedWord(group, 69, 29)
                markSpacedWord(group, 71, 28); markSpacedWord(group, 73, 27); markSpacedWord(group, 75, 26); markSpacedWord(group, 77, 25)
                markSpacedWord(group, 79, 24); markSpacedWord(group, 81, 23); markSpacedWord(group, 83, 22); markSpacedWord(group, 85, 21)
                markSpacedWord(group, 87, 20); markSpacedWord(group, 89, 19); markSpacedWord(group, 91, 18); markSpacedWord(group, 93, 17)
                markSpacedWord(group, 95, 16); markSpacedWord(group, 97, 15); markSpacedWord(group, 99, 14); markSpacedWord(group, 101, 13)
                markSpacedWord(group, 103, 12); markSpacedWord(group, 105, 11); markSpacedWord(group, 107, 10); markSpacedWord(group, 109, 9)
                markSpacedWord(group, 111, 8); markSpacedWord(group, 113, 7); markSpacedWord(group, 115, 6); markSpacedWord(group, 117, 5)
                markSpacedWord(group, 119, 4); markSpacedWord(group, 121, 3); markSpacedWord(group, 123, 2); markSpacedWord(group, 125, 1)
                offset &+= sweep.stride
            }
        case 129:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 1); markSpacedWord(group, 4, 2); markSpacedWord(group, 6, 3)
                markSpacedWord(group, 8, 4); markSpacedWord(group, 10, 5); markSpacedWord(group, 12, 6); markSpacedWord(group, 14, 7)
                markSpacedWord(group, 16, 8); markSpacedWord(group, 18, 9); markSpacedWord(group, 20, 10); markSpacedWord(group, 22, 11)
                markSpacedWord(group, 24, 12); markSpacedWord(group, 26, 13); markSpacedWord(group, 28, 14); markSpacedWord(group, 30, 15)
                markSpacedWord(group, 32, 16); markSpacedWord(group, 34, 17); markSpacedWord(group, 36, 18); markSpacedWord(group, 38, 19)
                markSpacedWord(group, 40, 20); markSpacedWord(group, 42, 21); markSpacedWord(group, 44, 22); markSpacedWord(group, 46, 23)
                markSpacedWord(group, 48, 24); markSpacedWord(group, 50, 25); markSpacedWord(group, 52, 26); markSpacedWord(group, 54, 27)
                markSpacedWord(group, 56, 28); markSpacedWord(group, 58, 29); markSpacedWord(group, 60, 30); markSpacedWord(group, 62, 31)
                markSpacedWord(group, 64, 32); markSpacedWord(group, 66, 33); markSpacedWord(group, 68, 34); markSpacedWord(group, 70, 35)
                markSpacedWord(group, 72, 36); markSpacedWord(group, 74, 37); markSpacedWord(group, 76, 38); markSpacedWord(group, 78, 39)
                markSpacedWord(group, 80, 40); markSpacedWord(group, 82, 41); markSpacedWord(group, 84, 42); markSpacedWord(group, 86, 43)
                markSpacedWord(group, 88, 44); markSpacedWord(group, 90, 45); markSpacedWord(group, 92, 46); markSpacedWord(group, 94, 47)
                markSpacedWord(group, 96, 48); markSpacedWord(group, 98, 49); markSpacedWord(group, 100, 50); markSpacedWord(group, 102, 51)
                markSpacedWord(group, 104, 52); markSpacedWord(group, 106, 53); markSpacedWord(group, 108, 54); markSpacedWord(group, 110, 55)
                markSpacedWord(group, 112, 56); markSpacedWord(group, 114, 57); markSpacedWord(group, 116, 58); markSpacedWord(group, 118, 59)
                markSpacedWord(group, 120, 60); markSpacedWord(group, 122, 61); markSpacedWord(group, 124, 62); markSpacedWord(group, 126, 63)
                offset &+= sweep.stride
            }
        case 131:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 3); markSpacedWord(group, 4, 6); markSpacedWord(group, 6, 9)
                markSpacedWord(group, 8, 12); markSpacedWord(group, 10, 15); markSpacedWord(group, 12, 18); markSpacedWord(group, 14, 21)
                markSpacedWord(group, 16, 24); markSpacedWord(group, 18, 27); markSpacedWord(group, 20, 30); markSpacedWord(group, 22, 33)
                markSpacedWord(group, 24, 36); markSpacedWord(group, 26, 39); markSpacedWord(group, 28, 42); markSpacedWord(group, 30, 45)
                markSpacedWord(group, 32, 48); markSpacedWord(group, 34, 51); markSpacedWord(group, 36, 54); markSpacedWord(group, 38, 57)
                markSpacedWord(group, 40, 60); markSpacedWord(group, 42, 63); markSpacedWord(group, 45, 2); markSpacedWord(group, 47, 5)
                markSpacedWord(group, 49, 8); markSpacedWord(group, 51, 11); markSpacedWord(group, 53, 14); markSpacedWord(group, 55, 17)
                markSpacedWord(group, 57, 20); markSpacedWord(group, 59, 23); markSpacedWord(group, 61, 26); markSpacedWord(group, 63, 29)
                markSpacedWord(group, 65, 32); markSpacedWord(group, 67, 35); markSpacedWord(group, 69, 38); markSpacedWord(group, 71, 41)
                markSpacedWord(group, 73, 44); markSpacedWord(group, 75, 47); markSpacedWord(group, 77, 50); markSpacedWord(group, 79, 53)
                markSpacedWord(group, 81, 56); markSpacedWord(group, 83, 59); markSpacedWord(group, 85, 62); markSpacedWord(group, 88, 1)
                markSpacedWord(group, 90, 4); markSpacedWord(group, 92, 7); markSpacedWord(group, 94, 10); markSpacedWord(group, 96, 13)
                markSpacedWord(group, 98, 16); markSpacedWord(group, 100, 19); markSpacedWord(group, 102, 22); markSpacedWord(group, 104, 25)
                markSpacedWord(group, 106, 28); markSpacedWord(group, 108, 31); markSpacedWord(group, 110, 34); markSpacedWord(group, 112, 37)
                markSpacedWord(group, 114, 40); markSpacedWord(group, 116, 43); markSpacedWord(group, 118, 46); markSpacedWord(group, 120, 49)
                markSpacedWord(group, 122, 52); markSpacedWord(group, 124, 55); markSpacedWord(group, 126, 58); markSpacedWord(group, 128, 61)
                offset &+= sweep.stride
            }
        case 133:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 5); markSpacedWord(group, 4, 10); markSpacedWord(group, 6, 15)
                markSpacedWord(group, 8, 20); markSpacedWord(group, 10, 25); markSpacedWord(group, 12, 30); markSpacedWord(group, 14, 35)
                markSpacedWord(group, 16, 40); markSpacedWord(group, 18, 45); markSpacedWord(group, 20, 50); markSpacedWord(group, 22, 55)
                markSpacedWord(group, 24, 60); markSpacedWord(group, 27, 1); markSpacedWord(group, 29, 6); markSpacedWord(group, 31, 11)
                markSpacedWord(group, 33, 16); markSpacedWord(group, 35, 21); markSpacedWord(group, 37, 26); markSpacedWord(group, 39, 31)
                markSpacedWord(group, 41, 36); markSpacedWord(group, 43, 41); markSpacedWord(group, 45, 46); markSpacedWord(group, 47, 51)
                markSpacedWord(group, 49, 56); markSpacedWord(group, 51, 61); markSpacedWord(group, 54, 2); markSpacedWord(group, 56, 7)
                markSpacedWord(group, 58, 12); markSpacedWord(group, 60, 17); markSpacedWord(group, 62, 22); markSpacedWord(group, 64, 27)
                markSpacedWord(group, 66, 32); markSpacedWord(group, 68, 37); markSpacedWord(group, 70, 42); markSpacedWord(group, 72, 47)
                markSpacedWord(group, 74, 52); markSpacedWord(group, 76, 57); markSpacedWord(group, 78, 62); markSpacedWord(group, 81, 3)
                markSpacedWord(group, 83, 8); markSpacedWord(group, 85, 13); markSpacedWord(group, 87, 18); markSpacedWord(group, 89, 23)
                markSpacedWord(group, 91, 28); markSpacedWord(group, 93, 33); markSpacedWord(group, 95, 38); markSpacedWord(group, 97, 43)
                markSpacedWord(group, 99, 48); markSpacedWord(group, 101, 53); markSpacedWord(group, 103, 58); markSpacedWord(group, 105, 63)
                markSpacedWord(group, 108, 4); markSpacedWord(group, 110, 9); markSpacedWord(group, 112, 14); markSpacedWord(group, 114, 19)
                markSpacedWord(group, 116, 24); markSpacedWord(group, 118, 29); markSpacedWord(group, 120, 34); markSpacedWord(group, 122, 39)
                markSpacedWord(group, 124, 44); markSpacedWord(group, 126, 49); markSpacedWord(group, 128, 54); markSpacedWord(group, 130, 59)
                offset &+= sweep.stride
            }
        case 135:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 7); markSpacedWord(group, 4, 14); markSpacedWord(group, 6, 21)
                markSpacedWord(group, 8, 28); markSpacedWord(group, 10, 35); markSpacedWord(group, 12, 42); markSpacedWord(group, 14, 49)
                markSpacedWord(group, 16, 56); markSpacedWord(group, 18, 63); markSpacedWord(group, 21, 6); markSpacedWord(group, 23, 13)
                markSpacedWord(group, 25, 20); markSpacedWord(group, 27, 27); markSpacedWord(group, 29, 34); markSpacedWord(group, 31, 41)
                markSpacedWord(group, 33, 48); markSpacedWord(group, 35, 55); markSpacedWord(group, 37, 62); markSpacedWord(group, 40, 5)
                markSpacedWord(group, 42, 12); markSpacedWord(group, 44, 19); markSpacedWord(group, 46, 26); markSpacedWord(group, 48, 33)
                markSpacedWord(group, 50, 40); markSpacedWord(group, 52, 47); markSpacedWord(group, 54, 54); markSpacedWord(group, 56, 61)
                markSpacedWord(group, 59, 4); markSpacedWord(group, 61, 11); markSpacedWord(group, 63, 18); markSpacedWord(group, 65, 25)
                markSpacedWord(group, 67, 32); markSpacedWord(group, 69, 39); markSpacedWord(group, 71, 46); markSpacedWord(group, 73, 53)
                markSpacedWord(group, 75, 60); markSpacedWord(group, 78, 3); markSpacedWord(group, 80, 10); markSpacedWord(group, 82, 17)
                markSpacedWord(group, 84, 24); markSpacedWord(group, 86, 31); markSpacedWord(group, 88, 38); markSpacedWord(group, 90, 45)
                markSpacedWord(group, 92, 52); markSpacedWord(group, 94, 59); markSpacedWord(group, 97, 2); markSpacedWord(group, 99, 9)
                markSpacedWord(group, 101, 16); markSpacedWord(group, 103, 23); markSpacedWord(group, 105, 30); markSpacedWord(group, 107, 37)
                markSpacedWord(group, 109, 44); markSpacedWord(group, 111, 51); markSpacedWord(group, 113, 58); markSpacedWord(group, 116, 1)
                markSpacedWord(group, 118, 8); markSpacedWord(group, 120, 15); markSpacedWord(group, 122, 22); markSpacedWord(group, 124, 29)
                markSpacedWord(group, 126, 36); markSpacedWord(group, 128, 43); markSpacedWord(group, 130, 50); markSpacedWord(group, 132, 57)
                offset &+= sweep.stride
            }
        case 137:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 9); markSpacedWord(group, 4, 18); markSpacedWord(group, 6, 27)
                markSpacedWord(group, 8, 36); markSpacedWord(group, 10, 45); markSpacedWord(group, 12, 54); markSpacedWord(group, 14, 63)
                markSpacedWord(group, 17, 8); markSpacedWord(group, 19, 17); markSpacedWord(group, 21, 26); markSpacedWord(group, 23, 35)
                markSpacedWord(group, 25, 44); markSpacedWord(group, 27, 53); markSpacedWord(group, 29, 62); markSpacedWord(group, 32, 7)
                markSpacedWord(group, 34, 16); markSpacedWord(group, 36, 25); markSpacedWord(group, 38, 34); markSpacedWord(group, 40, 43)
                markSpacedWord(group, 42, 52); markSpacedWord(group, 44, 61); markSpacedWord(group, 47, 6); markSpacedWord(group, 49, 15)
                markSpacedWord(group, 51, 24); markSpacedWord(group, 53, 33); markSpacedWord(group, 55, 42); markSpacedWord(group, 57, 51)
                markSpacedWord(group, 59, 60); markSpacedWord(group, 62, 5); markSpacedWord(group, 64, 14); markSpacedWord(group, 66, 23)
                markSpacedWord(group, 68, 32); markSpacedWord(group, 70, 41); markSpacedWord(group, 72, 50); markSpacedWord(group, 74, 59)
                markSpacedWord(group, 77, 4); markSpacedWord(group, 79, 13); markSpacedWord(group, 81, 22); markSpacedWord(group, 83, 31)
                markSpacedWord(group, 85, 40); markSpacedWord(group, 87, 49); markSpacedWord(group, 89, 58); markSpacedWord(group, 92, 3)
                markSpacedWord(group, 94, 12); markSpacedWord(group, 96, 21); markSpacedWord(group, 98, 30); markSpacedWord(group, 100, 39)
                markSpacedWord(group, 102, 48); markSpacedWord(group, 104, 57); markSpacedWord(group, 107, 2); markSpacedWord(group, 109, 11)
                markSpacedWord(group, 111, 20); markSpacedWord(group, 113, 29); markSpacedWord(group, 115, 38); markSpacedWord(group, 117, 47)
                markSpacedWord(group, 119, 56); markSpacedWord(group, 122, 1); markSpacedWord(group, 124, 10); markSpacedWord(group, 126, 19)
                markSpacedWord(group, 128, 28); markSpacedWord(group, 130, 37); markSpacedWord(group, 132, 46); markSpacedWord(group, 134, 55)
                offset &+= sweep.stride
            }
        case 139:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 11); markSpacedWord(group, 4, 22); markSpacedWord(group, 6, 33)
                markSpacedWord(group, 8, 44); markSpacedWord(group, 10, 55); markSpacedWord(group, 13, 2); markSpacedWord(group, 15, 13)
                markSpacedWord(group, 17, 24); markSpacedWord(group, 19, 35); markSpacedWord(group, 21, 46); markSpacedWord(group, 23, 57)
                markSpacedWord(group, 26, 4); markSpacedWord(group, 28, 15); markSpacedWord(group, 30, 26); markSpacedWord(group, 32, 37)
                markSpacedWord(group, 34, 48); markSpacedWord(group, 36, 59); markSpacedWord(group, 39, 6); markSpacedWord(group, 41, 17)
                markSpacedWord(group, 43, 28); markSpacedWord(group, 45, 39); markSpacedWord(group, 47, 50); markSpacedWord(group, 49, 61)
                markSpacedWord(group, 52, 8); markSpacedWord(group, 54, 19); markSpacedWord(group, 56, 30); markSpacedWord(group, 58, 41)
                markSpacedWord(group, 60, 52); markSpacedWord(group, 62, 63); markSpacedWord(group, 65, 10); markSpacedWord(group, 67, 21)
                markSpacedWord(group, 69, 32); markSpacedWord(group, 71, 43); markSpacedWord(group, 73, 54); markSpacedWord(group, 76, 1)
                markSpacedWord(group, 78, 12); markSpacedWord(group, 80, 23); markSpacedWord(group, 82, 34); markSpacedWord(group, 84, 45)
                markSpacedWord(group, 86, 56); markSpacedWord(group, 89, 3); markSpacedWord(group, 91, 14); markSpacedWord(group, 93, 25)
                markSpacedWord(group, 95, 36); markSpacedWord(group, 97, 47); markSpacedWord(group, 99, 58); markSpacedWord(group, 102, 5)
                markSpacedWord(group, 104, 16); markSpacedWord(group, 106, 27); markSpacedWord(group, 108, 38); markSpacedWord(group, 110, 49)
                markSpacedWord(group, 112, 60); markSpacedWord(group, 115, 7); markSpacedWord(group, 117, 18); markSpacedWord(group, 119, 29)
                markSpacedWord(group, 121, 40); markSpacedWord(group, 123, 51); markSpacedWord(group, 125, 62); markSpacedWord(group, 128, 9)
                markSpacedWord(group, 130, 20); markSpacedWord(group, 132, 31); markSpacedWord(group, 134, 42); markSpacedWord(group, 136, 53)
                offset &+= sweep.stride
            }
        case 141:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 13); markSpacedWord(group, 4, 26); markSpacedWord(group, 6, 39)
                markSpacedWord(group, 8, 52); markSpacedWord(group, 11, 1); markSpacedWord(group, 13, 14); markSpacedWord(group, 15, 27)
                markSpacedWord(group, 17, 40); markSpacedWord(group, 19, 53); markSpacedWord(group, 22, 2); markSpacedWord(group, 24, 15)
                markSpacedWord(group, 26, 28); markSpacedWord(group, 28, 41); markSpacedWord(group, 30, 54); markSpacedWord(group, 33, 3)
                markSpacedWord(group, 35, 16); markSpacedWord(group, 37, 29); markSpacedWord(group, 39, 42); markSpacedWord(group, 41, 55)
                markSpacedWord(group, 44, 4); markSpacedWord(group, 46, 17); markSpacedWord(group, 48, 30); markSpacedWord(group, 50, 43)
                markSpacedWord(group, 52, 56); markSpacedWord(group, 55, 5); markSpacedWord(group, 57, 18); markSpacedWord(group, 59, 31)
                markSpacedWord(group, 61, 44); markSpacedWord(group, 63, 57); markSpacedWord(group, 66, 6); markSpacedWord(group, 68, 19)
                markSpacedWord(group, 70, 32); markSpacedWord(group, 72, 45); markSpacedWord(group, 74, 58); markSpacedWord(group, 77, 7)
                markSpacedWord(group, 79, 20); markSpacedWord(group, 81, 33); markSpacedWord(group, 83, 46); markSpacedWord(group, 85, 59)
                markSpacedWord(group, 88, 8); markSpacedWord(group, 90, 21); markSpacedWord(group, 92, 34); markSpacedWord(group, 94, 47)
                markSpacedWord(group, 96, 60); markSpacedWord(group, 99, 9); markSpacedWord(group, 101, 22); markSpacedWord(group, 103, 35)
                markSpacedWord(group, 105, 48); markSpacedWord(group, 107, 61); markSpacedWord(group, 110, 10); markSpacedWord(group, 112, 23)
                markSpacedWord(group, 114, 36); markSpacedWord(group, 116, 49); markSpacedWord(group, 118, 62); markSpacedWord(group, 121, 11)
                markSpacedWord(group, 123, 24); markSpacedWord(group, 125, 37); markSpacedWord(group, 127, 50); markSpacedWord(group, 129, 63)
                markSpacedWord(group, 132, 12); markSpacedWord(group, 134, 25); markSpacedWord(group, 136, 38); markSpacedWord(group, 138, 51)
                offset &+= sweep.stride
            }
        case 143:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 15); markSpacedWord(group, 4, 30); markSpacedWord(group, 6, 45)
                markSpacedWord(group, 8, 60); markSpacedWord(group, 11, 11); markSpacedWord(group, 13, 26); markSpacedWord(group, 15, 41)
                markSpacedWord(group, 17, 56); markSpacedWord(group, 20, 7); markSpacedWord(group, 22, 22); markSpacedWord(group, 24, 37)
                markSpacedWord(group, 26, 52); markSpacedWord(group, 29, 3); markSpacedWord(group, 31, 18); markSpacedWord(group, 33, 33)
                markSpacedWord(group, 35, 48); markSpacedWord(group, 37, 63); markSpacedWord(group, 40, 14); markSpacedWord(group, 42, 29)
                markSpacedWord(group, 44, 44); markSpacedWord(group, 46, 59); markSpacedWord(group, 49, 10); markSpacedWord(group, 51, 25)
                markSpacedWord(group, 53, 40); markSpacedWord(group, 55, 55); markSpacedWord(group, 58, 6); markSpacedWord(group, 60, 21)
                markSpacedWord(group, 62, 36); markSpacedWord(group, 64, 51); markSpacedWord(group, 67, 2); markSpacedWord(group, 69, 17)
                markSpacedWord(group, 71, 32); markSpacedWord(group, 73, 47); markSpacedWord(group, 75, 62); markSpacedWord(group, 78, 13)
                markSpacedWord(group, 80, 28); markSpacedWord(group, 82, 43); markSpacedWord(group, 84, 58); markSpacedWord(group, 87, 9)
                markSpacedWord(group, 89, 24); markSpacedWord(group, 91, 39); markSpacedWord(group, 93, 54); markSpacedWord(group, 96, 5)
                markSpacedWord(group, 98, 20); markSpacedWord(group, 100, 35); markSpacedWord(group, 102, 50); markSpacedWord(group, 105, 1)
                markSpacedWord(group, 107, 16); markSpacedWord(group, 109, 31); markSpacedWord(group, 111, 46); markSpacedWord(group, 113, 61)
                markSpacedWord(group, 116, 12); markSpacedWord(group, 118, 27); markSpacedWord(group, 120, 42); markSpacedWord(group, 122, 57)
                markSpacedWord(group, 125, 8); markSpacedWord(group, 127, 23); markSpacedWord(group, 129, 38); markSpacedWord(group, 131, 53)
                markSpacedWord(group, 134, 4); markSpacedWord(group, 136, 19); markSpacedWord(group, 138, 34); markSpacedWord(group, 140, 49)
                offset &+= sweep.stride
            }
        case 145:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 17); markSpacedWord(group, 4, 34); markSpacedWord(group, 6, 51)
                markSpacedWord(group, 9, 4); markSpacedWord(group, 11, 21); markSpacedWord(group, 13, 38); markSpacedWord(group, 15, 55)
                markSpacedWord(group, 18, 8); markSpacedWord(group, 20, 25); markSpacedWord(group, 22, 42); markSpacedWord(group, 24, 59)
                markSpacedWord(group, 27, 12); markSpacedWord(group, 29, 29); markSpacedWord(group, 31, 46); markSpacedWord(group, 33, 63)
                markSpacedWord(group, 36, 16); markSpacedWord(group, 38, 33); markSpacedWord(group, 40, 50); markSpacedWord(group, 43, 3)
                markSpacedWord(group, 45, 20); markSpacedWord(group, 47, 37); markSpacedWord(group, 49, 54); markSpacedWord(group, 52, 7)
                markSpacedWord(group, 54, 24); markSpacedWord(group, 56, 41); markSpacedWord(group, 58, 58); markSpacedWord(group, 61, 11)
                markSpacedWord(group, 63, 28); markSpacedWord(group, 65, 45); markSpacedWord(group, 67, 62); markSpacedWord(group, 70, 15)
                markSpacedWord(group, 72, 32); markSpacedWord(group, 74, 49); markSpacedWord(group, 77, 2); markSpacedWord(group, 79, 19)
                markSpacedWord(group, 81, 36); markSpacedWord(group, 83, 53); markSpacedWord(group, 86, 6); markSpacedWord(group, 88, 23)
                markSpacedWord(group, 90, 40); markSpacedWord(group, 92, 57); markSpacedWord(group, 95, 10); markSpacedWord(group, 97, 27)
                markSpacedWord(group, 99, 44); markSpacedWord(group, 101, 61); markSpacedWord(group, 104, 14); markSpacedWord(group, 106, 31)
                markSpacedWord(group, 108, 48); markSpacedWord(group, 111, 1); markSpacedWord(group, 113, 18); markSpacedWord(group, 115, 35)
                markSpacedWord(group, 117, 52); markSpacedWord(group, 120, 5); markSpacedWord(group, 122, 22); markSpacedWord(group, 124, 39)
                markSpacedWord(group, 126, 56); markSpacedWord(group, 129, 9); markSpacedWord(group, 131, 26); markSpacedWord(group, 133, 43)
                markSpacedWord(group, 135, 60); markSpacedWord(group, 138, 13); markSpacedWord(group, 140, 30); markSpacedWord(group, 142, 47)
                offset &+= sweep.stride
            }
        case 147:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 19); markSpacedWord(group, 4, 38); markSpacedWord(group, 6, 57)
                markSpacedWord(group, 9, 12); markSpacedWord(group, 11, 31); markSpacedWord(group, 13, 50); markSpacedWord(group, 16, 5)
                markSpacedWord(group, 18, 24); markSpacedWord(group, 20, 43); markSpacedWord(group, 22, 62); markSpacedWord(group, 25, 17)
                markSpacedWord(group, 27, 36); markSpacedWord(group, 29, 55); markSpacedWord(group, 32, 10); markSpacedWord(group, 34, 29)
                markSpacedWord(group, 36, 48); markSpacedWord(group, 39, 3); markSpacedWord(group, 41, 22); markSpacedWord(group, 43, 41)
                markSpacedWord(group, 45, 60); markSpacedWord(group, 48, 15); markSpacedWord(group, 50, 34); markSpacedWord(group, 52, 53)
                markSpacedWord(group, 55, 8); markSpacedWord(group, 57, 27); markSpacedWord(group, 59, 46); markSpacedWord(group, 62, 1)
                markSpacedWord(group, 64, 20); markSpacedWord(group, 66, 39); markSpacedWord(group, 68, 58); markSpacedWord(group, 71, 13)
                markSpacedWord(group, 73, 32); markSpacedWord(group, 75, 51); markSpacedWord(group, 78, 6); markSpacedWord(group, 80, 25)
                markSpacedWord(group, 82, 44); markSpacedWord(group, 84, 63); markSpacedWord(group, 87, 18); markSpacedWord(group, 89, 37)
                markSpacedWord(group, 91, 56); markSpacedWord(group, 94, 11); markSpacedWord(group, 96, 30); markSpacedWord(group, 98, 49)
                markSpacedWord(group, 101, 4); markSpacedWord(group, 103, 23); markSpacedWord(group, 105, 42); markSpacedWord(group, 107, 61)
                markSpacedWord(group, 110, 16); markSpacedWord(group, 112, 35); markSpacedWord(group, 114, 54); markSpacedWord(group, 117, 9)
                markSpacedWord(group, 119, 28); markSpacedWord(group, 121, 47); markSpacedWord(group, 124, 2); markSpacedWord(group, 126, 21)
                markSpacedWord(group, 128, 40); markSpacedWord(group, 130, 59); markSpacedWord(group, 133, 14); markSpacedWord(group, 135, 33)
                markSpacedWord(group, 137, 52); markSpacedWord(group, 140, 7); markSpacedWord(group, 142, 26); markSpacedWord(group, 144, 45)
                offset &+= sweep.stride
            }
        case 149:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 21); markSpacedWord(group, 4, 42); markSpacedWord(group, 6, 63)
                markSpacedWord(group, 9, 20); markSpacedWord(group, 11, 41); markSpacedWord(group, 13, 62); markSpacedWord(group, 16, 19)
                markSpacedWord(group, 18, 40); markSpacedWord(group, 20, 61); markSpacedWord(group, 23, 18); markSpacedWord(group, 25, 39)
                markSpacedWord(group, 27, 60); markSpacedWord(group, 30, 17); markSpacedWord(group, 32, 38); markSpacedWord(group, 34, 59)
                markSpacedWord(group, 37, 16); markSpacedWord(group, 39, 37); markSpacedWord(group, 41, 58); markSpacedWord(group, 44, 15)
                markSpacedWord(group, 46, 36); markSpacedWord(group, 48, 57); markSpacedWord(group, 51, 14); markSpacedWord(group, 53, 35)
                markSpacedWord(group, 55, 56); markSpacedWord(group, 58, 13); markSpacedWord(group, 60, 34); markSpacedWord(group, 62, 55)
                markSpacedWord(group, 65, 12); markSpacedWord(group, 67, 33); markSpacedWord(group, 69, 54); markSpacedWord(group, 72, 11)
                markSpacedWord(group, 74, 32); markSpacedWord(group, 76, 53); markSpacedWord(group, 79, 10); markSpacedWord(group, 81, 31)
                markSpacedWord(group, 83, 52); markSpacedWord(group, 86, 9); markSpacedWord(group, 88, 30); markSpacedWord(group, 90, 51)
                markSpacedWord(group, 93, 8); markSpacedWord(group, 95, 29); markSpacedWord(group, 97, 50); markSpacedWord(group, 100, 7)
                markSpacedWord(group, 102, 28); markSpacedWord(group, 104, 49); markSpacedWord(group, 107, 6); markSpacedWord(group, 109, 27)
                markSpacedWord(group, 111, 48); markSpacedWord(group, 114, 5); markSpacedWord(group, 116, 26); markSpacedWord(group, 118, 47)
                markSpacedWord(group, 121, 4); markSpacedWord(group, 123, 25); markSpacedWord(group, 125, 46); markSpacedWord(group, 128, 3)
                markSpacedWord(group, 130, 24); markSpacedWord(group, 132, 45); markSpacedWord(group, 135, 2); markSpacedWord(group, 137, 23)
                markSpacedWord(group, 139, 44); markSpacedWord(group, 142, 1); markSpacedWord(group, 144, 22); markSpacedWord(group, 146, 43)
                offset &+= sweep.stride
            }
        case 151:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 23); markSpacedWord(group, 4, 46); markSpacedWord(group, 7, 5)
                markSpacedWord(group, 9, 28); markSpacedWord(group, 11, 51); markSpacedWord(group, 14, 10); markSpacedWord(group, 16, 33)
                markSpacedWord(group, 18, 56); markSpacedWord(group, 21, 15); markSpacedWord(group, 23, 38); markSpacedWord(group, 25, 61)
                markSpacedWord(group, 28, 20); markSpacedWord(group, 30, 43); markSpacedWord(group, 33, 2); markSpacedWord(group, 35, 25)
                markSpacedWord(group, 37, 48); markSpacedWord(group, 40, 7); markSpacedWord(group, 42, 30); markSpacedWord(group, 44, 53)
                markSpacedWord(group, 47, 12); markSpacedWord(group, 49, 35); markSpacedWord(group, 51, 58); markSpacedWord(group, 54, 17)
                markSpacedWord(group, 56, 40); markSpacedWord(group, 58, 63); markSpacedWord(group, 61, 22); markSpacedWord(group, 63, 45)
                markSpacedWord(group, 66, 4); markSpacedWord(group, 68, 27); markSpacedWord(group, 70, 50); markSpacedWord(group, 73, 9)
                markSpacedWord(group, 75, 32); markSpacedWord(group, 77, 55); markSpacedWord(group, 80, 14); markSpacedWord(group, 82, 37)
                markSpacedWord(group, 84, 60); markSpacedWord(group, 87, 19); markSpacedWord(group, 89, 42); markSpacedWord(group, 92, 1)
                markSpacedWord(group, 94, 24); markSpacedWord(group, 96, 47); markSpacedWord(group, 99, 6); markSpacedWord(group, 101, 29)
                markSpacedWord(group, 103, 52); markSpacedWord(group, 106, 11); markSpacedWord(group, 108, 34); markSpacedWord(group, 110, 57)
                markSpacedWord(group, 113, 16); markSpacedWord(group, 115, 39); markSpacedWord(group, 117, 62); markSpacedWord(group, 120, 21)
                markSpacedWord(group, 122, 44); markSpacedWord(group, 125, 3); markSpacedWord(group, 127, 26); markSpacedWord(group, 129, 49)
                markSpacedWord(group, 132, 8); markSpacedWord(group, 134, 31); markSpacedWord(group, 136, 54); markSpacedWord(group, 139, 13)
                markSpacedWord(group, 141, 36); markSpacedWord(group, 143, 59); markSpacedWord(group, 146, 18); markSpacedWord(group, 148, 41)
                offset &+= sweep.stride
            }
        case 153:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 25); markSpacedWord(group, 4, 50); markSpacedWord(group, 7, 11)
                markSpacedWord(group, 9, 36); markSpacedWord(group, 11, 61); markSpacedWord(group, 14, 22); markSpacedWord(group, 16, 47)
                markSpacedWord(group, 19, 8); markSpacedWord(group, 21, 33); markSpacedWord(group, 23, 58); markSpacedWord(group, 26, 19)
                markSpacedWord(group, 28, 44); markSpacedWord(group, 31, 5); markSpacedWord(group, 33, 30); markSpacedWord(group, 35, 55)
                markSpacedWord(group, 38, 16); markSpacedWord(group, 40, 41); markSpacedWord(group, 43, 2); markSpacedWord(group, 45, 27)
                markSpacedWord(group, 47, 52); markSpacedWord(group, 50, 13); markSpacedWord(group, 52, 38); markSpacedWord(group, 54, 63)
                markSpacedWord(group, 57, 24); markSpacedWord(group, 59, 49); markSpacedWord(group, 62, 10); markSpacedWord(group, 64, 35)
                markSpacedWord(group, 66, 60); markSpacedWord(group, 69, 21); markSpacedWord(group, 71, 46); markSpacedWord(group, 74, 7)
                markSpacedWord(group, 76, 32); markSpacedWord(group, 78, 57); markSpacedWord(group, 81, 18); markSpacedWord(group, 83, 43)
                markSpacedWord(group, 86, 4); markSpacedWord(group, 88, 29); markSpacedWord(group, 90, 54); markSpacedWord(group, 93, 15)
                markSpacedWord(group, 95, 40); markSpacedWord(group, 98, 1); markSpacedWord(group, 100, 26); markSpacedWord(group, 102, 51)
                markSpacedWord(group, 105, 12); markSpacedWord(group, 107, 37); markSpacedWord(group, 109, 62); markSpacedWord(group, 112, 23)
                markSpacedWord(group, 114, 48); markSpacedWord(group, 117, 9); markSpacedWord(group, 119, 34); markSpacedWord(group, 121, 59)
                markSpacedWord(group, 124, 20); markSpacedWord(group, 126, 45); markSpacedWord(group, 129, 6); markSpacedWord(group, 131, 31)
                markSpacedWord(group, 133, 56); markSpacedWord(group, 136, 17); markSpacedWord(group, 138, 42); markSpacedWord(group, 141, 3)
                markSpacedWord(group, 143, 28); markSpacedWord(group, 145, 53); markSpacedWord(group, 148, 14); markSpacedWord(group, 150, 39)
                offset &+= sweep.stride
            }
        case 155:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 27); markSpacedWord(group, 4, 54); markSpacedWord(group, 7, 17)
                markSpacedWord(group, 9, 44); markSpacedWord(group, 12, 7); markSpacedWord(group, 14, 34); markSpacedWord(group, 16, 61)
                markSpacedWord(group, 19, 24); markSpacedWord(group, 21, 51); markSpacedWord(group, 24, 14); markSpacedWord(group, 26, 41)
                markSpacedWord(group, 29, 4); markSpacedWord(group, 31, 31); markSpacedWord(group, 33, 58); markSpacedWord(group, 36, 21)
                markSpacedWord(group, 38, 48); markSpacedWord(group, 41, 11); markSpacedWord(group, 43, 38); markSpacedWord(group, 46, 1)
                markSpacedWord(group, 48, 28); markSpacedWord(group, 50, 55); markSpacedWord(group, 53, 18); markSpacedWord(group, 55, 45)
                markSpacedWord(group, 58, 8); markSpacedWord(group, 60, 35); markSpacedWord(group, 62, 62); markSpacedWord(group, 65, 25)
                markSpacedWord(group, 67, 52); markSpacedWord(group, 70, 15); markSpacedWord(group, 72, 42); markSpacedWord(group, 75, 5)
                markSpacedWord(group, 77, 32); markSpacedWord(group, 79, 59); markSpacedWord(group, 82, 22); markSpacedWord(group, 84, 49)
                markSpacedWord(group, 87, 12); markSpacedWord(group, 89, 39); markSpacedWord(group, 92, 2); markSpacedWord(group, 94, 29)
                markSpacedWord(group, 96, 56); markSpacedWord(group, 99, 19); markSpacedWord(group, 101, 46); markSpacedWord(group, 104, 9)
                markSpacedWord(group, 106, 36); markSpacedWord(group, 108, 63); markSpacedWord(group, 111, 26); markSpacedWord(group, 113, 53)
                markSpacedWord(group, 116, 16); markSpacedWord(group, 118, 43); markSpacedWord(group, 121, 6); markSpacedWord(group, 123, 33)
                markSpacedWord(group, 125, 60); markSpacedWord(group, 128, 23); markSpacedWord(group, 130, 50); markSpacedWord(group, 133, 13)
                markSpacedWord(group, 135, 40); markSpacedWord(group, 138, 3); markSpacedWord(group, 140, 30); markSpacedWord(group, 142, 57)
                markSpacedWord(group, 145, 20); markSpacedWord(group, 147, 47); markSpacedWord(group, 150, 10); markSpacedWord(group, 152, 37)
                offset &+= sweep.stride
            }
        case 157:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 29); markSpacedWord(group, 4, 58); markSpacedWord(group, 7, 23)
                markSpacedWord(group, 9, 52); markSpacedWord(group, 12, 17); markSpacedWord(group, 14, 46); markSpacedWord(group, 17, 11)
                markSpacedWord(group, 19, 40); markSpacedWord(group, 22, 5); markSpacedWord(group, 24, 34); markSpacedWord(group, 26, 63)
                markSpacedWord(group, 29, 28); markSpacedWord(group, 31, 57); markSpacedWord(group, 34, 22); markSpacedWord(group, 36, 51)
                markSpacedWord(group, 39, 16); markSpacedWord(group, 41, 45); markSpacedWord(group, 44, 10); markSpacedWord(group, 46, 39)
                markSpacedWord(group, 49, 4); markSpacedWord(group, 51, 33); markSpacedWord(group, 53, 62); markSpacedWord(group, 56, 27)
                markSpacedWord(group, 58, 56); markSpacedWord(group, 61, 21); markSpacedWord(group, 63, 50); markSpacedWord(group, 66, 15)
                markSpacedWord(group, 68, 44); markSpacedWord(group, 71, 9); markSpacedWord(group, 73, 38); markSpacedWord(group, 76, 3)
                markSpacedWord(group, 78, 32); markSpacedWord(group, 80, 61); markSpacedWord(group, 83, 26); markSpacedWord(group, 85, 55)
                markSpacedWord(group, 88, 20); markSpacedWord(group, 90, 49); markSpacedWord(group, 93, 14); markSpacedWord(group, 95, 43)
                markSpacedWord(group, 98, 8); markSpacedWord(group, 100, 37); markSpacedWord(group, 103, 2); markSpacedWord(group, 105, 31)
                markSpacedWord(group, 107, 60); markSpacedWord(group, 110, 25); markSpacedWord(group, 112, 54); markSpacedWord(group, 115, 19)
                markSpacedWord(group, 117, 48); markSpacedWord(group, 120, 13); markSpacedWord(group, 122, 42); markSpacedWord(group, 125, 7)
                markSpacedWord(group, 127, 36); markSpacedWord(group, 130, 1); markSpacedWord(group, 132, 30); markSpacedWord(group, 134, 59)
                markSpacedWord(group, 137, 24); markSpacedWord(group, 139, 53); markSpacedWord(group, 142, 18); markSpacedWord(group, 144, 47)
                markSpacedWord(group, 147, 12); markSpacedWord(group, 149, 41); markSpacedWord(group, 152, 6); markSpacedWord(group, 154, 35)
                offset &+= sweep.stride
            }
        case 159:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 31); markSpacedWord(group, 4, 62); markSpacedWord(group, 7, 29)
                markSpacedWord(group, 9, 60); markSpacedWord(group, 12, 27); markSpacedWord(group, 14, 58); markSpacedWord(group, 17, 25)
                markSpacedWord(group, 19, 56); markSpacedWord(group, 22, 23); markSpacedWord(group, 24, 54); markSpacedWord(group, 27, 21)
                markSpacedWord(group, 29, 52); markSpacedWord(group, 32, 19); markSpacedWord(group, 34, 50); markSpacedWord(group, 37, 17)
                markSpacedWord(group, 39, 48); markSpacedWord(group, 42, 15); markSpacedWord(group, 44, 46); markSpacedWord(group, 47, 13)
                markSpacedWord(group, 49, 44); markSpacedWord(group, 52, 11); markSpacedWord(group, 54, 42); markSpacedWord(group, 57, 9)
                markSpacedWord(group, 59, 40); markSpacedWord(group, 62, 7); markSpacedWord(group, 64, 38); markSpacedWord(group, 67, 5)
                markSpacedWord(group, 69, 36); markSpacedWord(group, 72, 3); markSpacedWord(group, 74, 34); markSpacedWord(group, 77, 1)
                markSpacedWord(group, 79, 32); markSpacedWord(group, 81, 63); markSpacedWord(group, 84, 30); markSpacedWord(group, 86, 61)
                markSpacedWord(group, 89, 28); markSpacedWord(group, 91, 59); markSpacedWord(group, 94, 26); markSpacedWord(group, 96, 57)
                markSpacedWord(group, 99, 24); markSpacedWord(group, 101, 55); markSpacedWord(group, 104, 22); markSpacedWord(group, 106, 53)
                markSpacedWord(group, 109, 20); markSpacedWord(group, 111, 51); markSpacedWord(group, 114, 18); markSpacedWord(group, 116, 49)
                markSpacedWord(group, 119, 16); markSpacedWord(group, 121, 47); markSpacedWord(group, 124, 14); markSpacedWord(group, 126, 45)
                markSpacedWord(group, 129, 12); markSpacedWord(group, 131, 43); markSpacedWord(group, 134, 10); markSpacedWord(group, 136, 41)
                markSpacedWord(group, 139, 8); markSpacedWord(group, 141, 39); markSpacedWord(group, 144, 6); markSpacedWord(group, 146, 37)
                markSpacedWord(group, 149, 4); markSpacedWord(group, 151, 35); markSpacedWord(group, 154, 2); markSpacedWord(group, 156, 33)
                offset &+= sweep.stride
            }
        case 161:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 33); markSpacedWord(group, 5, 2); markSpacedWord(group, 7, 35)
                markSpacedWord(group, 10, 4); markSpacedWord(group, 12, 37); markSpacedWord(group, 15, 6); markSpacedWord(group, 17, 39)
                markSpacedWord(group, 20, 8); markSpacedWord(group, 22, 41); markSpacedWord(group, 25, 10); markSpacedWord(group, 27, 43)
                markSpacedWord(group, 30, 12); markSpacedWord(group, 32, 45); markSpacedWord(group, 35, 14); markSpacedWord(group, 37, 47)
                markSpacedWord(group, 40, 16); markSpacedWord(group, 42, 49); markSpacedWord(group, 45, 18); markSpacedWord(group, 47, 51)
                markSpacedWord(group, 50, 20); markSpacedWord(group, 52, 53); markSpacedWord(group, 55, 22); markSpacedWord(group, 57, 55)
                markSpacedWord(group, 60, 24); markSpacedWord(group, 62, 57); markSpacedWord(group, 65, 26); markSpacedWord(group, 67, 59)
                markSpacedWord(group, 70, 28); markSpacedWord(group, 72, 61); markSpacedWord(group, 75, 30); markSpacedWord(group, 77, 63)
                markSpacedWord(group, 80, 32); markSpacedWord(group, 83, 1); markSpacedWord(group, 85, 34); markSpacedWord(group, 88, 3)
                markSpacedWord(group, 90, 36); markSpacedWord(group, 93, 5); markSpacedWord(group, 95, 38); markSpacedWord(group, 98, 7)
                markSpacedWord(group, 100, 40); markSpacedWord(group, 103, 9); markSpacedWord(group, 105, 42); markSpacedWord(group, 108, 11)
                markSpacedWord(group, 110, 44); markSpacedWord(group, 113, 13); markSpacedWord(group, 115, 46); markSpacedWord(group, 118, 15)
                markSpacedWord(group, 120, 48); markSpacedWord(group, 123, 17); markSpacedWord(group, 125, 50); markSpacedWord(group, 128, 19)
                markSpacedWord(group, 130, 52); markSpacedWord(group, 133, 21); markSpacedWord(group, 135, 54); markSpacedWord(group, 138, 23)
                markSpacedWord(group, 140, 56); markSpacedWord(group, 143, 25); markSpacedWord(group, 145, 58); markSpacedWord(group, 148, 27)
                markSpacedWord(group, 150, 60); markSpacedWord(group, 153, 29); markSpacedWord(group, 155, 62); markSpacedWord(group, 158, 31)
                offset &+= sweep.stride
            }
        case 163:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 35); markSpacedWord(group, 5, 6); markSpacedWord(group, 7, 41)
                markSpacedWord(group, 10, 12); markSpacedWord(group, 12, 47); markSpacedWord(group, 15, 18); markSpacedWord(group, 17, 53)
                markSpacedWord(group, 20, 24); markSpacedWord(group, 22, 59); markSpacedWord(group, 25, 30); markSpacedWord(group, 28, 1)
                markSpacedWord(group, 30, 36); markSpacedWord(group, 33, 7); markSpacedWord(group, 35, 42); markSpacedWord(group, 38, 13)
                markSpacedWord(group, 40, 48); markSpacedWord(group, 43, 19); markSpacedWord(group, 45, 54); markSpacedWord(group, 48, 25)
                markSpacedWord(group, 50, 60); markSpacedWord(group, 53, 31); markSpacedWord(group, 56, 2); markSpacedWord(group, 58, 37)
                markSpacedWord(group, 61, 8); markSpacedWord(group, 63, 43); markSpacedWord(group, 66, 14); markSpacedWord(group, 68, 49)
                markSpacedWord(group, 71, 20); markSpacedWord(group, 73, 55); markSpacedWord(group, 76, 26); markSpacedWord(group, 78, 61)
                markSpacedWord(group, 81, 32); markSpacedWord(group, 84, 3); markSpacedWord(group, 86, 38); markSpacedWord(group, 89, 9)
                markSpacedWord(group, 91, 44); markSpacedWord(group, 94, 15); markSpacedWord(group, 96, 50); markSpacedWord(group, 99, 21)
                markSpacedWord(group, 101, 56); markSpacedWord(group, 104, 27); markSpacedWord(group, 106, 62); markSpacedWord(group, 109, 33)
                markSpacedWord(group, 112, 4); markSpacedWord(group, 114, 39); markSpacedWord(group, 117, 10); markSpacedWord(group, 119, 45)
                markSpacedWord(group, 122, 16); markSpacedWord(group, 124, 51); markSpacedWord(group, 127, 22); markSpacedWord(group, 129, 57)
                markSpacedWord(group, 132, 28); markSpacedWord(group, 134, 63); markSpacedWord(group, 137, 34); markSpacedWord(group, 140, 5)
                markSpacedWord(group, 142, 40); markSpacedWord(group, 145, 11); markSpacedWord(group, 147, 46); markSpacedWord(group, 150, 17)
                markSpacedWord(group, 152, 52); markSpacedWord(group, 155, 23); markSpacedWord(group, 157, 58); markSpacedWord(group, 160, 29)
                offset &+= sweep.stride
            }
        case 165:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 37); markSpacedWord(group, 5, 10); markSpacedWord(group, 7, 47)
                markSpacedWord(group, 10, 20); markSpacedWord(group, 12, 57); markSpacedWord(group, 15, 30); markSpacedWord(group, 18, 3)
                markSpacedWord(group, 20, 40); markSpacedWord(group, 23, 13); markSpacedWord(group, 25, 50); markSpacedWord(group, 28, 23)
                markSpacedWord(group, 30, 60); markSpacedWord(group, 33, 33); markSpacedWord(group, 36, 6); markSpacedWord(group, 38, 43)
                markSpacedWord(group, 41, 16); markSpacedWord(group, 43, 53); markSpacedWord(group, 46, 26); markSpacedWord(group, 48, 63)
                markSpacedWord(group, 51, 36); markSpacedWord(group, 54, 9); markSpacedWord(group, 56, 46); markSpacedWord(group, 59, 19)
                markSpacedWord(group, 61, 56); markSpacedWord(group, 64, 29); markSpacedWord(group, 67, 2); markSpacedWord(group, 69, 39)
                markSpacedWord(group, 72, 12); markSpacedWord(group, 74, 49); markSpacedWord(group, 77, 22); markSpacedWord(group, 79, 59)
                markSpacedWord(group, 82, 32); markSpacedWord(group, 85, 5); markSpacedWord(group, 87, 42); markSpacedWord(group, 90, 15)
                markSpacedWord(group, 92, 52); markSpacedWord(group, 95, 25); markSpacedWord(group, 97, 62); markSpacedWord(group, 100, 35)
                markSpacedWord(group, 103, 8); markSpacedWord(group, 105, 45); markSpacedWord(group, 108, 18); markSpacedWord(group, 110, 55)
                markSpacedWord(group, 113, 28); markSpacedWord(group, 116, 1); markSpacedWord(group, 118, 38); markSpacedWord(group, 121, 11)
                markSpacedWord(group, 123, 48); markSpacedWord(group, 126, 21); markSpacedWord(group, 128, 58); markSpacedWord(group, 131, 31)
                markSpacedWord(group, 134, 4); markSpacedWord(group, 136, 41); markSpacedWord(group, 139, 14); markSpacedWord(group, 141, 51)
                markSpacedWord(group, 144, 24); markSpacedWord(group, 146, 61); markSpacedWord(group, 149, 34); markSpacedWord(group, 152, 7)
                markSpacedWord(group, 154, 44); markSpacedWord(group, 157, 17); markSpacedWord(group, 159, 54); markSpacedWord(group, 162, 27)
                offset &+= sweep.stride
            }
        case 167:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 39); markSpacedWord(group, 5, 14); markSpacedWord(group, 7, 53)
                markSpacedWord(group, 10, 28); markSpacedWord(group, 13, 3); markSpacedWord(group, 15, 42); markSpacedWord(group, 18, 17)
                markSpacedWord(group, 20, 56); markSpacedWord(group, 23, 31); markSpacedWord(group, 26, 6); markSpacedWord(group, 28, 45)
                markSpacedWord(group, 31, 20); markSpacedWord(group, 33, 59); markSpacedWord(group, 36, 34); markSpacedWord(group, 39, 9)
                markSpacedWord(group, 41, 48); markSpacedWord(group, 44, 23); markSpacedWord(group, 46, 62); markSpacedWord(group, 49, 37)
                markSpacedWord(group, 52, 12); markSpacedWord(group, 54, 51); markSpacedWord(group, 57, 26); markSpacedWord(group, 60, 1)
                markSpacedWord(group, 62, 40); markSpacedWord(group, 65, 15); markSpacedWord(group, 67, 54); markSpacedWord(group, 70, 29)
                markSpacedWord(group, 73, 4); markSpacedWord(group, 75, 43); markSpacedWord(group, 78, 18); markSpacedWord(group, 80, 57)
                markSpacedWord(group, 83, 32); markSpacedWord(group, 86, 7); markSpacedWord(group, 88, 46); markSpacedWord(group, 91, 21)
                markSpacedWord(group, 93, 60); markSpacedWord(group, 96, 35); markSpacedWord(group, 99, 10); markSpacedWord(group, 101, 49)
                markSpacedWord(group, 104, 24); markSpacedWord(group, 106, 63); markSpacedWord(group, 109, 38); markSpacedWord(group, 112, 13)
                markSpacedWord(group, 114, 52); markSpacedWord(group, 117, 27); markSpacedWord(group, 120, 2); markSpacedWord(group, 122, 41)
                markSpacedWord(group, 125, 16); markSpacedWord(group, 127, 55); markSpacedWord(group, 130, 30); markSpacedWord(group, 133, 5)
                markSpacedWord(group, 135, 44); markSpacedWord(group, 138, 19); markSpacedWord(group, 140, 58); markSpacedWord(group, 143, 33)
                markSpacedWord(group, 146, 8); markSpacedWord(group, 148, 47); markSpacedWord(group, 151, 22); markSpacedWord(group, 153, 61)
                markSpacedWord(group, 156, 36); markSpacedWord(group, 159, 11); markSpacedWord(group, 161, 50); markSpacedWord(group, 164, 25)
                offset &+= sweep.stride
            }
        case 169:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 41); markSpacedWord(group, 5, 18); markSpacedWord(group, 7, 59)
                markSpacedWord(group, 10, 36); markSpacedWord(group, 13, 13); markSpacedWord(group, 15, 54); markSpacedWord(group, 18, 31)
                markSpacedWord(group, 21, 8); markSpacedWord(group, 23, 49); markSpacedWord(group, 26, 26); markSpacedWord(group, 29, 3)
                markSpacedWord(group, 31, 44); markSpacedWord(group, 34, 21); markSpacedWord(group, 36, 62); markSpacedWord(group, 39, 39)
                markSpacedWord(group, 42, 16); markSpacedWord(group, 44, 57); markSpacedWord(group, 47, 34); markSpacedWord(group, 50, 11)
                markSpacedWord(group, 52, 52); markSpacedWord(group, 55, 29); markSpacedWord(group, 58, 6); markSpacedWord(group, 60, 47)
                markSpacedWord(group, 63, 24); markSpacedWord(group, 66, 1); markSpacedWord(group, 68, 42); markSpacedWord(group, 71, 19)
                markSpacedWord(group, 73, 60); markSpacedWord(group, 76, 37); markSpacedWord(group, 79, 14); markSpacedWord(group, 81, 55)
                markSpacedWord(group, 84, 32); markSpacedWord(group, 87, 9); markSpacedWord(group, 89, 50); markSpacedWord(group, 92, 27)
                markSpacedWord(group, 95, 4); markSpacedWord(group, 97, 45); markSpacedWord(group, 100, 22); markSpacedWord(group, 102, 63)
                markSpacedWord(group, 105, 40); markSpacedWord(group, 108, 17); markSpacedWord(group, 110, 58); markSpacedWord(group, 113, 35)
                markSpacedWord(group, 116, 12); markSpacedWord(group, 118, 53); markSpacedWord(group, 121, 30); markSpacedWord(group, 124, 7)
                markSpacedWord(group, 126, 48); markSpacedWord(group, 129, 25); markSpacedWord(group, 132, 2); markSpacedWord(group, 134, 43)
                markSpacedWord(group, 137, 20); markSpacedWord(group, 139, 61); markSpacedWord(group, 142, 38); markSpacedWord(group, 145, 15)
                markSpacedWord(group, 147, 56); markSpacedWord(group, 150, 33); markSpacedWord(group, 153, 10); markSpacedWord(group, 155, 51)
                markSpacedWord(group, 158, 28); markSpacedWord(group, 161, 5); markSpacedWord(group, 163, 46); markSpacedWord(group, 166, 23)
                offset &+= sweep.stride
            }
        case 171:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 43); markSpacedWord(group, 5, 22); markSpacedWord(group, 8, 1)
                markSpacedWord(group, 10, 44); markSpacedWord(group, 13, 23); markSpacedWord(group, 16, 2); markSpacedWord(group, 18, 45)
                markSpacedWord(group, 21, 24); markSpacedWord(group, 24, 3); markSpacedWord(group, 26, 46); markSpacedWord(group, 29, 25)
                markSpacedWord(group, 32, 4); markSpacedWord(group, 34, 47); markSpacedWord(group, 37, 26); markSpacedWord(group, 40, 5)
                markSpacedWord(group, 42, 48); markSpacedWord(group, 45, 27); markSpacedWord(group, 48, 6); markSpacedWord(group, 50, 49)
                markSpacedWord(group, 53, 28); markSpacedWord(group, 56, 7); markSpacedWord(group, 58, 50); markSpacedWord(group, 61, 29)
                markSpacedWord(group, 64, 8); markSpacedWord(group, 66, 51); markSpacedWord(group, 69, 30); markSpacedWord(group, 72, 9)
                markSpacedWord(group, 74, 52); markSpacedWord(group, 77, 31); markSpacedWord(group, 80, 10); markSpacedWord(group, 82, 53)
                markSpacedWord(group, 85, 32); markSpacedWord(group, 88, 11); markSpacedWord(group, 90, 54); markSpacedWord(group, 93, 33)
                markSpacedWord(group, 96, 12); markSpacedWord(group, 98, 55); markSpacedWord(group, 101, 34); markSpacedWord(group, 104, 13)
                markSpacedWord(group, 106, 56); markSpacedWord(group, 109, 35); markSpacedWord(group, 112, 14); markSpacedWord(group, 114, 57)
                markSpacedWord(group, 117, 36); markSpacedWord(group, 120, 15); markSpacedWord(group, 122, 58); markSpacedWord(group, 125, 37)
                markSpacedWord(group, 128, 16); markSpacedWord(group, 130, 59); markSpacedWord(group, 133, 38); markSpacedWord(group, 136, 17)
                markSpacedWord(group, 138, 60); markSpacedWord(group, 141, 39); markSpacedWord(group, 144, 18); markSpacedWord(group, 146, 61)
                markSpacedWord(group, 149, 40); markSpacedWord(group, 152, 19); markSpacedWord(group, 154, 62); markSpacedWord(group, 157, 41)
                markSpacedWord(group, 160, 20); markSpacedWord(group, 162, 63); markSpacedWord(group, 165, 42); markSpacedWord(group, 168, 21)
                offset &+= sweep.stride
            }
        case 173:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 45); markSpacedWord(group, 5, 26); markSpacedWord(group, 8, 7)
                markSpacedWord(group, 10, 52); markSpacedWord(group, 13, 33); markSpacedWord(group, 16, 14); markSpacedWord(group, 18, 59)
                markSpacedWord(group, 21, 40); markSpacedWord(group, 24, 21); markSpacedWord(group, 27, 2); markSpacedWord(group, 29, 47)
                markSpacedWord(group, 32, 28); markSpacedWord(group, 35, 9); markSpacedWord(group, 37, 54); markSpacedWord(group, 40, 35)
                markSpacedWord(group, 43, 16); markSpacedWord(group, 45, 61); markSpacedWord(group, 48, 42); markSpacedWord(group, 51, 23)
                markSpacedWord(group, 54, 4); markSpacedWord(group, 56, 49); markSpacedWord(group, 59, 30); markSpacedWord(group, 62, 11)
                markSpacedWord(group, 64, 56); markSpacedWord(group, 67, 37); markSpacedWord(group, 70, 18); markSpacedWord(group, 72, 63)
                markSpacedWord(group, 75, 44); markSpacedWord(group, 78, 25); markSpacedWord(group, 81, 6); markSpacedWord(group, 83, 51)
                markSpacedWord(group, 86, 32); markSpacedWord(group, 89, 13); markSpacedWord(group, 91, 58); markSpacedWord(group, 94, 39)
                markSpacedWord(group, 97, 20); markSpacedWord(group, 100, 1); markSpacedWord(group, 102, 46); markSpacedWord(group, 105, 27)
                markSpacedWord(group, 108, 8); markSpacedWord(group, 110, 53); markSpacedWord(group, 113, 34); markSpacedWord(group, 116, 15)
                markSpacedWord(group, 118, 60); markSpacedWord(group, 121, 41); markSpacedWord(group, 124, 22); markSpacedWord(group, 127, 3)
                markSpacedWord(group, 129, 48); markSpacedWord(group, 132, 29); markSpacedWord(group, 135, 10); markSpacedWord(group, 137, 55)
                markSpacedWord(group, 140, 36); markSpacedWord(group, 143, 17); markSpacedWord(group, 145, 62); markSpacedWord(group, 148, 43)
                markSpacedWord(group, 151, 24); markSpacedWord(group, 154, 5); markSpacedWord(group, 156, 50); markSpacedWord(group, 159, 31)
                markSpacedWord(group, 162, 12); markSpacedWord(group, 164, 57); markSpacedWord(group, 167, 38); markSpacedWord(group, 170, 19)
                offset &+= sweep.stride
            }
        case 175:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 47); markSpacedWord(group, 5, 30); markSpacedWord(group, 8, 13)
                markSpacedWord(group, 10, 60); markSpacedWord(group, 13, 43); markSpacedWord(group, 16, 26); markSpacedWord(group, 19, 9)
                markSpacedWord(group, 21, 56); markSpacedWord(group, 24, 39); markSpacedWord(group, 27, 22); markSpacedWord(group, 30, 5)
                markSpacedWord(group, 32, 52); markSpacedWord(group, 35, 35); markSpacedWord(group, 38, 18); markSpacedWord(group, 41, 1)
                markSpacedWord(group, 43, 48); markSpacedWord(group, 46, 31); markSpacedWord(group, 49, 14); markSpacedWord(group, 51, 61)
                markSpacedWord(group, 54, 44); markSpacedWord(group, 57, 27); markSpacedWord(group, 60, 10); markSpacedWord(group, 62, 57)
                markSpacedWord(group, 65, 40); markSpacedWord(group, 68, 23); markSpacedWord(group, 71, 6); markSpacedWord(group, 73, 53)
                markSpacedWord(group, 76, 36); markSpacedWord(group, 79, 19); markSpacedWord(group, 82, 2); markSpacedWord(group, 84, 49)
                markSpacedWord(group, 87, 32); markSpacedWord(group, 90, 15); markSpacedWord(group, 92, 62); markSpacedWord(group, 95, 45)
                markSpacedWord(group, 98, 28); markSpacedWord(group, 101, 11); markSpacedWord(group, 103, 58); markSpacedWord(group, 106, 41)
                markSpacedWord(group, 109, 24); markSpacedWord(group, 112, 7); markSpacedWord(group, 114, 54); markSpacedWord(group, 117, 37)
                markSpacedWord(group, 120, 20); markSpacedWord(group, 123, 3); markSpacedWord(group, 125, 50); markSpacedWord(group, 128, 33)
                markSpacedWord(group, 131, 16); markSpacedWord(group, 133, 63); markSpacedWord(group, 136, 46); markSpacedWord(group, 139, 29)
                markSpacedWord(group, 142, 12); markSpacedWord(group, 144, 59); markSpacedWord(group, 147, 42); markSpacedWord(group, 150, 25)
                markSpacedWord(group, 153, 8); markSpacedWord(group, 155, 55); markSpacedWord(group, 158, 38); markSpacedWord(group, 161, 21)
                markSpacedWord(group, 164, 4); markSpacedWord(group, 166, 51); markSpacedWord(group, 169, 34); markSpacedWord(group, 172, 17)
                offset &+= sweep.stride
            }
        case 177:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 49); markSpacedWord(group, 5, 34); markSpacedWord(group, 8, 19)
                markSpacedWord(group, 11, 4); markSpacedWord(group, 13, 53); markSpacedWord(group, 16, 38); markSpacedWord(group, 19, 23)
                markSpacedWord(group, 22, 8); markSpacedWord(group, 24, 57); markSpacedWord(group, 27, 42); markSpacedWord(group, 30, 27)
                markSpacedWord(group, 33, 12); markSpacedWord(group, 35, 61); markSpacedWord(group, 38, 46); markSpacedWord(group, 41, 31)
                markSpacedWord(group, 44, 16); markSpacedWord(group, 47, 1); markSpacedWord(group, 49, 50); markSpacedWord(group, 52, 35)
                markSpacedWord(group, 55, 20); markSpacedWord(group, 58, 5); markSpacedWord(group, 60, 54); markSpacedWord(group, 63, 39)
                markSpacedWord(group, 66, 24); markSpacedWord(group, 69, 9); markSpacedWord(group, 71, 58); markSpacedWord(group, 74, 43)
                markSpacedWord(group, 77, 28); markSpacedWord(group, 80, 13); markSpacedWord(group, 82, 62); markSpacedWord(group, 85, 47)
                markSpacedWord(group, 88, 32); markSpacedWord(group, 91, 17); markSpacedWord(group, 94, 2); markSpacedWord(group, 96, 51)
                markSpacedWord(group, 99, 36); markSpacedWord(group, 102, 21); markSpacedWord(group, 105, 6); markSpacedWord(group, 107, 55)
                markSpacedWord(group, 110, 40); markSpacedWord(group, 113, 25); markSpacedWord(group, 116, 10); markSpacedWord(group, 118, 59)
                markSpacedWord(group, 121, 44); markSpacedWord(group, 124, 29); markSpacedWord(group, 127, 14); markSpacedWord(group, 129, 63)
                markSpacedWord(group, 132, 48); markSpacedWord(group, 135, 33); markSpacedWord(group, 138, 18); markSpacedWord(group, 141, 3)
                markSpacedWord(group, 143, 52); markSpacedWord(group, 146, 37); markSpacedWord(group, 149, 22); markSpacedWord(group, 152, 7)
                markSpacedWord(group, 154, 56); markSpacedWord(group, 157, 41); markSpacedWord(group, 160, 26); markSpacedWord(group, 163, 11)
                markSpacedWord(group, 165, 60); markSpacedWord(group, 168, 45); markSpacedWord(group, 171, 30); markSpacedWord(group, 174, 15)
                offset &+= sweep.stride
            }
        case 179:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 51); markSpacedWord(group, 5, 38); markSpacedWord(group, 8, 25)
                markSpacedWord(group, 11, 12); markSpacedWord(group, 13, 63); markSpacedWord(group, 16, 50); markSpacedWord(group, 19, 37)
                markSpacedWord(group, 22, 24); markSpacedWord(group, 25, 11); markSpacedWord(group, 27, 62); markSpacedWord(group, 30, 49)
                markSpacedWord(group, 33, 36); markSpacedWord(group, 36, 23); markSpacedWord(group, 39, 10); markSpacedWord(group, 41, 61)
                markSpacedWord(group, 44, 48); markSpacedWord(group, 47, 35); markSpacedWord(group, 50, 22); markSpacedWord(group, 53, 9)
                markSpacedWord(group, 55, 60); markSpacedWord(group, 58, 47); markSpacedWord(group, 61, 34); markSpacedWord(group, 64, 21)
                markSpacedWord(group, 67, 8); markSpacedWord(group, 69, 59); markSpacedWord(group, 72, 46); markSpacedWord(group, 75, 33)
                markSpacedWord(group, 78, 20); markSpacedWord(group, 81, 7); markSpacedWord(group, 83, 58); markSpacedWord(group, 86, 45)
                markSpacedWord(group, 89, 32); markSpacedWord(group, 92, 19); markSpacedWord(group, 95, 6); markSpacedWord(group, 97, 57)
                markSpacedWord(group, 100, 44); markSpacedWord(group, 103, 31); markSpacedWord(group, 106, 18); markSpacedWord(group, 109, 5)
                markSpacedWord(group, 111, 56); markSpacedWord(group, 114, 43); markSpacedWord(group, 117, 30); markSpacedWord(group, 120, 17)
                markSpacedWord(group, 123, 4); markSpacedWord(group, 125, 55); markSpacedWord(group, 128, 42); markSpacedWord(group, 131, 29)
                markSpacedWord(group, 134, 16); markSpacedWord(group, 137, 3); markSpacedWord(group, 139, 54); markSpacedWord(group, 142, 41)
                markSpacedWord(group, 145, 28); markSpacedWord(group, 148, 15); markSpacedWord(group, 151, 2); markSpacedWord(group, 153, 53)
                markSpacedWord(group, 156, 40); markSpacedWord(group, 159, 27); markSpacedWord(group, 162, 14); markSpacedWord(group, 165, 1)
                markSpacedWord(group, 167, 52); markSpacedWord(group, 170, 39); markSpacedWord(group, 173, 26); markSpacedWord(group, 176, 13)
                offset &+= sweep.stride
            }
        case 181:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 53); markSpacedWord(group, 5, 42); markSpacedWord(group, 8, 31)
                markSpacedWord(group, 11, 20); markSpacedWord(group, 14, 9); markSpacedWord(group, 16, 62); markSpacedWord(group, 19, 51)
                markSpacedWord(group, 22, 40); markSpacedWord(group, 25, 29); markSpacedWord(group, 28, 18); markSpacedWord(group, 31, 7)
                markSpacedWord(group, 33, 60); markSpacedWord(group, 36, 49); markSpacedWord(group, 39, 38); markSpacedWord(group, 42, 27)
                markSpacedWord(group, 45, 16); markSpacedWord(group, 48, 5); markSpacedWord(group, 50, 58); markSpacedWord(group, 53, 47)
                markSpacedWord(group, 56, 36); markSpacedWord(group, 59, 25); markSpacedWord(group, 62, 14); markSpacedWord(group, 65, 3)
                markSpacedWord(group, 67, 56); markSpacedWord(group, 70, 45); markSpacedWord(group, 73, 34); markSpacedWord(group, 76, 23)
                markSpacedWord(group, 79, 12); markSpacedWord(group, 82, 1); markSpacedWord(group, 84, 54); markSpacedWord(group, 87, 43)
                markSpacedWord(group, 90, 32); markSpacedWord(group, 93, 21); markSpacedWord(group, 96, 10); markSpacedWord(group, 98, 63)
                markSpacedWord(group, 101, 52); markSpacedWord(group, 104, 41); markSpacedWord(group, 107, 30); markSpacedWord(group, 110, 19)
                markSpacedWord(group, 113, 8); markSpacedWord(group, 115, 61); markSpacedWord(group, 118, 50); markSpacedWord(group, 121, 39)
                markSpacedWord(group, 124, 28); markSpacedWord(group, 127, 17); markSpacedWord(group, 130, 6); markSpacedWord(group, 132, 59)
                markSpacedWord(group, 135, 48); markSpacedWord(group, 138, 37); markSpacedWord(group, 141, 26); markSpacedWord(group, 144, 15)
                markSpacedWord(group, 147, 4); markSpacedWord(group, 149, 57); markSpacedWord(group, 152, 46); markSpacedWord(group, 155, 35)
                markSpacedWord(group, 158, 24); markSpacedWord(group, 161, 13); markSpacedWord(group, 164, 2); markSpacedWord(group, 166, 55)
                markSpacedWord(group, 169, 44); markSpacedWord(group, 172, 33); markSpacedWord(group, 175, 22); markSpacedWord(group, 178, 11)
                offset &+= sweep.stride
            }
        case 183:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 55); markSpacedWord(group, 5, 46); markSpacedWord(group, 8, 37)
                markSpacedWord(group, 11, 28); markSpacedWord(group, 14, 19); markSpacedWord(group, 17, 10); markSpacedWord(group, 20, 1)
                markSpacedWord(group, 22, 56); markSpacedWord(group, 25, 47); markSpacedWord(group, 28, 38); markSpacedWord(group, 31, 29)
                markSpacedWord(group, 34, 20); markSpacedWord(group, 37, 11); markSpacedWord(group, 40, 2); markSpacedWord(group, 42, 57)
                markSpacedWord(group, 45, 48); markSpacedWord(group, 48, 39); markSpacedWord(group, 51, 30); markSpacedWord(group, 54, 21)
                markSpacedWord(group, 57, 12); markSpacedWord(group, 60, 3); markSpacedWord(group, 62, 58); markSpacedWord(group, 65, 49)
                markSpacedWord(group, 68, 40); markSpacedWord(group, 71, 31); markSpacedWord(group, 74, 22); markSpacedWord(group, 77, 13)
                markSpacedWord(group, 80, 4); markSpacedWord(group, 82, 59); markSpacedWord(group, 85, 50); markSpacedWord(group, 88, 41)
                markSpacedWord(group, 91, 32); markSpacedWord(group, 94, 23); markSpacedWord(group, 97, 14); markSpacedWord(group, 100, 5)
                markSpacedWord(group, 102, 60); markSpacedWord(group, 105, 51); markSpacedWord(group, 108, 42); markSpacedWord(group, 111, 33)
                markSpacedWord(group, 114, 24); markSpacedWord(group, 117, 15); markSpacedWord(group, 120, 6); markSpacedWord(group, 122, 61)
                markSpacedWord(group, 125, 52); markSpacedWord(group, 128, 43); markSpacedWord(group, 131, 34); markSpacedWord(group, 134, 25)
                markSpacedWord(group, 137, 16); markSpacedWord(group, 140, 7); markSpacedWord(group, 142, 62); markSpacedWord(group, 145, 53)
                markSpacedWord(group, 148, 44); markSpacedWord(group, 151, 35); markSpacedWord(group, 154, 26); markSpacedWord(group, 157, 17)
                markSpacedWord(group, 160, 8); markSpacedWord(group, 162, 63); markSpacedWord(group, 165, 54); markSpacedWord(group, 168, 45)
                markSpacedWord(group, 171, 36); markSpacedWord(group, 174, 27); markSpacedWord(group, 177, 18); markSpacedWord(group, 180, 9)
                offset &+= sweep.stride
            }
        case 185:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 57); markSpacedWord(group, 5, 50); markSpacedWord(group, 8, 43)
                markSpacedWord(group, 11, 36); markSpacedWord(group, 14, 29); markSpacedWord(group, 17, 22); markSpacedWord(group, 20, 15)
                markSpacedWord(group, 23, 8); markSpacedWord(group, 26, 1); markSpacedWord(group, 28, 58); markSpacedWord(group, 31, 51)
                markSpacedWord(group, 34, 44); markSpacedWord(group, 37, 37); markSpacedWord(group, 40, 30); markSpacedWord(group, 43, 23)
                markSpacedWord(group, 46, 16); markSpacedWord(group, 49, 9); markSpacedWord(group, 52, 2); markSpacedWord(group, 54, 59)
                markSpacedWord(group, 57, 52); markSpacedWord(group, 60, 45); markSpacedWord(group, 63, 38); markSpacedWord(group, 66, 31)
                markSpacedWord(group, 69, 24); markSpacedWord(group, 72, 17); markSpacedWord(group, 75, 10); markSpacedWord(group, 78, 3)
                markSpacedWord(group, 80, 60); markSpacedWord(group, 83, 53); markSpacedWord(group, 86, 46); markSpacedWord(group, 89, 39)
                markSpacedWord(group, 92, 32); markSpacedWord(group, 95, 25); markSpacedWord(group, 98, 18); markSpacedWord(group, 101, 11)
                markSpacedWord(group, 104, 4); markSpacedWord(group, 106, 61); markSpacedWord(group, 109, 54); markSpacedWord(group, 112, 47)
                markSpacedWord(group, 115, 40); markSpacedWord(group, 118, 33); markSpacedWord(group, 121, 26); markSpacedWord(group, 124, 19)
                markSpacedWord(group, 127, 12); markSpacedWord(group, 130, 5); markSpacedWord(group, 132, 62); markSpacedWord(group, 135, 55)
                markSpacedWord(group, 138, 48); markSpacedWord(group, 141, 41); markSpacedWord(group, 144, 34); markSpacedWord(group, 147, 27)
                markSpacedWord(group, 150, 20); markSpacedWord(group, 153, 13); markSpacedWord(group, 156, 6); markSpacedWord(group, 158, 63)
                markSpacedWord(group, 161, 56); markSpacedWord(group, 164, 49); markSpacedWord(group, 167, 42); markSpacedWord(group, 170, 35)
                markSpacedWord(group, 173, 28); markSpacedWord(group, 176, 21); markSpacedWord(group, 179, 14); markSpacedWord(group, 182, 7)
                offset &+= sweep.stride
            }
        case 187:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 59); markSpacedWord(group, 5, 54); markSpacedWord(group, 8, 49)
                markSpacedWord(group, 11, 44); markSpacedWord(group, 14, 39); markSpacedWord(group, 17, 34); markSpacedWord(group, 20, 29)
                markSpacedWord(group, 23, 24); markSpacedWord(group, 26, 19); markSpacedWord(group, 29, 14); markSpacedWord(group, 32, 9)
                markSpacedWord(group, 35, 4); markSpacedWord(group, 37, 63); markSpacedWord(group, 40, 58); markSpacedWord(group, 43, 53)
                markSpacedWord(group, 46, 48); markSpacedWord(group, 49, 43); markSpacedWord(group, 52, 38); markSpacedWord(group, 55, 33)
                markSpacedWord(group, 58, 28); markSpacedWord(group, 61, 23); markSpacedWord(group, 64, 18); markSpacedWord(group, 67, 13)
                markSpacedWord(group, 70, 8); markSpacedWord(group, 73, 3); markSpacedWord(group, 75, 62); markSpacedWord(group, 78, 57)
                markSpacedWord(group, 81, 52); markSpacedWord(group, 84, 47); markSpacedWord(group, 87, 42); markSpacedWord(group, 90, 37)
                markSpacedWord(group, 93, 32); markSpacedWord(group, 96, 27); markSpacedWord(group, 99, 22); markSpacedWord(group, 102, 17)
                markSpacedWord(group, 105, 12); markSpacedWord(group, 108, 7); markSpacedWord(group, 111, 2); markSpacedWord(group, 113, 61)
                markSpacedWord(group, 116, 56); markSpacedWord(group, 119, 51); markSpacedWord(group, 122, 46); markSpacedWord(group, 125, 41)
                markSpacedWord(group, 128, 36); markSpacedWord(group, 131, 31); markSpacedWord(group, 134, 26); markSpacedWord(group, 137, 21)
                markSpacedWord(group, 140, 16); markSpacedWord(group, 143, 11); markSpacedWord(group, 146, 6); markSpacedWord(group, 149, 1)
                markSpacedWord(group, 151, 60); markSpacedWord(group, 154, 55); markSpacedWord(group, 157, 50); markSpacedWord(group, 160, 45)
                markSpacedWord(group, 163, 40); markSpacedWord(group, 166, 35); markSpacedWord(group, 169, 30); markSpacedWord(group, 172, 25)
                markSpacedWord(group, 175, 20); markSpacedWord(group, 178, 15); markSpacedWord(group, 181, 10); markSpacedWord(group, 184, 5)
                offset &+= sweep.stride
            }
        case 189:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 61); markSpacedWord(group, 5, 58); markSpacedWord(group, 8, 55)
                markSpacedWord(group, 11, 52); markSpacedWord(group, 14, 49); markSpacedWord(group, 17, 46); markSpacedWord(group, 20, 43)
                markSpacedWord(group, 23, 40); markSpacedWord(group, 26, 37); markSpacedWord(group, 29, 34); markSpacedWord(group, 32, 31)
                markSpacedWord(group, 35, 28); markSpacedWord(group, 38, 25); markSpacedWord(group, 41, 22); markSpacedWord(group, 44, 19)
                markSpacedWord(group, 47, 16); markSpacedWord(group, 50, 13); markSpacedWord(group, 53, 10); markSpacedWord(group, 56, 7)
                markSpacedWord(group, 59, 4); markSpacedWord(group, 62, 1); markSpacedWord(group, 64, 62); markSpacedWord(group, 67, 59)
                markSpacedWord(group, 70, 56); markSpacedWord(group, 73, 53); markSpacedWord(group, 76, 50); markSpacedWord(group, 79, 47)
                markSpacedWord(group, 82, 44); markSpacedWord(group, 85, 41); markSpacedWord(group, 88, 38); markSpacedWord(group, 91, 35)
                markSpacedWord(group, 94, 32); markSpacedWord(group, 97, 29); markSpacedWord(group, 100, 26); markSpacedWord(group, 103, 23)
                markSpacedWord(group, 106, 20); markSpacedWord(group, 109, 17); markSpacedWord(group, 112, 14); markSpacedWord(group, 115, 11)
                markSpacedWord(group, 118, 8); markSpacedWord(group, 121, 5); markSpacedWord(group, 124, 2); markSpacedWord(group, 126, 63)
                markSpacedWord(group, 129, 60); markSpacedWord(group, 132, 57); markSpacedWord(group, 135, 54); markSpacedWord(group, 138, 51)
                markSpacedWord(group, 141, 48); markSpacedWord(group, 144, 45); markSpacedWord(group, 147, 42); markSpacedWord(group, 150, 39)
                markSpacedWord(group, 153, 36); markSpacedWord(group, 156, 33); markSpacedWord(group, 159, 30); markSpacedWord(group, 162, 27)
                markSpacedWord(group, 165, 24); markSpacedWord(group, 168, 21); markSpacedWord(group, 171, 18); markSpacedWord(group, 174, 15)
                markSpacedWord(group, 177, 12); markSpacedWord(group, 180, 9); markSpacedWord(group, 183, 6); markSpacedWord(group, 186, 3)
                offset &+= sweep.stride
            }
        case 191:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 2, 63); markSpacedWord(group, 5, 62); markSpacedWord(group, 8, 61)
                markSpacedWord(group, 11, 60); markSpacedWord(group, 14, 59); markSpacedWord(group, 17, 58); markSpacedWord(group, 20, 57)
                markSpacedWord(group, 23, 56); markSpacedWord(group, 26, 55); markSpacedWord(group, 29, 54); markSpacedWord(group, 32, 53)
                markSpacedWord(group, 35, 52); markSpacedWord(group, 38, 51); markSpacedWord(group, 41, 50); markSpacedWord(group, 44, 49)
                markSpacedWord(group, 47, 48); markSpacedWord(group, 50, 47); markSpacedWord(group, 53, 46); markSpacedWord(group, 56, 45)
                markSpacedWord(group, 59, 44); markSpacedWord(group, 62, 43); markSpacedWord(group, 65, 42); markSpacedWord(group, 68, 41)
                markSpacedWord(group, 71, 40); markSpacedWord(group, 74, 39); markSpacedWord(group, 77, 38); markSpacedWord(group, 80, 37)
                markSpacedWord(group, 83, 36); markSpacedWord(group, 86, 35); markSpacedWord(group, 89, 34); markSpacedWord(group, 92, 33)
                markSpacedWord(group, 95, 32); markSpacedWord(group, 98, 31); markSpacedWord(group, 101, 30); markSpacedWord(group, 104, 29)
                markSpacedWord(group, 107, 28); markSpacedWord(group, 110, 27); markSpacedWord(group, 113, 26); markSpacedWord(group, 116, 25)
                markSpacedWord(group, 119, 24); markSpacedWord(group, 122, 23); markSpacedWord(group, 125, 22); markSpacedWord(group, 128, 21)
                markSpacedWord(group, 131, 20); markSpacedWord(group, 134, 19); markSpacedWord(group, 137, 18); markSpacedWord(group, 140, 17)
                markSpacedWord(group, 143, 16); markSpacedWord(group, 146, 15); markSpacedWord(group, 149, 14); markSpacedWord(group, 152, 13)
                markSpacedWord(group, 155, 12); markSpacedWord(group, 158, 11); markSpacedWord(group, 161, 10); markSpacedWord(group, 164, 9)
                markSpacedWord(group, 167, 8); markSpacedWord(group, 170, 7); markSpacedWord(group, 173, 6); markSpacedWord(group, 176, 5)
                markSpacedWord(group, 179, 4); markSpacedWord(group, 182, 3); markSpacedWord(group, 185, 2); markSpacedWord(group, 188, 1)
                offset &+= sweep.stride
            }
        case 193:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 1); markSpacedWord(group, 6, 2); markSpacedWord(group, 9, 3)
                markSpacedWord(group, 12, 4); markSpacedWord(group, 15, 5); markSpacedWord(group, 18, 6); markSpacedWord(group, 21, 7)
                markSpacedWord(group, 24, 8); markSpacedWord(group, 27, 9); markSpacedWord(group, 30, 10); markSpacedWord(group, 33, 11)
                markSpacedWord(group, 36, 12); markSpacedWord(group, 39, 13); markSpacedWord(group, 42, 14); markSpacedWord(group, 45, 15)
                markSpacedWord(group, 48, 16); markSpacedWord(group, 51, 17); markSpacedWord(group, 54, 18); markSpacedWord(group, 57, 19)
                markSpacedWord(group, 60, 20); markSpacedWord(group, 63, 21); markSpacedWord(group, 66, 22); markSpacedWord(group, 69, 23)
                markSpacedWord(group, 72, 24); markSpacedWord(group, 75, 25); markSpacedWord(group, 78, 26); markSpacedWord(group, 81, 27)
                markSpacedWord(group, 84, 28); markSpacedWord(group, 87, 29); markSpacedWord(group, 90, 30); markSpacedWord(group, 93, 31)
                markSpacedWord(group, 96, 32); markSpacedWord(group, 99, 33); markSpacedWord(group, 102, 34); markSpacedWord(group, 105, 35)
                markSpacedWord(group, 108, 36); markSpacedWord(group, 111, 37); markSpacedWord(group, 114, 38); markSpacedWord(group, 117, 39)
                markSpacedWord(group, 120, 40); markSpacedWord(group, 123, 41); markSpacedWord(group, 126, 42); markSpacedWord(group, 129, 43)
                markSpacedWord(group, 132, 44); markSpacedWord(group, 135, 45); markSpacedWord(group, 138, 46); markSpacedWord(group, 141, 47)
                markSpacedWord(group, 144, 48); markSpacedWord(group, 147, 49); markSpacedWord(group, 150, 50); markSpacedWord(group, 153, 51)
                markSpacedWord(group, 156, 52); markSpacedWord(group, 159, 53); markSpacedWord(group, 162, 54); markSpacedWord(group, 165, 55)
                markSpacedWord(group, 168, 56); markSpacedWord(group, 171, 57); markSpacedWord(group, 174, 58); markSpacedWord(group, 177, 59)
                markSpacedWord(group, 180, 60); markSpacedWord(group, 183, 61); markSpacedWord(group, 186, 62); markSpacedWord(group, 189, 63)
                offset &+= sweep.stride
            }
        case 195:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 3); markSpacedWord(group, 6, 6); markSpacedWord(group, 9, 9)
                markSpacedWord(group, 12, 12); markSpacedWord(group, 15, 15); markSpacedWord(group, 18, 18); markSpacedWord(group, 21, 21)
                markSpacedWord(group, 24, 24); markSpacedWord(group, 27, 27); markSpacedWord(group, 30, 30); markSpacedWord(group, 33, 33)
                markSpacedWord(group, 36, 36); markSpacedWord(group, 39, 39); markSpacedWord(group, 42, 42); markSpacedWord(group, 45, 45)
                markSpacedWord(group, 48, 48); markSpacedWord(group, 51, 51); markSpacedWord(group, 54, 54); markSpacedWord(group, 57, 57)
                markSpacedWord(group, 60, 60); markSpacedWord(group, 63, 63); markSpacedWord(group, 67, 2); markSpacedWord(group, 70, 5)
                markSpacedWord(group, 73, 8); markSpacedWord(group, 76, 11); markSpacedWord(group, 79, 14); markSpacedWord(group, 82, 17)
                markSpacedWord(group, 85, 20); markSpacedWord(group, 88, 23); markSpacedWord(group, 91, 26); markSpacedWord(group, 94, 29)
                markSpacedWord(group, 97, 32); markSpacedWord(group, 100, 35); markSpacedWord(group, 103, 38); markSpacedWord(group, 106, 41)
                markSpacedWord(group, 109, 44); markSpacedWord(group, 112, 47); markSpacedWord(group, 115, 50); markSpacedWord(group, 118, 53)
                markSpacedWord(group, 121, 56); markSpacedWord(group, 124, 59); markSpacedWord(group, 127, 62); markSpacedWord(group, 131, 1)
                markSpacedWord(group, 134, 4); markSpacedWord(group, 137, 7); markSpacedWord(group, 140, 10); markSpacedWord(group, 143, 13)
                markSpacedWord(group, 146, 16); markSpacedWord(group, 149, 19); markSpacedWord(group, 152, 22); markSpacedWord(group, 155, 25)
                markSpacedWord(group, 158, 28); markSpacedWord(group, 161, 31); markSpacedWord(group, 164, 34); markSpacedWord(group, 167, 37)
                markSpacedWord(group, 170, 40); markSpacedWord(group, 173, 43); markSpacedWord(group, 176, 46); markSpacedWord(group, 179, 49)
                markSpacedWord(group, 182, 52); markSpacedWord(group, 185, 55); markSpacedWord(group, 188, 58); markSpacedWord(group, 191, 61)
                offset &+= sweep.stride
            }
        case 197:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 5); markSpacedWord(group, 6, 10); markSpacedWord(group, 9, 15)
                markSpacedWord(group, 12, 20); markSpacedWord(group, 15, 25); markSpacedWord(group, 18, 30); markSpacedWord(group, 21, 35)
                markSpacedWord(group, 24, 40); markSpacedWord(group, 27, 45); markSpacedWord(group, 30, 50); markSpacedWord(group, 33, 55)
                markSpacedWord(group, 36, 60); markSpacedWord(group, 40, 1); markSpacedWord(group, 43, 6); markSpacedWord(group, 46, 11)
                markSpacedWord(group, 49, 16); markSpacedWord(group, 52, 21); markSpacedWord(group, 55, 26); markSpacedWord(group, 58, 31)
                markSpacedWord(group, 61, 36); markSpacedWord(group, 64, 41); markSpacedWord(group, 67, 46); markSpacedWord(group, 70, 51)
                markSpacedWord(group, 73, 56); markSpacedWord(group, 76, 61); markSpacedWord(group, 80, 2); markSpacedWord(group, 83, 7)
                markSpacedWord(group, 86, 12); markSpacedWord(group, 89, 17); markSpacedWord(group, 92, 22); markSpacedWord(group, 95, 27)
                markSpacedWord(group, 98, 32); markSpacedWord(group, 101, 37); markSpacedWord(group, 104, 42); markSpacedWord(group, 107, 47)
                markSpacedWord(group, 110, 52); markSpacedWord(group, 113, 57); markSpacedWord(group, 116, 62); markSpacedWord(group, 120, 3)
                markSpacedWord(group, 123, 8); markSpacedWord(group, 126, 13); markSpacedWord(group, 129, 18); markSpacedWord(group, 132, 23)
                markSpacedWord(group, 135, 28); markSpacedWord(group, 138, 33); markSpacedWord(group, 141, 38); markSpacedWord(group, 144, 43)
                markSpacedWord(group, 147, 48); markSpacedWord(group, 150, 53); markSpacedWord(group, 153, 58); markSpacedWord(group, 156, 63)
                markSpacedWord(group, 160, 4); markSpacedWord(group, 163, 9); markSpacedWord(group, 166, 14); markSpacedWord(group, 169, 19)
                markSpacedWord(group, 172, 24); markSpacedWord(group, 175, 29); markSpacedWord(group, 178, 34); markSpacedWord(group, 181, 39)
                markSpacedWord(group, 184, 44); markSpacedWord(group, 187, 49); markSpacedWord(group, 190, 54); markSpacedWord(group, 193, 59)
                offset &+= sweep.stride
            }
        case 199:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 7); markSpacedWord(group, 6, 14); markSpacedWord(group, 9, 21)
                markSpacedWord(group, 12, 28); markSpacedWord(group, 15, 35); markSpacedWord(group, 18, 42); markSpacedWord(group, 21, 49)
                markSpacedWord(group, 24, 56); markSpacedWord(group, 27, 63); markSpacedWord(group, 31, 6); markSpacedWord(group, 34, 13)
                markSpacedWord(group, 37, 20); markSpacedWord(group, 40, 27); markSpacedWord(group, 43, 34); markSpacedWord(group, 46, 41)
                markSpacedWord(group, 49, 48); markSpacedWord(group, 52, 55); markSpacedWord(group, 55, 62); markSpacedWord(group, 59, 5)
                markSpacedWord(group, 62, 12); markSpacedWord(group, 65, 19); markSpacedWord(group, 68, 26); markSpacedWord(group, 71, 33)
                markSpacedWord(group, 74, 40); markSpacedWord(group, 77, 47); markSpacedWord(group, 80, 54); markSpacedWord(group, 83, 61)
                markSpacedWord(group, 87, 4); markSpacedWord(group, 90, 11); markSpacedWord(group, 93, 18); markSpacedWord(group, 96, 25)
                markSpacedWord(group, 99, 32); markSpacedWord(group, 102, 39); markSpacedWord(group, 105, 46); markSpacedWord(group, 108, 53)
                markSpacedWord(group, 111, 60); markSpacedWord(group, 115, 3); markSpacedWord(group, 118, 10); markSpacedWord(group, 121, 17)
                markSpacedWord(group, 124, 24); markSpacedWord(group, 127, 31); markSpacedWord(group, 130, 38); markSpacedWord(group, 133, 45)
                markSpacedWord(group, 136, 52); markSpacedWord(group, 139, 59); markSpacedWord(group, 143, 2); markSpacedWord(group, 146, 9)
                markSpacedWord(group, 149, 16); markSpacedWord(group, 152, 23); markSpacedWord(group, 155, 30); markSpacedWord(group, 158, 37)
                markSpacedWord(group, 161, 44); markSpacedWord(group, 164, 51); markSpacedWord(group, 167, 58); markSpacedWord(group, 171, 1)
                markSpacedWord(group, 174, 8); markSpacedWord(group, 177, 15); markSpacedWord(group, 180, 22); markSpacedWord(group, 183, 29)
                markSpacedWord(group, 186, 36); markSpacedWord(group, 189, 43); markSpacedWord(group, 192, 50); markSpacedWord(group, 195, 57)
                offset &+= sweep.stride
            }
        case 201:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 9); markSpacedWord(group, 6, 18); markSpacedWord(group, 9, 27)
                markSpacedWord(group, 12, 36); markSpacedWord(group, 15, 45); markSpacedWord(group, 18, 54); markSpacedWord(group, 21, 63)
                markSpacedWord(group, 25, 8); markSpacedWord(group, 28, 17); markSpacedWord(group, 31, 26); markSpacedWord(group, 34, 35)
                markSpacedWord(group, 37, 44); markSpacedWord(group, 40, 53); markSpacedWord(group, 43, 62); markSpacedWord(group, 47, 7)
                markSpacedWord(group, 50, 16); markSpacedWord(group, 53, 25); markSpacedWord(group, 56, 34); markSpacedWord(group, 59, 43)
                markSpacedWord(group, 62, 52); markSpacedWord(group, 65, 61); markSpacedWord(group, 69, 6); markSpacedWord(group, 72, 15)
                markSpacedWord(group, 75, 24); markSpacedWord(group, 78, 33); markSpacedWord(group, 81, 42); markSpacedWord(group, 84, 51)
                markSpacedWord(group, 87, 60); markSpacedWord(group, 91, 5); markSpacedWord(group, 94, 14); markSpacedWord(group, 97, 23)
                markSpacedWord(group, 100, 32); markSpacedWord(group, 103, 41); markSpacedWord(group, 106, 50); markSpacedWord(group, 109, 59)
                markSpacedWord(group, 113, 4); markSpacedWord(group, 116, 13); markSpacedWord(group, 119, 22); markSpacedWord(group, 122, 31)
                markSpacedWord(group, 125, 40); markSpacedWord(group, 128, 49); markSpacedWord(group, 131, 58); markSpacedWord(group, 135, 3)
                markSpacedWord(group, 138, 12); markSpacedWord(group, 141, 21); markSpacedWord(group, 144, 30); markSpacedWord(group, 147, 39)
                markSpacedWord(group, 150, 48); markSpacedWord(group, 153, 57); markSpacedWord(group, 157, 2); markSpacedWord(group, 160, 11)
                markSpacedWord(group, 163, 20); markSpacedWord(group, 166, 29); markSpacedWord(group, 169, 38); markSpacedWord(group, 172, 47)
                markSpacedWord(group, 175, 56); markSpacedWord(group, 179, 1); markSpacedWord(group, 182, 10); markSpacedWord(group, 185, 19)
                markSpacedWord(group, 188, 28); markSpacedWord(group, 191, 37); markSpacedWord(group, 194, 46); markSpacedWord(group, 197, 55)
                offset &+= sweep.stride
            }
        case 203:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 11); markSpacedWord(group, 6, 22); markSpacedWord(group, 9, 33)
                markSpacedWord(group, 12, 44); markSpacedWord(group, 15, 55); markSpacedWord(group, 19, 2); markSpacedWord(group, 22, 13)
                markSpacedWord(group, 25, 24); markSpacedWord(group, 28, 35); markSpacedWord(group, 31, 46); markSpacedWord(group, 34, 57)
                markSpacedWord(group, 38, 4); markSpacedWord(group, 41, 15); markSpacedWord(group, 44, 26); markSpacedWord(group, 47, 37)
                markSpacedWord(group, 50, 48); markSpacedWord(group, 53, 59); markSpacedWord(group, 57, 6); markSpacedWord(group, 60, 17)
                markSpacedWord(group, 63, 28); markSpacedWord(group, 66, 39); markSpacedWord(group, 69, 50); markSpacedWord(group, 72, 61)
                markSpacedWord(group, 76, 8); markSpacedWord(group, 79, 19); markSpacedWord(group, 82, 30); markSpacedWord(group, 85, 41)
                markSpacedWord(group, 88, 52); markSpacedWord(group, 91, 63); markSpacedWord(group, 95, 10); markSpacedWord(group, 98, 21)
                markSpacedWord(group, 101, 32); markSpacedWord(group, 104, 43); markSpacedWord(group, 107, 54); markSpacedWord(group, 111, 1)
                markSpacedWord(group, 114, 12); markSpacedWord(group, 117, 23); markSpacedWord(group, 120, 34); markSpacedWord(group, 123, 45)
                markSpacedWord(group, 126, 56); markSpacedWord(group, 130, 3); markSpacedWord(group, 133, 14); markSpacedWord(group, 136, 25)
                markSpacedWord(group, 139, 36); markSpacedWord(group, 142, 47); markSpacedWord(group, 145, 58); markSpacedWord(group, 149, 5)
                markSpacedWord(group, 152, 16); markSpacedWord(group, 155, 27); markSpacedWord(group, 158, 38); markSpacedWord(group, 161, 49)
                markSpacedWord(group, 164, 60); markSpacedWord(group, 168, 7); markSpacedWord(group, 171, 18); markSpacedWord(group, 174, 29)
                markSpacedWord(group, 177, 40); markSpacedWord(group, 180, 51); markSpacedWord(group, 183, 62); markSpacedWord(group, 187, 9)
                markSpacedWord(group, 190, 20); markSpacedWord(group, 193, 31); markSpacedWord(group, 196, 42); markSpacedWord(group, 199, 53)
                offset &+= sweep.stride
            }
        case 205:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 13); markSpacedWord(group, 6, 26); markSpacedWord(group, 9, 39)
                markSpacedWord(group, 12, 52); markSpacedWord(group, 16, 1); markSpacedWord(group, 19, 14); markSpacedWord(group, 22, 27)
                markSpacedWord(group, 25, 40); markSpacedWord(group, 28, 53); markSpacedWord(group, 32, 2); markSpacedWord(group, 35, 15)
                markSpacedWord(group, 38, 28); markSpacedWord(group, 41, 41); markSpacedWord(group, 44, 54); markSpacedWord(group, 48, 3)
                markSpacedWord(group, 51, 16); markSpacedWord(group, 54, 29); markSpacedWord(group, 57, 42); markSpacedWord(group, 60, 55)
                markSpacedWord(group, 64, 4); markSpacedWord(group, 67, 17); markSpacedWord(group, 70, 30); markSpacedWord(group, 73, 43)
                markSpacedWord(group, 76, 56); markSpacedWord(group, 80, 5); markSpacedWord(group, 83, 18); markSpacedWord(group, 86, 31)
                markSpacedWord(group, 89, 44); markSpacedWord(group, 92, 57); markSpacedWord(group, 96, 6); markSpacedWord(group, 99, 19)
                markSpacedWord(group, 102, 32); markSpacedWord(group, 105, 45); markSpacedWord(group, 108, 58); markSpacedWord(group, 112, 7)
                markSpacedWord(group, 115, 20); markSpacedWord(group, 118, 33); markSpacedWord(group, 121, 46); markSpacedWord(group, 124, 59)
                markSpacedWord(group, 128, 8); markSpacedWord(group, 131, 21); markSpacedWord(group, 134, 34); markSpacedWord(group, 137, 47)
                markSpacedWord(group, 140, 60); markSpacedWord(group, 144, 9); markSpacedWord(group, 147, 22); markSpacedWord(group, 150, 35)
                markSpacedWord(group, 153, 48); markSpacedWord(group, 156, 61); markSpacedWord(group, 160, 10); markSpacedWord(group, 163, 23)
                markSpacedWord(group, 166, 36); markSpacedWord(group, 169, 49); markSpacedWord(group, 172, 62); markSpacedWord(group, 176, 11)
                markSpacedWord(group, 179, 24); markSpacedWord(group, 182, 37); markSpacedWord(group, 185, 50); markSpacedWord(group, 188, 63)
                markSpacedWord(group, 192, 12); markSpacedWord(group, 195, 25); markSpacedWord(group, 198, 38); markSpacedWord(group, 201, 51)
                offset &+= sweep.stride
            }
        case 207:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 15); markSpacedWord(group, 6, 30); markSpacedWord(group, 9, 45)
                markSpacedWord(group, 12, 60); markSpacedWord(group, 16, 11); markSpacedWord(group, 19, 26); markSpacedWord(group, 22, 41)
                markSpacedWord(group, 25, 56); markSpacedWord(group, 29, 7); markSpacedWord(group, 32, 22); markSpacedWord(group, 35, 37)
                markSpacedWord(group, 38, 52); markSpacedWord(group, 42, 3); markSpacedWord(group, 45, 18); markSpacedWord(group, 48, 33)
                markSpacedWord(group, 51, 48); markSpacedWord(group, 54, 63); markSpacedWord(group, 58, 14); markSpacedWord(group, 61, 29)
                markSpacedWord(group, 64, 44); markSpacedWord(group, 67, 59); markSpacedWord(group, 71, 10); markSpacedWord(group, 74, 25)
                markSpacedWord(group, 77, 40); markSpacedWord(group, 80, 55); markSpacedWord(group, 84, 6); markSpacedWord(group, 87, 21)
                markSpacedWord(group, 90, 36); markSpacedWord(group, 93, 51); markSpacedWord(group, 97, 2); markSpacedWord(group, 100, 17)
                markSpacedWord(group, 103, 32); markSpacedWord(group, 106, 47); markSpacedWord(group, 109, 62); markSpacedWord(group, 113, 13)
                markSpacedWord(group, 116, 28); markSpacedWord(group, 119, 43); markSpacedWord(group, 122, 58); markSpacedWord(group, 126, 9)
                markSpacedWord(group, 129, 24); markSpacedWord(group, 132, 39); markSpacedWord(group, 135, 54); markSpacedWord(group, 139, 5)
                markSpacedWord(group, 142, 20); markSpacedWord(group, 145, 35); markSpacedWord(group, 148, 50); markSpacedWord(group, 152, 1)
                markSpacedWord(group, 155, 16); markSpacedWord(group, 158, 31); markSpacedWord(group, 161, 46); markSpacedWord(group, 164, 61)
                markSpacedWord(group, 168, 12); markSpacedWord(group, 171, 27); markSpacedWord(group, 174, 42); markSpacedWord(group, 177, 57)
                markSpacedWord(group, 181, 8); markSpacedWord(group, 184, 23); markSpacedWord(group, 187, 38); markSpacedWord(group, 190, 53)
                markSpacedWord(group, 194, 4); markSpacedWord(group, 197, 19); markSpacedWord(group, 200, 34); markSpacedWord(group, 203, 49)
                offset &+= sweep.stride
            }
        case 209:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 17); markSpacedWord(group, 6, 34); markSpacedWord(group, 9, 51)
                markSpacedWord(group, 13, 4); markSpacedWord(group, 16, 21); markSpacedWord(group, 19, 38); markSpacedWord(group, 22, 55)
                markSpacedWord(group, 26, 8); markSpacedWord(group, 29, 25); markSpacedWord(group, 32, 42); markSpacedWord(group, 35, 59)
                markSpacedWord(group, 39, 12); markSpacedWord(group, 42, 29); markSpacedWord(group, 45, 46); markSpacedWord(group, 48, 63)
                markSpacedWord(group, 52, 16); markSpacedWord(group, 55, 33); markSpacedWord(group, 58, 50); markSpacedWord(group, 62, 3)
                markSpacedWord(group, 65, 20); markSpacedWord(group, 68, 37); markSpacedWord(group, 71, 54); markSpacedWord(group, 75, 7)
                markSpacedWord(group, 78, 24); markSpacedWord(group, 81, 41); markSpacedWord(group, 84, 58); markSpacedWord(group, 88, 11)
                markSpacedWord(group, 91, 28); markSpacedWord(group, 94, 45); markSpacedWord(group, 97, 62); markSpacedWord(group, 101, 15)
                markSpacedWord(group, 104, 32); markSpacedWord(group, 107, 49); markSpacedWord(group, 111, 2); markSpacedWord(group, 114, 19)
                markSpacedWord(group, 117, 36); markSpacedWord(group, 120, 53); markSpacedWord(group, 124, 6); markSpacedWord(group, 127, 23)
                markSpacedWord(group, 130, 40); markSpacedWord(group, 133, 57); markSpacedWord(group, 137, 10); markSpacedWord(group, 140, 27)
                markSpacedWord(group, 143, 44); markSpacedWord(group, 146, 61); markSpacedWord(group, 150, 14); markSpacedWord(group, 153, 31)
                markSpacedWord(group, 156, 48); markSpacedWord(group, 160, 1); markSpacedWord(group, 163, 18); markSpacedWord(group, 166, 35)
                markSpacedWord(group, 169, 52); markSpacedWord(group, 173, 5); markSpacedWord(group, 176, 22); markSpacedWord(group, 179, 39)
                markSpacedWord(group, 182, 56); markSpacedWord(group, 186, 9); markSpacedWord(group, 189, 26); markSpacedWord(group, 192, 43)
                markSpacedWord(group, 195, 60); markSpacedWord(group, 199, 13); markSpacedWord(group, 202, 30); markSpacedWord(group, 205, 47)
                offset &+= sweep.stride
            }
        case 211:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 19); markSpacedWord(group, 6, 38); markSpacedWord(group, 9, 57)
                markSpacedWord(group, 13, 12); markSpacedWord(group, 16, 31); markSpacedWord(group, 19, 50); markSpacedWord(group, 23, 5)
                markSpacedWord(group, 26, 24); markSpacedWord(group, 29, 43); markSpacedWord(group, 32, 62); markSpacedWord(group, 36, 17)
                markSpacedWord(group, 39, 36); markSpacedWord(group, 42, 55); markSpacedWord(group, 46, 10); markSpacedWord(group, 49, 29)
                markSpacedWord(group, 52, 48); markSpacedWord(group, 56, 3); markSpacedWord(group, 59, 22); markSpacedWord(group, 62, 41)
                markSpacedWord(group, 65, 60); markSpacedWord(group, 69, 15); markSpacedWord(group, 72, 34); markSpacedWord(group, 75, 53)
                markSpacedWord(group, 79, 8); markSpacedWord(group, 82, 27); markSpacedWord(group, 85, 46); markSpacedWord(group, 89, 1)
                markSpacedWord(group, 92, 20); markSpacedWord(group, 95, 39); markSpacedWord(group, 98, 58); markSpacedWord(group, 102, 13)
                markSpacedWord(group, 105, 32); markSpacedWord(group, 108, 51); markSpacedWord(group, 112, 6); markSpacedWord(group, 115, 25)
                markSpacedWord(group, 118, 44); markSpacedWord(group, 121, 63); markSpacedWord(group, 125, 18); markSpacedWord(group, 128, 37)
                markSpacedWord(group, 131, 56); markSpacedWord(group, 135, 11); markSpacedWord(group, 138, 30); markSpacedWord(group, 141, 49)
                markSpacedWord(group, 145, 4); markSpacedWord(group, 148, 23); markSpacedWord(group, 151, 42); markSpacedWord(group, 154, 61)
                markSpacedWord(group, 158, 16); markSpacedWord(group, 161, 35); markSpacedWord(group, 164, 54); markSpacedWord(group, 168, 9)
                markSpacedWord(group, 171, 28); markSpacedWord(group, 174, 47); markSpacedWord(group, 178, 2); markSpacedWord(group, 181, 21)
                markSpacedWord(group, 184, 40); markSpacedWord(group, 187, 59); markSpacedWord(group, 191, 14); markSpacedWord(group, 194, 33)
                markSpacedWord(group, 197, 52); markSpacedWord(group, 201, 7); markSpacedWord(group, 204, 26); markSpacedWord(group, 207, 45)
                offset &+= sweep.stride
            }
        case 213:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 21); markSpacedWord(group, 6, 42); markSpacedWord(group, 9, 63)
                markSpacedWord(group, 13, 20); markSpacedWord(group, 16, 41); markSpacedWord(group, 19, 62); markSpacedWord(group, 23, 19)
                markSpacedWord(group, 26, 40); markSpacedWord(group, 29, 61); markSpacedWord(group, 33, 18); markSpacedWord(group, 36, 39)
                markSpacedWord(group, 39, 60); markSpacedWord(group, 43, 17); markSpacedWord(group, 46, 38); markSpacedWord(group, 49, 59)
                markSpacedWord(group, 53, 16); markSpacedWord(group, 56, 37); markSpacedWord(group, 59, 58); markSpacedWord(group, 63, 15)
                markSpacedWord(group, 66, 36); markSpacedWord(group, 69, 57); markSpacedWord(group, 73, 14); markSpacedWord(group, 76, 35)
                markSpacedWord(group, 79, 56); markSpacedWord(group, 83, 13); markSpacedWord(group, 86, 34); markSpacedWord(group, 89, 55)
                markSpacedWord(group, 93, 12); markSpacedWord(group, 96, 33); markSpacedWord(group, 99, 54); markSpacedWord(group, 103, 11)
                markSpacedWord(group, 106, 32); markSpacedWord(group, 109, 53); markSpacedWord(group, 113, 10); markSpacedWord(group, 116, 31)
                markSpacedWord(group, 119, 52); markSpacedWord(group, 123, 9); markSpacedWord(group, 126, 30); markSpacedWord(group, 129, 51)
                markSpacedWord(group, 133, 8); markSpacedWord(group, 136, 29); markSpacedWord(group, 139, 50); markSpacedWord(group, 143, 7)
                markSpacedWord(group, 146, 28); markSpacedWord(group, 149, 49); markSpacedWord(group, 153, 6); markSpacedWord(group, 156, 27)
                markSpacedWord(group, 159, 48); markSpacedWord(group, 163, 5); markSpacedWord(group, 166, 26); markSpacedWord(group, 169, 47)
                markSpacedWord(group, 173, 4); markSpacedWord(group, 176, 25); markSpacedWord(group, 179, 46); markSpacedWord(group, 183, 3)
                markSpacedWord(group, 186, 24); markSpacedWord(group, 189, 45); markSpacedWord(group, 193, 2); markSpacedWord(group, 196, 23)
                markSpacedWord(group, 199, 44); markSpacedWord(group, 203, 1); markSpacedWord(group, 206, 22); markSpacedWord(group, 209, 43)
                offset &+= sweep.stride
            }
        case 215:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 23); markSpacedWord(group, 6, 46); markSpacedWord(group, 10, 5)
                markSpacedWord(group, 13, 28); markSpacedWord(group, 16, 51); markSpacedWord(group, 20, 10); markSpacedWord(group, 23, 33)
                markSpacedWord(group, 26, 56); markSpacedWord(group, 30, 15); markSpacedWord(group, 33, 38); markSpacedWord(group, 36, 61)
                markSpacedWord(group, 40, 20); markSpacedWord(group, 43, 43); markSpacedWord(group, 47, 2); markSpacedWord(group, 50, 25)
                markSpacedWord(group, 53, 48); markSpacedWord(group, 57, 7); markSpacedWord(group, 60, 30); markSpacedWord(group, 63, 53)
                markSpacedWord(group, 67, 12); markSpacedWord(group, 70, 35); markSpacedWord(group, 73, 58); markSpacedWord(group, 77, 17)
                markSpacedWord(group, 80, 40); markSpacedWord(group, 83, 63); markSpacedWord(group, 87, 22); markSpacedWord(group, 90, 45)
                markSpacedWord(group, 94, 4); markSpacedWord(group, 97, 27); markSpacedWord(group, 100, 50); markSpacedWord(group, 104, 9)
                markSpacedWord(group, 107, 32); markSpacedWord(group, 110, 55); markSpacedWord(group, 114, 14); markSpacedWord(group, 117, 37)
                markSpacedWord(group, 120, 60); markSpacedWord(group, 124, 19); markSpacedWord(group, 127, 42); markSpacedWord(group, 131, 1)
                markSpacedWord(group, 134, 24); markSpacedWord(group, 137, 47); markSpacedWord(group, 141, 6); markSpacedWord(group, 144, 29)
                markSpacedWord(group, 147, 52); markSpacedWord(group, 151, 11); markSpacedWord(group, 154, 34); markSpacedWord(group, 157, 57)
                markSpacedWord(group, 161, 16); markSpacedWord(group, 164, 39); markSpacedWord(group, 167, 62); markSpacedWord(group, 171, 21)
                markSpacedWord(group, 174, 44); markSpacedWord(group, 178, 3); markSpacedWord(group, 181, 26); markSpacedWord(group, 184, 49)
                markSpacedWord(group, 188, 8); markSpacedWord(group, 191, 31); markSpacedWord(group, 194, 54); markSpacedWord(group, 198, 13)
                markSpacedWord(group, 201, 36); markSpacedWord(group, 204, 59); markSpacedWord(group, 208, 18); markSpacedWord(group, 211, 41)
                offset &+= sweep.stride
            }
        case 217:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 25); markSpacedWord(group, 6, 50); markSpacedWord(group, 10, 11)
                markSpacedWord(group, 13, 36); markSpacedWord(group, 16, 61); markSpacedWord(group, 20, 22); markSpacedWord(group, 23, 47)
                markSpacedWord(group, 27, 8); markSpacedWord(group, 30, 33); markSpacedWord(group, 33, 58); markSpacedWord(group, 37, 19)
                markSpacedWord(group, 40, 44); markSpacedWord(group, 44, 5); markSpacedWord(group, 47, 30); markSpacedWord(group, 50, 55)
                markSpacedWord(group, 54, 16); markSpacedWord(group, 57, 41); markSpacedWord(group, 61, 2); markSpacedWord(group, 64, 27)
                markSpacedWord(group, 67, 52); markSpacedWord(group, 71, 13); markSpacedWord(group, 74, 38); markSpacedWord(group, 77, 63)
                markSpacedWord(group, 81, 24); markSpacedWord(group, 84, 49); markSpacedWord(group, 88, 10); markSpacedWord(group, 91, 35)
                markSpacedWord(group, 94, 60); markSpacedWord(group, 98, 21); markSpacedWord(group, 101, 46); markSpacedWord(group, 105, 7)
                markSpacedWord(group, 108, 32); markSpacedWord(group, 111, 57); markSpacedWord(group, 115, 18); markSpacedWord(group, 118, 43)
                markSpacedWord(group, 122, 4); markSpacedWord(group, 125, 29); markSpacedWord(group, 128, 54); markSpacedWord(group, 132, 15)
                markSpacedWord(group, 135, 40); markSpacedWord(group, 139, 1); markSpacedWord(group, 142, 26); markSpacedWord(group, 145, 51)
                markSpacedWord(group, 149, 12); markSpacedWord(group, 152, 37); markSpacedWord(group, 155, 62); markSpacedWord(group, 159, 23)
                markSpacedWord(group, 162, 48); markSpacedWord(group, 166, 9); markSpacedWord(group, 169, 34); markSpacedWord(group, 172, 59)
                markSpacedWord(group, 176, 20); markSpacedWord(group, 179, 45); markSpacedWord(group, 183, 6); markSpacedWord(group, 186, 31)
                markSpacedWord(group, 189, 56); markSpacedWord(group, 193, 17); markSpacedWord(group, 196, 42); markSpacedWord(group, 200, 3)
                markSpacedWord(group, 203, 28); markSpacedWord(group, 206, 53); markSpacedWord(group, 210, 14); markSpacedWord(group, 213, 39)
                offset &+= sweep.stride
            }
        case 219:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 27); markSpacedWord(group, 6, 54); markSpacedWord(group, 10, 17)
                markSpacedWord(group, 13, 44); markSpacedWord(group, 17, 7); markSpacedWord(group, 20, 34); markSpacedWord(group, 23, 61)
                markSpacedWord(group, 27, 24); markSpacedWord(group, 30, 51); markSpacedWord(group, 34, 14); markSpacedWord(group, 37, 41)
                markSpacedWord(group, 41, 4); markSpacedWord(group, 44, 31); markSpacedWord(group, 47, 58); markSpacedWord(group, 51, 21)
                markSpacedWord(group, 54, 48); markSpacedWord(group, 58, 11); markSpacedWord(group, 61, 38); markSpacedWord(group, 65, 1)
                markSpacedWord(group, 68, 28); markSpacedWord(group, 71, 55); markSpacedWord(group, 75, 18); markSpacedWord(group, 78, 45)
                markSpacedWord(group, 82, 8); markSpacedWord(group, 85, 35); markSpacedWord(group, 88, 62); markSpacedWord(group, 92, 25)
                markSpacedWord(group, 95, 52); markSpacedWord(group, 99, 15); markSpacedWord(group, 102, 42); markSpacedWord(group, 106, 5)
                markSpacedWord(group, 109, 32); markSpacedWord(group, 112, 59); markSpacedWord(group, 116, 22); markSpacedWord(group, 119, 49)
                markSpacedWord(group, 123, 12); markSpacedWord(group, 126, 39); markSpacedWord(group, 130, 2); markSpacedWord(group, 133, 29)
                markSpacedWord(group, 136, 56); markSpacedWord(group, 140, 19); markSpacedWord(group, 143, 46); markSpacedWord(group, 147, 9)
                markSpacedWord(group, 150, 36); markSpacedWord(group, 153, 63); markSpacedWord(group, 157, 26); markSpacedWord(group, 160, 53)
                markSpacedWord(group, 164, 16); markSpacedWord(group, 167, 43); markSpacedWord(group, 171, 6); markSpacedWord(group, 174, 33)
                markSpacedWord(group, 177, 60); markSpacedWord(group, 181, 23); markSpacedWord(group, 184, 50); markSpacedWord(group, 188, 13)
                markSpacedWord(group, 191, 40); markSpacedWord(group, 195, 3); markSpacedWord(group, 198, 30); markSpacedWord(group, 201, 57)
                markSpacedWord(group, 205, 20); markSpacedWord(group, 208, 47); markSpacedWord(group, 212, 10); markSpacedWord(group, 215, 37)
                offset &+= sweep.stride
            }
        case 221:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 29); markSpacedWord(group, 6, 58); markSpacedWord(group, 10, 23)
                markSpacedWord(group, 13, 52); markSpacedWord(group, 17, 17); markSpacedWord(group, 20, 46); markSpacedWord(group, 24, 11)
                markSpacedWord(group, 27, 40); markSpacedWord(group, 31, 5); markSpacedWord(group, 34, 34); markSpacedWord(group, 37, 63)
                markSpacedWord(group, 41, 28); markSpacedWord(group, 44, 57); markSpacedWord(group, 48, 22); markSpacedWord(group, 51, 51)
                markSpacedWord(group, 55, 16); markSpacedWord(group, 58, 45); markSpacedWord(group, 62, 10); markSpacedWord(group, 65, 39)
                markSpacedWord(group, 69, 4); markSpacedWord(group, 72, 33); markSpacedWord(group, 75, 62); markSpacedWord(group, 79, 27)
                markSpacedWord(group, 82, 56); markSpacedWord(group, 86, 21); markSpacedWord(group, 89, 50); markSpacedWord(group, 93, 15)
                markSpacedWord(group, 96, 44); markSpacedWord(group, 100, 9); markSpacedWord(group, 103, 38); markSpacedWord(group, 107, 3)
                markSpacedWord(group, 110, 32); markSpacedWord(group, 113, 61); markSpacedWord(group, 117, 26); markSpacedWord(group, 120, 55)
                markSpacedWord(group, 124, 20); markSpacedWord(group, 127, 49); markSpacedWord(group, 131, 14); markSpacedWord(group, 134, 43)
                markSpacedWord(group, 138, 8); markSpacedWord(group, 141, 37); markSpacedWord(group, 145, 2); markSpacedWord(group, 148, 31)
                markSpacedWord(group, 151, 60); markSpacedWord(group, 155, 25); markSpacedWord(group, 158, 54); markSpacedWord(group, 162, 19)
                markSpacedWord(group, 165, 48); markSpacedWord(group, 169, 13); markSpacedWord(group, 172, 42); markSpacedWord(group, 176, 7)
                markSpacedWord(group, 179, 36); markSpacedWord(group, 183, 1); markSpacedWord(group, 186, 30); markSpacedWord(group, 189, 59)
                markSpacedWord(group, 193, 24); markSpacedWord(group, 196, 53); markSpacedWord(group, 200, 18); markSpacedWord(group, 203, 47)
                markSpacedWord(group, 207, 12); markSpacedWord(group, 210, 41); markSpacedWord(group, 214, 6); markSpacedWord(group, 217, 35)
                offset &+= sweep.stride
            }
        case 223:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 31); markSpacedWord(group, 6, 62); markSpacedWord(group, 10, 29)
                markSpacedWord(group, 13, 60); markSpacedWord(group, 17, 27); markSpacedWord(group, 20, 58); markSpacedWord(group, 24, 25)
                markSpacedWord(group, 27, 56); markSpacedWord(group, 31, 23); markSpacedWord(group, 34, 54); markSpacedWord(group, 38, 21)
                markSpacedWord(group, 41, 52); markSpacedWord(group, 45, 19); markSpacedWord(group, 48, 50); markSpacedWord(group, 52, 17)
                markSpacedWord(group, 55, 48); markSpacedWord(group, 59, 15); markSpacedWord(group, 62, 46); markSpacedWord(group, 66, 13)
                markSpacedWord(group, 69, 44); markSpacedWord(group, 73, 11); markSpacedWord(group, 76, 42); markSpacedWord(group, 80, 9)
                markSpacedWord(group, 83, 40); markSpacedWord(group, 87, 7); markSpacedWord(group, 90, 38); markSpacedWord(group, 94, 5)
                markSpacedWord(group, 97, 36); markSpacedWord(group, 101, 3); markSpacedWord(group, 104, 34); markSpacedWord(group, 108, 1)
                markSpacedWord(group, 111, 32); markSpacedWord(group, 114, 63); markSpacedWord(group, 118, 30); markSpacedWord(group, 121, 61)
                markSpacedWord(group, 125, 28); markSpacedWord(group, 128, 59); markSpacedWord(group, 132, 26); markSpacedWord(group, 135, 57)
                markSpacedWord(group, 139, 24); markSpacedWord(group, 142, 55); markSpacedWord(group, 146, 22); markSpacedWord(group, 149, 53)
                markSpacedWord(group, 153, 20); markSpacedWord(group, 156, 51); markSpacedWord(group, 160, 18); markSpacedWord(group, 163, 49)
                markSpacedWord(group, 167, 16); markSpacedWord(group, 170, 47); markSpacedWord(group, 174, 14); markSpacedWord(group, 177, 45)
                markSpacedWord(group, 181, 12); markSpacedWord(group, 184, 43); markSpacedWord(group, 188, 10); markSpacedWord(group, 191, 41)
                markSpacedWord(group, 195, 8); markSpacedWord(group, 198, 39); markSpacedWord(group, 202, 6); markSpacedWord(group, 205, 37)
                markSpacedWord(group, 209, 4); markSpacedWord(group, 212, 35); markSpacedWord(group, 216, 2); markSpacedWord(group, 219, 33)
                offset &+= sweep.stride
            }
        case 225:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 33); markSpacedWord(group, 7, 2); markSpacedWord(group, 10, 35)
                markSpacedWord(group, 14, 4); markSpacedWord(group, 17, 37); markSpacedWord(group, 21, 6); markSpacedWord(group, 24, 39)
                markSpacedWord(group, 28, 8); markSpacedWord(group, 31, 41); markSpacedWord(group, 35, 10); markSpacedWord(group, 38, 43)
                markSpacedWord(group, 42, 12); markSpacedWord(group, 45, 45); markSpacedWord(group, 49, 14); markSpacedWord(group, 52, 47)
                markSpacedWord(group, 56, 16); markSpacedWord(group, 59, 49); markSpacedWord(group, 63, 18); markSpacedWord(group, 66, 51)
                markSpacedWord(group, 70, 20); markSpacedWord(group, 73, 53); markSpacedWord(group, 77, 22); markSpacedWord(group, 80, 55)
                markSpacedWord(group, 84, 24); markSpacedWord(group, 87, 57); markSpacedWord(group, 91, 26); markSpacedWord(group, 94, 59)
                markSpacedWord(group, 98, 28); markSpacedWord(group, 101, 61); markSpacedWord(group, 105, 30); markSpacedWord(group, 108, 63)
                markSpacedWord(group, 112, 32); markSpacedWord(group, 116, 1); markSpacedWord(group, 119, 34); markSpacedWord(group, 123, 3)
                markSpacedWord(group, 126, 36); markSpacedWord(group, 130, 5); markSpacedWord(group, 133, 38); markSpacedWord(group, 137, 7)
                markSpacedWord(group, 140, 40); markSpacedWord(group, 144, 9); markSpacedWord(group, 147, 42); markSpacedWord(group, 151, 11)
                markSpacedWord(group, 154, 44); markSpacedWord(group, 158, 13); markSpacedWord(group, 161, 46); markSpacedWord(group, 165, 15)
                markSpacedWord(group, 168, 48); markSpacedWord(group, 172, 17); markSpacedWord(group, 175, 50); markSpacedWord(group, 179, 19)
                markSpacedWord(group, 182, 52); markSpacedWord(group, 186, 21); markSpacedWord(group, 189, 54); markSpacedWord(group, 193, 23)
                markSpacedWord(group, 196, 56); markSpacedWord(group, 200, 25); markSpacedWord(group, 203, 58); markSpacedWord(group, 207, 27)
                markSpacedWord(group, 210, 60); markSpacedWord(group, 214, 29); markSpacedWord(group, 217, 62); markSpacedWord(group, 221, 31)
                offset &+= sweep.stride
            }
        case 227:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 35); markSpacedWord(group, 7, 6); markSpacedWord(group, 10, 41)
                markSpacedWord(group, 14, 12); markSpacedWord(group, 17, 47); markSpacedWord(group, 21, 18); markSpacedWord(group, 24, 53)
                markSpacedWord(group, 28, 24); markSpacedWord(group, 31, 59); markSpacedWord(group, 35, 30); markSpacedWord(group, 39, 1)
                markSpacedWord(group, 42, 36); markSpacedWord(group, 46, 7); markSpacedWord(group, 49, 42); markSpacedWord(group, 53, 13)
                markSpacedWord(group, 56, 48); markSpacedWord(group, 60, 19); markSpacedWord(group, 63, 54); markSpacedWord(group, 67, 25)
                markSpacedWord(group, 70, 60); markSpacedWord(group, 74, 31); markSpacedWord(group, 78, 2); markSpacedWord(group, 81, 37)
                markSpacedWord(group, 85, 8); markSpacedWord(group, 88, 43); markSpacedWord(group, 92, 14); markSpacedWord(group, 95, 49)
                markSpacedWord(group, 99, 20); markSpacedWord(group, 102, 55); markSpacedWord(group, 106, 26); markSpacedWord(group, 109, 61)
                markSpacedWord(group, 113, 32); markSpacedWord(group, 117, 3); markSpacedWord(group, 120, 38); markSpacedWord(group, 124, 9)
                markSpacedWord(group, 127, 44); markSpacedWord(group, 131, 15); markSpacedWord(group, 134, 50); markSpacedWord(group, 138, 21)
                markSpacedWord(group, 141, 56); markSpacedWord(group, 145, 27); markSpacedWord(group, 148, 62); markSpacedWord(group, 152, 33)
                markSpacedWord(group, 156, 4); markSpacedWord(group, 159, 39); markSpacedWord(group, 163, 10); markSpacedWord(group, 166, 45)
                markSpacedWord(group, 170, 16); markSpacedWord(group, 173, 51); markSpacedWord(group, 177, 22); markSpacedWord(group, 180, 57)
                markSpacedWord(group, 184, 28); markSpacedWord(group, 187, 63); markSpacedWord(group, 191, 34); markSpacedWord(group, 195, 5)
                markSpacedWord(group, 198, 40); markSpacedWord(group, 202, 11); markSpacedWord(group, 205, 46); markSpacedWord(group, 209, 17)
                markSpacedWord(group, 212, 52); markSpacedWord(group, 216, 23); markSpacedWord(group, 219, 58); markSpacedWord(group, 223, 29)
                offset &+= sweep.stride
            }
        case 229:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 37); markSpacedWord(group, 7, 10); markSpacedWord(group, 10, 47)
                markSpacedWord(group, 14, 20); markSpacedWord(group, 17, 57); markSpacedWord(group, 21, 30); markSpacedWord(group, 25, 3)
                markSpacedWord(group, 28, 40); markSpacedWord(group, 32, 13); markSpacedWord(group, 35, 50); markSpacedWord(group, 39, 23)
                markSpacedWord(group, 42, 60); markSpacedWord(group, 46, 33); markSpacedWord(group, 50, 6); markSpacedWord(group, 53, 43)
                markSpacedWord(group, 57, 16); markSpacedWord(group, 60, 53); markSpacedWord(group, 64, 26); markSpacedWord(group, 67, 63)
                markSpacedWord(group, 71, 36); markSpacedWord(group, 75, 9); markSpacedWord(group, 78, 46); markSpacedWord(group, 82, 19)
                markSpacedWord(group, 85, 56); markSpacedWord(group, 89, 29); markSpacedWord(group, 93, 2); markSpacedWord(group, 96, 39)
                markSpacedWord(group, 100, 12); markSpacedWord(group, 103, 49); markSpacedWord(group, 107, 22); markSpacedWord(group, 110, 59)
                markSpacedWord(group, 114, 32); markSpacedWord(group, 118, 5); markSpacedWord(group, 121, 42); markSpacedWord(group, 125, 15)
                markSpacedWord(group, 128, 52); markSpacedWord(group, 132, 25); markSpacedWord(group, 135, 62); markSpacedWord(group, 139, 35)
                markSpacedWord(group, 143, 8); markSpacedWord(group, 146, 45); markSpacedWord(group, 150, 18); markSpacedWord(group, 153, 55)
                markSpacedWord(group, 157, 28); markSpacedWord(group, 161, 1); markSpacedWord(group, 164, 38); markSpacedWord(group, 168, 11)
                markSpacedWord(group, 171, 48); markSpacedWord(group, 175, 21); markSpacedWord(group, 178, 58); markSpacedWord(group, 182, 31)
                markSpacedWord(group, 186, 4); markSpacedWord(group, 189, 41); markSpacedWord(group, 193, 14); markSpacedWord(group, 196, 51)
                markSpacedWord(group, 200, 24); markSpacedWord(group, 203, 61); markSpacedWord(group, 207, 34); markSpacedWord(group, 211, 7)
                markSpacedWord(group, 214, 44); markSpacedWord(group, 218, 17); markSpacedWord(group, 221, 54); markSpacedWord(group, 225, 27)
                offset &+= sweep.stride
            }
        case 231:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 39); markSpacedWord(group, 7, 14); markSpacedWord(group, 10, 53)
                markSpacedWord(group, 14, 28); markSpacedWord(group, 18, 3); markSpacedWord(group, 21, 42); markSpacedWord(group, 25, 17)
                markSpacedWord(group, 28, 56); markSpacedWord(group, 32, 31); markSpacedWord(group, 36, 6); markSpacedWord(group, 39, 45)
                markSpacedWord(group, 43, 20); markSpacedWord(group, 46, 59); markSpacedWord(group, 50, 34); markSpacedWord(group, 54, 9)
                markSpacedWord(group, 57, 48); markSpacedWord(group, 61, 23); markSpacedWord(group, 64, 62); markSpacedWord(group, 68, 37)
                markSpacedWord(group, 72, 12); markSpacedWord(group, 75, 51); markSpacedWord(group, 79, 26); markSpacedWord(group, 83, 1)
                markSpacedWord(group, 86, 40); markSpacedWord(group, 90, 15); markSpacedWord(group, 93, 54); markSpacedWord(group, 97, 29)
                markSpacedWord(group, 101, 4); markSpacedWord(group, 104, 43); markSpacedWord(group, 108, 18); markSpacedWord(group, 111, 57)
                markSpacedWord(group, 115, 32); markSpacedWord(group, 119, 7); markSpacedWord(group, 122, 46); markSpacedWord(group, 126, 21)
                markSpacedWord(group, 129, 60); markSpacedWord(group, 133, 35); markSpacedWord(group, 137, 10); markSpacedWord(group, 140, 49)
                markSpacedWord(group, 144, 24); markSpacedWord(group, 147, 63); markSpacedWord(group, 151, 38); markSpacedWord(group, 155, 13)
                markSpacedWord(group, 158, 52); markSpacedWord(group, 162, 27); markSpacedWord(group, 166, 2); markSpacedWord(group, 169, 41)
                markSpacedWord(group, 173, 16); markSpacedWord(group, 176, 55); markSpacedWord(group, 180, 30); markSpacedWord(group, 184, 5)
                markSpacedWord(group, 187, 44); markSpacedWord(group, 191, 19); markSpacedWord(group, 194, 58); markSpacedWord(group, 198, 33)
                markSpacedWord(group, 202, 8); markSpacedWord(group, 205, 47); markSpacedWord(group, 209, 22); markSpacedWord(group, 212, 61)
                markSpacedWord(group, 216, 36); markSpacedWord(group, 220, 11); markSpacedWord(group, 223, 50); markSpacedWord(group, 227, 25)
                offset &+= sweep.stride
            }
        case 233:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 41); markSpacedWord(group, 7, 18); markSpacedWord(group, 10, 59)
                markSpacedWord(group, 14, 36); markSpacedWord(group, 18, 13); markSpacedWord(group, 21, 54); markSpacedWord(group, 25, 31)
                markSpacedWord(group, 29, 8); markSpacedWord(group, 32, 49); markSpacedWord(group, 36, 26); markSpacedWord(group, 40, 3)
                markSpacedWord(group, 43, 44); markSpacedWord(group, 47, 21); markSpacedWord(group, 50, 62); markSpacedWord(group, 54, 39)
                markSpacedWord(group, 58, 16); markSpacedWord(group, 61, 57); markSpacedWord(group, 65, 34); markSpacedWord(group, 69, 11)
                markSpacedWord(group, 72, 52); markSpacedWord(group, 76, 29); markSpacedWord(group, 80, 6); markSpacedWord(group, 83, 47)
                markSpacedWord(group, 87, 24); markSpacedWord(group, 91, 1); markSpacedWord(group, 94, 42); markSpacedWord(group, 98, 19)
                markSpacedWord(group, 101, 60); markSpacedWord(group, 105, 37); markSpacedWord(group, 109, 14); markSpacedWord(group, 112, 55)
                markSpacedWord(group, 116, 32); markSpacedWord(group, 120, 9); markSpacedWord(group, 123, 50); markSpacedWord(group, 127, 27)
                markSpacedWord(group, 131, 4); markSpacedWord(group, 134, 45); markSpacedWord(group, 138, 22); markSpacedWord(group, 141, 63)
                markSpacedWord(group, 145, 40); markSpacedWord(group, 149, 17); markSpacedWord(group, 152, 58); markSpacedWord(group, 156, 35)
                markSpacedWord(group, 160, 12); markSpacedWord(group, 163, 53); markSpacedWord(group, 167, 30); markSpacedWord(group, 171, 7)
                markSpacedWord(group, 174, 48); markSpacedWord(group, 178, 25); markSpacedWord(group, 182, 2); markSpacedWord(group, 185, 43)
                markSpacedWord(group, 189, 20); markSpacedWord(group, 192, 61); markSpacedWord(group, 196, 38); markSpacedWord(group, 200, 15)
                markSpacedWord(group, 203, 56); markSpacedWord(group, 207, 33); markSpacedWord(group, 211, 10); markSpacedWord(group, 214, 51)
                markSpacedWord(group, 218, 28); markSpacedWord(group, 222, 5); markSpacedWord(group, 225, 46); markSpacedWord(group, 229, 23)
                offset &+= sweep.stride
            }
        case 235:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 43); markSpacedWord(group, 7, 22); markSpacedWord(group, 11, 1)
                markSpacedWord(group, 14, 44); markSpacedWord(group, 18, 23); markSpacedWord(group, 22, 2); markSpacedWord(group, 25, 45)
                markSpacedWord(group, 29, 24); markSpacedWord(group, 33, 3); markSpacedWord(group, 36, 46); markSpacedWord(group, 40, 25)
                markSpacedWord(group, 44, 4); markSpacedWord(group, 47, 47); markSpacedWord(group, 51, 26); markSpacedWord(group, 55, 5)
                markSpacedWord(group, 58, 48); markSpacedWord(group, 62, 27); markSpacedWord(group, 66, 6); markSpacedWord(group, 69, 49)
                markSpacedWord(group, 73, 28); markSpacedWord(group, 77, 7); markSpacedWord(group, 80, 50); markSpacedWord(group, 84, 29)
                markSpacedWord(group, 88, 8); markSpacedWord(group, 91, 51); markSpacedWord(group, 95, 30); markSpacedWord(group, 99, 9)
                markSpacedWord(group, 102, 52); markSpacedWord(group, 106, 31); markSpacedWord(group, 110, 10); markSpacedWord(group, 113, 53)
                markSpacedWord(group, 117, 32); markSpacedWord(group, 121, 11); markSpacedWord(group, 124, 54); markSpacedWord(group, 128, 33)
                markSpacedWord(group, 132, 12); markSpacedWord(group, 135, 55); markSpacedWord(group, 139, 34); markSpacedWord(group, 143, 13)
                markSpacedWord(group, 146, 56); markSpacedWord(group, 150, 35); markSpacedWord(group, 154, 14); markSpacedWord(group, 157, 57)
                markSpacedWord(group, 161, 36); markSpacedWord(group, 165, 15); markSpacedWord(group, 168, 58); markSpacedWord(group, 172, 37)
                markSpacedWord(group, 176, 16); markSpacedWord(group, 179, 59); markSpacedWord(group, 183, 38); markSpacedWord(group, 187, 17)
                markSpacedWord(group, 190, 60); markSpacedWord(group, 194, 39); markSpacedWord(group, 198, 18); markSpacedWord(group, 201, 61)
                markSpacedWord(group, 205, 40); markSpacedWord(group, 209, 19); markSpacedWord(group, 212, 62); markSpacedWord(group, 216, 41)
                markSpacedWord(group, 220, 20); markSpacedWord(group, 223, 63); markSpacedWord(group, 227, 42); markSpacedWord(group, 231, 21)
                offset &+= sweep.stride
            }
        case 237:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 45); markSpacedWord(group, 7, 26); markSpacedWord(group, 11, 7)
                markSpacedWord(group, 14, 52); markSpacedWord(group, 18, 33); markSpacedWord(group, 22, 14); markSpacedWord(group, 25, 59)
                markSpacedWord(group, 29, 40); markSpacedWord(group, 33, 21); markSpacedWord(group, 37, 2); markSpacedWord(group, 40, 47)
                markSpacedWord(group, 44, 28); markSpacedWord(group, 48, 9); markSpacedWord(group, 51, 54); markSpacedWord(group, 55, 35)
                markSpacedWord(group, 59, 16); markSpacedWord(group, 62, 61); markSpacedWord(group, 66, 42); markSpacedWord(group, 70, 23)
                markSpacedWord(group, 74, 4); markSpacedWord(group, 77, 49); markSpacedWord(group, 81, 30); markSpacedWord(group, 85, 11)
                markSpacedWord(group, 88, 56); markSpacedWord(group, 92, 37); markSpacedWord(group, 96, 18); markSpacedWord(group, 99, 63)
                markSpacedWord(group, 103, 44); markSpacedWord(group, 107, 25); markSpacedWord(group, 111, 6); markSpacedWord(group, 114, 51)
                markSpacedWord(group, 118, 32); markSpacedWord(group, 122, 13); markSpacedWord(group, 125, 58); markSpacedWord(group, 129, 39)
                markSpacedWord(group, 133, 20); markSpacedWord(group, 137, 1); markSpacedWord(group, 140, 46); markSpacedWord(group, 144, 27)
                markSpacedWord(group, 148, 8); markSpacedWord(group, 151, 53); markSpacedWord(group, 155, 34); markSpacedWord(group, 159, 15)
                markSpacedWord(group, 162, 60); markSpacedWord(group, 166, 41); markSpacedWord(group, 170, 22); markSpacedWord(group, 174, 3)
                markSpacedWord(group, 177, 48); markSpacedWord(group, 181, 29); markSpacedWord(group, 185, 10); markSpacedWord(group, 188, 55)
                markSpacedWord(group, 192, 36); markSpacedWord(group, 196, 17); markSpacedWord(group, 199, 62); markSpacedWord(group, 203, 43)
                markSpacedWord(group, 207, 24); markSpacedWord(group, 211, 5); markSpacedWord(group, 214, 50); markSpacedWord(group, 218, 31)
                markSpacedWord(group, 222, 12); markSpacedWord(group, 225, 57); markSpacedWord(group, 229, 38); markSpacedWord(group, 233, 19)
                offset &+= sweep.stride
            }
        case 239:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 47); markSpacedWord(group, 7, 30); markSpacedWord(group, 11, 13)
                markSpacedWord(group, 14, 60); markSpacedWord(group, 18, 43); markSpacedWord(group, 22, 26); markSpacedWord(group, 26, 9)
                markSpacedWord(group, 29, 56); markSpacedWord(group, 33, 39); markSpacedWord(group, 37, 22); markSpacedWord(group, 41, 5)
                markSpacedWord(group, 44, 52); markSpacedWord(group, 48, 35); markSpacedWord(group, 52, 18); markSpacedWord(group, 56, 1)
                markSpacedWord(group, 59, 48); markSpacedWord(group, 63, 31); markSpacedWord(group, 67, 14); markSpacedWord(group, 70, 61)
                markSpacedWord(group, 74, 44); markSpacedWord(group, 78, 27); markSpacedWord(group, 82, 10); markSpacedWord(group, 85, 57)
                markSpacedWord(group, 89, 40); markSpacedWord(group, 93, 23); markSpacedWord(group, 97, 6); markSpacedWord(group, 100, 53)
                markSpacedWord(group, 104, 36); markSpacedWord(group, 108, 19); markSpacedWord(group, 112, 2); markSpacedWord(group, 115, 49)
                markSpacedWord(group, 119, 32); markSpacedWord(group, 123, 15); markSpacedWord(group, 126, 62); markSpacedWord(group, 130, 45)
                markSpacedWord(group, 134, 28); markSpacedWord(group, 138, 11); markSpacedWord(group, 141, 58); markSpacedWord(group, 145, 41)
                markSpacedWord(group, 149, 24); markSpacedWord(group, 153, 7); markSpacedWord(group, 156, 54); markSpacedWord(group, 160, 37)
                markSpacedWord(group, 164, 20); markSpacedWord(group, 168, 3); markSpacedWord(group, 171, 50); markSpacedWord(group, 175, 33)
                markSpacedWord(group, 179, 16); markSpacedWord(group, 182, 63); markSpacedWord(group, 186, 46); markSpacedWord(group, 190, 29)
                markSpacedWord(group, 194, 12); markSpacedWord(group, 197, 59); markSpacedWord(group, 201, 42); markSpacedWord(group, 205, 25)
                markSpacedWord(group, 209, 8); markSpacedWord(group, 212, 55); markSpacedWord(group, 216, 38); markSpacedWord(group, 220, 21)
                markSpacedWord(group, 224, 4); markSpacedWord(group, 227, 51); markSpacedWord(group, 231, 34); markSpacedWord(group, 235, 17)
                offset &+= sweep.stride
            }
        case 241:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 49); markSpacedWord(group, 7, 34); markSpacedWord(group, 11, 19)
                markSpacedWord(group, 15, 4); markSpacedWord(group, 18, 53); markSpacedWord(group, 22, 38); markSpacedWord(group, 26, 23)
                markSpacedWord(group, 30, 8); markSpacedWord(group, 33, 57); markSpacedWord(group, 37, 42); markSpacedWord(group, 41, 27)
                markSpacedWord(group, 45, 12); markSpacedWord(group, 48, 61); markSpacedWord(group, 52, 46); markSpacedWord(group, 56, 31)
                markSpacedWord(group, 60, 16); markSpacedWord(group, 64, 1); markSpacedWord(group, 67, 50); markSpacedWord(group, 71, 35)
                markSpacedWord(group, 75, 20); markSpacedWord(group, 79, 5); markSpacedWord(group, 82, 54); markSpacedWord(group, 86, 39)
                markSpacedWord(group, 90, 24); markSpacedWord(group, 94, 9); markSpacedWord(group, 97, 58); markSpacedWord(group, 101, 43)
                markSpacedWord(group, 105, 28); markSpacedWord(group, 109, 13); markSpacedWord(group, 112, 62); markSpacedWord(group, 116, 47)
                markSpacedWord(group, 120, 32); markSpacedWord(group, 124, 17); markSpacedWord(group, 128, 2); markSpacedWord(group, 131, 51)
                markSpacedWord(group, 135, 36); markSpacedWord(group, 139, 21); markSpacedWord(group, 143, 6); markSpacedWord(group, 146, 55)
                markSpacedWord(group, 150, 40); markSpacedWord(group, 154, 25); markSpacedWord(group, 158, 10); markSpacedWord(group, 161, 59)
                markSpacedWord(group, 165, 44); markSpacedWord(group, 169, 29); markSpacedWord(group, 173, 14); markSpacedWord(group, 176, 63)
                markSpacedWord(group, 180, 48); markSpacedWord(group, 184, 33); markSpacedWord(group, 188, 18); markSpacedWord(group, 192, 3)
                markSpacedWord(group, 195, 52); markSpacedWord(group, 199, 37); markSpacedWord(group, 203, 22); markSpacedWord(group, 207, 7)
                markSpacedWord(group, 210, 56); markSpacedWord(group, 214, 41); markSpacedWord(group, 218, 26); markSpacedWord(group, 222, 11)
                markSpacedWord(group, 225, 60); markSpacedWord(group, 229, 45); markSpacedWord(group, 233, 30); markSpacedWord(group, 237, 15)
                offset &+= sweep.stride
            }
        case 243:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 51); markSpacedWord(group, 7, 38); markSpacedWord(group, 11, 25)
                markSpacedWord(group, 15, 12); markSpacedWord(group, 18, 63); markSpacedWord(group, 22, 50); markSpacedWord(group, 26, 37)
                markSpacedWord(group, 30, 24); markSpacedWord(group, 34, 11); markSpacedWord(group, 37, 62); markSpacedWord(group, 41, 49)
                markSpacedWord(group, 45, 36); markSpacedWord(group, 49, 23); markSpacedWord(group, 53, 10); markSpacedWord(group, 56, 61)
                markSpacedWord(group, 60, 48); markSpacedWord(group, 64, 35); markSpacedWord(group, 68, 22); markSpacedWord(group, 72, 9)
                markSpacedWord(group, 75, 60); markSpacedWord(group, 79, 47); markSpacedWord(group, 83, 34); markSpacedWord(group, 87, 21)
                markSpacedWord(group, 91, 8); markSpacedWord(group, 94, 59); markSpacedWord(group, 98, 46); markSpacedWord(group, 102, 33)
                markSpacedWord(group, 106, 20); markSpacedWord(group, 110, 7); markSpacedWord(group, 113, 58); markSpacedWord(group, 117, 45)
                markSpacedWord(group, 121, 32); markSpacedWord(group, 125, 19); markSpacedWord(group, 129, 6); markSpacedWord(group, 132, 57)
                markSpacedWord(group, 136, 44); markSpacedWord(group, 140, 31); markSpacedWord(group, 144, 18); markSpacedWord(group, 148, 5)
                markSpacedWord(group, 151, 56); markSpacedWord(group, 155, 43); markSpacedWord(group, 159, 30); markSpacedWord(group, 163, 17)
                markSpacedWord(group, 167, 4); markSpacedWord(group, 170, 55); markSpacedWord(group, 174, 42); markSpacedWord(group, 178, 29)
                markSpacedWord(group, 182, 16); markSpacedWord(group, 186, 3); markSpacedWord(group, 189, 54); markSpacedWord(group, 193, 41)
                markSpacedWord(group, 197, 28); markSpacedWord(group, 201, 15); markSpacedWord(group, 205, 2); markSpacedWord(group, 208, 53)
                markSpacedWord(group, 212, 40); markSpacedWord(group, 216, 27); markSpacedWord(group, 220, 14); markSpacedWord(group, 224, 1)
                markSpacedWord(group, 227, 52); markSpacedWord(group, 231, 39); markSpacedWord(group, 235, 26); markSpacedWord(group, 239, 13)
                offset &+= sweep.stride
            }
        case 245:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 53); markSpacedWord(group, 7, 42); markSpacedWord(group, 11, 31)
                markSpacedWord(group, 15, 20); markSpacedWord(group, 19, 9); markSpacedWord(group, 22, 62); markSpacedWord(group, 26, 51)
                markSpacedWord(group, 30, 40); markSpacedWord(group, 34, 29); markSpacedWord(group, 38, 18); markSpacedWord(group, 42, 7)
                markSpacedWord(group, 45, 60); markSpacedWord(group, 49, 49); markSpacedWord(group, 53, 38); markSpacedWord(group, 57, 27)
                markSpacedWord(group, 61, 16); markSpacedWord(group, 65, 5); markSpacedWord(group, 68, 58); markSpacedWord(group, 72, 47)
                markSpacedWord(group, 76, 36); markSpacedWord(group, 80, 25); markSpacedWord(group, 84, 14); markSpacedWord(group, 88, 3)
                markSpacedWord(group, 91, 56); markSpacedWord(group, 95, 45); markSpacedWord(group, 99, 34); markSpacedWord(group, 103, 23)
                markSpacedWord(group, 107, 12); markSpacedWord(group, 111, 1); markSpacedWord(group, 114, 54); markSpacedWord(group, 118, 43)
                markSpacedWord(group, 122, 32); markSpacedWord(group, 126, 21); markSpacedWord(group, 130, 10); markSpacedWord(group, 133, 63)
                markSpacedWord(group, 137, 52); markSpacedWord(group, 141, 41); markSpacedWord(group, 145, 30); markSpacedWord(group, 149, 19)
                markSpacedWord(group, 153, 8); markSpacedWord(group, 156, 61); markSpacedWord(group, 160, 50); markSpacedWord(group, 164, 39)
                markSpacedWord(group, 168, 28); markSpacedWord(group, 172, 17); markSpacedWord(group, 176, 6); markSpacedWord(group, 179, 59)
                markSpacedWord(group, 183, 48); markSpacedWord(group, 187, 37); markSpacedWord(group, 191, 26); markSpacedWord(group, 195, 15)
                markSpacedWord(group, 199, 4); markSpacedWord(group, 202, 57); markSpacedWord(group, 206, 46); markSpacedWord(group, 210, 35)
                markSpacedWord(group, 214, 24); markSpacedWord(group, 218, 13); markSpacedWord(group, 222, 2); markSpacedWord(group, 225, 55)
                markSpacedWord(group, 229, 44); markSpacedWord(group, 233, 33); markSpacedWord(group, 237, 22); markSpacedWord(group, 241, 11)
                offset &+= sweep.stride
            }
        case 247:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 55); markSpacedWord(group, 7, 46); markSpacedWord(group, 11, 37)
                markSpacedWord(group, 15, 28); markSpacedWord(group, 19, 19); markSpacedWord(group, 23, 10); markSpacedWord(group, 27, 1)
                markSpacedWord(group, 30, 56); markSpacedWord(group, 34, 47); markSpacedWord(group, 38, 38); markSpacedWord(group, 42, 29)
                markSpacedWord(group, 46, 20); markSpacedWord(group, 50, 11); markSpacedWord(group, 54, 2); markSpacedWord(group, 57, 57)
                markSpacedWord(group, 61, 48); markSpacedWord(group, 65, 39); markSpacedWord(group, 69, 30); markSpacedWord(group, 73, 21)
                markSpacedWord(group, 77, 12); markSpacedWord(group, 81, 3); markSpacedWord(group, 84, 58); markSpacedWord(group, 88, 49)
                markSpacedWord(group, 92, 40); markSpacedWord(group, 96, 31); markSpacedWord(group, 100, 22); markSpacedWord(group, 104, 13)
                markSpacedWord(group, 108, 4); markSpacedWord(group, 111, 59); markSpacedWord(group, 115, 50); markSpacedWord(group, 119, 41)
                markSpacedWord(group, 123, 32); markSpacedWord(group, 127, 23); markSpacedWord(group, 131, 14); markSpacedWord(group, 135, 5)
                markSpacedWord(group, 138, 60); markSpacedWord(group, 142, 51); markSpacedWord(group, 146, 42); markSpacedWord(group, 150, 33)
                markSpacedWord(group, 154, 24); markSpacedWord(group, 158, 15); markSpacedWord(group, 162, 6); markSpacedWord(group, 165, 61)
                markSpacedWord(group, 169, 52); markSpacedWord(group, 173, 43); markSpacedWord(group, 177, 34); markSpacedWord(group, 181, 25)
                markSpacedWord(group, 185, 16); markSpacedWord(group, 189, 7); markSpacedWord(group, 192, 62); markSpacedWord(group, 196, 53)
                markSpacedWord(group, 200, 44); markSpacedWord(group, 204, 35); markSpacedWord(group, 208, 26); markSpacedWord(group, 212, 17)
                markSpacedWord(group, 216, 8); markSpacedWord(group, 219, 63); markSpacedWord(group, 223, 54); markSpacedWord(group, 227, 45)
                markSpacedWord(group, 231, 36); markSpacedWord(group, 235, 27); markSpacedWord(group, 239, 18); markSpacedWord(group, 243, 9)
                offset &+= sweep.stride
            }
        case 249:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 57); markSpacedWord(group, 7, 50); markSpacedWord(group, 11, 43)
                markSpacedWord(group, 15, 36); markSpacedWord(group, 19, 29); markSpacedWord(group, 23, 22); markSpacedWord(group, 27, 15)
                markSpacedWord(group, 31, 8); markSpacedWord(group, 35, 1); markSpacedWord(group, 38, 58); markSpacedWord(group, 42, 51)
                markSpacedWord(group, 46, 44); markSpacedWord(group, 50, 37); markSpacedWord(group, 54, 30); markSpacedWord(group, 58, 23)
                markSpacedWord(group, 62, 16); markSpacedWord(group, 66, 9); markSpacedWord(group, 70, 2); markSpacedWord(group, 73, 59)
                markSpacedWord(group, 77, 52); markSpacedWord(group, 81, 45); markSpacedWord(group, 85, 38); markSpacedWord(group, 89, 31)
                markSpacedWord(group, 93, 24); markSpacedWord(group, 97, 17); markSpacedWord(group, 101, 10); markSpacedWord(group, 105, 3)
                markSpacedWord(group, 108, 60); markSpacedWord(group, 112, 53); markSpacedWord(group, 116, 46); markSpacedWord(group, 120, 39)
                markSpacedWord(group, 124, 32); markSpacedWord(group, 128, 25); markSpacedWord(group, 132, 18); markSpacedWord(group, 136, 11)
                markSpacedWord(group, 140, 4); markSpacedWord(group, 143, 61); markSpacedWord(group, 147, 54); markSpacedWord(group, 151, 47)
                markSpacedWord(group, 155, 40); markSpacedWord(group, 159, 33); markSpacedWord(group, 163, 26); markSpacedWord(group, 167, 19)
                markSpacedWord(group, 171, 12); markSpacedWord(group, 175, 5); markSpacedWord(group, 178, 62); markSpacedWord(group, 182, 55)
                markSpacedWord(group, 186, 48); markSpacedWord(group, 190, 41); markSpacedWord(group, 194, 34); markSpacedWord(group, 198, 27)
                markSpacedWord(group, 202, 20); markSpacedWord(group, 206, 13); markSpacedWord(group, 210, 6); markSpacedWord(group, 213, 63)
                markSpacedWord(group, 217, 56); markSpacedWord(group, 221, 49); markSpacedWord(group, 225, 42); markSpacedWord(group, 229, 35)
                markSpacedWord(group, 233, 28); markSpacedWord(group, 237, 21); markSpacedWord(group, 241, 14); markSpacedWord(group, 245, 7)
                offset &+= sweep.stride
            }
        case 251:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 59); markSpacedWord(group, 7, 54); markSpacedWord(group, 11, 49)
                markSpacedWord(group, 15, 44); markSpacedWord(group, 19, 39); markSpacedWord(group, 23, 34); markSpacedWord(group, 27, 29)
                markSpacedWord(group, 31, 24); markSpacedWord(group, 35, 19); markSpacedWord(group, 39, 14); markSpacedWord(group, 43, 9)
                markSpacedWord(group, 47, 4); markSpacedWord(group, 50, 63); markSpacedWord(group, 54, 58); markSpacedWord(group, 58, 53)
                markSpacedWord(group, 62, 48); markSpacedWord(group, 66, 43); markSpacedWord(group, 70, 38); markSpacedWord(group, 74, 33)
                markSpacedWord(group, 78, 28); markSpacedWord(group, 82, 23); markSpacedWord(group, 86, 18); markSpacedWord(group, 90, 13)
                markSpacedWord(group, 94, 8); markSpacedWord(group, 98, 3); markSpacedWord(group, 101, 62); markSpacedWord(group, 105, 57)
                markSpacedWord(group, 109, 52); markSpacedWord(group, 113, 47); markSpacedWord(group, 117, 42); markSpacedWord(group, 121, 37)
                markSpacedWord(group, 125, 32); markSpacedWord(group, 129, 27); markSpacedWord(group, 133, 22); markSpacedWord(group, 137, 17)
                markSpacedWord(group, 141, 12); markSpacedWord(group, 145, 7); markSpacedWord(group, 149, 2); markSpacedWord(group, 152, 61)
                markSpacedWord(group, 156, 56); markSpacedWord(group, 160, 51); markSpacedWord(group, 164, 46); markSpacedWord(group, 168, 41)
                markSpacedWord(group, 172, 36); markSpacedWord(group, 176, 31); markSpacedWord(group, 180, 26); markSpacedWord(group, 184, 21)
                markSpacedWord(group, 188, 16); markSpacedWord(group, 192, 11); markSpacedWord(group, 196, 6); markSpacedWord(group, 200, 1)
                markSpacedWord(group, 203, 60); markSpacedWord(group, 207, 55); markSpacedWord(group, 211, 50); markSpacedWord(group, 215, 45)
                markSpacedWord(group, 219, 40); markSpacedWord(group, 223, 35); markSpacedWord(group, 227, 30); markSpacedWord(group, 231, 25)
                markSpacedWord(group, 235, 20); markSpacedWord(group, 239, 15); markSpacedWord(group, 243, 10); markSpacedWord(group, 247, 5)
                offset &+= sweep.stride
            }
        case 253:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 61); markSpacedWord(group, 7, 58); markSpacedWord(group, 11, 55)
                markSpacedWord(group, 15, 52); markSpacedWord(group, 19, 49); markSpacedWord(group, 23, 46); markSpacedWord(group, 27, 43)
                markSpacedWord(group, 31, 40); markSpacedWord(group, 35, 37); markSpacedWord(group, 39, 34); markSpacedWord(group, 43, 31)
                markSpacedWord(group, 47, 28); markSpacedWord(group, 51, 25); markSpacedWord(group, 55, 22); markSpacedWord(group, 59, 19)
                markSpacedWord(group, 63, 16); markSpacedWord(group, 67, 13); markSpacedWord(group, 71, 10); markSpacedWord(group, 75, 7)
                markSpacedWord(group, 79, 4); markSpacedWord(group, 83, 1); markSpacedWord(group, 86, 62); markSpacedWord(group, 90, 59)
                markSpacedWord(group, 94, 56); markSpacedWord(group, 98, 53); markSpacedWord(group, 102, 50); markSpacedWord(group, 106, 47)
                markSpacedWord(group, 110, 44); markSpacedWord(group, 114, 41); markSpacedWord(group, 118, 38); markSpacedWord(group, 122, 35)
                markSpacedWord(group, 126, 32); markSpacedWord(group, 130, 29); markSpacedWord(group, 134, 26); markSpacedWord(group, 138, 23)
                markSpacedWord(group, 142, 20); markSpacedWord(group, 146, 17); markSpacedWord(group, 150, 14); markSpacedWord(group, 154, 11)
                markSpacedWord(group, 158, 8); markSpacedWord(group, 162, 5); markSpacedWord(group, 166, 2); markSpacedWord(group, 169, 63)
                markSpacedWord(group, 173, 60); markSpacedWord(group, 177, 57); markSpacedWord(group, 181, 54); markSpacedWord(group, 185, 51)
                markSpacedWord(group, 189, 48); markSpacedWord(group, 193, 45); markSpacedWord(group, 197, 42); markSpacedWord(group, 201, 39)
                markSpacedWord(group, 205, 36); markSpacedWord(group, 209, 33); markSpacedWord(group, 213, 30); markSpacedWord(group, 217, 27)
                markSpacedWord(group, 221, 24); markSpacedWord(group, 225, 21); markSpacedWord(group, 229, 18); markSpacedWord(group, 233, 15)
                markSpacedWord(group, 237, 12); markSpacedWord(group, 241, 9); markSpacedWord(group, 245, 6); markSpacedWord(group, 249, 3)
                offset &+= sweep.stride
            }
        case 255:
            while offset != sweep.stop {
                let group = bytes + offset
                markSpacedWord(group, 0, 0); markSpacedWord(group, 3, 63); markSpacedWord(group, 7, 62); markSpacedWord(group, 11, 61)
                markSpacedWord(group, 15, 60); markSpacedWord(group, 19, 59); markSpacedWord(group, 23, 58); markSpacedWord(group, 27, 57)
                markSpacedWord(group, 31, 56); markSpacedWord(group, 35, 55); markSpacedWord(group, 39, 54); markSpacedWord(group, 43, 53)
                markSpacedWord(group, 47, 52); markSpacedWord(group, 51, 51); markSpacedWord(group, 55, 50); markSpacedWord(group, 59, 49)
                markSpacedWord(group, 63, 48); markSpacedWord(group, 67, 47); markSpacedWord(group, 71, 46); markSpacedWord(group, 75, 45)
                markSpacedWord(group, 79, 44); markSpacedWord(group, 83, 43); markSpacedWord(group, 87, 42); markSpacedWord(group, 91, 41)
                markSpacedWord(group, 95, 40); markSpacedWord(group, 99, 39); markSpacedWord(group, 103, 38); markSpacedWord(group, 107, 37)
                markSpacedWord(group, 111, 36); markSpacedWord(group, 115, 35); markSpacedWord(group, 119, 34); markSpacedWord(group, 123, 33)
                markSpacedWord(group, 127, 32); markSpacedWord(group, 131, 31); markSpacedWord(group, 135, 30); markSpacedWord(group, 139, 29)
                markSpacedWord(group, 143, 28); markSpacedWord(group, 147, 27); markSpacedWord(group, 151, 26); markSpacedWord(group, 155, 25)
                markSpacedWord(group, 159, 24); markSpacedWord(group, 163, 23); markSpacedWord(group, 167, 22); markSpacedWord(group, 171, 21)
                markSpacedWord(group, 175, 20); markSpacedWord(group, 179, 19); markSpacedWord(group, 183, 18); markSpacedWord(group, 187, 17)
                markSpacedWord(group, 191, 16); markSpacedWord(group, 195, 15); markSpacedWord(group, 199, 14); markSpacedWord(group, 203, 13)
                markSpacedWord(group, 207, 12); markSpacedWord(group, 211, 11); markSpacedWord(group, 215, 10); markSpacedWord(group, 219, 9)
                markSpacedWord(group, 223, 8); markSpacedWord(group, 227, 7); markSpacedWord(group, 231, 6); markSpacedWord(group, 235, 5)
                markSpacedWord(group, 239, 4); markSpacedWord(group, 243, 3); markSpacedWord(group, 247, 2); markSpacedWord(group, 251, 1)
                offset &+= sweep.stride
            }
        default:
            preconditionFailure("Spaced marking requires an odd factor from 113 to 255")
        }
        // END GENERATED SPACED 64
    }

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
